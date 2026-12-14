import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import 'app_theme_data.dart';

enum AppToastTone { neutral, success, error }

void showAppToast(
  BuildContext context,
  String message, {
  AppToastTone tone = AppToastTone.neutral,
  String? actionLabel,
  VoidCallback? onAction,
  bool? persist,
}) {
  final messenger = ScaffoldMessenger.of(context);
  final colors = Theme.of(context).colorScheme;
  final (background, foreground, icon) = switch (tone) {
    AppToastTone.neutral => (
        colors.inverseSurface,
        colors.onInverseSurface,
        null
      ),
    AppToastTone.success => (
        colors.inverseSurface,
        colors.onInverseSurface,
        Icons.check_circle_outline
      ),
    AppToastTone.error => (
        colors.errorContainer,
        colors.onErrorContainer,
        Icons.error_outline
      ),
  };

  messenger
    ..clearSnackBars()
    ..removeCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        persist: persist,
        margin: appToastMargin,
        padding: appToastPadding,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(appToastRadius)),
        ),
        backgroundColor: background,
        content: icon == null
            ? SafeEmojiText(message, style: TextStyle(color: foreground))
            : Row(
                children: [
                  Icon(icon, size: 18, color: foreground),
                  const SizedBox(width: 8),
                  Expanded(
                      child: SafeEmojiText(message,
                          style: TextStyle(color: foreground))),
                ],
              ),
        action: actionLabel != null && onAction != null
            ? SnackBarAction(
                label: actionLabel,
                textColor: tone == AppToastTone.error
                    ? foreground
                    : colors.inversePrimary,
                // Let SnackBarAction close its own bar before running the callback.
                onPressed: () => scheduleMicrotask(onAction),
              )
            : null,
      ),
    );
}
