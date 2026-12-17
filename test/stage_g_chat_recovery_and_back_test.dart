import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/rendering.dart' show BackdropFilterLayer;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/main.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/messages/message_cache.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/navigation/scroll_chrome_scaffold.dart';
import 'package:flutterweibo/session/web_session.dart';

import 'web_session_test.dart' show MemoryCookieStore;

const _connectivityChannel =
    EventChannel('dev.fluttercommunity.plus/connectivity_status');

Widget _app(Widget home, {GlobalKey<NavigatorState>? navigatorKey}) =>
    MaterialApp(
      navigatorKey: navigatorKey,
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    );

Finder _tab(String title) => find.descendant(
      of: find.byType(GlassBottomNavigation),
      matching: find.bySemanticsLabel(title),
    );

Future<void> _tapTab(WidgetTester tester, String title) async {
  await tester.tap(_tab(title));
  await tester.pumpAndSettle();
}

Map<String, dynamic> _conversation(String title) => {
      'ok': 1,
      'data': {
        'maxPage': 1,
        'data': [
          {'scheme': '/message/chat?uid=456', 'title': title},
        ],
      },
    };

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('cold-start chats wait for verification of the saved owner',
      (tester) async {
    final verified = Completer<Map<String, dynamic>>();
    final paths = <String>[];
    await _withSavedSession(tester, (uri) async {
      paths.add(uri.path);
      return switch (uri.path) {
        '/api/config' => await verified.future,
        '/message/msglist' => _conversation('恢复的会话'),
        _ => {'ok': 1, 'data': {}},
      };
    }, () async {
      await _openChatsAtStartup(tester);
      expect(paths, contains('/api/config'));
      expect(paths, isNot(contains('/message/msglist')));
      expect(find.text('重试'), findsNothing);
      verified.complete({
        'ok': 1,
        'data': {'login': true, 'uid': '123'},
      });
      await _pumpUntil(tester, find.text('恢复的会话'));
      expect(paths.where((path) => path == '/message/msglist'), hasLength(1));
      expect(find.text('恢复的会话'), findsOneWidget);
    });
  });

  testWidgets('reconnecting after offline cold start verifies identity now',
      (tester) async {
    var online = false;
    var identityReads = 0;
    final network = _mockConnectivity(tester);
    await _withSavedSession(tester, (uri) async {
      if (uri.path == '/api/config') {
        identityReads++;
        if (!online) throw const SocketException('offline');
        return {
          'ok': 1,
          'data': {'login': true, 'uid': '123'},
        };
      }
      if (uri.path == '/message/msglist') return _conversation('联网的会话');
      return {'ok': 1, 'data': {}};
    }, () async {
      await _openChatsAtStartup(tester);
      await _pumpUntil(tester, find.text('重试'));
      final before = identityReads;
      network.sink!.success(['none']);
      await tester.pump();
      online = true;
      network.sink!.success(['wifi']);
      await _pumpUntil(tester, find.text('联网的会话'));
      expect(identityReads, before + 1);
      expect(find.text('联网的会话'), findsOneWidget);
    });
  });

  testWidgets('first pull refreshes an offline inbox with search visible',
      (tester) async {
    var online = false;
    var reads = 0;
    final api = ChatApi(
      uid: '123',
      sendText: (_, __) async {},
      getJson: (_) async {
        reads++;
        if (!online) throw const SocketException('offline');
        return _conversation('下拉后的会话');
      },
    );
    await tester.pumpWidget(_app(Scaffold(body: ChatInbox(api: api))));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    online = true;
    await tester.drag(find.byType(ListView), const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text('下拉后的会话'), findsOneWidget);
  });

  testWidgets('cached inbox keeps Retry and recovers on account verification',
      (tester) async {
    final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('stage-g-inbox-cache-')))!;
    addTearDown(() => directory.delete(recursive: true));
    final saved = ChatApi(
      uid: '123',
      sendText: (_, __) async {},
      getJson: (_) async => _conversation('缓存的会话'),
    );
    final cache = (await tester.runAsync(() async {
      final cache = MessageCache(directory: () async => directory);
      await cache
          .conversations('123', false)
          .write((await saved.conversations(1)).items);
      return cache;
    }))!;

    final verified = ValueNotifier(false);
    addTearDown(verified.dispose);
    var reads = 0;
    await tester.pumpWidget(_app(Scaffold(
      body: ValueListenableBuilder(
        valueListenable: verified,
        builder: (_, authenticated, __) => ChatInbox(
          cache: cache,
          sessionListenable: verified,
          isSessionVerified: () => verified.value,
          api: ChatApi(
            uid: '123',
            isCurrent: () => true,
            sendText: (_, __) async {},
            getJson: (_) async {
              reads++;
              if (!authenticated) throw const SocketException('offline');
              return _conversation('核验后的会话');
            },
          ),
        ),
      ),
    )));
    await _pumpUntil(tester, find.text('重试'));
    expect(reads, 1);
    expect(find.text('缓存的会话'), findsOneWidget);
    verified.value = true;
    await _pumpUntil(tester, find.text('核验后的会话'));
    expect(reads, 2);
    expect(find.text('重试'), findsNothing);
  });

  testWidgets('returning from message requests retries a failed inbox',
      (tester) async {
    var online = false;
    final paths = <String>[];
    final api = ChatApi(
      uid: '123',
      sendText: (_, __) async {},
      getJson: (uri) async {
        paths.add(uri.path);
        if (!online) throw const SocketException('offline');
        return _conversation(uri.path == '/message/notelist' ? '陌生人' : '普通会话');
      },
    );
    await tester.pumpWidget(_app(Scaffold(body: ChatInbox(api: api))));
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    online = true;
    await tester.tap(find.text('陌生人私信'));
    await tester.pumpAndSettle();
    expect(find.text('陌生人'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('普通会话'), findsOneWidget);
    expect(
        paths, ['/message/msglist', '/message/notelist', '/message/msglist']);
  });

  testWidgets('system Back returns from each root tab and pops pushed routes',
      (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(_shell(), navigatorKey: navigator));
    await tester.pumpAndSettle();
    for (final title in ['搜索', '消息', '我的']) {
      await _tapTab(tester, title);
      expect(
          tester
              .widget<GlassBottomNavigation>(find.byType(GlassBottomNavigation))
              .selectedIndex,
          isNot(0));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('首页内容'), findsOneWidget);
      expect(find.text('再按一次退出'), findsNothing);
    }

    await _tapTab(tester, '搜索');
    unawaited(navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => const Scaffold(body: Text('二级页面'))),
    ));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('二级页面'), findsNothing);
    expect(find.text('搜索内容'), findsOneWidget);
  });

  testWidgets('board closes first and Home requires two Back presses',
      (tester) async {
    var exits = 0;
    await tester.pumpWidget(_app(_shell(onExit: () async => exits++)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('home-feed-menu')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.keyboard_arrow_up_rounded), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.keyboard_arrow_up_rounded), findsNothing);
    expect(find.text('再按一次退出'), findsNothing);
    expect(exits, 0);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('再按一次退出'), findsOneWidget);
    expect(exits, 0);
    await tester.pump(const Duration(seconds: 3));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('再按一次退出'), findsOneWidget);
    expect(exits, 0);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(exits, 1);
  });

  testWidgets('Back from inline chats resets the Home exit window',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'weibo.appearance.message_layout': 'notifications',
    });
    var exits = 0;
    await tester.pumpWidget(_app(_shell(
      onExit: () async => exits++,
      chatsBuilder: (_, __, ___) => const Center(child: Text('聊天内容')),
    )));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pump();
    await _tapTab(tester, '消息');
    await tester.tap(find.text('私信'));
    await tester.pumpAndSettle();
    expect(find.text('聊天内容'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('首页内容'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(exits, 0);
    expect(find.text('再按一次退出'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'hidden scroll chrome retains size and state with a plain bar and no blur layers',
      (tester) async {
    final bar = GlassBottomNavigation(
      destinations: const [
        NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
        NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
      ],
      selectedIndex: 0,
      onDestinationSelected: (_) {},
    );
    Widget app(bool hidden) => _app(ScrollChromeScaffold(
          hidden: hidden,
          scope: 'home',
          body: const SizedBox.expand(key: ValueKey('body')),
          extendBody: false,
          bottomNavigationBar:
              GlassAccessibilityScope(reduceTransparency: true, child: bar),
        ));
    await tester.pumpWidget(app(false));
    await tester.pumpAndSettle();
    final finder = find.byType(GlassBottomNavigation);
    final element = tester.element(finder);
    final size = tester.getSize(finder);
    final body = find.byKey(const ValueKey('body'));
    final bodyHeight = tester.getSize(body).height;
    // The plain bar never paints a blur layer, visible or hidden.
    expect(tester.layers.whereType<BackdropFilterLayer>(), isEmpty);

    await tester.pumpWidget(app(true));
    await tester.pumpAndSettle();
    expect(tester.layers.whereType<BackdropFilterLayer>(), isEmpty);
    expect(tester.element(finder), same(element));
    expect(tester.getSize(finder), size);
    expect(tester.getSize(body).height, bodyHeight);

    await tester.pumpWidget(app(false));
    await tester.pumpAndSettle();
    expect(tester.layers.whereType<BackdropFilterLayer>(), isEmpty);
    expect(tester.element(finder), same(element));
  });
}

ClientShell _shell({
  Future<void> Function()? onExit,
  Widget Function(BuildContext, ScrollController?, List<Widget>)? chatsBuilder,
}) =>
    ClientShell(
      defaultHomeFeed: 3,
      feedBuilder: (_, scroll) => ListView(
        controller: scroll,
        children: const [
          Padding(
            padding: EdgeInsets.only(top: 60),
            child: Text('首页内容'),
          )
        ],
      ),
      searchBuilder: (_, __, ___) => const Center(child: Text('搜索内容')),
      onFeedSelected: (_) {},
      accountStatus: 'signed in',
      authenticated: true,
      onLogin: () {},
      onSearch: (_, __) {},
      onProfile: () {},
      onClearSession: () async {},
      onExitApp: onExit,
      chatsBuilder: chatsBuilder,
    );

Future<void> _openChatsAtStartup(WidgetTester tester) async {
  // The matching saved offline owner makes the shell usable before /api/config.
  await tester.pump();
  await tester.pump();
  await tester.tapAt(tester.getCenter(_tab('消息')));
  await tester.pump();
  await tester.tap(find.text('私信'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
  expect(find.byType(ChatInbox), findsOneWidget);
}

Future<void> _pumpUntil(WidgetTester tester, Finder found) async {
  for (var i = 0; i < 50 && found.evaluate().isEmpty; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(found, findsOneWidget);
}

Future<void> _withSavedSession(
  WidgetTester tester,
  Future<Map<String, dynamic>> Function(Uri) request,
  Future<void> Function() exercise,
) async {
  final fingerprint = sha256.convert(utf8.encode('old-test-session'));
  FlutterSecureStorage.setMockInitialValues({
    'message_cache_owner': '123:$fingerprint',
    'weibo.appearance.message_layout': 'tabs', // obsolete key is ignored
  });
  final temp = (await tester
      .runAsync(() => Directory.systemTemp.createTemp('stage-g-chat-')))!;
  addTearDown(() => temp.delete(recursive: true));
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(paths, (_) async => temp.path);
  final session = WebSession(store: MemoryCookieStore());
  addTearDown(session.dispose);
  await HttpOverrides.runZoned(() async {
    await tester.pumpWidget(PostActions(
      api: PostActionsApi(
        getJson: (_) async => {},
        postForm: (_, __) async => {},
      ),
      child: _app(FeedProbePage(session: session)),
    ));
    await exercise();
    await tester.pumpWidget(const SizedBox());
  }, createHttpClient: (_) => _Client(request));
}

_ConnectivityEvents _mockConnectivity(WidgetTester tester) {
  final events = _ConnectivityEvents();
  const check = MethodChannel('dev.fluttercommunity.plus/connectivity');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(check, (_) async => ['none']);
  messenger.setMockStreamHandler(_connectivityChannel, events);
  addTearDown(() {
    messenger.setMockMethodCallHandler(check, null);
    messenger.setMockStreamHandler(_connectivityChannel, null);
  });
  return events;
}

class _ConnectivityEvents extends MockStreamHandler {
  MockStreamHandlerEventSink? sink;

  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {
    sink = events;
  }

  @override
  void onCancel(Object? arguments) => sink = null;
}

class _Client extends Fake implements HttpClient {
  _Client(this.request);

  final Future<Map<String, dynamic>> Function(Uri) request;

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri uri) async =>
      _Request(() => request(uri));

  @override
  void close({bool force = false}) {}
}

class _Request extends Fake implements HttpClientRequest {
  _Request(this.request);

  final Future<Map<String, dynamic>> Function() request;

  @override
  bool followRedirects = false;
  @override
  final headers = _Headers();

  @override
  Future<HttpClientResponse> close() async => _Response(await request());

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}
}

class _Headers extends Fake implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.body);

  final Map<String, dynamic> body;

  @override
  int get statusCode => 200;
  @override
  List<Cookie> get cookies => [];

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      Stream.value(utf8.encode(jsonEncode(body))).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
