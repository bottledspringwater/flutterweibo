import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/session/login_diagnostics.dart';
import 'package:flutterweibo/ui/app_ui.dart';

const _diagnosticAllowedOrigins = {
  'https://passport.weibo.com',
  'https://passport.weibo.cn',
};

UserScript sessionDiagnosticsUserScript(String source) => UserScript(
      source: source,
      groupName: 'weibo-login-diagnostics',
      injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
      forMainFrameOnly: true,
      allowedOriginRules: _diagnosticAllowedOrigins,
    );

Future<void> installSessionDiagnostics(
  InAppWebViewController web,
  String script,
) async {
  await web.addUserScript(userScript: sessionDiagnosticsUserScript(script));
  await web.evaluateJavascript(source: script);
}

Future<void> removeSessionDiagnostics(InAppWebViewController web) async {
  Object? failure;
  try {
    await web.removeUserScriptsByGroupName(
      groupName: 'weibo-login-diagnostics',
    );
  } catch (error) {
    failure = error;
  }
  // Attempt current-page cleanup even if removing future scripts fails.
  try {
    await web.evaluateJavascript(
      source:
          'if (window.__weiboLoginDiagnosticsStop) window.__weiboLoginDiagnosticsStop();',
    );
  } catch (error) {
    failure ??= error;
  }
  if (failure != null) throw failure;
}

String sessionDiagnosticTitle(BuildContext context, DiagnosticMode mode) =>
    ui(context, Copy.loginDiagnostics0, [
      ui(
        context,
        switch (mode) {
          DiagnosticMode.off => Copy.offByDefault,
          DiagnosticMode.on => Copy.messageOn,
          DiagnosticMode.unconfirmed => Copy.unconfirmed,
        },
      ),
    ]);

String sessionDiagnosticText(
  BuildContext context,
  LoginDiagnostics diagnostics,
  Copy? navigationError,
) =>
    [
      ui(context, Copy.loginRequests0, [diagnostics.attempts]),
      ui(context, Copy.loginHttpStatus0,
          [diagnostics.httpStatus ?? ui(context, Copy.notRecorded)]),
      ui(context, Copy.weiboResponseCode0,
          [diagnostics.resultCode ?? ui(context, Copy.notRecorded)]),
      ui(context, Copy.verificationStage0,
          [diagnostics.action ?? ui(context, Copy.notRecorded)]),
      ui(context, diagnostics.summary),
      '\n',
      ui(context, Copy.pageRedirect0, [
        ui(context, navigationError ?? Copy.noFailureRecorded),
      ]),
    ].join();

/// Bottom sheet displaying temporary WebView login diagnostics and clipboard
/// export controls.
class SessionDiagnosticsSheet extends StatefulWidget {
  const SessionDiagnosticsSheet({
    super.key,
    required this.diagnosticUpdates,
    required this.diagnostics,
    required this.diagnosticSwitch,
    required this.navigationError,
    required this.isDesktopLoginComplete,
    required this.onToggle,
  });

  final Listenable diagnosticUpdates;
  final LoginDiagnostics diagnostics;
  final LoginDiagnosticSwitch diagnosticSwitch;
  final ValueListenable<Copy?> navigationError;
  final bool Function() isDesktopLoginComplete;
  final Future<Copy?> Function(bool enabled) onToggle;

  @override
  State<SessionDiagnosticsSheet> createState() =>
      _SessionDiagnosticsSheetState();
}

class _SessionDiagnosticsSheetState extends State<SessionDiagnosticsSheet> {
  Copy? _toggleError;
  bool _copied = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.diagnosticUpdates,
        builder: (context, _) {
          final theme = Theme.of(context);
          final diagnosticText = sessionDiagnosticText(
            context,
            widget.diagnostics,
            widget.navigationError.value,
          );
          final error = _toggleError ??
              (widget.diagnosticSwitch.mode == DiagnosticMode.unconfirmed
                  ? Copy.closeAndReopenTheLoginPageTo
                  : null);
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  sessionDiagnosticTitle(
                      context, widget.diagnosticSwitch.mode),
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                AppSwitchRow(
                  title: ui(context, Copy.recordLoginDiagnosticsTemporarily),
                  value: widget.diagnosticSwitch.mode != DiagnosticMode.off,
                  onChanged: widget.isDesktopLoginComplete() ||
                          widget.diagnosticSwitch.changing
                      ? null
                      : (enabled) async {
                          setState(() {
                            _copied = false;
                            _toggleError = null;
                          });
                          final nextError = await widget.onToggle(enabled);
                          if (mounted) {
                            setState(() => _toggleError = nextError);
                          }
                        },
                ),
                if (error != null)
                  UiText(error,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.error)),
                const SizedBox(height: 8),
                Text(
                  diagnosticText,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(
                        ClipboardData(text: diagnosticText));
                    if (mounted) setState(() => _copied = true);
                  },
                  icon: Icon(
                    _copied ? Icons.check_rounded : Icons.copy_rounded,
                    size: 16,
                  ),
                  label: UiText(_copied
                      ? Copy.loginDiagnosticsCopiedWithoutAccountInformation
                      : Copy.copyDiagnostics),
                ),
              ],
            ),
          );
        },
      );
}
