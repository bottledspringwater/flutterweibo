import 'dart:async';

import '../l10n/ui_text.dart';
import '../performance/fast_patterns.dart';
import '../ui/app_ui.dart';
import '../ui/app_theme_data.dart' show appCapsuleRadius;
import 'package:material_ui/material_ui.dart';

Widget animatedLikeIcon(BuildContext context, Widget child) =>
    !appReduceMotion(context)
        ? AnimatedSwitcher(
            duration: const Duration(milliseconds: 150),
            transitionBuilder: (child, animation) => ScaleTransition(
              scale: Tween(begin: .84, end: 1.0).animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOut),
              ),
              child: FadeTransition(opacity: animation, child: child),
            ),
            child: child,
          )
        : child;

String formatInteractionCount(BuildContext context, int count) {
  final isZh =
      (Localizations.maybeLocaleOf(context)?.languageCode ?? 'zh') == 'zh';
  if (!isZh) return uiCount(context, count);
  if (count >= 100000000) {
    return '${trimTrailingPointZero((count / 100000000).toStringAsFixed(1))}亿';
  }
  if (count >= 10000) {
    return '${trimTrailingPointZero((count / 10000).toStringAsFixed(1))}万';
  }
  return uiCount(context, count);
}

enum PostAction {
  repost(Copy.repost, Icons.repeat_rounded),
  comment(Copy.comment, Icons.chat_bubble_outline_rounded),
  like(Copy.like, Icons.favorite_border_rounded);

  const PostAction(this.label, this.icon);
  final Copy label;
  final IconData icon;
}

class PostActionButton extends StatelessWidget {
  const PostActionButton({
    super.key,
    required this.action,
    this.count,
    this.liked = false,
    this.onPressed,
    this.onShortTap,
    this.longPress = false,
    this.label,
    this.iconOnly = false,
  });

  final PostAction action;
  final int? count;
  final bool liked, longPress, iconOnly;
  final VoidCallback? onPressed, onShortTap;
  final Copy? label;

  @override
  Widget build(BuildContext context) {
    final text = ui(context, label ?? (liked ? Copy.liked : action.label));
    final count = this.count ?? 0;
    final caption = count == 0 ? text : formatInteractionCount(context, count);
    final colors = Theme.of(context).colorScheme;
    final onPressed = this.onPressed;
    final isLike = action == PostAction.like;
    final foreground = liked ? appLikedColor(colors) : colors.onSurfaceVariant;
    final color = onPressed == null
        ? colors.onSurface.withValues(alpha: .38)
        : foreground;

    void activate() {
      if (isLike) {
        unawaited(AppHaptics.light(context));
      } else if (longPress) {
        unawaited(AppHaptics.medium(context));
      } else {
        unawaited(AppHaptics.tap(context));
      }
      onPressed?.call();
    }

    final enabled = onPressed != null;
    final glyph = Icon(
      liked ? Icons.favorite_rounded : action.icon,
      key: ValueKey(liked),
      size: iconOnly ? 21 : 17,
      color: color,
    );
    final icon = isLike ? animatedLikeIcon(context, glyph) : glyph;
    final button = AppPressable(
      key: ValueKey('action-${action.name}'),
      borderRadius: const BorderRadius.all(Radius.circular(appCapsuleRadius)),
      enableFeedback: false,
      // Consume short taps in long-press mode so they do not open the post.
      onPressed:
          !enabled ? null : (longPress ? (onShortTap ?? () {}) : activate),
      onLongPress: enabled && longPress ? activate : null,
      child: ConstrainedBox(
        constraints:
            BoxConstraints(minWidth: 48, minHeight: iconOnly ? 48 : 42),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: iconOnly
                ? icon
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      icon,
                      const SizedBox(width: 6),
                      Flexible(
                        child: UiText(
                          caption,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: color,
                            fontSize: 12,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
    return Semantics(
      label: count == 0 ? text : '$text $caption',
      hint: longPress ? ui(context, Copy.longPressToInteract) : null,
      excludeSemantics: true,
      button: true,
      enabled: enabled,
      toggled: iconOnly && isLike ? liked : null,
      onTap: enabled && !longPress ? activate : null,
      onLongPress: enabled && longPress ? activate : null,
      child: iconOnly
          ? Tooltip(
              message: text,
              enableFeedback: false,
              triggerMode: longPress ? TooltipTriggerMode.manual : null,
              child: button,
            )
          : button,
    );
  }
}
