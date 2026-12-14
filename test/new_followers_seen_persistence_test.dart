import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/main.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/profile/new_followers_api.dart';
import 'package:flutterweibo/profile/new_followers_page.dart';
import 'package:flutterweibo/profile/new_followers_seen_store.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';

import 'web_session_test.dart' show MemoryCookieStore;

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  NewFollowersSeenSession open(NewFollowersSeenStore store,
          {String uid = '123', bool Function()? isCurrent}) =>
      NewFollowersSeenSession(store, uid, isCurrent: isCurrent ?? () => true);

  for (final lowerCount in [1, 0]) {
    test('3 → $lowerCount → ${lowerCount + 1} relights across restarts',
        () async {
      final store = NewFollowersSeenStore();
      final first = open(store);
      await first.ready;
      first.observeCount(3);
      first.markViewed(['5', '4', '3'], requestedUnreadCount: 3);
      final saved = await store.read('123');
      expect(saved!.latestSeenFollowerIds, ['5', '4', '3']);
      expect(saved.updatedAt.isUtc, isTrue);

      final restartedStore = NewFollowersSeenStore();
      final restarted = open(restartedStore);
      await restarted.ready;
      restarted.observeCount(3);
      expect(restarted.visibleCount, 0);
      restarted.observeCount(null);
      expect(restarted.visibleCount, isNull);
      restarted.observeCount(lowerCount);
      expect(restarted.visibleCount, 0);
      expect((await restartedStore.read('123'))!.seenUnreadCount, lowerCount);
      final afterClamp = open(NewFollowersSeenStore());
      await afterClamp.ready;
      afterClamp.observeCount(lowerCount + 1);
      expect(afterClamp.visibleCount, lowerCount + 1);
    });
  }

  test('only an unseen head relights a same-count badge before marking viewed',
      () async {
    final store = NewFollowersSeenStore();
    final seen = open(store);
    await seen.ready;
    seen.observeCount(3);
    seen.markViewed(['5', '4', '3'], requestedUnreadCount: 3);
    expect(seen.observeFirstPage(['5', '4', '2']), isFalse);
    expect(seen.visibleCount, 0);
    expect(seen.observeFirstPage(['4', '6', '5']), isTrue);
    expect(seen.observeFirstPage(['6', '5', '4']), isTrue);
    expect(seen.visibleCount, 3);
    expect((await store.read('123'))!.latestSeenFollowerIds, ['5', '4', '3']);
    seen.markViewed(['6', '5', '4'], requestedUnreadCount: 3);
    expect(seen.visibleCount, 0);
    expect((await store.read('123'))!.latestSeenFollowerIds, ['6', '5', '4']);

    seen.observeCount(4);
    seen.markViewed(['6', '5', '4'], requestedUnreadCount: 3);
    expect(seen.visibleCount, 4, reason: 'A newer count arrived in flight');
  });

  test('logout removes only the old UID and rejects queued stale writes',
      () async {
    final store = NewFollowersSeenStore();
    var generation = 1;
    final old = open(store, isCurrent: () => generation == 1);
    final other = open(store, uid: '456');
    await Future.wait([old.ready, other.ready]);
    other.observeCount(5);
    other.markViewed(['15'], requestedUnreadCount: 5);
    old.observeCount(3);
    old.markViewed(['5'], requestedUnreadCount: 3);
    expect((await store.read('123'))!.seenUnreadCount, 3);

    old.markViewed(['6'], requestedUnreadCount: 3);
    generation++;
    await store.clear('123');
    old.markViewed(['7'], requestedUnreadCount: 4);
    expect(old.visibleCount, isNull);
    expect(await store.read('123'), isNull);
    expect((await store.read('456'))!.latestSeenFollowerIds, ['15']);
    final restarted = open(store);
    await restarted.ready;
    restarted.observeCount(3);
    expect(restarted.visibleCount, 3);
  });

  testWidgets('a continuation keeps the unread count sent with page one',
      (tester) async {
    final queries = <(String?, String?)>[];
    var unread = 3;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: NewFollowersPage(
        api: NewFollowersApi(
          uid: '123',
          readUnreadCount: () => unread,
          getJson: (uri) async {
            if (uri.path == '/ajax/statuses/config') {
              return {'ok': 1, 'data': '123'};
            }
            final page = uri.queryParameters['page'];
            queries.add((page, uri.queryParameters['newFollowerCount']));
            return page == '1' ? _firstPage('5') : {'ok': 1};
          },
        ),
        onFirstPageLoaded: (_) => unread = 4,
      ),
    ));
    await tester.pumpAndSettle();
    expect(queries, [('1', '3'), ('2', '3')]);
  });

  testWidgets('main shell persists a successful first page across app restarts',
      (tester) async {
    final backend = _Backend();
    await HttpOverrides.runZoned(() async {
      await _startShell(tester);
      expect(_shell(tester).unread.followers, 3);

      backend.firstPage = Future.value({'ok': 0});
      await _openPeople(tester);
      expect(backend.firstPageRequests, 0);
      final tab = find.text('New followers');
      final badge = find.ancestor(of: tab, matching: find.byType(Badge));
      expect(tester.widget<Badge>(badge).isLabelVisible, isTrue);
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(find.byType(NewFollowersPage), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect((await NewFollowersSeenStore().read('123')), isNull);

      final firstPage = Completer<Map<String, dynamic>>();
      backend.firstPage = firstPage.future;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.tap(find.text('Following'));
      await tester.pumpAndSettle();
      firstPage.complete(_firstPage('5'));
      await tester.pumpAndSettle();
      expect(find.text('Follower 5'), findsNothing);
      expect(tester.widget<Badge>(badge).isLabelVisible, isTrue);
      expect(await NewFollowersSeenStore().read('123'), isNull);

      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(find.text('Follower 5'), findsOneWidget);
      expect(tester.widget<Badge>(badge).isLabelVisible, isFalse);
      expect((await NewFollowersSeenStore().read('123'))!.latestSeenFollowerIds,
          ['5']);
      await tester.pumpWidget(const SizedBox.shrink());

      await _startShell(tester);
      expect(_shell(tester).unread.followers, 0);

      final store = NewFollowersSeenStore();
      final other = open(store, uid: '456');
      await other.ready;
      other.observeCount(2);
      other.markViewed(['9'], requestedUnreadCount: 2);
      await store.read('456');
      final logout = _shell(tester).onClearSession();
      var loggedOut = false;
      unawaited(logout.then((_) => loggedOut = true));
      // The secure index, native jars and cache cleanup settle independently.
      for (var i = 0; i < 100 && !loggedOut; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)));
      }
      expect(loggedOut, isTrue);
      await logout;
      await tester.pumpAndSettle();
      expect(_shell(tester).unread.followers, isNull);
      expect(await store.read('123'), isNull);
      expect((await store.read('456'))!.latestSeenFollowerIds, ['9']);
      await tester.pumpWidget(const SizedBox.shrink());
    }, createHttpClient: (_) => _Client(backend));
  });

  testWidgets('a session replacement drops an in-flight first page',
      (tester) async {
    final backend = _Backend();
    final firstPage = Completer<Map<String, dynamic>>();
    backend.firstPage = firstPage.future;
    await HttpOverrides.runZoned(() async {
      final mobile = await _startShell(tester);
      await _openPeople(tester);
      await tester.tap(find.text('New followers'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(backend.firstPageRequests, 1);

      await mobile.clear();
      await tester.pumpAndSettle();
      firstPage.complete(_firstPage('5'));
      await tester.pumpAndSettle();
      expect(find.text('Follower 5'), findsNothing);
      expect(await NewFollowersSeenStore().read('123'), isNull);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(_shell(tester).unread.followers, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, createHttpClient: (_) => _Client(backend));
  });
}

Map<String, dynamic> _firstPage(String uid) => {
      'ok': 1,
      'new_follows': {
        'list': [
          {'idstr': uid, 'screen_name': 'Follower $uid'}
        ],
      },
    };

Future<void> _openPeople(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Me'));
  await tester.pumpAndSettle();
  // The unified Me profile opens people from its following/followers stats.
  _shell(tester).onPeople!();
  await tester.pumpAndSettle();
}

ClientShell _shell(WidgetTester tester) =>
    tester.widget<ClientShell>(find.byType(ClientShell));

Future<WebSession> _startShell(WidgetTester tester) async {
  final mobile = WebSession(store: MemoryCookieStore());
  final desktop =
      WebSession(site: WeiboSite.desktop, store: MemoryCookieStore());
  addTearDown(mobile.dispose);
  addTearDown(desktop.dispose);
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: FeedProbePage(session: mobile, desktopSession: desktop),
  ));
  await tester.pumpAndSettle();
  expect(_shell(tester).authenticated, isTrue);
  return mobile;
}

class _Backend {
  Future<Map<String, dynamic>>? firstPage;
  int firstPageRequests = 0;

  Future<Map<String, dynamic>> read(Uri uri) async {
    switch (uri.path) {
      case '/api/config':
        return {
          'ok': 1,
          'data': {'login': true, 'uid': '123', 'st': 'test-token'}
        };
      case '/api/remind/unread':
        return {
          'ok': 1,
          'data': {'uid': '123', 'follower': 3}
        };
      case '/ajax/statuses/config':
        return {'ok': 1, 'data': '123'};
      case '/ajax/friendships/friends':
        if (uri.queryParameters['type'] != 'new_follows') {
          return {'ok': 1, 'users': []};
        }
        if (uri.queryParameters['page'] == '1') {
          firstPageRequests++;
          return firstPage!;
        }
        return {'ok': 1};
      default:
        return {'ok': 1, 'data': {}};
    }
  }
}

class _Client implements HttpClient {
  _Client(this.backend);
  final _Backend backend;

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _Request(backend, url);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request implements HttpClientRequest {
  _Request(this.backend, this.url);
  final _Backend backend;
  final Uri url;

  @override
  bool followRedirects = false;

  @override
  final headers = _Headers();

  @override
  Future<HttpClientResponse> close() async =>
      _Response(utf8.encode(jsonEncode(await backend.read(url))));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Headers implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.bytes);
  final List<int> bytes;

  @override
  int get statusCode => 200;
  @override
  List<Cookie> get cookies => [];
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(bytes).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
