import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import '../diagnostics/diagnostic_log.dart';
import '../l10n/ui_text.dart';
import '../ui/app_ui.dart';
import 'login_completion.dart';
import 'login_diagnostics.dart';
import 'web_session.dart';
import 'weibo_site.dart';

class SessionPage extends StatefulWidget {
  const SessionPage(
      {super.key,
      required this.session,
      this.expectedUid,
      this.autoReturn = false,
      this.verifyWebIm = false,
      this.desktopFallback});
  final WebSession session;
  final String? expectedUid;
  final bool autoReturn;
  final bool verifyWebIm;
  final WebSession? desktopFallback;
  @override
  State<SessionPage> createState() => _SessionPageState();
}

class _SessionPageState extends State<SessionPage> with WidgetsBindingObserver {
  InAppWebViewController? _web;
  double _progress = 0;
  Timer? _checkTimer;
  bool _checkingLogin = false;
  bool _recheckLogin = false;
  bool _foreground = true;
  bool _pageLoaded = false;
  WebUri? _currentUrl;
  bool _sawWebImAuthRedirect = false;
  bool _returnedToWebIm = false;
  String? _loginScript;
  late final _login = LoginCompletion(
      verify: _verifyLogin,
      save: _saveSession,
      onCompleted: _returnAfterLogin,
      canComplete: () => _canCheck);
  bool _webReady = false;
  bool _ownsFlow = false;
  String? _desktopUserAgent;
  String get _resolvedDesktopUserAgent {
    final resolved = _desktopUserAgent ?? widget.session.userAgent;
    return resolved != null && resolved.isNotEmpty
        ? resolved
        : WeiboSite.desktopUserAgentFor(platform: defaultTargetPlatform);
  }

