import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/profile/profile_section_view.dart';
import 'package:flutterweibo/profile/profile_sections.dart';
import 'package:flutterweibo/session/content_web_page.dart';
import 'package:flutterweibo/session/web_dark_mode.dart';
import 'package:flutterweibo/settings/official_profile_web_page.dart';
import 'package:flutterweibo/ui/app_ui.dart';

class _RecordingWebController extends PlatformInAppWebViewController {
  _RecordingWebController()
      : super.implementation(const PlatformInAppWebViewControllerCreationParams(
          id: 'web-dark-mode-test',
        ));

  final settingsHistory = <InAppWebViewSettings>[];
  final addedScripts = <UserScript>[];
  final removedGroups = <String>[];
  final evaluatedSources = <String>[];
  int stopLoadingCount = 0;
  Completer<void>? nextSetSettingsGate;

  @override
  Future<void> setSettings({required InAppWebViewSettings settings}) async {
    final gate = nextSetSettingsGate;
    if (gate != null) {
      nextSetSettingsGate = null;
      await gate.future;
    }
    settingsHistory.add(settings);
  }

  @override
  Future<void> addUserScript({required UserScript userScript}) async {
    addedScripts.add(userScript);
  }

  @override
  Future<void> removeUserScriptsByGroupName({required String groupName}) async {
    removedGroups.add(groupName);
    addedScripts.removeWhere((script) => script.groupName == groupName);
  }

  @override
  Future<dynamic> evaluateJavascript({
    required String source,
    ContentWorld? contentWorld,
  }) async {
    evaluatedSources.add(source);
    return null;
  }

  @override
  Future<void> stopLoading() async {
    stopLoadingCount++;
  }
}

class _RecordingWebView extends PlatformInAppWebViewWidget {
  _RecordingWebView(PlatformInAppWebViewWidgetCreationParams params)
      : super.implementation(params);

  @override
  Widget build(BuildContext context) => const SizedBox.expand();

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      params.controllerFromPlatform!(controller) as T;

  @override
  void dispose() {}
}

class _RecordingWebPlatform extends InAppWebViewPlatform {
  final controller = _RecordingWebController();
  final views = <_RecordingWebView>[];

  _RecordingWebView get latestView => views.last;

  InAppWebViewController get web =>
      latestView.controllerFromPlatform(controller);

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) {
    final view = _RecordingWebView(params);
    views.add(view);
    return view;
  }
}

void _installTestPlatform(_RecordingWebPlatform platform) {
  final previous = InAppWebViewPlatform.instance;
  InAppWebViewPlatform.instance = platform;
  addTearDown(() {
    if (previous != null) InAppWebViewPlatform.instance = previous;
  });
}

Widget _localizedApp({
  required ThemeData theme,
  required Widget home,
}) =>
    MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      theme: theme,
      home: home,
    );

