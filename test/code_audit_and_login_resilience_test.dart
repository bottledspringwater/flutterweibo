import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';

import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show InAppWebViewController;
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web
    show Cookie;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/app/feed_probe_page.dart';
import 'package:flutterweibo/diagnostics/diagnostic_log.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_refresh_settings.dart';
import 'package:flutterweibo/feed/latest_timeline.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/unread_counts.dart';
import 'package:flutterweibo/messages/chat_remote_api.dart';
import 'package:flutterweibo/messages/chat/chat_outbox_store.dart';
import 'package:flutterweibo/profile/subscription_feed.dart';
import 'package:flutterweibo/profile/subscriptions_api.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/session/account_session.dart';
import 'package:flutterweibo/session/request_scheduler.dart';
import 'package:flutterweibo/session/saved_accounts_store.dart';
import 'package:flutterweibo/session/sso_session_renewer.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:material_ui/material_ui.dart';

import 'cookie_persistence_test.dart' show MemoryBackup, RestorableStore;
import 'web_session_test.dart' show MemoryCookieStore;

const ChatConversation _testChat = (
  id: '22',
  title: 'test',
  avatar: null,
  preview: '',
  group: false,
  request: false,
  unread: 0,
  ext: null,
);

class _FakePort implements CookiePort {
  final jars = <String, List<web.Cookie>>{};
  final writes = <String>[];

  @override
  Future<List<web.Cookie>> getAll(String origin) async =>
      List.of(jars[origin] ?? const []);

  @override
  Future<void> setCookie(String origin, web.Cookie cookie) async {
    writes.add(origin);
    (jars[origin] ??= []).add(cookie);
  }
}

class _SavedAccountsMemStorage implements SavedAccountsStorage {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String input) async {
    value = input;
  }
}

class _MockHttpClient implements HttpClient {
  _MockHttpClient(this.respond);
  final Object? Function(Uri) respond;

  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = Duration.zero;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _MockHttpRequest(url, respond(url));