  Copy? _pageError;
  final _navigationError = ValueNotifier<Copy?>(null);
  bool _navigationForbidden = false;
  bool _desktopAuthenticated = false;
  late final _diagnostics = LoginDiagnostics(
    log: DiagnosticLog.app,
    source: widget.session.site == WeiboSite.mobile
        ? DiagnosticSource.mobile
        : DiagnosticSource.desktop,
  );
  late final _diagnosticSwitch = LoginDiagnosticSwitch(
      install: _installDiagnostics, remove: _removeDiagnostics);
  late final _diagnosticUpdates =
      Listenable.merge([_diagnostics, _diagnosticSwitch, _navigationError]);
  String? _diagnosticScript;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _prepare();
    });
  }

  Future<void> _prepare() async {
    _ownsFlow = true;
    await widget.session.beginWebFlow();
    if (!mounted || !_ownsFlow) return;
    if (widget.session.site == WeiboSite.desktop) {
      try {
        _desktopUserAgent = await widget.session.resolveUserAgent();
      } catch (_) {
        // Fall back to the platform default desktop UA below.
      }
      if (!mounted || !_ownsFlow) return;
    }
    try {
      _loginScript = await rootBundle.loadString('assets/login_status.js');
    } catch (_) {
      if (mounted)
        setState(() => _pageError = Copy.loginDetectionIsUnavailableGoBackAnd);
    }
    if (!mounted || !_ownsFlow) return;
    try {
      _diagnosticScript =
          await rootBundle.loadString('assets/login_diagnostics.js');
    } catch (_) {
      // A missing diagnostic asset must not prevent the ordinary login page.
    }
    if (mounted && _ownsFlow) setState(() => _webReady = true);
  }

  void _finishFlow({bool deferNotification = false}) {
    if (!_ownsFlow) return;
    _ownsFlow = false;
    _checkTimer?.cancel();
    _login.invalidate();
    widget.session.endWebFlow(deferNotification: deferNotification);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _finishFlow(deferNotification: true);
    _login.dispose();
    _diagnostics.dispose();
    _diagnosticSwitch.dispose();
    _navigationError.dispose();
    super.dispose();
  }

  UserScript _script() => UserScript(
          source: _diagnosticScript!,
          groupName: 'weibo-login-diagnostics',
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: true,
          allowedOriginRules: {
            'https://passport.weibo.com',
            'https://passport.weibo.cn'
          });

  Future<void> _installDiagnostics() async {
    final web = _web!;
    await web.addUserScript(userScript: _script());
    await web.evaluateJavascript(source: _diagnosticScript!);
  }

  Future<void> _removeDiagnostics() async {
    final web = _web!;
    Object? failure;
    try {
      await web.removeUserScriptsByGroupName(
          groupName: 'weibo-login-diagnostics');
    } catch (error) {
      failure = error;
    }
    // Attempt current-page cleanup even if removing future scripts fails.
    try {
      await web.evaluateJavascript(
          source:
              'if (window.__weiboLoginDiagnosticsStop) window.__weiboLoginDiagnosticsStop();');
    } catch (error) {
      failure ??= error;
    }
    if (failure != null) throw failure;
  }

  Future<Copy?> _toggleDiagnostics(bool enabled) async {
    if (!_ownsFlow || _diagnosticSwitch.changing || _web == null) return null;
    if (_diagnosticScript == null) {
      return Copy.diagnosticsCouldNotLoadRestartTheApp;
    }
    if (await _diagnosticSwitch.setEnabled(enabled)) return null;
    return _diagnosticSwitch.mode == DiagnosticMode.unconfirmed
        ? Copy.closeAndReopenTheLoginPageTo
        : Copy.unableToEnableDiagnosticsCollectionHasBeen;
  }

  String _diagnosticTitle(BuildContext context) =>
      ui(context, Copy.loginDiagnostics0, [
        ui(
          context,
          switch (_diagnosticSwitch.mode) {
            DiagnosticMode.off => Copy.offByDefault,
            DiagnosticMode.on => Copy.messageOn,
            DiagnosticMode.unconfirmed => Copy.unconfirmed,
          },
        ),
      ]);

  String _diagnosticText(BuildContext context) => [
        ui(context, Copy.loginRequests0, [_diagnostics.attempts]),
        ui(context, Copy.loginHttpStatus0,
            [_diagnostics.httpStatus ?? ui(context, Copy.notRecorded)]),
        ui(context, Copy.weiboResponseCode0,
            [_diagnostics.resultCode ?? ui(context, Copy.notRecorded)]),
        ui(context, Copy.verificationStage0,
            [_diagnostics.action ?? ui(context, Copy.notRecorded)]),
        ui(context, _diagnostics.summary),
        '\n',
        ui(context, Copy.pageRedirect0, [
          ui(context, _navigationError.value ?? Copy.noFailureRecorded),
        ]),
      ].join();

  Future<void> _showDiagnostics() async {
    Copy? toggleError;
    var copied = false;
    await showAppBottomSheet<void>(
      context,
      builder: (_) => StatefulBuilder(
        builder: (context, setSheetState) => ListenableBuilder(
          listenable: _diagnosticUpdates,
          builder: (context, _) {
            final theme = Theme.of(context);
            final diagnosticText = _diagnosticText(context);
            final error = toggleError ??
                (_diagnosticSwitch.mode == DiagnosticMode.unconfirmed
                    ? Copy.closeAndReopenTheLoginPageTo
                    : null);
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_diagnosticTitle(context),
                      style: theme.textTheme.titleLarge),
                  const SizedBox(height: 8),
                  AppSwitchRow(
                    title: ui(context, Copy.recordLoginDiagnosticsTemporarily),
                    value: _diagnosticSwitch.mode != DiagnosticMode.off,
                    onChanged:
                        _desktopLoginComplete || _diagnosticSwitch.changing
                            ? null
                            : (enabled) async {
                                setSheetState(() {
                                  copied = false;
                                  toggleError = null;
                                });
                                final error = await _toggleDiagnostics(enabled);
                                if (context.mounted) {
                                  setSheetState(() => toggleError = error);
                                }
                              },
                  ),
                  if (error != null)
                    UiText(error,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.error)),
                  const SizedBox(height: 8),
                  Text(diagnosticText,
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          height: 1.4)),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(
                          ClipboardData(text: diagnosticText));
                      if (context.mounted) setSheetState(() => copied = true);
                    },
                    icon: Icon(
                        copied ? Icons.check_rounded : Icons.copy_rounded,
                        size: 16),
                    label: UiText(copied
                        ? Copy.loginDiagnosticsCopiedWithoutAccountInformation
                        : Copy.copyDiagnostics),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    if (mounted && _ownsFlow && !_desktopLoginComplete) await _checkLogin();
  }

  bool get _verifyWebIm =>
      widget.verifyWebIm && widget.session.site == WeiboSite.desktop;

  Uri get _initialUri => _verifyWebIm
      ? Uri.https('api.weibo.com', '/chat/')
      : Uri.parse(widget.session.site.origin);

  bool _isWebImAuthUrl(WebUri? url) {
    if (url == null) return false;
    final host = url.host;
    if (host == 'passport.weibo.com' || host == 'login.sina.com.cn') {
      return true;
    }
    return host == WeiboSite.desktop.host &&
        (url.path.startsWith('/newlogin') || url.path.startsWith('/login'));
  }

  bool get _isWebImLandingOnDesktop =>
      _verifyWebIm &&
      _sawWebImAuthRedirect &&
      !_returnedToWebIm &&
      _currentUrl?.host == WeiboSite.desktop.host &&
      !_isWebImAuthUrl(_currentUrl);

  void _trackWebImNavigation(WebUri? url) {
    if (_verifyWebIm && _isWebImAuthUrl(url)) {
      _sawWebImAuthRedirect = true;
    }
  }

  bool get _shouldCheck =>
      mounted &&
      _ownsFlow &&
      _foreground &&
      _pageLoaded &&
      _web != null &&
      _loginScript != null &&
      _currentUrl?.scheme == 'https' &&
      (_currentUrl?.host ==
              (_verifyWebIm ? 'api.weibo.com' : widget.session.site.host) ||
          _isWebImLandingOnDesktop);
  bool get _canCheck =>
      _shouldCheck && ModalRoute.of(context)?.isCurrent == true;

  Future<bool> _verifyLogin() async {
    if (!_canCheck) return false;
    final landing = _isWebImLandingOnDesktop;
    final webIm = _verifyWebIm && !landing;
    final site = landing ? WeiboSite.desktop : widget.session.site;
    final result = await _web!.callAsyncJavaScript(
      functionBody: _loginScript!,
      arguments: {
        'origin': webIm
            ? 'https://api.weibo.com'
            : site.origin.replaceFirst(RegExp(r'/$'), ''),
        'path': webIm
            ? '/webim/query_primary_info.json'
            : site == WeiboSite.mobile
                ? '/api/config'
                : '/ajax/statuses/config',
        'mobile': site == WeiboSite.mobile,
        if (_verifyWebIm) 'webIm': webIm,
        'expectedUid': widget.expectedUid,
      },
    ).timeout(const Duration(seconds: 15));
    if (result == null || result.error != null)
      throw StateError('Identity unavailable');
    if (landing) {
      if (result.value == true && _canCheck) {
        _returnedToWebIm = true;
        unawaited(_web!.loadUrl(
            urlRequest: URLRequest(url: WebUri(_initialUri.toString()))));
      }
      return false;
    }
    return result.value == true;
  }

  Future<bool> _saveSession() async {
    if (!_canCheck) return false;
    final ready = await widget.session.restore(controller: _web);
    return ready &&
        !widget.session.restoreFailed &&
        !widget.session.persistenceFailed;
  }

  void _returnAfterLogin() {
    if (!_canCheck) return;
    if (widget.session.site == WeiboSite.mobile || widget.autoReturn) {
      _returnWithSession();
    } else {
      setState(() {});
    }
  }

  void _returnWithSession() {
    _finishFlow();
    Navigator.of(context).pop(true);
  }

  bool get _desktopLoginComplete =>
      widget.session.site == WeiboSite.desktop &&
      _login.status == LoginCompletionStatus.completed;

  void _scheduleCheck() {
    _checkTimer?.cancel();
    // A covered Flutter route may return without a WebView navigation or app
    // lifecycle event. Keep a cheap timer, but send no requests while covered.
    if (_shouldCheck && !_desktopLoginComplete)
      _checkTimer = Timer(const Duration(seconds: 5), _checkLogin);
  }

  Future<void> _checkLogin() async {
    _checkTimer?.cancel();
    if (!_canCheck) {
      _login.invalidate();
      _scheduleCheck();
      return;
    }
    // Navigation can invalidate an in-flight check just before onLoadStop.
    // Coalesce those events and verify the current page without waiting 5s.
    if (_checkingLogin) {
      if (_login.status == LoginCompletionStatus.waiting) _recheckLogin = true;
      return;
    }
    _checkingLogin = true;
    try {
      do {
        _recheckLogin = false;
        await _login.check();
      } while (_recheckLogin && _canCheck && !_desktopLoginComplete);
    } finally {
      _checkingLogin = false;
      _scheduleCheck();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      _checkTimer?.cancel();
      _login.invalidate();
    } else {
      _checkLogin();
    }
  }

  Copy? get _loginStatus => switch (_login.status) {
        LoginCompletionStatus.waiting ||
        LoginCompletionStatus.completed =>
          null,
        LoginCompletionStatus.checking => Copy.verifyingLogin,
        LoginCompletionStatus.saving => Copy.loggedInSavingYourSession,
        LoginCompletionStatus.saveFailed => Copy.loginVerifiedButItCouldNotBe,
        LoginCompletionStatus.verificationFailed =>
          Copy.unableToVerifyLoginCheckYourConnection,
      };

  Future<void> _tryDesktopLogin() async {
    final session = widget.desktopFallback;
    if (session == null) return;
    final authenticated = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => SessionPage(session: session)),
    );
    if (mounted && authenticated == true) {
      setState(() => _desktopAuthenticated = true);
    }
  }

  void _retryNavigation() {
    final web = _web;
    if (web == null) return;
    if (_navigationError.value == null) {
      unawaited(web.reload());
    } else {
      setState(() {
        _sawWebImAuthRedirect = false;
        _returnedToWebIm = false;
        _navigationError.value = null;
        _navigationForbidden = false;
        _progress = 0;
      });
      unawaited(web.loadUrl(
          urlRequest: URLRequest(url: WebUri(_initialUri.toString()))));
    }
  }

  void _navigationFailed({int? status}) {
    if (!mounted || !_ownsFlow) return;
    _checkTimer?.cancel();
    _login.invalidate();
    DiagnosticLog.app.record(DiagnosticEvent.loginWeb, DiagnosticOutcome.failed,
        http: status);
    setState(() {
      _pageLoaded = false;
      if (status == 403) _navigationForbidden = true;
      if (status != null || _navigationError.value == null) {
        _navigationError.value = Copy.unableToLoadTheLoginPageReturn;
      }
    });
  }

  Widget _buildLoginStatus() => ListenableBuilder(
        listenable: _login,
        builder: (context, _) {
          final status = _loginStatus;
          final pageError = _pageError;
          final expectsSameAccount = widget.expectedUid != null;
          if (!expectsSameAccount && status == null && pageError == null) {
            return const SizedBox.shrink();
          }
          final theme = Theme.of(context);
          final colors = theme.colorScheme;
          final style = theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          );
          return Semantics(
            liveRegion: true,
            child: ColoredBox(
              color: colors.surfaceContainerLow,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (expectsSameAccount)
                      UiText(Copy.useTheSameAccountAsYourMobile, style: style),
                    if (status != null) UiText(status, style: style),
                    if (pageError != null)
                      UiText(pageError,
                          style: style?.copyWith(color: colors.error)),
                  ],
                ),
              ),
            ),
          );
        },
      );

  Widget _buildWebView(BuildContext context) => InAppWebView(
        initialUrlRequest: URLRequest(url: WebUri(_initialUri.toString())),
        initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            userAgent: widget.session.site == WeiboSite.desktop
                ? _resolvedDesktopUserAgent
                : null,
            preferredContentMode: widget.session.site == WeiboSite.desktop
                ? UserPreferredContentMode.DESKTOP
                : UserPreferredContentMode.RECOMMENDED,
            underPageBackgroundColor:
                Theme.of(context).brightness == Brightness.dark
                    ? Theme.of(context).colorScheme.surface
                    : null,
            // Android must follow the original SSO navigation
            // without the plugin cancelling and reloading it.
            useShouldOverrideUrlLoading:
                defaultTargetPlatform != TargetPlatform.android),
        initialUserScripts: UnmodifiableListView<UserScript>([
          if (_diagnosticSwitch.mode != DiagnosticMode.off &&
              _diagnosticScript != null)
            _script()
        ]),
        onWebViewCreated: (web) {
          if (!mounted || !_ownsFlow) return;
          setState(() => _web = web);
          web.addJavaScriptHandler(
              handlerName: 'weiboLoginDiagnostics',
              callback: (args) {
                if (mounted &&
                    _ownsFlow &&
                    (_diagnosticSwitch.mode != DiagnosticMode.off ||
                        _diagnosticSwitch.changing) &&
                    args.length == 1) {
                  _diagnostics.receive(args.first);
                }
                return null;
              });
        },
        onLoadStart: (web, url) {
          if (!mounted || !_ownsFlow) return;
          _checkTimer?.cancel();
          _login.invalidate();
          setState(() {
            _trackWebImNavigation(url);
            _currentUrl = url;
            _pageLoaded = false;
            _progress = 0;
          });
        },
        onProgressChanged: (web, progress) {
          if (mounted && _ownsFlow) setState(() => _progress = progress / 100);
        },
        onLoadStop: (web, url) {
          if (!mounted || !_ownsFlow || _navigationError.value != null) return;
          _trackWebImNavigation(url);
          _currentUrl = url;
          _pageLoaded = true;
          _checkLogin();
        },
        onUpdateVisitedHistory: (web, url, isReload) {
          if (!mounted || !_ownsFlow) return;
          _trackWebImNavigation(url);
          _currentUrl = url;
          _login.invalidate();
          if (_pageLoaded) _checkLogin();
        },
        onReceivedError: (web, request, error) {
          if (request.isForMainFrame == true) _navigationFailed();
        },
        onReceivedHttpError: (web, request, response) {
          if (request.isForMainFrame == true) {
            _navigationFailed(status: response.statusCode);
          }
        },
        shouldOverrideUrlLoading: defaultTargetPlatform ==
                TargetPlatform.android
            ? null
            : (web, action) async =>
                ['http', 'https', 'about'].contains(action.request.url?.scheme)
                    ? NavigationActionPolicy.ALLOW
                    : NavigationActionPolicy.CANCEL,
      );

  Widget _buildLoginContent(BuildContext context) {
    if (!_webReady) return const SizedBox.expand();
    if (_desktopLoginComplete) {
      return _LoginResultCard(
        icon: Icons.check_circle_outline_rounded,
        message: Copy.loggedInSuccessfully,
        actionLabel: Copy.verifyMobileLogin,
        onAction: _returnWithSession,
      );
    }

    final navigationError = _navigationError.value;
    return Stack(
      fit: StackFit.expand,
      children: [
        _buildWebView(context),
        if (navigationError != null)
          ColoredBox(
            color: Theme.of(context).colorScheme.surface,
            child: _LoginResultCard(
              icon: Icons.error_outline_rounded,
              message: _desktopAuthenticated
                  ? CopyMessage(Copy.desktopLoginSaved0, [navigationError])
                  : navigationError,
              actionLabel: _desktopAuthenticated
                  ? Copy.verifyMobileSession
                  : Copy.returnToWeiboAndRetry,
              onAction: _retryNavigation,
              additionalAction: _navigationForbidden &&
                      !_desktopAuthenticated &&
                      widget.desktopFallback != null
                  ? TextButton(
                      onPressed: _tryDesktopLogin,
                      child: const UiText(Copy.useDesktopLogin),
                    )
                  : null,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) _finishFlow();
        },
        child: Scaffold(
          appBar: AppBar(
            title: UiText(widget.session.site == WeiboSite.mobile
                ? Copy.logInToWeibo2
                : Copy.desktopWeiboLogin),
            actions: [
              if (kDebugMode)
                ListenableBuilder(
                  listenable: _diagnosticSwitch,
                  builder: (context, _) => IconButton(
                    tooltip: _diagnosticTitle(context),
                    onPressed: _web == null ? null : _showDiagnostics,
                    icon: const Icon(Icons.bug_report_outlined),
                  ),
                ),
              IconButton(
                tooltip: ui(context, Copy.reloadPage),
                onPressed: _web == null || _desktopLoginComplete
                    ? null
                    : _retryNavigation,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!_desktopLoginComplete) _buildLoginStatus(),
                if (_progress < 1 &&
                    _navigationError.value == null &&
                    !_desktopLoginComplete)
                  LinearProgressIndicator(
                    value: _progress > 0 ? _progress : null,
                    minHeight: 2,
                  ),
                Expanded(child: _buildLoginContent(context)),
              ],
            ),
          ),
        ),
      );
}

class _LoginResultCard extends StatelessWidget {
  const _LoginResultCard({
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.additionalAction,
  });

  final IconData icon;
  final Object message;
  final Copy actionLabel;
  final VoidCallback onAction;
  final Widget? additionalAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: AppSection(children: [
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: colors.onSurfaceVariant, size: 28),
                  const SizedBox(height: 12),
                  UiText(message,
                      style: theme.textTheme.bodyLarge,
                      textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.surfaceContainerHighest,
                      foregroundColor: colors.onSurface,
                    ),
                    onPressed: onAction,
                    child: UiText(actionLabel),
                  ),
                  if (additionalAction != null) additionalAction!,
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
