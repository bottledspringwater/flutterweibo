import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../diagnostics/diagnostic_log.dart';
import '../l10n/ui_text.dart';
import 'app_pill_button.dart';
import 'app_toast.dart';
import 'app_theme_data.dart';

bool isRoutineSessionDiagnosticTag(String? tag) {
  if (tag == null) return true;
  final trimmed = tag.trim();
  if (trimmed.isEmpty) return true;
  return trimmed.contains('code=-100') || trimmed.contains('sessionExpired');
}

class DiagnosticTagChip extends StatelessWidget {
  const DiagnosticTagChip(this.tag, {super.key});
  final String tag;
  Future<void> _copyDiagnostic(BuildContext context) async {
    final snippet = DiagnosticLog.app.formatRecentFailureSnippet(tag: tag);
    await Clipboard.setData(
        ClipboardData(text: snippet.isEmpty ? tag : snippet));
    if (context.mounted) {
      showAppToast(context, ui(context, Copy.errorDetailsCopied),
          tone: AppToastTone.success);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: ui(context, Copy.copyErrorDetails),
      child: InkWell(
        borderRadius: const BorderRadius.all(Radius.circular(6)),
        onTap: () => _copyDiagnostic(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  tag,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.onSurfaceVariant.withValues(alpha: 0.75),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.copy_rounded,
                size: 12,
                color: colors.onSurfaceVariant.withValues(alpha: 0.75),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AppStateView extends StatelessWidget {
  const AppStateView(
      {super.key,
      this.icon,
      required this.title,
      this.detail,
      this.diagnosticTag,
      this.actions = const [],
      this.retryLabel,
      this.onRetry,
      this.padding = const EdgeInsets.fromLTRB(32, 48, 32, 32)});
  final IconData? icon;
  final Object title;
  final Object? detail, retryLabel;
  final String? diagnosticTag;
  final List<Widget> actions;
  final VoidCallback? onRetry;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
        padding: padding,
        child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[
            Icon(icon, size: 44, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 16)
          ],
          UiText(title,
              textAlign: TextAlign.center,
              style: icon == null ? null : theme.textTheme.titleMedium),
          if (detail != null) ...[
            const SizedBox(height: 10),
            UiText(detail!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant))
          ],
          if (!isRoutineSessionDiagnosticTag(diagnosticTag)) ...[
            const SizedBox(height: 4),
            DiagnosticTagChip(diagnosticTag!),
          ],
          if (actions.isNotEmpty) ...[const SizedBox(height: 12), ...actions],
          if (onRetry != null || retryLabel != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: AppPillButton(
                compact: true,
                onPressed: onRetry,
                label: UiText(retryLabel ?? Copy.retry),
              ),
            ),
        ])));
  }
}

enum AppInlineBannerTone { error, info }

class AppInlineBanner extends StatelessWidget {
  const AppInlineBanner(
      {super.key,
      required this.message,
      this.tone = AppInlineBannerTone.info,
      this.icon,
      this.trailing,
      this.dismiss});
  final Object message;
  final AppInlineBannerTone tone;
  final IconData? icon;
  final Widget? trailing, dismiss;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final error = tone == AppInlineBannerTone.error;
    final foreground =
        error ? colors.onErrorContainer : colors.onSecondaryContainer;
    return Material(
        color: error ? colors.errorContainer : colors.secondaryContainer,
        borderRadius: const BorderRadius.all(Radius.circular(appInputRadius)),
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(children: [
              Icon(
                  icon ??
                      (error
                          ? Icons.error_outline
                          : Icons.info_outline_rounded),
                  size: 18,
                  color: foreground),
              const SizedBox(width: 8),
              Expanded(
                  child: UiText(message,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: foreground))),
              if (trailing != null) trailing!,
              if (dismiss != null) dismiss!
            ])));
  }
}
