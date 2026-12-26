import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/session/login_completion.dart';
import 'package:flutterweibo/ui/app_ui.dart';

/// Live-region status strip shown above the login WebView while verifying or
/// reporting setup errors.
class SessionLoginStatusBanner extends StatelessWidget {
  const SessionLoginStatusBanner({
    super.key,
    required this.login,
    required this.expectsSameAccount,
    this.pageError,
  });

  final LoginCompletion login;
  final bool expectsSameAccount;
  final Copy? pageError;

  static Copy? _statusCopy(LoginCompletionStatus status) => switch (status) {
        LoginCompletionStatus.waiting ||
        LoginCompletionStatus.completed =>
          null,
        LoginCompletionStatus.checking => Copy.verifyingLogin,
        LoginCompletionStatus.saving => Copy.loggedInSavingYourSession,
        LoginCompletionStatus.saveFailed => Copy.loginVerifiedButItCouldNotBe,
        LoginCompletionStatus.verificationFailed =>
          Copy.unableToVerifyLoginCheckYourConnection,
      };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: login,
        builder: (context, _) {
          final status = _statusCopy(login.status);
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
                      UiText(pageError!,
                          style: style?.copyWith(color: colors.error)),
                  ],
                ),
              ),
            ),
          );
        },
      );
}

/// Centered recovery or completion card displayed instead of or over the login
/// WebView.
class LoginResultCard extends StatelessWidget {
  const LoginResultCard({
    super.key,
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

  static const _cardPadding = EdgeInsets.all(24);
  static const _cardConstraints = BoxConstraints(maxWidth: 420);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: _cardPadding,
        child: ConstrainedBox(
          constraints: _cardConstraints,
          child: AppSection(children: [
            Padding(
              padding: _cardPadding,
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
