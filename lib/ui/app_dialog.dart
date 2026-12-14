import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import 'app_haptics.dart';
import 'app_theme_data.dart';

class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    this.content,
    required this.actions,
  });

  final Widget title;
  final Widget? content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      backgroundColor: theme.colorScheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: theme.dialogTheme.shape ??
          const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(appDialogRadius)),
          ),
      scrollable: true,
      title: title,
      titleTextStyle:
          theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
      content: content,
      actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      actions: actions,
    );
  }
}

Future<T?> showAppDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) =>
    showDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      animationStyle: MediaQuery.disableAnimationsOf(context) ||
              MediaQuery.accessibleNavigationOf(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: builder,
    );

Future<DateTime?> showAppDatePicker(
  BuildContext context, {
  required DateTime firstDate,
  required DateTime lastDate,
  required DateTime initialDate,
  required String helpText,
}) =>
    showDatePicker(
      context: context,
      firstDate: firstDate,
      lastDate: lastDate,
      initialDate: initialDate,
      helpText: helpText,
    );

Future<bool> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  Widget? content,
  required String cancelLabel,
  required String confirmLabel,
  bool destructive = false,
}) async {
  if (destructive) unawaited(AppHaptics.heavy(context));
  final result = await showAppDialog<bool>(
    context,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      final colors = theme.colorScheme;
      return AppDialog(
        title: SafeEmojiText(title),
        content: content ?? (message == null ? null : SafeEmojiText(message)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            style:
                TextButton.styleFrom(foregroundColor: colors.onSurfaceVariant),
            child: Text(cancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: destructive
                ? FilledButton.styleFrom(
                    foregroundColor: colors.onError,
                    backgroundColor: colors.error,
                  )
                : null,
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result ?? false;
}
