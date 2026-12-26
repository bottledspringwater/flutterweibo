import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' hide Cookie;
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web
    show Cookie;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/main.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_refresh_settings.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/reading/reading_position_settings.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/navigation/scroll_chrome_scaffold.dart';
import 'package:flutterweibo/profile/subscriptions_page.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/sso_session_renewer.dart';
import 'package:flutterweibo/session/weibo_site.dart';

import 'package:flutterweibo/ui/app_ui.dart';

import 'web_session_test.dart' show MemoryCookieStore;

class DelayedCookieStore extends MemoryCookieStore {
  final ready = Completer<void>();
  @override
  Future<List<web.Cookie>> read(InAppWebViewController? controller) async {
    await ready.future;
    return super.read(controller);
  }
}

class _DraftTestClient implements HttpClient {
  _DraftTestClient([this.response]);
  final Object? Function(Uri)? response;

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _DraftTestRequest(url, response?.call(url));

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DraftTestRequest implements HttpClientRequest {
  _DraftTestRequest(this.url, this.response);

  final Uri url;
  final Object? response;

  @override
  bool followRedirects = false;

  @override
  final headers = _DraftTestHeaders();

  @override
  Future<HttpClientResponse> close() async =>
      _DraftTestResponse(url.path, response);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DraftTestHeaders implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DraftTestResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _DraftTestResponse(this.path, this.response);

  final String path;
  final Object? response;

  @override
  int get statusCode => 200;

  @override
  List<Cookie> get cookies => [];

  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
      {Function? onError, void Function()? onDone, bool? cancelOnError}) {
    final body = response != null
        ? jsonEncode(response)
        : path == '/api/config'
            ? '{"ok":1,"data":{"login":true,"uid":"123"}}'
            : '{"ok":1,"data":{}}';
    return Stream.value(utf8.encode(body)).listen(onData,
        onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('desktop rejection renews only the verified desktop account',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final mobile = WebSession(store: MemoryCookieStore());
    final jar = MemoryCookieStore()..cookies = [];
    final desktop = WebSession(store: jar, site: WeiboSite.desktop);
    final attempts = <(WeiboSite, String)>[];
    final renewer = SilentSsoRenewer(
      mobileSession: mobile,
      desktopSession: desktop,
      ssoVault: SsoCookieVault(),
      runAttempt: (site, uid) async {
        attempts.add((site, uid));
        jar.cookies = [web.Cookie(name: 'SUB', value: 'desktop-renewed')];
        return desktop.restore();
      },
    );
    addTearDown(mobile.dispose);
    addTearDown(desktop.dispose);
    addTearDown(renewer.dispose);
    await HttpOverrides.runZoned(() async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: FeedProbePage(
            session: mobile, desktopSession: desktop, ssoRenewer: renewer),
      ));
      await tester.pumpAndSettle();
      final fingerprint = mobile.loginFingerprint;
      expect(fingerprint, isNotNull);
      expect(desktop.loginFingerprint, isNull);
      desktop.reportAuthenticationRejection(desktop.generation);
      await tester.pumpAndSettle();
      expect(attempts, [(WeiboSite.desktop, '123')]);
      expect(desktop.snapshot.cookieHeader, 'SUB=desktop-renewed');
      expect(mobile.loginFingerprint, fingerprint);
      expect(tester.widget<ClientShell>(find.byType(ClientShell)).authenticated,
          isTrue);
      await tester.pumpWidget(const SizedBox());
    },
        createHttpClient: (_) => _DraftTestClient((uri) =>
            uri.path == '/ajax/statuses/config'
                ? {'ok': 1, 'data': '123'}
                : null));
  });

  for (final savedOwner in [false, true]) {
    testWidgets(
        'visitor or replaced credential never restores the old latest landing (owner=$savedOwner)',
        (tester) async {
      final old = sha256.convert(utf8.encode('different-credential'));
      FlutterSecureStorage.setMockInitialValues({
        if (savedOwner) 'message_cache_owner': '123:$old',
      });
      final store = DelayedCookieStore();
      final session = WebSession(store: store);
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: FeedProbePage(session: session),
      ));
      expect(find.byType(ClientShell), findsNothing);
      store.ready.complete();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        final shells = find.byType(ClientShell);
        if (shells.evaluate().isNotEmpty) {
          final shell = tester.widget<ClientShell>(shells);
          expect(shell.defaultHomeFeed, 1);
          expect(shell.authenticated, isFalse);
        }
      }
      expect(find.byType(ClientShell), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      session.dispose();
    });
  }

  testWidgets(
      'saved login opens latest without ever mounting hot, even without cached posts',
      (tester) async {
    final fingerprint = sha256.convert(utf8.encode('old-test-session'));
    FlutterSecureStorage.setMockInitialValues({
      'message_cache_owner': '123:$fingerprint',
    });
    final store = DelayedCookieStore();
    final session = WebSession(store: store);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: FeedProbePage(session: session),
    ));
    expect(find.byType(ClientShell), findsNothing);
    store.ready.complete();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      final shells = find.byType(ClientShell);
      if (shells.evaluate().isNotEmpty) {
        expect(tester.widget<ClientShell>(shells).defaultHomeFeed, 3);
      }
    }
    expect(find.byType(ClientShell), findsOneWidget);
    expect(find.text('热点'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    session.dispose();
  });
  testWidgets('Home subscriptions use shell insets, scrolling and keep-alive',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'weibo.appearance.home_boards': '["latest","subscriptions"]',
      'weibo.appearance.hide_bars_on_scroll': 'true',
      'weibo.subscriptions.local.v1.123':
          '{"owner":"123","includeSpecial":false,"users":[{"id":"2","name":"Author"}]}',
    });
    final session = WebSession(store: MemoryCookieStore());
    final desktop =
        WebSession(store: MemoryCookieStore(), site: WeiboSite.desktop);
    addTearDown(session.dispose);
    addTearDown(desktop.dispose);
    final surface = ValueNotifier((Brightness.light, false));
    addTearDown(surface.dispose);
    var timelineRequests = 0;
    Object? respond(Uri uri) {
      switch (uri.path) {
        case '/ajax/statuses/config':
          return {'ok': 1, 'data': '123'};
        case '/ajax/statuses/mymblog':
          timelineRequests++;
          return {
            'ok': 1,
            'data': {
              'list': [
                for (var i = 1; i <= 30; i++)
                  {
                    'idstr': '${1000 - i}',
                    'text_raw': 'Subscribed post $i',
                    'created_at': '2026-11-25T22:00:00+08:00',
                    'user': {'idstr': '2', 'screen_name': 'Author'},
                  },
              ],
              'bottom_tips_visible': true,
            },
          };
        case '/ajax/profile/followContent':
          return {
            'ok': 1,
            'data': {
              'follows': {'users': []}
            },
          };
      }
      return null;
    }

    await HttpOverrides.runZoned(() async {
      await tester.pumpWidget(ValueListenableBuilder(
        valueListenable: surface,
        builder: (context, mode, _) => MaterialApp(
          locale: const Locale('en'),
          theme: buildAppTheme(mode.$1, pureBlack: mode.$2)
              .copyWith(platform: TargetPlatform.iOS),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) {
            const insets = EdgeInsets.only(top: 24, bottom: 20);
            return MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(padding: insets, viewPadding: insets),
              child: child!,
            );
          },
          home: FeedProbePage(session: session, desktopSession: desktop),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(SubscriptionsPage), findsNothing);
      expect(timelineRequests, 0);
      final pages = find.byType(PageView);
      await tester.drag(pages, const Offset(-540, 0));
      await tester.pumpAndSettle();

      final page = find.byType(SubscriptionsPage);
      final timeline =
          find.byKey(const PageStorageKey('subscription-timeline:123'));
      final tab = find.byKey(const ValueKey('home-tab-subscriptions'));
      final chrome = find.byType(ScrollChromeScaffold);
      expect(page, findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('Subscribed post 1'), findsOneWidget);
      expect(find.descendant(of: tab, matching: find.text('Subscriptions')),
          findsOneWidget);
      for (final (mode, color) in [
        ((Brightness.light, false), const Color(0xfffafafa)),
        ((Brightness.dark, false), const Color(0xff141414)),
        ((Brightness.dark, true), const Color(0xff000000)),
      ]) {
        surface.value = mode;
        await tester.pumpAndSettle();
        expect(Theme.of(tester.element(page)).scaffoldBackgroundColor, color);
        expect(find.descendant(of: page, matching: find.byType(Scaffold)),
            findsNothing);
      }
      final list = tester.widget<ListView>(timeline);
      expect(list.padding!.resolve(TextDirection.ltr).top, 80);
      expect(list.padding!.resolve(TextDirection.ltr).bottom, greaterThan(20));
      final refresh = find.descendant(
          of: page, matching: find.bySubtype<RefreshIndicator>());
      expect(tester.widget<RefreshIndicator>(refresh).edgeOffset, 80);

      final scroll = list.controller!;
      await tester.drag(timeline, const Offset(0, -240));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      expect(tester.widget<ScrollChromeScaffold>(chrome).hidden, isTrue);
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'flutter/status_bar',
          const JSONMethodCodec()
              .encodeMethodCall(const MethodCall('handleScrollToTop')),
          (_) {});
      await tester.pumpAndSettle();
      expect(scroll.offset, 0);
      expect(tester.widget<ScrollChromeScaffold>(chrome).hidden, isFalse);

      scroll.jumpTo(240);
      await tester.pumpAndSettle();
      await tester.drag(pages, const Offset(540, 0));
      await tester.pumpAndSettle();
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(tester.widget<ListView>(timeline).controller, same(scroll));
      expect(scroll.offset, 240);
      expect(timelineRequests, 1);
      Finder bottomTab(String label) => find.descendant(
          of: find.byType(GlassBottomNavigation),
          matching: find.bySemanticsLabel(label));
      await tester.tapAt(tester.getCenter(bottomTab('Home')));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(scroll.offset, 0);

      await tester.tap(find.descendant(
          of: page,
          matching: find.widgetWithText(TextButton, 'Manage subscriptions')));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.widgetWithText(AppSwitchRow, 'Include Special Follows'),
          findsOneWidget);
      final search = find.byType(TextField);
      expect(search, findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      await tester.enterText(search, 'Author');
      await tester.pump();
      expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
      expect(find.byType(AppSwitchRow), findsNothing);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.text('Subscribed post 1'), findsOneWidget);

      await tester.tapAt(tester.getCenter(bottomTab('Me')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppRow, 'Subscriptions'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, createHttpClient: (_) => _DraftTestClient(respond));
  });

  testWidgets('empty drafts returns to the composer that opened it',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final session = WebSession(store: MemoryCookieStore());
    addTearDown(session.dispose);
    await HttpOverrides.runZoned(() async {
      await tester.pumpWidget(PostActions(
        api: PostActionsApi(
          getJson: (_) async => {},
          postForm: (_, __) async => {},
        ),
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: FeedProbePage(session: session),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.widget<ClientShell>(find.byType(ClientShell)).authenticated,
          isTrue);
      await tester.tap(find.byTooltip('Me'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppRow, 'Drafts'), findsNothing);
      await tester.tap(find.byTooltip('Compose'));
      await tester.pumpAndSettle();
      expect(find.byType(ActionComposer), findsOneWidget);
      await tester.tap(find.byTooltip('Drafts'));
      await tester.pumpAndSettle();
      expect(find.text('No drafts yet'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(ActionComposer), findsOneWidget);
      expect(find.byKey(const Key('composer-send')), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(ActionComposer), findsNothing);
      expect(find.byTooltip('Me'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, createHttpClient: (_) => _DraftTestClient());
  });

  testWidgets('cold start respects autoRefreshOnColdStart preference',
      (tester) async {
    addTearDown(FeedRefreshSettings.resetForTest);
    FlutterSecureStorage.setMockInitialValues({});
    FeedRefreshSettings.resetForTest(autoRefreshOnColdStart: false);
    final session = WebSession(store: MemoryCookieStore());
    final desktop =
        WebSession(store: MemoryCookieStore(), site: WeiboSite.desktop);
    addTearDown(session.dispose);
    addTearDown(desktop.dispose);
    var timelineRequests = 0;
    Object? respond(Uri uri) {
      switch (uri.path) {
        case '/ajax/statuses/config':
          return {'ok': 1, 'data': '123'};
        case '/ajax/feed/friendstimeline':
          timelineRequests++;
          return {
            'ok': 1,
            'statuses': [
              {
                'idstr': '901',
                'text_raw': 'Cold start latest post',
                'created_at': '2026-12-09T10:00:00+08:00',
                'user': {'idstr': '2', 'screen_name': 'Tester'},
              }
            ],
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
        home: FeedProbePage(session: session, desktopSession: desktop),
      ));
      await tester.pumpAndSettle();
      expect(timelineRequests, 0);
      expect(find.text('准备好了'), findsOneWidget);

      await tester.tap(find.text('刷新'));
      await tester.pumpAndSettle();
      expect(timelineRequests, 1);
      expect(find.text('Cold start latest post'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, createHttpClient: (_) => _DraftTestClient(respond));

    // When enabled (default), cold start fetches automatically.
    FeedRefreshSettings.resetForTest(autoRefreshOnColdStart: true);
    timelineRequests = 0;
    final autoSession = WebSession(store: MemoryCookieStore());
    final autoDesktop =
        WebSession(store: MemoryCookieStore(), site: WeiboSite.desktop);
    addTearDown(autoSession.dispose);
    addTearDown(autoDesktop.dispose);
    await HttpOverrides.runZoned(() async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: FeedProbePage(session: autoSession, desktopSession: autoDesktop),
      ));
      await tester.pumpAndSettle();
      expect(timelineRequests, 1);
      expect(find.text('Cold start latest post'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, createHttpClient: (_) => _DraftTestClient(respond));
  });

  testWidgets(
      'cold start opens at newest top in newestFirst even with saved mid-feed anchor, and refreshes at top when enabled',
      (tester) async {
    addTearDown(FeedRefreshSettings.resetForTest);
    FlutterSecureStorage.setMockInitialValues({});
    await ReadingPositionSettings.load();

    final cachedPosts = [
      for (var id = 910; id >= 901; id--)
        postToSnapshot(WeiboPost(
          id: '$id',
          author: 'Author',
          text: 'Cached post $id\nline1\nline2\nline3\nline4',
        )),
    ];

    ReadingStore createSeededStore() => _MemoryTimelineStore({
          'posts': cachedPosts,
          'anchor': '902',
        });

    var timelineRequests = 0;
    Object? respond(Uri uri) {
      switch (uri.path) {
        case '/ajax/statuses/config':
          return {'ok': 1, 'data': '123'};
        case '/ajax/feed/friendstimeline':
          timelineRequests++;
          return {
            'ok': 1,
            'statuses': [
              {
                'idstr': '920',
                'text_raw': 'Fresh top post 920',
                'created_at': '2026-12-09T10:00:00+08:00',
                'user': {'idstr': '2', 'screen_name': 'Tester'},
              }
            ],
          };
      }
      return null;
    }

    // 1. newestFirst + autoRefreshOnColdStart=false: lands at top ('910'), no network request.
    FeedRefreshSettings.resetForTest(
      autoRefreshOnColdStart: false,
      refreshOrder: FeedRefreshOrder.newestFirst,
    );
    final store1 = createSeededStore();
    addTearDown(store1.dispose);
    final s1 = WebSession(store: MemoryCookieStore());
    final d1 = WebSession(store: MemoryCookieStore(), site: WeiboSite.desktop);
    addTearDown(() {
      s1.dispose();
      d1.dispose();
    });
    await HttpOverrides.runZoned(() async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: FeedProbePage(session: s1, desktopSession: d1, reading: store1),
      ));
      await tester.pumpAndSettle();
      expect(timelineRequests, 0);
      expect(find.textContaining('Cached post 910'), findsOneWidget);
      expect(find.text('查看新微博'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, createHttpClient: (_) => _DraftTestClient(respond));

    // 2. newestFirst + autoRefreshOnColdStart=true: refreshes automatically and shows '920' at top.
    FeedRefreshSettings.resetForTest(
      autoRefreshOnColdStart: true,
      refreshOrder: FeedRefreshOrder.newestFirst,
    );
    final store2 = createSeededStore();
    addTearDown(store2.dispose);
    final s2 = WebSession(store: MemoryCookieStore());
    final d2 = WebSession(store: MemoryCookieStore(), site: WeiboSite.desktop);
    addTearDown(() {
      s2.dispose();
      d2.dispose();
    });
    await HttpOverrides.runZoned(() async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: FeedProbePage(session: s2, desktopSession: d2, reading: store2),
      ));
      await tester.pumpAndSettle();
      expect(timelineRequests, 1);
      expect(find.text('Fresh top post 920'), findsOneWidget);
      expect(find.text('查看新微博'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, createHttpClient: (_) => _DraftTestClient(respond));
  });
}

class _MemoryTimelineStore extends ReadingStore {
  _MemoryTimelineStore(this.saved);
  Map<String, dynamic> saved;

  @override
  Future<Map<String, dynamic>> loadTimeline(String uid, String key) async =>
      Map<String, dynamic>.of(saved);

  @override
  Future<void> saveTimeline(
      String uid, String key, Map<String, dynamic> snapshot) async {
    saved = Map<String, dynamic>.of(snapshot);
  }

  @override
  Future<void> saveTimelineAnchor(String uid, String key, String id) async {
    saved['anchor'] = id;
  }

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
