import 'dart:async';
import 'dart:io' as io;

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/session/request_scheduler.dart';
import 'package:flutterweibo/session/session_page.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/ui/app_ui.dart';

class _TestCookies extends SessionCookieStore {
  final saving = Completer<List<Cookie>>();

  @override
  Future<List<Cookie>> read(InAppWebViewController? controller) async =>
      controller == null ? [] : saving.future;

  @override
  Future<String> userAgent() async => 'test-user-agent';

  @override
  Future<void> write(io.Cookie cookie) async {}

  @override
  Future<bool> clear() async => true;
}

class _TestWebController extends PlatformInAppWebViewController {
  _TestWebController()
      : super.implementation(const PlatformInAppWebViewControllerCreationParams(
          id: 'test-login',
        ));

  final verification = Completer<CallAsyncJavaScriptResult?>();
  final handlers = <String, JavaScriptHandlerCallback>{};
  final installedScripts = <UserScript>[];
  final requestedUrls = <WebUri?>[];
  final verificationArguments = <Map<String, dynamic>>[];

  @override
  void addJavaScriptHandler({
    required String handlerName,
    required JavaScriptHandlerCallback callback,
  }) {
    handlers[handlerName] = callback;
  }

  @override
  Future<void> addUserScript({required UserScript userScript}) async {
    installedScripts.add(userScript);
  }

  @override
  Future<void> removeUserScriptsByGroupName({required String groupName}) async {
    installedScripts.removeWhere((script) => script.groupName == groupName);
  }

  @override
  Future<dynamic> evaluateJavascript({
    required String source,
    ContentWorld? contentWorld,
  }) async {}

  @override
  Future<CallAsyncJavaScriptResult?> callAsyncJavaScript({
    required String functionBody,
    Map<String, dynamic> arguments = const {},
    ContentWorld? contentWorld,
  }) {
    verificationArguments.add(arguments);
    return verification.future;
  }

  @override
  Future<void> loadUrl({
    required URLRequest urlRequest,
    Uri? iosAllowingReadAccessTo,
    WebUri? allowingReadAccessTo,
  }) async {
    requestedUrls.add(urlRequest.url);
  }
}

class _TestWebView extends PlatformInAppWebViewWidget {
  _TestWebView(PlatformInAppWebViewWidgetCreationParams params)
      : super.implementation(params);

  @override
  Widget build(BuildContext context) => const SizedBox.expand();

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      params.controllerFromPlatform!(controller) as T;

  @override
  void dispose() {}
}

class _TestWebPlatform extends InAppWebViewPlatform {
  final controller = _TestWebController();
  late _TestWebView view;

  InAppWebViewController get web => view.controllerFromPlatform(controller);

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) =>
      view = _TestWebView(params);
}

