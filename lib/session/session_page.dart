import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/diagnostics/diagnostic_log.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/session/login_completion.dart';
import 'package:flutterweibo/session/login_diagnostics.dart';
import 'package:flutterweibo/session/page/login_diagnostics_sheet.dart';
import 'package:flutterweibo/session/page/session_status_widgets.dart';
import 'package:flutterweibo/session/page/session_web_view.dart';
import 'package:flutterweibo/session/request_scheduler.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/ui/app_ui.dart';

class SessionPage extends StatefulWidget {
  const SessionPage({
    super.key,
    required this.session,
    this.expectedUid,
    this.autoReturn = false,
    this.verifyWebIm = false,
    this.desktopFallback,
  });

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
  late final RequestScheduler _loginRequests;
  RequestScheduler? _ownerRequests;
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
    canComplete: () => _canCheck,
  );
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
    install: () => installSessionDiagnostics(_web!, _diagnosticScript!),
    remove: () => removeSessionDiagnostics(_web!),
  );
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
    // beginWebFlow temporarily hides the active cookie fingerprint.
    final uid = widget.expectedUid;
    final owner = uid == null || uid.isEmpty
        ? null
        : widget.session.requestScope?.forRenewal(uid);
    _ownerRequests = owner;
    _loginRequests = owner != null && widget.session.loginFingerprint == null
        ? owner
        : widget.session.requests;
    final paused = await _loginRequests.hasServerPause() ||
        (owner != null &&
            owner != _loginRequests &&
            await owner.hasServerPause());
    if (paused && owner != null && owner != _loginRequests) {
      if (owner.remainingServerPause != null) _loginRequests.inherit(owner);
      owner.inherit(_loginRequests);
    }
    if (!mounted) return;
    if (paused) {
      setState(
          () => _navigationError.value = Copy.weiboRateLimitedTryAgainLater);
      return;
    }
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
      if (mounted) {
        setState(() => _pageError = Copy.loginDetectionIsUnavailableGoBackAnd);
      }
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

  void _cancelCheckTimer() {
    _checkTimer?.cancel();
    _checkTimer = null;
  }

  void _finishFlow({bool deferNotification = false}) {
    if (!_ownsFlow) return;
    _ownsFlow = false;
    _cancelCheckTimer();
    _login.invalidate();
    widget.session.endWebFlow(deferNotification: deferNotification);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelCheckTimer();
    _finishFlow(deferNotification: true);
    _login.dispose();
    _diagnostics.dispose();
    _diagnosticSwitch.dispose();
    _navigationError.dispose();
    super.dispose();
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

  Future<void> _showDiagnostics() async {
    await showAppBottomSheet<void>(
      context,
      builder: (_) => SessionDiagnosticsSheet(
        diagnosticUpdates: _diagnosticUpdates,
        diagnostics: _diagnostics,
        diagnosticSwitch: _diagnosticSwitch,
        navigationError: _navigationError,
        isDesktopLoginComplete: () => _desktopLoginComplete,
        onToggle: _toggleDiagnostics,
      ),
    );
    if (mounted && _ownsFlow && !_desktopLoginComplete) await _checkLogin();
  }

  bool get _verifyWebIm =>
      widget.verifyWebIm && widget.session.site == WeiboSite.desktop;

  Uri get _initialUri => _verifyWebIm
      ? Uri.https('api.weibo.com', '/chat/')
      : Uri.parse(widget.session.site.origin);

  bool get _isWebImLandingOnDesktop =>
      _verifyWebIm &&
      _sawWebImAuthRedirect &&
      !_returnedToWebIm &&
      _currentUrl?.host == WeiboSite.desktop.host &&
      !isWebImAuthUrl(_currentUrl);

  void _trackWebImNavigation(WebUri? url) {
    if (_verifyWebIm && isWebImAuthUrl(url)) {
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

  Future<void> _persistLoginPause() async {
    final owner = _ownerRequests;
    if (owner != null && owner != _loginRequests) owner.inherit(_loginRequests);
    await _loginRequests.persisted;
    if (owner != null && owner != _loginRequests) await owner.persisted;
  }

  Future<bool> _verifyLogin() async {
    if (!_canCheck) return false;
    if (await _loginRequests.hasServerPause()) {
      await _persistLoginPause();
      if (_canCheck)
        setState(() => _pageError = Copy.weiboRateLimitedTryAgainLater);
      return false;
    }
    if (!_canCheck) return false;
    if (_pageError == Copy.weiboRateLimitedTryAgainLater) {
      setState(() => _pageError = null);
    }
    final landing = _isWebImLandingOnDesktop;
    final webIm = _verifyWebIm && !landing;
    final verified = await verifyWebSessionLogin(
      web: _web!,
      loginScript: _loginScript!,
      requests: _loginRequests,
      site: landing ? WeiboSite.desktop : widget.session.site,
      verifyWebIm: _verifyWebIm,
      webIm: webIm,
      expectedUid: widget.expectedUid,
    );
    if (_loginRequests.remainingServerPause != null) {
      await _persistLoginPause();
      if (_canCheck)
        setState(() => _pageError = Copy.weiboRateLimitedTryAgainLater);
      return false;
    }
    if (landing) {
      if (verified && _canCheck) {
        _returnedToWebIm = true;
        unawaited(_web!.loadUrl(
          urlRequest: URLRequest(url: WebUri(_initialUri.toString())),
        ));
      }
      return false;
    }
    return verified;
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
    _cancelCheckTimer();
    // A covered Flutter route may return without a WebView navigation or app
    // lifecycle event. Keep a cheap timer, but send no requests while covered.
    if (_shouldCheck && !_desktopLoginComplete) {
      _checkTimer = Timer(
          _loginRequests.remainingServerPause ?? const Duration(seconds: 5),
          _checkLogin);
    }
  }

  Future<void> _checkLogin() async {
    _cancelCheckTimer();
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
      _cancelCheckTimer();
      _login.invalidate();
    } else {
      _checkLogin();
    }
  }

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
    if (web == null || _loginRequests.remainingServerPause != null) return;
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
        urlRequest: URLRequest(url: WebUri(_initialUri.toString())),
      ));
    }
  }

  void _navigationFailed({int? status, Map<String, String>? headers}) {
    if (!mounted || !_ownsFlow) return;
    final limited = _loginRequests.observeWebViewLimit(status, headers) ||
        _loginRequests.remainingServerPause != null;
    if (limited) unawaited(_persistLoginPause());
    _cancelCheckTimer();
    _login.invalidate();
    DiagnosticLog.app.record(
      DiagnosticEvent.loginWeb,
      DiagnosticOutcome.failed,
      http: status,
    );
    setState(() {
      _pageLoaded = false;
      if (limited) {
        _web = null;
        _navigationForbidden = false;
        _navigationError.value = Copy.weiboRateLimitedTryAgainLater;
      } else if (status == 403) {
        _navigationForbidden = true;
      }
      if (!limited && (status != null || _navigationError.value == null)) {
        _navigationError.value = Copy.unableToLoadTheLoginPageReturn;
      }
    });
  }

  void _handleWebViewCreated(InAppWebViewController web) {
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
      },
    );
  }

  bool get _loginBlocked =>
      _navigationError.value == Copy.weiboRateLimitedTryAgainLater;

  Widget _buildLoginContent(BuildContext context) {
    if (_loginBlocked) {
      return LoginResultCard(
        icon: Icons.schedule_rounded,
        message: Copy.weiboRateLimitedTryAgainLater,
        actionLabel: Copy.back,
        onAction: () => Navigator.of(context).maybePop(),
      );
    }
    if (!_webReady) return const SizedBox.expand();
    if (_desktopLoginComplete) {
      return LoginResultCard(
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
        SessionLoginWebView(
          initialUri: _initialUri,
          site: widget.session.site,
          desktopUserAgent: _resolvedDesktopUserAgent,
          diagnosticMode: _diagnosticSwitch.mode,
          diagnosticScript: _diagnosticScript,
          onWebViewCreated: _handleWebViewCreated,
          onLoadStart: (web, url) {
            if (!mounted || !_ownsFlow) return;
            _cancelCheckTimer();
            _login.invalidate();
            setState(() {
              _trackWebImNavigation(url);
              _currentUrl = url;
              _pageLoaded = false;
              _progress = 0;
            });
          },
          onProgressChanged: (web, progress) {
            if (mounted && _ownsFlow) {
              setState(() => _progress = progress / 100);
            }
          },
          onLoadStop: (web, url) {
            if (!mounted || !_ownsFlow || _navigationError.value != null) {
              return;
            }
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
          onMainFrameError: _navigationFailed,
        ),
        if (navigationError != null)
          ColoredBox(
            color: Theme.of(context).colorScheme.surface,
            child: LoginResultCard(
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
          appBar: AppPageBar(
            title: UiText(widget.session.site == WeiboSite.mobile
                ? Copy.logInToWeibo2
                : Copy.desktopWeiboLogin),
            actions: [
              if (kDebugMode)
                ListenableBuilder(
                  listenable: _diagnosticSwitch,
                  builder: (context, _) => IconButton(
                    tooltip:
                        sessionDiagnosticTitle(context, _diagnosticSwitch.mode),
                    onPressed: _web == null ? null : _showDiagnostics,
                    icon: const Icon(Icons.bug_report_outlined),
                  ),
                ),
              IconButton(
                tooltip: ui(context, Copy.reloadPage),
                onPressed: _web == null ||
                        _desktopLoginComplete ||
                        _pageError == Copy.weiboRateLimitedTryAgainLater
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
                if (!_desktopLoginComplete && !_loginBlocked)
                  SessionLoginStatusBanner(
                    login: _login,
                    expectsSameAccount: widget.expectedUid != null,
                    pageError: _pageError,
                  ),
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
