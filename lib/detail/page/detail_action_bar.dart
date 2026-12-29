import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../feed/feed_actions_settings.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import '../detail_action_bar_settings.dart';
import '../post_action_button.dart';

class DetailActionBar extends StatelessWidget {
  const DetailActionBar({
    required this.onRepost,
    required this.onComment,
    required this.onLike,
    required this.liked,
    this.onBookmark,
    this.favorited = false,
    this.repostCount = 0,
    this.likeCount = 0,
  });

  /// Read inside the extended Scaffold body, where Flutter includes the
  /// measured action row and its device-specific bottom inset.
  static double bottomClearanceOf(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom;

  final VoidCallback? onRepost, onComment, onLike, onBookmark;
  final bool liked, favorited;
  final int repostCount, likeCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppGlassBottomBar(
      key: const Key('detail-action-bar'),
      surfaceColor: theme.colorScheme.surface,
      borderColor: appCardDividerColor(theme),
      child: LayoutBuilder(builder: (context, constraints) {
        return ValueListenableBuilder<double?>(
          valueListenable: DisplayCornerRadius.listenable,
          builder: (context, cornerRadiusDp, child) => Padding(
            padding: EdgeInsets.only(
                bottom: resolveCircularBottomBarInset(
              MediaQuery.of(context),
              platform: theme.platform,
              tabCount: 5,
              barHeight: 52,
              barWidth:
                  constraints.hasBoundedWidth ? constraints.maxWidth : null,
              nativeCornerRadiusDp: cornerRadiusDp,
            )),
            child: child,
          ),
          child: ValueListenableBuilder<bool>(
            valueListenable: FeedActionsSettings.longPressActions,
            builder: (context, longPress, _) => _actions(context, longPress),
          ),
        );
      }),
    );
  }

  Widget _actions(BuildContext context, bool longPress) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    void shortTapHint() =>
        showAppToast(context, strings.longPressToRepostAndCommentHint);
    final disabled = colors.onSurface.withValues(alpha: .38);
    final commentFg = onComment == null ? disabled : colors.onSurfaceVariant;
    final likeColor = liked
        ? appLikedColor(colors)
        : onLike == null
            ? disabled
            : colors.onSurfaceVariant;
    final comment = Expanded(
      child: _dockPressable(
        context,
        key: const ValueKey('action-comment'),
        tooltip: ui(context, Copy.comment),
        onPressed: onComment,
        longPress: longPress,
        onShortTap: shortTapHint,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: appIsAmoled(colors)
                  ? colors.surfaceContainerLow
                  : colors.surfaceContainer,
              borderRadius: BorderRadius.circular(appCapsuleRadius),
              border: Border.fromBorderSide(appSurfaceBorder(colors)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(children: [
                Expanded(
                    child: Text(strings.detailWriteCommentPlaceholder,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(fontSize: 13, color: commentFg))),
                const SizedBox(width: 8),
                Icon(Icons.image_outlined, size: 18, color: commentFg),
              ]),
            ),
          ),
        ),
      ),
    );
    final buttons = [
      _DockActionButton(
        actionKey: const ValueKey('action-repost'),
        tooltip: ui(context, Copy.repost),
        icon: Icon(Icons.repeat_rounded,
            size: 19,
            color: onRepost == null ? disabled : colors.onSurfaceVariant),
        count: repostCount,
        longPress: longPress,
        onShortTap: shortTapHint,
        onPressed: onRepost,
      ),
      _DockActionButton(
        actionKey: const ValueKey('action-like'),
        tooltip:
            ui(context, liked ? Copy.detailActionLiked : Copy.detailActionLike),
        icon: animatedLikeIcon(
            context,
            Icon(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                key: ValueKey(liked), size: 19, color: likeColor)),
        count: likeCount,
        toggled: liked,
        longPress: longPress,
        onShortTap: shortTapHint,
        onPressed: onLike,
        lightHaptic: true,
      ),
      _DockActionButton(
        actionKey: const ValueKey('action-bookmark'),
        tooltip: ui(context, favorited ? Copy.removeBookmark : Copy.bookmark),
        icon: Icon(
            favorited ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
            size: 20,
            color: favorited
                ? colors.primary
                : onBookmark == null
                    ? disabled
                    : colors.onSurfaceVariant),
        toggled: favorited,
        onPressed: onBookmark,
      ),
    ];
    return ValueListenableBuilder<DetailActionBarSide>(
      valueListenable: DetailActionBarSettings.side,
      builder: (context, side, _) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
            children: side == DetailActionBarSide.left
                ? [...buttons.reversed, comment]
                : [comment, ...buttons]),
      ),
    );
  }
}

class _DockActionButton extends StatelessWidget {
  const _DockActionButton({
    required this.actionKey,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.count = 0,
    this.toggled,
    this.longPress = false,
    this.onShortTap,
    this.lightHaptic = false,
  });

  final Key actionKey;
  final String tooltip;
  final Widget icon;
  final VoidCallback? onPressed, onShortTap;
  final int count;
  final bool? toggled;
  final bool longPress, lightHaptic;

  @override
  Widget build(BuildContext context) {
    final countText = count > 0 ? formatInteractionCount(context, count) : null;
    return _dockPressable(
      context,
      key: actionKey,
      tooltip: tooltip,
      countText: countText,
      toggled: toggled,
      longPress: longPress,
      onShortTap: onShortTap,
      onPressed: onPressed,
      lightHaptic: lightHaptic,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                icon,
                if (countText != null) ...[
                  const SizedBox(width: 4),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 48),
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(countText,
                            maxLines: 1,
                            style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ]))),
                  ),
                ],
              ]),
        ),
      ),
    );
  }
}

Widget _dockPressable(
  BuildContext context, {
  required Key key,
  required String tooltip,
  required VoidCallback? onPressed,
  required bool longPress,
  required VoidCallback? onShortTap,
  required Widget child,
  String? countText,
  bool? toggled,
  bool lightHaptic = false,
}) {
  void activate() {
    final haptic = lightHaptic
        ? AppHaptics.light
        : longPress
            ? AppHaptics.medium
            : AppHaptics.tap;
    unawaited(haptic(context));
    onPressed?.call();
  }

  final enabled = onPressed != null;
  final hold = enabled && longPress ? activate : null;
  return Semantics(
    label: countText == null ? tooltip : '$tooltip $countText',
    hint: longPress ? ui(context, Copy.longPressToInteract) : null,
    excludeSemantics: true,
    button: true,
    enabled: enabled,
    toggled: toggled,
    onTap: enabled && !longPress ? activate : null,
    onLongPress: hold,
    child: Tooltip(
      message: tooltip,
      enableFeedback: false,
      triggerMode: longPress ? TooltipTriggerMode.manual : null,
      child: AppPressable(
        key: key,
        borderRadius: BorderRadius.circular(appCapsuleRadius),
        enableFeedback: false,
        onPressed: !enabled
            ? null
            : longPress
                ? onShortTap
                : activate,
        onLongPress: hold,
        child: child,
      ),
    ),
  );
}
