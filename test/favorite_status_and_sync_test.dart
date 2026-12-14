import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/account_library_api.dart';
import 'package:flutterweibo/feed/account_library_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';
import 'package:material_ui/material_ui.dart';

const _badge = ValueKey('post-bookmarked-123');
const _post = WeiboPost(id: '123', author: '作者', text: '微博正文');
const _bookmarkPath = '/ajax/statuses/createFavorites';
const _unbookmarkPath = '/ajax/statuses/destoryFavorites';

Future<Map<String, dynamic>> _config(Uri _) async => {
      'ok': 1,
      'data': {'login': true, 'st': 'test-token', 'uid': '42'},
    };

Map<String, dynamic> _postRow([bool? favorited]) => {
      'idstr': '123',
      'text': _post.text,
      'attitudes_status': 0,
      if (favorited != null) 'favorited': favorited,
    };

Map<String, dynamic> _mobilePost([bool? favorited]) =>
    {'ok': 1, 'data': _postRow(favorited)};

AccountLibraryApi _libraryApi(
        {bool Function()? hasFavorite, List<Object>? tags}) =>
    AccountLibraryApi(getJson: (uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '42'};
      expect(uri.path, '/ajax/favorites/all_fav');
      return {
        'ok': 1,
        'total_page': 1,
        'data': {
          'status': [
            if (hasFavorite?.call() ?? true)
              {..._postRow(), if (tags != null) 'tags': tags},
          ],
        },
      };
    });

Widget _app(PostActionsApi actions, Widget home, {ReadingStore? store}) {
  final app = PostActions(
    api: actions,
    child: MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    ),
  );
  return store == null ? app : ReadingScope(store: store, child: app);
}

// Keep real favorite notifications while avoiding history and offline I/O.
class _WidgetReadingStore extends ReadingStore {
  @override
  Future<void> record(String uid, WeiboPost post) async {}

  @override
  Future<Map<String, dynamic>> loadSharedSnapshot(
          String uid, String key) async =>
      {};

  @override
  Future<void> saveSharedSnapshot(
    String uid,
    String key,
    Map<String, dynamic> value, {
    String category = 'reading',
    bool protect = false,
    bool authoritative = false,
    int? expectedGeneration,
  }) async {}
}

