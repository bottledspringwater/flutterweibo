import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/session/login_diagnostics.dart';
import 'package:flutterweibo/session/page/login_diagnostics_sheet.dart';
import 'package:flutterweibo/session/request_scheduler.dart';
import 'package:flutterweibo/session/weibo_site.dart';

const _allowedLoginSchemes = {'http', 'https', 'about'};

String _stripTrailingSlash(String value) =>
    value.endsWith('/') ? value.substring(0, value.length - 1) : value;

bool isWebImAuthUrl(WebUri? url) {
  if (url == null) return false;
  final host = url.host;
  if (host == 'passport.weibo.com' || host == 'login.sina.com.cn') {
    return true;
  }
  return host == WeiboSite.desktop.host &&
      (url.path.startsWith('/newlogin') || url.path.startsWith('/login'));
}

Future<bool> verifyWebSessionLogin({
  required InAppWebViewController web,
  required String loginScript,
  required RequestScheduler requests,
  required WeiboSite site,
  required bool verifyWebIm,
  required bool webIm,
  required String? expectedUid,
}) async {
  final result = await web.callAsyncJavaScript(
    functionBody: loginScript,
    arguments: {
      'origin': webIm
          ? 'https://api.weibo.com'
          : _stripTrailingSlash(site.origin),
      'path': webIm
          ? '/webim/query_primary_info.json'
          : site == WeiboSite.mobile
              ? '/api/config'
              : '/ajax/statuses/config',
      'mobile': site == WeiboSite.mobile,
      if (verifyWebIm) 'webIm': webIm,
      'expectedUid': expectedUid,
    },
  ).timeout(const Duration(seconds: 15));
  if (result == null || result.error != null) {
    throw StateError('Identity unavailable');
  }
  if (requests.observeLoginResult(result.value)) return false;
  return result.value == true;
}

/// Embedded login WebView wired with desktop/mobile user-agent, dark surface
/// background, optional diagnostics script, and navigation hooks.
class SessionLoginWebView extends StatelessWidget {
  const SessionLoginWebView({
    super.key,
    required this.initialUri,
    required this.site,
    required this.desktopUserAgent,
    required this.diagnosticMode,
    required this.diagnosticScript,
    required this.onWebViewCreated,
    required this.onLoadStart,
    required this.onProgressChanged,
    required this.onLoadStop,
    required this.onUpdateVisitedHistory,
    required this.onMainFrameError,
  });

  final Uri initialUri;
  final WeiboSite site;
  final String desktopUserAgent;
  final DiagnosticMode diagnosticMode;
  final String? diagnosticScript;
  final void Function(InAppWebViewController web) onWebViewCreated;
  final void Function(InAppWebViewController web, WebUri? url) onLoadStart;
  final void Function(InAppWebViewController web, int progress)
      onProgressChanged;
  final void Function(InAppWebViewController web, WebUri? url) onLoadStop;
  final void Function(
          InAppWebViewController web, WebUri? url, bool? isReload)
      onUpdateVisitedHistory;
  final void Function({int? status, Map<String, String>? headers})
      onMainFrameError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(initialUri.toString())),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        userAgent: site == WeiboSite.desktop ? desktopUserAgent : null,
        preferredContentMode: site == WeiboSite.desktop
            ? UserPreferredContentMode.DESKTOP
            : UserPreferredContentMode.RECOMMENDED,
        underPageBackgroundColor: theme.brightness == Brightness.dark
            ? theme.colorScheme.surface
            : null,
        // Android must follow the original SSO navigation
        // without the plugin cancelling and reloading it.
        useShouldOverrideUrlLoading:
            defaultTargetPlatform != TargetPlatform.android,
      ),
      initialUserScripts: UnmodifiableListView<UserScript>([
        if (diagnosticMode != DiagnosticMode.off && diagnosticScript != null)
          sessionDiagnosticsUserScript(diagnosticScript!),
      ]),
      onWebViewCreated: onWebViewCreated,
      onLoadStart: onLoadStart,
      onProgressChanged: onProgressChanged,
      onLoadStop: onLoadStop,
      onUpdateVisitedHistory: onUpdateVisitedHistory,
      onReceivedError: (web, request, error) {
        if (request.isForMainFrame == true) onMainFrameError();
      },
      onReceivedHttpError: (web, request, response) {
        if (request.isForMainFrame == true) {
          onMainFrameError(
              status: response.statusCode, headers: response.headers);
        }
      },
      shouldOverrideUrlLoading: defaultTargetPlatform == TargetPlatform.android
          ? null
          : (web, action) async =>
              _allowedLoginSchemes.contains(action.request.url?.scheme)
                  ? NavigationActionPolicy.ALLOW
                  : NavigationActionPolicy.CANCEL,
    );
  }
}