Future<_TestWebPlatform> _openSession(
  WidgetTester tester,
  WebSession session, {
  String? expectedUid,
  Completer<bool?>? webImResult,
  Brightness brightness = Brightness.light,
  bool pureBlack = false,
  bool missingLoginScript = false,
  bool blocked = false,
}) async {
  final platform = _TestWebPlatform();
  InAppWebViewPlatform.instance = platform;
  const assets = {'assets/login_status.js', 'assets/login_diagnostics.js'};
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMessageHandler('flutter/assets', (message) async {
    final key = const StringCodec().decodeMessage(message);
    if (!assets.contains(key)) return null;
    if (missingLoginScript && key == 'assets/login_status.js') return null;
    return const StringCodec().encodeMessage('// Test script');
  });
  addTearDown(() {
    messenger.setMockMessageHandler('flutter/assets', null);
    for (final asset in assets) {
      rootBundle.evict(asset);
    }
  });
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('zh'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    theme: buildAppTheme(brightness, pureBlack: pureBlack),
    home: webImResult == null
        ? SessionPage(session: session, expectedUid: expectedUid)
        : const SizedBox(),
  ));
  if (webImResult != null) {
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    webImResult.complete(navigator.push<bool>(MaterialPageRoute(
        builder: (_) => SessionPage(
            session: session,
            expectedUid: expectedUid,
            autoReturn: true,
            verifyWebIm: true))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
  await tester.pump();
  await tester.pump();
  if (blocked) return platform;
  expect(find.byType(InAppWebView), findsOneWidget);
  platform.view.params.onWebViewCreated!(platform.web);
  await tester.pump();
  return platform;
}

void main() {
  for (final uid in [null, '123']) {
    testWidgets(
        'login for ${uid ?? "current session"} respects an existing pause',
        (tester) async {
      final scope = RequestScope(() => null);
      final session = WebSession(store: _TestCookies(), requestScope: scope);
      addTearDown(session.dispose);
      final gate = uid == null ? session.requests : scope.forRenewal(uid);
      gate.noteRateLimit(const Duration(minutes: 5));
      final generation = session.generation;
      await _openSession(tester, session, expectedUid: uid, blocked: true);
      expect(find.byType(InAppWebView), findsNothing);
      expect(find.textContaining('请求过于频繁'), findsOneWidget);
      expect(session.generation, generation);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
      'a limited identity check suspends the timer and navigation checks',
      (tester) async {
    final session = WebSession(store: _TestCookies());
    addTearDown(session.dispose);
    final platform = await _openSession(tester, session);
    final params = platform.view.params;
    final url = WebUri(WeiboSite.mobile.origin);
    params.onLoadStop!(platform.web, url);
    await tester.pump();
    platform.controller.verification.complete(CallAsyncJavaScriptResult(
        value: {'rateLimited': true, 'retryAfterSeconds': 300}));
    await tester.pump();
    params.onLoadStop!(platform.web, url);
    await tester.pump(const Duration(seconds: 6));
    expect(platform.controller.verificationArguments, hasLength(1));
    expect(session.requests.isRateLimited, isTrue);
    await session.requests.clearAuthRateLimit();
    expect(session.requests.isRateLimited, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('missing cookies persist login 429 for the expected account',
      (tester) async {
    final root = io.Directory.systemTemp.createTempSync();
    addTearDown(() => root.deleteSync(recursive: true));
    RequestScope scope() =>
        RequestScope(() => null, directory: () async => root);
    final requests = scope();
    final owner = requests.forRenewal('123');
    final session = WebSession(store: _TestCookies(), requestScope: requests);
    addTearDown(session.dispose);
    expect(session.loginFingerprint, isNull);
    final platform =
        await _openSession(tester, session, expectedUid: '123', blocked: true);

    // Let real filesystem operations complete between fake widget frames.
    Future<void> flushStorage() async {
      var done = false;
      owner.persisted.then((_) => done = true);
      final elapsed = Stopwatch()..start();
      while (!done && elapsed.elapsed < const Duration(seconds: 5)) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
      }
      expect(done, isTrue, reason: 'Account pause storage timed out');
      await tester.pump();
    }

    await flushStorage();
    platform.view.params.onWebViewCreated!(platform.web);
    platform.view.params.onReceivedHttpError!(
        platform.web,
        WebResourceRequest(
            url: WebUri(WeiboSite.mobile.origin), isForMainFrame: true),
        WebResourceResponse(statusCode: 429, headers: {'Retry-After': '300'}));
    expect(owner.isRateLimited, isTrue);
    expect(requests.current.isRateLimited, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await flushStorage();
    expect(
        await tester.runAsync(() => scope().forRenewal('123').hasServerPause()),
        isTrue);
  });

  testWidgets('a throttled login page cannot be reloaded during the pause',
      (tester) async {
    final session = WebSession(store: _TestCookies());
    addTearDown(session.dispose);
    final platform = await _openSession(tester, session);
    platform.view.params.onReceivedHttpError!(
        platform.web,
        WebResourceRequest(
            url: WebUri(WeiboSite.mobile.origin), isForMainFrame: true),
        WebResourceResponse(statusCode: 429, headers: {'Retry-After': '300'}));
    await tester.pump();
    expect(session.requests.isRateLimited, isTrue);
    expect(find.textContaining('请求过于频繁'), findsOneWidget);
    expect(find.byType(InAppWebView), findsNothing);
    expect(find.widgetWithText(FilledButton, '返回'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (name, brightness, pureBlack) in [
    ('light', Brightness.light, false),
    ('dark', Brightness.dark, false),
    ('pure black', Brightness.dark, true),
  ]) {
    testWidgets('idle login WebView sits flush under the $name app bar',
        (tester) async {
      final session = WebSession(store: _TestCookies());
      addTearDown(session.dispose);
      final platform = await _openSession(tester, session,
          brightness: brightness, pureBlack: pureBlack);
      final webView = find.byType(InAppWebView);
      final appBarBottom = tester.getBottomLeft(find.byType(AppBar)).dy;
      expect(find.text('请在网页中完成登录，成功后将自动返回。'), findsNothing);
      expect(find.byType(AppDisclosure), findsNothing);
      expect(tester.getSize(find.byType(LinearProgressIndicator)).height, 2);
      expect(tester.getTopLeft(webView).dy, appBarBottom + 2);

      platform.view.params.onProgressChanged!(platform.web, 100);
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(tester.getTopLeft(webView).dy, appBarBottom);
    });
  }

  testWidgets('toolbar diagnostics sheet captures, displays and copies status',
      (tester) async {
    final session = WebSession(store: _TestCookies());
    addTearDown(session.dispose);
    final platform = await _openSession(tester, session);
    platform.view.params.onProgressChanged!(platform.web, 100);
    await tester.pump();
    String? clipboard;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    final diagnostics = find.descendant(
      of: find.byType(AppBar),
      matching: find.byIcon(Icons.bug_report_outlined),
    );
    expect(find.text('临时捕获登录结果'), findsNothing);
    await tester.tap(diagnostics);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.textContaining('登录请求次数：0'), findsOneWidget);
    expect(
        tester.widget<AppSwitchRow>(find.byType(AppSwitchRow)).value, isFalse);
    await tester.tap(find.byType(AppSwitchRow));
    await tester.pumpAndSettle();
    expect(
        tester.widget<AppSwitchRow>(find.byType(AppSwitchRow)).value, isTrue);
    expect(platform.controller.installedScripts, hasLength(1));

    final report = platform.controller.handlers['weiboLoginDiagnostics']!;
    report([
      {'kind': 'login', 'phase': 'request'}
    ]);
    report([
      {'kind': 'login', 'phase': 'response', 'status': 200, 'retcode': 200000}
    ]);
    await tester.pump();
    expect(find.textContaining('登录请求次数：1'), findsOneWidget);
    await tester.tap(find.text('复制诊断信息'));
    await tester.pump();
    expect(clipboard, contains('登录请求 HTTP 状态：200'));
    expect(find.text('已复制'), findsOneWidget);

    await tester.tap(find.byType(AppSwitchRow));
    await tester.pumpAndSettle();
    expect(
        tester.widget<AppSwitchRow>(find.byType(AppSwitchRow)).value, isFalse);
    expect(platform.controller.installedScripts, isEmpty);

    platform.view.params.onLoadStop!(
        platform.web, WebUri(WeiboSite.mobile.origin));
    await tester.pump();
    expect(platform.controller.verificationArguments, isEmpty);

    Navigator.of(tester.element(find.byType(BottomSheet))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.textContaining('登录请求次数'), findsNothing);
    expect(find.byType(InAppWebView), findsOneWidget);
    expect(platform.controller.verificationArguments, hasLength(1));
    platform.controller.verification
        .complete(CallAsyncJavaScriptResult(value: false));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('WebIM verifies the API profile and returns after saving',
      (tester) async {
    final store = _TestCookies();
    final session = WebSession(site: WeiboSite.desktop, store: store);
    addTearDown(session.dispose);
    final result = Completer<bool?>();
    final platform = await _openSession(tester, session,
        expectedUid: '123', webImResult: result);
    final params = platform.view.params;
    final url = params.initialUrlRequest!.url!;
    expect(url.toString(), 'https://api.weibo.com/chat/');
    params.onLoadStop!(platform.web, url);
    await tester.pump();
    expect(platform.controller.verificationArguments.single, {
      'origin': 'https://api.weibo.com',
      'path': '/webim/query_primary_info.json',
      'mobile': false,
      'webIm': true,
      'expectedUid': '123',
    });
    platform.controller.verification
        .complete(CallAsyncJavaScriptResult(value: true));
    await tester.pump();
    expect(find.byType(InAppWebView), findsOneWidget);
    store.saving.complete([Cookie(name: 'SUB', value: 'test-session')]);
    await tester.pumpAndSettle();
    expect(find.byType(SessionPage), findsNothing);
    expect(await result.future, isTrue);
  });

  testWidgets('same-account reminder and active verification stay compact',
      (tester) async {
    final store = _TestCookies();
    final session = WebSession(site: WeiboSite.desktop, store: store);
    addTearDown(session.dispose);
    final platform = await _openSession(tester, session, expectedUid: '123');
    final url = WebUri(WeiboSite.desktop.origin);
    platform.view.params.onProgressChanged!(platform.web, 100);
    await tester.pump();
    expect(find.text('请使用同一微博账号登录'), findsOneWidget);
    expect(find.text('请在网页中登录'), findsNothing);
    expect(
        tester.getTopLeft(find.byType(InAppWebView)).dy -
            tester.getBottomLeft(find.byType(AppBar)).dy,
        lessThan(40));

    platform.view.params.onLoadStop!(platform.web, url);
    await tester.pump();
    expect(find.text('正在确认登录状态…'), findsOneWidget);
    expect(
        platform.controller.verificationArguments.single['expectedUid'], '123');
    platform.controller.verification
        .complete(CallAsyncJavaScriptResult(value: true));
    await tester.pump();
    expect(find.text('正在保存登录信息…'), findsOneWidget);
    store.saving.complete([Cookie(name: 'SUB', value: 'test-session')]);
    await tester.pump();
    expect(find.byType(InAppWebView), findsNothing);
    expect(find.text('登录成功'), findsOneWidget);
    final card =
        find.ancestor(of: find.text('继续验证'), matching: find.byType(Card));
    expect(card, findsOneWidget);
  });

  testWidgets('missing login detection keeps a compact recovery message',
      (tester) async {
    final session = WebSession(store: _TestCookies());
    addTearDown(session.dispose);
    final platform =
        await _openSession(tester, session, missingLoginScript: true);
    platform.view.params.onProgressChanged!(platform.web, 100);
    await tester.pump();
    expect(find.text('登录检测暂不可用，请返回后重新打开登录页。'), findsOneWidget);
    expect(find.text('请在网页中完成登录，成功后将自动返回。'), findsNothing);
    expect(
        tester.getTopLeft(find.byType(InAppWebView)).dy -
            tester.getBottomLeft(find.byType(AppBar)).dy,
        lessThan(40));
  });

  testWidgets('navigation error shows a neutral card and retries the site',
      (tester) async {
    final session = WebSession(store: _TestCookies());
    addTearDown(session.dispose);
    final platform = await _openSession(tester, session,
        brightness: Brightness.dark, pureBlack: true);
    final url = WebUri(WeiboSite.mobile.origin);
    platform.view.params.onReceivedHttpError!(
        platform.web,
        WebResourceRequest(url: url, isForMainFrame: true),
        WebResourceResponse(statusCode: 403));
    await tester.pump();
    final card = find.ancestor(
      of: find.text('登录页加载失败，请重试'),
      matching: find.byType(Card),
    );
    expect(card, findsOneWidget);
    expect(tester.widget<Card>(card).color, const Color(0xff0d0d0d));
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(platform.controller.requestedUrls, [url]);
    expect(find.text('登录页加载失败，请重试'), findsNothing);
    expect(find.byType(InAppWebView), findsOneWidget);
  });
}