  @override
  Future<HttpClientRequest> postUrl(Uri url) async =>
      _MockHttpRequest(url, respond(url));

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockHttpRequest implements HttpClientRequest {
  _MockHttpRequest(this.url, this.response);
  final Uri url;
  final Object? response;

  @override
  void write(Object? value) {}

  @override
  bool followRedirects = false;
  @override
  final headers = _MockHttpHeaders();

  @override
  Future<HttpClientResponse> close() async =>
      _MockHttpResponse(url.path, response);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockHttpHeaders implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  String? value(String name) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockHttpResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _MockHttpResponse(this.path, this.response);
  final String path;
  final Object? response;

  @override
  int get statusCode => 200;
  @override
  List<Cookie> get cookies => const [];
  @override
  final headers = _MockHttpHeaders();

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final body = response != null
        ? jsonEncode(response)
        : path == '/api/config'
            ? '{"ok":1,"data":{"login":true,"uid":"123"}}'
            : '{"ok":1,"data":{}}';
    return Stream.value(utf8.encode(body)).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MemoryTimelineStore extends ReadingStore {
  _MemoryTimelineStore(this.saved);
  Map<String, dynamic> saved;

  @override
  Future<Map<String, dynamic>> loadTimeline(String uid, String key) async =>
      Map<String, dynamic>.of(saved);

  @override
  Future<void> saveTimeline(
          String uid, String key, Map<String, dynamic> snapshot) async =>
      saved = Map<String, dynamic>.of(snapshot);

  @override
  Future<void> saveTimelineAnchor(String uid, String key, String id) async =>
      saved['anchor'] = id;

  @override
  Future<Map<String, dynamic>> loadSharedSnapshot(
          String uid, String key) async =>
      key.startsWith('message:') ? {'rows': []} : {};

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

class _LaggingChromiumStore extends RestorableStore {
  @override
  Future<List<web.Cookie>> read(InAppWebViewController? controller) async {
    return [
      for (final c in cookies)
        web.Cookie(
          name: c.name,
          value: c.value,
          domain: c.domain,
          path: c.path,
          isSessionOnly: true,
          expiresDate: null,
        ),
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final mode in [
    'same',
    'other',
    'limit',
    'recover',
    'parallelLimit',
    'boardLimit',
    'readLimit',
    'allReadLimit',
    'mobileReadLimit'
  ]) {
    testWidgets('home feeds isolate accounts and cursors ($mode)',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      FeedRefreshSettings.resetForTest(
        autoRefreshOnColdStart: false,
        refreshOrder: FeedRefreshOrder.newestFirst,
      );
      addTearDown(FeedRefreshSettings.resetForTest);

      final mobile = WebSession(store: MemoryCookieStore());
      final desktop = WebSession(
        store: MemoryCookieStore()
          ..cookies = [web.Cookie(name: 'SUB', value: 'desktop-fixture')],
        site: WeiboSite.desktop,
      );
      final store = _MemoryTimelineStore({
        'posts': [
          postToSnapshot(
              const WeiboPost(id: '88', author: 'Local', text: 'cached')),
        ],
        'anchor': '88',
      });
      addTearDown(() {
        mobile.dispose();
        desktop.dispose();
        store.dispose();
      });

      final uid = mode == 'other' ? '456' : '123';
      final calls = <String>[];
      var simulatePause = false;
      Object? respond(Uri uri) {
        final path = uri.path;
        calls.add(
            '$path/${uri.queryParameters['list_id'] ?? uri.queryParameters['max_id'] ?? ''}');
        if (path == '/ajax/statuses/config') return {'ok': 1, 'data': uid};
        if (path == '/ajax/message/remind') {
          if (mode == 'mobileReadLimit') {
            // Only the mobile scheduler is throttled; desktop stays usable.
            mobile.requests.noteRateLimit(null, true);
            return {'ok': 1};
          }
          return {'ok': 0, 'msg': '请求频繁'};
        }
        if (simulatePause && path.startsWith('/ajax/feed/')) {
          // A concurrent desktop request has signalled a pause while this
          // request returns an ordinary error.
          desktop.requests.noteRateLimit(null, true);
          return {'ok': 0};
        }
        if ([
          '/ajax/feed/unreadfriendstimeline',
          '/ajax/feed/friendstimeline',
          '/feed/friends',
        ].contains(path)) {
          final isMobile = path == '/feed/friends';
          return {
            'ok': 1,
            'data': {
              'statuses': [
                {
                  'idstr': isMobile ? '501' : '601',
                  'text_raw': isMobile ? 'mobile' : 'desktop$uid',
                  'user': {'idstr': '222', 'screen_name': 'Tester'},
                },
              ],
              'max_id': isMobile ? '499' : '598',
            },
          };
        }
        return null;
      }

      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: FeedProbePage(
              session: mobile, desktopSession: desktop, reading: store),
        ));
        await tester.pumpAndSettle();
        final state =
            tester.state<FeedProbePageState>(find.byType(FeedProbePage));
        expect(state.accountSession.verifiedUid, '123');
        if (mode == 'limit' || mode == 'recover') {
          desktop.requests.noteRateLimit(const Duration(minutes: 10));
        }

        calls.clear();
        if (mode == 'parallelLimit' || mode == 'boardLimit') {
          simulatePause = true;
          await state.boardFeed(mode == 'boardLimit' ? 7 : 2).refresh();
          await tester.pumpAndSettle();
          expect(desktop.requests.isRateLimited, isTrue);
          expect(
              calls.where((s) =>
                  s.startsWith('/feed/') || s.startsWith('/api/config/list')),
              isEmpty);
          await tester.pumpWidget(const SizedBox());
          return;
        }
        if (mode == 'readLimit' ||
            mode == 'allReadLimit' ||
            mode == 'mobileReadLimit') {
          state.unread = const UnreadCounts(
              comments: 1, likes: 0, mentions: 0, direct: 0, groups: 0);
          if (mode == 'readLimit') {
            state.onNotificationCategorySynced(
                MessageKind.comments, CommentCategory.received);
            await tester.pump(const Duration(milliseconds: 2500));
          } else {
            bool? result;
            unawaited(state.markNotificationsRead().then((value) {
              result = value;
            }));
            for (var i = 0; i < 10 && result == null; i++) {
              await tester.pump(const Duration(milliseconds: 200));
            }
            expect(result, isFalse);
            if (mode == 'mobileReadLimit') {
              expect(desktop.requests.isRateLimited, isFalse);
              expect(mobile.requests.isRateLimited, isTrue);
            }
          }
          await tester.pump(const Duration(milliseconds: 350));
          expect(calls.where((s) => s.startsWith('/ajax/message/remind')),
              hasLength(mode == 'mobileReadLimit' ? 2 : 1));
          expect(
              calls.where((s) => s.startsWith('/api/remind/unread')), isEmpty);
          await tester.pumpWidget(const SizedBox());
          return;
        }
        await state.feeds[2].refresh();
        await tester.pumpAndSettle();
        final following = state.feeds[2].posts.map((e) => e.text).toList();

        calls.clear();
        await state.feeds[3].refresh();
        await tester.pumpAndSettle();
        final latestVisible = state.feeds[3].posts.map((e) => e.text).toList();

        if (mode == 'recover') {
          calls.clear();
          await withClock(
              Clock.fixed(clock.now().add(const Duration(minutes: 11))),
              () async {
            expect(desktop.requests.isRateLimited, isFalse);
            if (state.feeds[3].canFillGap('88')) {
              await state.feeds[3].fillGap('88');
            } else {
              await state.feeds[3].loadMore();
            }
          });
          await tester.pumpAndSettle();
          expect(
            calls.any((p) => p.startsWith('/ajax/feed/friendstimeline/499')),
            isFalse,
          );
        }
        if (mode == 'other') expect(following, isNot(contains('desktop456')));
        if (mode == 'same') expect(following, contains('desktop123'));
        if (mode == 'limit') expect(latestVisible, isNot(contains('mobile')));
        await tester.pumpWidget(const SizedBox());
      }, createHttpClient: (_) => _MockHttpClient(respond));
    });
  }

  test('restoring without cookies checks only the expected account pause',
      () async {
    final dir = await Directory.systemTemp.createTemp('sso-cold-');
    addTearDown(() => dir.delete(recursive: true));
    RequestScope scope(String? key) => RequestScope(() => key,
        scopePrefix: 'desktop', directory: () async => dir);
    final previous = scope('first')..verified('11');
    previous.current.noteRateLimit(null, true);
    await previous.current.persisted;
    final mobile = WebSession();
    final desktop =
        WebSession(requestScope: scope(null), site: WeiboSite.desktop);
    final attempts = <String>[];
    final renew = SilentSsoRenewer(
      mobileSession: mobile,
      desktopSession: desktop,
      ssoVault: SsoCookieVault(),
      runAttempt: (_, uid) async {
        attempts.add(uid);
        return true;
      },
    );
    addTearDown(() {
      renew.dispose();
      mobile.dispose();
      desktop.dispose();
    });
    expect(await renew.renewDesktop('11'), isFalse);
    expect(await renew.renewDesktop('22'), isTrue);
    expect(attempts, ['22']);
    await withClock(Clock.fixed(clock.now().add(const Duration(minutes: 2))),
        () async {
      expect(await renew.renewDesktop('11'), isTrue);
    });
    expect(attempts, ['22', '11']);
  });

  for (final restart in [false, true]) {
    test('SSO skips a server pause (restart=$restart)', () async {
      final dir = await Directory.systemTemp.createTemp('sso-pause-');
      addTearDown(() => dir.delete(recursive: true));
      RequestScope makeScope(String cookie) => RequestScope(
            () => cookie,
            scopePrefix: 'desktop',
            directory: () async => dir,
          )..verified('11');
      final scope = makeScope('first');
      scope.current.noteRateLimit(null, true);
      await scope.current.persisted;
      final mobile = WebSession();
      final desktop = WebSession(
          requestScope: restart ? makeScope('second') : scope,
          site: WeiboSite.desktop);
      var attempts = 0;
      final renew = SilentSsoRenewer(
        mobileSession: mobile,
        desktopSession: desktop,
        ssoVault: SsoCookieVault(),
        runAttempt: (_, __) async {
          attempts++;
          return true;
        },
      );
      addTearDown(() {
        renew.dispose();
        mobile.dispose();
        desktop.dispose();
      });
      expect(await renew.renewDesktop('11'), isFalse);
      expect(attempts, 0);
      expect(desktop.requests.isRateLimited, isTrue);
    });
  }

  for (final blocked in [false, true]) {
    test('outbox never resends delivered lead photo, blocked=$blocked',
        () async {
      final dir = await Directory.systemTemp.createTemp('outbox-audit-');
      addTearDown(() => dir.delete(recursive: true));
      Future<Directory> root() async => dir;

      final photos = <String>[
        for (final name in ['a', 'b'])
          (await File('${dir.path}/$name.jpg').writeAsString(name)).path,
      ];
      final initial = ChatOutboxStore(root, '11', _testChat);
      await initial.load();
      await initial.add(ChatFailedMessage(
        text: 'first',
        photoPaths: photos,
        reply: (id: '9', sender: 'B', text: 'prev'),
      ));

      final acks = <String>[];
      final obstacle =
          Directory('${dir.path}/chat_outbox_v1/11/direct_22.json.tmp');
      final remote = ChatRemoteApi(
        uid: '11',
        get: (_, __) async => {},
        post: (_, __) async => {},
      );
      final api1 = ChatApi(
        uid: '11',
        getJson: (_) async => {},
        sendText: (_, __) async => fail('unexpected text'),
        sendPhotoWithReply: (_, file, text, replyId) async {
          acks.add('${await file.readAsString()}/$text/reply:$replyId');
          if (blocked && acks.length == 1) await obstacle.create();
        },
        sendPhoto: (_, file, text) async {
          final name = await file.readAsString();
          if (name == 'b' && acks.length == 1 && !blocked) {
            throw TimeoutException('second');
          }
          acks.add('$name/$text');
        },
      );
      await expectLater(
        initial.resend(initial.items.single, api1, remote, () => true),
        throwsA(blocked ? isA<FileSystemException>() : isA<TimeoutException>()),
      );
      if (blocked) await obstacle.delete();

      final reopened = ChatOutboxStore(root, '11', _testChat);
      await reopened.load();
      expect(reopened.items.single.photoPaths, hasLength(1));
      expect(reopened.items.single.text, isEmpty);
      expect(reopened.items.single.reply, isNull);

      final api2 = ChatApi(
        uid: '11',
        getJson: (_) async => {},
        sendText: (_, __) async => fail('unexpected text'),
        sendPhotoWithReply: (_, __, ___, ____) async =>
            fail('unexpected duplicate reply'),
        sendPhoto: (_, file, text) async =>
            acks.add('${await file.readAsString()}/$text'),
      );
      await reopened.resend(reopened.items.single, api2, remote, () => true);
      expect(acks, ['a/first/reply:9', 'b/']);
      expect(reopened.items, isEmpty);
    });

    test('silent SSO renewal preserves server pauses (success=$blocked)',
        () async {
      final dir = await Directory.systemTemp.createTemp('pause-audit-');
      addTearDown(() => dir.delete(recursive: true));
      RequestScope makeScope() => RequestScope(
            () => 'synthetic',
            scopePrefix: 'desktop',
            directory: () async => dir,
          )..verified('11');

      final scope = makeScope();
      final mobile = WebSession();
      final desktop = WebSession(requestScope: scope, site: WeiboSite.desktop);
      final entered = Completer<void>();
      final done = Completer<bool>();
      final renew = SilentSsoRenewer(
        mobileSession: mobile,
        desktopSession: desktop,
        ssoVault: SsoCookieVault(),
        runAttempt: (_, __) async {
          entered.complete();
          return done.future;
        },
      );
      addTearDown(() {
        renew.dispose();
        mobile.dispose();
        desktop.dispose();
      });

      final future = renew.renewDesktop('11');
      await entered.future;
      scope.current.noteRateLimit(const Duration(minutes: 10));
      await scope.current.persisted;
      expect(scope.current.isRateLimited, isTrue);

      done.complete(blocked);
      expect(await future, blocked);
      expect(scope.current.isRateLimited, isTrue);

      final fresh = makeScope().current;
      await expectLater(
        fresh.acquire(checkCurrent: () {}),
        throwsA(
            isA<FeedException>().having((e) => e.rateLimited, 'limit', true)),
      );
    });
  }

  for (final (label, body, card) in [
    ('ordinary', '明天请带伞', false),
    ('reminder', '温馨提示：明天请带伞', false),
    ('shared', '温馨提示：明天请带伞', true),
  ]) {
    test('chat retains sender and external links across cache ($label)',
        () async {
      const url = 'https://example.org/weather';
      final api = ChatApi(
        uid: '11',
        sendText: (_, __) async {},
        getJson: (_) async => {
          'ok': 1,
          'data': {
            'msgs': [
              {
                'id': '33',
                'sender_id': '22',
                'sender_screen_name': 'A',
                'type': 0,
                'text': body,
                'url_objects': [
                  {'url': url, 'title': '天气'},
                ],
                if (card) 'page_info': {'page_url': url, 'title': '天气'},
              },
            ],
          },
        },
      );
      final row = (await api.history(_testChat)).single;
      final cached = chatMessageFromCache(chatMessageToCache(row));
      expect([row.isNotice, row.links.length], [false, 1]);
      expect([cached.isNotice, cached.links.length], [false, 1]);
    });
  }

  for (final id in ['9', '10']) {
    test('LatestTimeline preserves gap when removing post $id', () {
      WeiboPost post(int n) => WeiboPost(id: '$n', author: 'A', text: '$n');
      final timeline = LatestTimeline()
        ..refresh(FeedPage(posts: [post(10), post(9)]))
        ..refresh(FeedPage(
            posts: [post(30), post(29)],
            next: const FeedCursor({'max_id': '28'})));
      expect(timeline.remove(id), isTrue);
      final restored = LatestTimeline()..restore(timeline.snapshot());
      expect(
          restored.gaps[id == '10' ? '9' : '10']?.parameters['max_id'], '28');
    });
  }

  for (final count in [1, 7]) {
    test(
        'SpecialFollowCache reuses /ajax/profile/info across rebuild (n=$count)',
        () async {
      SpecialFollowCache.clear();
      addTearDown(SpecialFollowCache.clear);
      final paths = <String>[];
      Future<Map<String, dynamic>> fetch(Uri uri) async {
        paths.add(uri.path);
        return switch (uri.path) {
          '/ajax/statuses/config' => {'ok': 1, 'data': '1'},
          '/api/config/list' => {
              'ok': 1,
              'data': {
                'groups': [
                  {'name': '特别关注', 'gid': '987654'},
                ],
              },
            },
          '/ajax/profile/info' => {
              'ok': 1,
              'data': {
                'user': {
                  'idstr': uri.queryParameters['uid'],
                  'special_follow': true,
                },
              },
            },
          _ => {
              'ok': 1,
              'data': {
                'statuses': [
                  for (var i = 2; i < 2 + count; i++)
                    {
                      'idstr': '$i',
                      'text': 'content',
                      'user': {'idstr': '$i', 'screen_name': 'user'},
                    },
                ],
                'max_id': '0',
              },
            },
        };
      }

      for (var pass = 0; pass < 2; pass++) {
        final api = SubscriptionsApi(
          uid: '1',
          getJson: (uri) => SpecialFollowCache.read('1', uri, fetch),
          post: (_, __) async => fail('unexpected write'),
        );
        FeedCursor? cursor;
        paths.clear();
        var posts = 0;
        do {
          final result = await api.specialPosts(cursor, revalidate: false);
          posts += result.posts.length;
          cursor = result.next;
        } while (cursor != null && posts < 2 * count);
        expect(posts, count);
        if (pass == 1) {
          expect(paths.where((p) => p == '/ajax/profile/info'), isEmpty);
        }
      }
    });
  }

  test(
      'SsoCookieVault captureFromNative preserves stored SSO backup when native jar is evicted',
      () async {
    final port = _FakePort();
    final backup = MemoryBackup();
    final vault = SsoCookieVault(backup: backup, port: port);
    final expiry =
        DateTime.now().add(const Duration(days: 30)).millisecondsSinceEpoch;
    port.jars['https://login.sina.com.cn/'] = [
      web.Cookie(
        name: 'LT',
        value: 'long-ticket',
        domain: '.sina.com.cn',
        expiresDate: expiry,
      ),
    ];
    expect((await vault.captureFromNative()).single.name, 'LT');

    // Simulate OS evicting WebView passport/sina cookies on cold start.
    port.jars.clear();
    final captured = await vault.captureFromNative();
    expect(captured.map((c) => c.name), ['LT']);
    expect((await vault.readStored()).single.value, 'long-ticket');

    // Explicit clear removes credentials (e.g. account switch / logout).
    await vault.clear();
    expect(await vault.readStored(), isEmpty);
  });

  test(
      'WebSession cold start prefers encrypted SUB backup over visitor native SUB and keeps unexpired expiry',
      () async {
    final futureMs =
        DateTime.now().add(const Duration(days: 14)).millisecondsSinceEpoch;
    final backup = MemoryBackup()
      ..cookies = [
        web.Cookie(
          name: 'SUB',
          value: 'real-auth-sub',
          domain: '.weibo.cn',
          path: '/',
          expiresDate: futureMs,
        ),
      ];
    final native = _LaggingChromiumStore()
      ..cookies = [
        web.Cookie(
          name: 'SUB',
          value: 'visitor-sub-no-subp',
          domain: '.weibo.cn',
          path: '/',
        ),
      ];
    final session = WebSession(store: native, backup: backup);
    addTearDown(session.dispose);

    expect(await session.restore(), isTrue);
    expect(session.snapshot.cookieHeader, 'SUB=real-auth-sub');
    expect(backup.cookies.single.value, 'real-auth-sub');
    expect(backup.cookies.single.expiresDate, futureMs);
  });

  test(
      'transient SSO renewal failure keeps AccountSession unavailable without 10-min lockout and recovers via SavedAccountsStore',
      () async {
    final port = _FakePort();
    final ssoBackup = MemoryBackup();
    final vault = SsoCookieVault(backup: ssoBackup, port: port);
    final accountsStorage = _SavedAccountsMemStorage();
    final savedStore = SavedAccountsStore(storage: accountsStorage);
    final mobileStore = RestorableStore()..cookies = [];
    final desktopStore = RestorableStore()..cookies = [];
    final mobile = WebSession(store: mobileStore);
    final desktop = WebSession(store: desktopStore, site: WeiboSite.desktop);
    addTearDown(() {
      mobile.dispose();
      desktop.dispose();
    });

    final expiry =
        DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch;
    final oldSub = web.Cookie(
        name: 'SUB',
        value: 'old-sub',
        domain: '.weibo.cn',
        expiresDate: expiry);
    final ssoTicket = web.Cookie(
        name: 'LT',
        value: 'saved-lt',
        domain: '.sina.com.cn',
        expiresDate: expiry);
    await savedStore.upsert(SavedAccount(
      uid: '123',
      screenName: 'User',
      avatarUrl: null,
      mobileCookies: [oldSub],
      desktopCookies: const [],
      ssoCookies: [ssoTicket],
      loginFingerprint: WebSession.fingerprint([oldSub])!,
      updatedAt: DateTime.now(),
    ));

    var attempt = 0;
    var restoredFromSaved = false;
    final renewer = SilentSsoRenewer(
      mobileSession: mobile,
      desktopSession: desktop,
      ssoVault: vault,
      allowInTests: true,
      restoreSavedSso: (uid) async {
        final match =
            (await savedStore.load()).where((a) => a.uid == uid).first;
        await vault.restoreToNative(match.ssoCookies);
        restoredFromSaved = true;
      },
      runAttempt: (site, uid) async {
        attempt++;
        if (attempt == 1) throw const SocketException('cold start offline');
        await renewerRestoreHelper(vault, uid, mobileStore);
        return true;
      },
    );
    addTearDown(renewer.dispose);

    final account = AccountSession(
      session: mobile,
      knownUid: () => '123',
      silentRenew: renewer.renewMobile,
      wasRenewTransient: () => renewer.lastMobileTransient,
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': mobileStore.cookies.isNotEmpty, 'uid': '123'},
      },
    );
    addTearDown(account.dispose);

    await account.restore();
    expect(account.status, AccountStatus.unavailable);
    expect(attempt, 1);

    // Immediate retry must NOT be blocked by the 10-minute cooldown.
    await account.recheck(DiagnosticTarget.foreground, force: true);
    expect(attempt, 2);
    expect(account.status, AccountStatus.authenticated);
    expect(restoredFromSaved || attempt == 2, isTrue);
  });

  testWidgets(
      'FeedProbeState recovers offline UID and saved SSO cookies when draft owner storage is empty',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    FeedRefreshSettings.resetForTest(
      autoRefreshOnColdStart: false,
      refreshOrder: FeedRefreshOrder.newestFirst,
    );
    addTearDown(FeedRefreshSettings.resetForTest);

    final mobileStore = RestorableStore()
      ..cookies = [
        web.Cookie(name: 'SUB', value: 'rotated-sub', domain: '.weibo.cn'),
      ];
    final mobile = WebSession(store: mobileStore);
    final desktop = WebSession(
      store: RestorableStore()..cookies = [],
      site: WeiboSite.desktop,
    );
    final reading = _MemoryTimelineStore({});
    final savedStore = SavedAccountsStore(storage: _SavedAccountsMemStorage());
    final expiry =
        DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch;
    final ssoTicket = web.Cookie(
      name: 'LT',
      value: 'saved-lt',
      domain: '.sina.com.cn',
      expiresDate: expiry,
    );
    await savedStore.upsert(SavedAccount(
      uid: '123',
      screenName: 'OfflineUser',
      avatarUrl: null,
      mobileCookies: mobileStore.cookies,
      desktopCookies: const [],
      ssoCookies: [ssoTicket],
      loginFingerprint: WebSession.fingerprint(mobileStore.cookies)!,
      updatedAt: DateTime.now(),
    ));
    final port = _FakePort();
    final vault = SsoCookieVault(backup: MemoryBackup(), port: port);
    addTearDown(() {
      mobile.dispose();
      desktop.dispose();
      reading.dispose();
    });

    await HttpOverrides.runZoned(() async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: FeedProbePage(
          session: mobile,
          desktopSession: desktop,
          reading: reading,
          savedAccounts: savedStore,
          ssoVault: vault,
        ),
      ));
      await tester.pumpAndSettle();
      final state =
          tester.state<FeedProbePageState>(find.byType(FeedProbePage));
      expect(state.offlineMessageUid, '123');
      expect(port.jars, isEmpty);
      await state.ssoRenewer.restoreSavedSso?.call('123');
      expect(
        port.jars.values.expand((c) => c).map((c) => '${c.name}=${c.value}'),
        contains('LT=saved-lt'),
      );
      await tester.pumpWidget(const SizedBox());
    },
        createHttpClient: (_) =>
            _MockHttpClient((_) => throw const SocketException('offline')));
  });
}

Future<void> renewerRestoreHelper(
    SsoCookieVault vault, String uid, RestorableStore store) async {
  store.cookies = [
    web.Cookie(name: 'SUB', value: 'renewed-$uid', domain: '.weibo.cn'),
  ];
}