void main() {
  for (final mobileFavorite in [null, false]) {
    test('detail merges desktop favorites when mobile says $mobileFavorite',
        () async {
      final reads = <String>[];
      final api = PostDetailApi(
        canReadDesktopMedia: () => true,
        getJson: (uri) async {
          reads.add(uri.path);
          if (uri.path == '/ajax/statuses/show') {
            return {..._postRow(), 'is_favorite': 1};
          }
          return _mobilePost(mobileFavorite);
        },
      );

      final detail = await api.fetchPost('123');
      expect(reads, ['/statuses/show', '/ajax/statuses/show']);
      expect(detail.favorited, isTrue);
      expect(detail.post.favorited, isTrue);
      expect(detail.post.favoritedObservedAt, isNull);
    });
  }

  test(
      'favorite status prefers explicit desktop values and falls back to mobile',
      () async {
    bool? desktopFavorite = false;
    final reads = <String>[];
    final api = PostDetailApi(getJson: (uri) async {
      reads.add(uri.path);
      return uri.host == 'weibo.com'
          ? _postRow(desktopFavorite)
          : _mobilePost(true);
    });

    expect(await api.fetchFavoriteStatus('123'), isFalse);
    expect(reads, ['/ajax/statuses/show']);
    desktopFavorite = null;
    reads.clear();
    expect(await api.fetchFavoriteStatus('123'), isTrue);
    expect(reads, ['/ajax/statuses/show', '/statuses/show']);
  });

  test('favorite library stamps membership and retains tag assignments',
      () async {
    final tagCases = <List<Object>?>[
      null,
      [],
      [
        {'id': '7', 'tag': '稍后阅读', 'count': 2},
      ],
    ];
    for (final tags in tagCases) {
      final page = await _libraryApi(tags: tags)
          .fetch(AccountLibraryTab.favorites, '42', null);
      final post = page.posts.single;
      expect(post.favorited, isTrue);
      expect(post.favorite?.observedAt, greaterThan(0));
      expect(post.favoriteTags?.length, tags?.length);
      if (tags?.isNotEmpty == true) {
        final tag = post.favoriteTags!.single;
        expect((tag.id, tag.name, tag.count), ('7', '稍后阅读', 2));
      }
    }
  });

  test('favorite observations are ordered, capped, and scoped to the owner',
      () {
    final store = ReadingStore()..owner.value = '42';
    addTearDown(store.dispose);
    store.recordFavorite('42', '123', false, observedAt: 20);
    store.recordFavorites('42', {'123': true, '0': true}, observedAt: 19);
    store.recordFavorite('99', '123', true, observedAt: 21);
    expect(store.favorites.value, {'123': (favorited: false, observedAt: 20)});

    store.recordFavorites(
      '42',
      {for (var id = 1000; id < 1500; id++) '$id': true},
      observedAt: 21,
    );
    expect(store.favorites.value, hasLength(500));
    expect(store.favorites.value.containsKey('123'), isFalse);
    expect(store.favorites.value.keys.first, '1000');

    store.owner.value = '99';
    expect(store.favorites.value, isEmpty);
  });

  test('favorite mutations try mobile before falling back to desktop JSON',
      () async {
    final paths = <String>[];
    final api = PostActionsApi(
      getJson: _config,
      desktopGetJson: (uri) async {
        expect(uri.host, 'weibo.com');
        expect(uri.path, '/ajax/statuses/config');
        return {'ok': 1, 'data': '42'};
      },
      postForm: (uri, form) async {
        paths.add(uri.path);
        expect(form, {'id': '123', 'st': 'test-token'});
        return {'ok': 0, 'msg': '操作失败'};
      },
      desktopPostJson: (uri, json) async {
        expect(uri.host, 'weibo.com');
        paths.add(uri.path);
        expect(json, {'id': '123'});
        return {'ok': uri.path == _bookmarkPath ? 1 : true};
      },
    );
    await api.setFavorited('123', true);
    await api.setFavorited('123', false);
    expect(paths, [
      '/api/statuses/createfav',
      _bookmarkPath,
      '/api/statuses/destroyfav',
      _unbookmarkPath,
    ]);
  });

  test('desktop transport sends allowlisted favorite writes as JSON', () async {
    final client = _TestHttpClient(
      (_, __, ___) async => _TestResponse(200, '{"ok":1}'),
    );
    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(
        site: WeiboSite.desktop,
        store: _TestCookieStore(WeiboSite.desktop),
      );
      final transport = WeiboTransport(session);
      addTearDown(session.dispose);
      addTearDown(transport.close);

      for (final path in [_bookmarkPath, _unbookmarkPath]) {
        await transport.postJson(Uri.https('weibo.com', path), {'id': '123'});
      }
      expect(
        () => transport.postJson(
          Uri.https('weibo.com', '/ajax/statuses/destroyFavorites'),
          {'id': '123'},
        ),
        throwsA(isA<FeedException>()),
      );
    }, createHttpClient: (_) => client);

    expect(client.calls.map((call) => call.$2.path),
        [_bookmarkPath, _unbookmarkPath]);
    for (final (method, _, request) in client.calls) {
      expect(method, 'POST');
      expect(request.rawHeaders.values[io.HttpHeaders.contentTypeHeader],
          contains('application/json'));
      expect(jsonDecode(request.body.toString()), {'id': '123'});
    }
  });

  testWidgets('detail unbookmark wins over a pending read and syncs both lists',
      (tester) async {
    final store = _WidgetReadingStore()..owner.value = '42';
    addTearDown(store.dispose);
    final response = Completer<Map<String, dynamic>>();
    final detailApi = PostDetailApi(getJson: (uri) async {
      if (uri.path == '/statuses/show') return response.future;
      return {
        'ok': 1,
        'data': {'data': [], 'max': 0},
      };
    });
    var hasFavorite = true;
    final actions = PostActionsApi(
      getJson: _config,
      postForm: (uri, _) async {
        expect(uri.path, '/api/statuses/destroyfav');
        hasFavorite = false;
        return {'ok': 1};
      },
    );
    const timelineCard = ValueKey('timeline-card');
    await tester.pumpWidget(_app(
      actions,
      Scaffold(
        body: Column(children: [
          const PostCard(key: timelineCard, post: _post, showMetrics: false),
          Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => PostDetailPage(
                  initial: const WeiboPost(
                    id: '123',
                    author: '作者',
                    text: '详情正文',
                    favorited: true,
                  ),
                  api: detailApi,
                ),
              )),
              child: const Text('打开详情'),
            ),
          ),
          Expanded(
            child: AccountLibraryPage(
              uid: '42',
              api: _libraryApi(hasFavorite: () => hasFavorite),
              detailApi: detailApi,
              onLogin: () {},
              embeddedTab: AccountLibraryTab.favorites,
            ),
          ),
        ]),
      ),
      store: store,
    ));
    await tester.pumpAndSettle();

    Finder badgeIn(Finder parent) =>
        find.descendant(of: parent, matching: find.byKey(_badge));
    final library = find.byType(AccountLibraryPage, skipOffstage: false);
    final feed = tester
        .widget<FeedList>(find.descendant(
          of: library,
          matching: find.byType(FeedList, skipOffstage: false),
          skipOffstage: false,
        ))
        .controller;
    expect(feed.posts.single.id, '123');
    expect(badgeIn(find.byKey(timelineCard)), findsOneWidget);

    await tester.tap(find.text('打开详情'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final detailBadge = badgeIn(find.byType(PostDetailPage));
    expect(detailBadge, findsOneWidget);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final removeAction = find.text('取消收藏');
    final label = tester.widget<Text>(removeAction);
    expect(label.style?.color,
        Theme.of(tester.element(removeAction)).colorScheme.primary);
    await tester.tap(removeAction);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(hasFavorite, isFalse);
    expect(detailBadge, findsNothing);
    expect(feed.posts, isEmpty);
    expect(store.favorites.value['123']?.favorited, isFalse);

    response.complete(_mobilePost(true));
    await tester.pumpAndSettle();
    expect(detailBadge, findsNothing);
    expect(store.favorites.value['123']?.favorited, isFalse);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(badgeIn(find.byKey(timelineCard)), findsNothing);
    expect(feed.posts, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('card bookmark badge tracks writes and already-bookmarked errors',
      (tester) async {
    final store = _WidgetReadingStore()..owner.value = '42';
    addTearDown(store.dispose);
    final paths = <String>[];
    final actions = PostActionsApi(
      getJson: _config,
      postForm: (uri, _) async {
        paths.add(uri.path);
        return paths.length == 3 ? {'ok': 0, 'msg': '该微博已收藏'} : {'ok': 1};
      },
      desktopPostJson: (_, __) async => throw StateError('unexpected fallback'),
    );
    await tester.pumpWidget(_app(
      actions,
      const Scaffold(body: PostCard(post: _post, showMetrics: false)),
      store: store,
    ));

    Future<void> choose(String action) async {
      await tester.longPress(find.text(_post.text));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }

    expect(find.byKey(_badge), findsNothing);
    await choose('收藏');
    expect(find.byKey(_badge), findsOneWidget);
    expect(find.text('已收藏'), findsOneWidget);
    await choose('取消收藏');
    expect(find.byKey(_badge), findsNothing);
    await choose('收藏');
    expect(find.byKey(_badge), findsOneWidget);
    expect(store.favorites.value['123']?.favorited, isTrue);
    expect(paths, [
      '/api/statuses/createfav',
      '/api/statuses/destroyfav',
      '/api/statuses/createfav',
    ]);
    store.recordFavorite('42', '123', false);
    await tester.pump();
    expect(find.byKey(_badge), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _TestCookieStore extends SessionCookieStore {
  _TestCookieStore(this.site);

  final WeiboSite site;

  @override
  Future<List<Cookie>> read(InAppWebViewController? controller) async {
    final domain = site == WeiboSite.mobile ? '.weibo.cn' : '.weibo.com';
    return [
      Cookie(name: 'SUB', value: 'synthetic-session', domain: domain),
      Cookie(name: 'XSRF-TOKEN', value: 'xsrf-1', domain: domain),
    ];
  }

  @override
  Future<String> userAgent() async => 'test-ua';

  @override
  Future<void> write(io.Cookie cookie) async {}

  @override
  Future<bool> clear() async => true;
}

class _TestHeaders implements io.HttpHeaders {
  final values = <String, Object>{};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestRequest implements io.HttpClientRequest {
  _TestRequest(this._onClose);

  final Future<io.HttpClientResponse> Function(_TestRequest) _onClose;
  final body = StringBuffer();
  final rawHeaders = _TestHeaders();
  @override
  io.HttpHeaders get headers => rawHeaders;
  @override
  bool followRedirects = false;

  @override
  void write(Object? object) => body.write(object);

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}

  @override
  Future<io.HttpClientResponse> close() => _onClose(this);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestResponse extends Stream<List<int>> implements io.HttpClientResponse {
  _TestResponse(this.statusCode, this._body);

  @override
  final int statusCode;
  final String _body;

  @override
  List<io.Cookie> get cookies => const [];

  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(utf8.encode(_body)).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestHttpClient implements io.HttpClient {
  _TestHttpClient(this._handler);

  final Future<io.HttpClientResponse> Function(String, Uri, _TestRequest)
      _handler;
  final calls = <(String, Uri, _TestRequest)>[];

  @override
  Duration? connectionTimeout;

  @override
  Future<io.HttpClientRequest> getUrl(Uri uri) async {
    late final _TestRequest req;
    req = _TestRequest((r) => _handler('GET', uri, r));
    calls.add(('GET', uri, req));
    return req;
  }

  @override
  Future<io.HttpClientRequest> postUrl(Uri uri) async {
    late final _TestRequest req;
    req = _TestRequest((r) => _handler('POST', uri, r));
    calls.add(('POST', uri, req));
    return req;
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