void main() {
  setUp(() => WebDarkModeSettings.resetForTest());

  test('WebDarkMode formats CSS colors and pre-inversion canvas accurately', () {
    expect(WebDarkMode.colorToCssHex(const Color(0xFF121316)), '#121316');
    expect(WebDarkMode.colorToCssHex(const Color(0xFF000000)), '#000000');
    expect(WebDarkMode.preInvertCanvasHex(const Color(0xFF000000)), '#ffffff');
    expect(WebDarkMode.preInvertCanvasHex(const Color(0xFF121316)), '#ececec');
  });

  test('WebDarkMode bootstrap JS keeps CSS, subframe, and nested media rules',
      () {
    final script = WebDarkMode.buildBootstrapScript(
      enabled: true,
      darkSurface: const Color(0xFF121316),
    );
    expect(script, contains('window.self !== window.top'));
    expect(script, contains('color-scheme: light !important'));
    expect(script, contains('filter: invert(1) hue-rotate(180deg) !important'));
    expect(script, contains('html.\' + INVERT_CLS + \' img,'));
    expect(script, contains('html.\' + INVERT_CLS + \' video,'));
    expect(script, contains('html.\' + INVERT_CLS + \' canvas,'));
    expect(script, contains('html.\' + INVERT_CLS + \' iframe,'));
    expect(script, isNot(contains('picture')));
    expect(
      script,
      contains('[style*="background-image"][style*="url("]'),
    );
    expect(script, contains('filter: none !important;'));
    expect(script, isNot(contains('INVERT_CLS + \' svg')));
    expect(script, contains('data-fw-added-data-theme'));
    expect(script, contains('data-fw-added-woo-dark'));
    expect(
      WebDarkMode.userScript(
        enabled: true,
        darkSurface: const Color(0xFF121316),
      ).forMainFrameOnly,
      isTrue,
    );
  });

  test('isOfficialProfileUri enforces HTTPS, port 443, empty userInfo, and path',
      () {
    expect(
      isOfficialProfileUri(Uri.https('weibo.com', '/set/index')),
      isTrue,
    );
    for (final bad in [
      'http://weibo.com/set/index',
      'https://weibo.com:8443/set/index',
      'https://user@weibo.com/set/index',
      'https://weibo.com/set/other',
      'https://m.weibo.cn/set/index',
    ]) {
      expect(isOfficialProfileUri(Uri.parse(bad)), isFalse, reason: bad);
    }
  });

  testWidgets('ContentWebPage keeps light theme clean with zero dark script',
      (tester) async {
    final platform = _RecordingWebPlatform();
    _installTestPlatform(platform);

    final changes = ChangeNotifier();
    addTearDown(changes.dispose);

    await tester.pumpWidget(_localizedApp(
      theme: buildAppTheme(Brightness.light),
      home: ContentWebPage(
        target: Uri.https('huodong.weibo.com', '/2026'),
        openedGeneration: 1,
        sessionGeneration: () => 1,
        sessionChanges: changes,
      ),
    ));
    await tester.pump();

    expect(find.byKey(const ValueKey('web-dark-mode-toggle')), findsNothing);
    expect(find.byKey(const ValueKey('web-dark-loading-mask')), findsNothing);
    final params = platform.latestView.params;
    expect(params.initialUserScripts, isEmpty);
    expect(params.initialSettings?.forceDark, ForceDark.OFF);
    expect(params.initialSettings?.algorithmicDarkeningAllowed, isFalse);
    expect(params.initialSettings?.underPageBackgroundColor, Colors.white);
    expect(params.initialSettings?.useShouldOverrideUrlLoading, isTrue);
    expect(params.initialSettings?.allowFileAccess, isFalse);
    expect(params.initialSettings?.allowContentAccess, isFalse);
    expect(params.initialSettings?.thirdPartyCookiesEnabled, isFalse);
    expect(
      params.initialSettings?.mixedContentMode,
      MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
    );
  });

  for (final (label, pureBlack) in [
    ('neutral dark', false),
    ('pure black', true),
  ]) {
    testWidgets(
        'ContentWebPage adapts $label, guards mask clear, and toggles cleanly',
        (tester) async {
      final platform = _RecordingWebPlatform();
      _installTestPlatform(platform);

      final changes = ChangeNotifier();
      addTearDown(changes.dispose);
      final theme = buildAppTheme(Brightness.dark, pureBlack: pureBlack);

      await tester.pumpWidget(_localizedApp(
        theme: theme,
        home: ContentWebPage(
          target: Uri.https('huodong.weibo.com', '/2026'),
          openedGeneration: 1,
          sessionGeneration: () => 1,
          sessionChanges: changes,
        ),
      ));
      await tester.pump();

      final toggleFinder = find.byKey(const ValueKey('web-dark-mode-toggle'));
      expect(toggleFinder, findsOneWidget);
      expect(find.byIcon(Icons.light_mode_outlined), findsOneWidget);

      final params = platform.latestView.params;
      expect(params.initialSettings?.forceDark, ForceDark.OFF);
      expect(params.initialSettings?.algorithmicDarkeningAllowed, isFalse);
      expect(
        params.initialSettings?.underPageBackgroundColor,
        theme.colorScheme.surface,
      );
      expect(params.initialUserScripts, hasLength(1));
      expect(
        params.initialUserScripts!.single.groupName,
        WebDarkMode.groupName,
      );
      expect(
        params.initialUserScripts!.single.injectionTime,
        UserScriptInjectionTime.AT_DOCUMENT_START,
      );
      expect(params.initialUserScripts!.single.forMainFrameOnly, isTrue);

      params.onWebViewCreated!(platform.web);
      await tester.pump();
      expect(
        find.byKey(const ValueKey('web-dark-loading-mask')),
        findsOneWidget,
      );

      // Subframe errors and low progress must not dismiss the loading mask early.
      params.onProgressChanged!(platform.web, 40);
      params.onReceivedError!(
        platform.web,
        WebResourceRequest(
          url: WebUri('https://huodong.weibo.com/sub.html'),
          isForMainFrame: false,
        ),
        WebResourceError(
          description: 'subframe error',
          type: WebResourceErrorType.UNKNOWN,
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('web-dark-loading-mask')),
        findsOneWidget,
      );

      params.onProgressChanged!(platform.web, 75);
      await tester.pump();
      expect(find.byKey(const ValueKey('web-dark-loading-mask')), findsNothing);

      // Toggle off to original page colors.
      await tester.tap(toggleFinder);
      await tester.pump();
      expect(find.byIcon(Icons.dark_mode_outlined), findsOneWidget);
      expect(platform.controller.removedGroups, [WebDarkMode.groupName]);
      expect(platform.controller.addedScripts, isEmpty);
      expect(
        platform.controller.evaluatedSources.last,
        contains('window.__flutterweiboSetDarkMode(false,'),
      );
      final offSettings = platform.controller.settingsHistory.last;
      expect(offSettings.underPageBackgroundColor, Colors.white);
      expect(offSettings.useShouldOverrideUrlLoading, isTrue);
      expect(offSettings.allowFileAccess, isFalse);
      expect(offSettings.allowContentAccess, isFalse);
      expect(offSettings.thirdPartyCookiesEnabled, isFalse);
      expect(
        offSettings.mixedContentMode,
        MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
      );

      // Toggle back on to dark adaptation.
      await tester.tap(toggleFinder);
      await tester.pump();
      expect(find.byIcon(Icons.light_mode_outlined), findsOneWidget);
      expect(platform.controller.addedScripts, hasLength(1));
      expect(
        platform.controller.settingsHistory.last.underPageBackgroundColor,
        theme.colorScheme.surface,
      );
      expect(
        platform.controller.evaluatedSources.last,
        contains('window.__flutterweiboSetDarkMode(true,'),
      );

      // Redirect completion re-evaluates bootstrap script using latest state.
      final evalBeforeLoadStop = platform.controller.evaluatedSources.length;
      params.onLoadStop!(
        platform.web,
        WebUri('https://huodong.weibo.com/2026/next'),
      );
      await tester.pump();
      expect(
        platform.controller.evaluatedSources.length,
        greaterThan(evalBeforeLoadStop),
      );
      expect(
        platform.controller.evaluatedSources.last,
        contains('window.__flutterweiboSetDarkMode(true,'),
      );
    });
  }

  testWidgets(
      'ContentWebPage serializes toggle races and keeps Light state across later onLoadStop',
      (tester) async {
    final platform = _RecordingWebPlatform();
    _installTestPlatform(platform);

    final changes = ChangeNotifier();
    addTearDown(changes.dispose);
    final brightness = ValueNotifier(Brightness.dark);
    addTearDown(brightness.dispose);

    await tester.pumpWidget(ValueListenableBuilder<Brightness>(
      valueListenable: brightness,
      builder: (_, mode, __) => _localizedApp(
        theme: buildAppTheme(mode),
        home: ContentWebPage(
          target: Uri.https('weibo.com', '/p/1'),
          openedGeneration: 1,
          sessionGeneration: () => 1,
          sessionChanges: changes,
        ),
      ),
    ));
    await tester.pump();
    platform.latestView.params.onWebViewCreated!(platform.web);
    platform.latestView.params.onLoadStop!(
      platform.web,
      WebUri('https://weibo.com/p/1'),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('web-dark-mode-toggle')), findsOneWidget);

    // Block first setSettings while quickly toggling OFF then ON.
    final gate = Completer<void>();
    platform.controller.nextSetSettingsGate = gate;
    await tester.tap(find.byKey(const ValueKey('web-dark-mode-toggle')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('web-dark-mode-toggle')));
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();

    // Stale OFF operation must NOT leave addedScripts empty or overwrite final ON state.
    expect(platform.controller.addedScripts, hasLength(1));
    expect(
      platform.controller.evaluatedSources.last,
      contains('window.__flutterweiboSetDarkMode(true,'),
    );

    // Switch live theme to Light and verify subsequent navigation stays Light.
    brightness.value = Brightness.light;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('web-dark-mode-toggle')), findsNothing);
    expect(
      platform.controller.evaluatedSources.last,
      contains('window.__flutterweiboSetDarkMode(false,'),
    );
    final lightSettings = platform.controller.settingsHistory.last;
    expect(lightSettings.underPageBackgroundColor, Colors.white);
    expect(lightSettings.allowFileAccess, isFalse);
    expect(lightSettings.thirdPartyCookiesEnabled, isFalse);

    platform.latestView.params.onLoadStop!(
      platform.web,
      WebUri('https://weibo.com/p/2'),
    );
    await tester.pump();
    expect(
      platform.controller.evaluatedSources.last,
      contains('window.__flutterweiboSetDarkMode(false,'),
    );
  });

  testWidgets(
      'OfficialProfileWebPage adapts dark mode, preserves security flags, and stops unapproved loads',
      (tester) async {
    final platform = _RecordingWebPlatform();
    _installTestPlatform(platform);

    final identity = ChangeNotifier();
    addTearDown(identity.dispose);
    var current = true;

    await tester.pumpWidget(_localizedApp(
      theme: buildAppTheme(Brightness.dark, pureBlack: true),
      home: OfficialProfileWebPage(
        identity: identity,
        isCurrent: () => current,
        userAgent: 'TestDesktopUA/1.0',
      ),
    ));
    await tester.pump();

    expect(find.byKey(const ValueKey('web-dark-mode-toggle')), findsOneWidget);
    final params = platform.latestView.params;
    expect(params.initialSettings?.userAgent, 'TestDesktopUA/1.0');
    expect(params.initialSettings?.useShouldOverrideUrlLoading, isTrue);
    expect(params.initialSettings?.allowFileAccess, isFalse);
    expect(params.initialSettings?.allowContentAccess, isFalse);
    expect(params.initialSettings?.thirdPartyCookiesEnabled, isFalse);
    expect(
      params.initialSettings?.mixedContentMode,
      MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
    );
    expect(params.initialUserScripts, hasLength(1));

    params.onWebViewCreated!(platform.web);
    await tester.pump();

    // Unapproved onLoadStart (e.g. Android POST redirect) stops loading immediately.
    params.onLoadStart!(
      platform.web,
      WebUri('https://outside.invalid/evil'),
    );
    expect(platform.controller.stopLoadingCount, 1);

    params.onLoadStart!(
      platform.web,
      WebUri('https://weibo.com/set/index'),
    );
    expect(platform.controller.stopLoadingCount, 1);

    await tester.tap(find.byKey(const ValueKey('web-dark-mode-toggle')));
    await tester.pump();
    final updatedSettings = platform.controller.settingsHistory.last;
    expect(updatedSettings.userAgent, 'TestDesktopUA/1.0');
    expect(updatedSettings.useShouldOverrideUrlLoading, isTrue);
    expect(updatedSettings.allowFileAccess, isFalse);
    expect(updatedSettings.allowContentAccess, isFalse);
    expect(updatedSettings.thirdPartyCookiesEnabled, isFalse);
    expect(
      updatedSettings.mixedContentMode,
      MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
    );

    current = false;
    identity.notifyListeners();
    await tester.pump();
    expect(find.byKey(const ValueKey('web-dark-mode-toggle')), findsNothing);
    expect(find.byType(AppStateView), findsOneWidget);
  });

  testWidgets(
      'openProfileSectionLink uses PostEmbedScope for Weibo links and external browser otherwise',
      (tester) async {
    final openedWeb = <Uri>[];
    final externalCalls = <String>[];
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      externalCalls.add(call.method);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));

    late BuildContext captured;
    await tester.pumpWidget(_localizedApp(
      theme: buildAppTheme(Brightness.dark),
      home: PostEmbedScope(
        onOpenWeb: (_, uri) => openedWeb.add(uri),
        onOpenArticleWeb: (_, __) {},
        resolveShortLink: (uri) async => uri,
        sessionGeneration: () => 1,
        sessionChanges: Listenable.merge(const []),
        child: Scaffold(
          body: Builder(builder: (context) {
            captured = context;
            return const SizedBox.shrink();
          }),
        ),
      ),
    ));

    await openProfileSectionLink(
      captured,
      '100',
      const ProfileSectionLink(
        title: 'Event',
        url: 'https://huodong.weibo.com/event/2026',
      ),
      (_) async => const <String, dynamic>{},
    );
    expect(
      openedWeb.map((u) => u.toString()),
      ['https://huodong.weibo.com/event/2026'],
    );
    expect(externalCalls, isEmpty);

    await openProfileSectionLink(
      captured,
      '100',
      const ProfileSectionLink(
        title: 'External',
        url: 'https://example.com/about',
      ),
      (_) async => const <String, dynamic>{},
    );
    expect(openedWeb, hasLength(1));
    expect(externalCalls, isNotEmpty);
  });
}
