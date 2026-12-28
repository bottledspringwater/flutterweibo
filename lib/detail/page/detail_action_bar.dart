import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../../feed/feed_actions_settings.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_glass.dart';
import '../../ui/app_ui.dart';
import '../detail_action_bar_settings.dart';
import '../post_action_button.dart';

class DetailActionBar extends StatelessWidget {
  const DetailActionBar({
    required this.onRepost,
    required this.onComment,
    required this.onLike,
    required this.liked,
  });

  final VoidCallback? onRepost, onComment, onLike;
  final bool liked;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final actions = ValueListenableBuilder<bool>(
      valueListenable: FeedActionsSettings.longPressActions,
      builder: (context, longPressActions, _) {
        VoidCallback? shortTapHint() => longPressActions
            ? () =>
                showAppToast(context, strings.longPressToRepostAndCommentHint)
            : null;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PostActionButton(
                action: PostAction.repost,
                iconOnly: true,
                longPress: longPressActions,
                onShortTap: shortTapHint(),
                onPressed: onRepost,
              ),
              PostActionButton(
                action: PostAction.comment,
                iconOnly: true,
                longPress: longPressActions,
                onShortTap: shortTapHint(),
                onPressed: onComment,
              ),
              PostActionButton(
                action: PostAction.like,
                iconOnly: true,
                liked: liked,
                label: liked ? Copy.detailActionLiked : Copy.detailActionLike,
                longPress: longPressActions,
                onShortTap: shortTapHint(),
                onPressed: onLike,
              ),
            ],
          ),
        );
      },
    );
    final fill =
        appIsAmoled(colors) ? colors.surface : colors.surfaceContainerHigh;
    final quality = appGlassQuality(context);
    final surface = quality == GlassQuality.minimal
        ? Material(
            color: fill,
            shape:
                StadiumBorder(side: BorderSide(color: colors.outlineVariant)),
            elevation: 3,
            child: actions,
          )
        : GlassContainer(
            shape: const LiquidRoundedSuperellipse(borderRadius: 24),
            quality: quality ?? GlassQuality.standard,
            useOwnLayer: true,
            settings: appLiquidGlassSettings(
              context,
              glassColor: fill.withValues(alpha: .80),
              blur: 8,
              thickness: 8,
            ),
            child: actions,
          );
    return ValueListenableBuilder<double?>(
      valueListenable: DisplayCornerRadius.listenable,
      builder: (context, cornerRadiusDp, child) => Padding(
        padding: resolveCircularCornerPillPadding(
          MediaQuery.of(context),
          platform: Theme.of(context).platform,
          nativeCornerRadiusDp: cornerRadiusDp,
        ),
        child: child,
      ),
      child: ValueListenableBuilder<DetailActionBarSide>(
        valueListenable: DetailActionBarSettings.side,
        child: surface,
        builder: (context, side, child) => Align(
          key: const Key('detail-action-bar'),
          alignment: side == DetailActionBarSide.left
              ? Alignment.bottomLeft
              : Alignment.bottomRight,
          heightFactor: 1,
          widthFactor: 1,
          child: child,
        ),
      ),
    );
  }
}
