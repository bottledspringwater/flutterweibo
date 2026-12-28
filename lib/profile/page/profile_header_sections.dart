import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../reading/cached_image.dart';
import '../profile_api.dart';
import '../profile_chrome.dart';
import '../../ui/app_ui.dart';
import 'profile_pinned_sliver.dart';

const double _primaryActionHeight = 36.0;
const double _commonAvatarSize = 20.0;
const double _commonAvatarOverlap = 13.0;

ButtonStyle _profileTonalButtonStyle(
  ColorScheme colors,
  TextStyle? labelStyle,
  OutlinedBorder shape, {
  EdgeInsetsGeometry padding = EdgeInsets.zero,
  bool square = false,
}) =>
    FilledButton.styleFrom(
      shape: shape,
      backgroundColor: colors.surfaceContainerHigh,
      foregroundColor: colors.onSurface,
      side: BorderSide.none,
      elevation: 0,
      minimumSize: square
          ? const Size.square(_primaryActionHeight)
          : const Size(0, _primaryActionHeight),
      fixedSize: square ? const Size.square(_primaryActionHeight) : null,
      maximumSize: square
          ? const Size.square(_primaryActionHeight)
          : const Size(double.infinity, _primaryActionHeight),
      padding: padding,
      tapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      textStyle: labelStyle,
    );

/// Embedded self-profile actions across from the overlapping avatar.
class ProfileEmbeddedPrimaryActions extends StatelessWidget {
  const ProfileEmbeddedPrimaryActions({
    super.key,
    required this.offlineLabel,
    required this.editLabel,
    this.onOpenOffline,
    this.onEditProfile,
  });

  final String offlineLabel;
  final String editLabel;
  final VoidCallback? onOpenOffline;
  final VoidCallback? onEditProfile;

  @override
  Widget build(BuildContext context) {
    if (onOpenOffline == null && onEditProfile == null) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label =
        theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (onOpenOffline != null)
        FilledButton.tonalIcon(
          key: const ValueKey('profile-offline-saves'),
          style: _profileTonalButtonStyle(
            colors,
            label,
            const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          onPressed: onOpenOffline,
          icon: const Icon(Icons.download_done_rounded, size: 16),
          label: Text(offlineLabel),
        ),
      if (onOpenOffline != null && onEditProfile != null)
        const SizedBox(width: 8),
      if (onEditProfile != null)
        FilledButton.tonal(
          key: const ValueKey('profile-edit'),
          style: _profileTonalButtonStyle(
            colors,
            label,
            const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          onPressed: onEditProfile,
          child: Text(editLabel),
        ),
    ]);
  }
}

/// Visitor profile actions (message, group assignment, follow) across from the avatar.
class ProfileVisitorPrimaryActions extends StatelessWidget {
  const ProfileVisitorPrimaryActions({
    super.key,
    required this.showMessage,
    required this.showSetGroup,
    required this.showFollow,
    required this.following,
    required this.isMutual,
    required this.followsMeOnly,
    required this.actionsDisabled,
    required this.chatLabel,
    required this.setGroupLabel,
    required this.followBackLabel,
    this.onMessage,
    this.onSetGroup,
    this.onChangeFollow,
  });

  final bool showMessage;
  final bool showSetGroup;
  final bool showFollow;
  final bool following;
  final bool isMutual;
  final bool followsMeOnly;
  final bool actionsDisabled;
  final String chatLabel;
  final String setGroupLabel;
  final String followBackLabel;
  final VoidCallback? onMessage;
  final VoidCallback? onSetGroup;
  final VoidCallback? onChangeFollow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label =
        theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (showMessage)
        Tooltip(
          message: chatLabel,
          child: FilledButton.tonal(
            key: const ValueKey('profile-message'),
            style: _profileTonalButtonStyle(
              colors,
              label,
              const CircleBorder(),
              square: true,
            ),
            onPressed: onMessage,
            child: const Icon(Icons.mail_outline, size: 18),
          ),
        ),
      if (showSetGroup)
        Tooltip(
          message: setGroupLabel,
          child: FilledButton.tonal(
            key: const ValueKey('profile-set-group'),
            style: _profileTonalButtonStyle(
              colors,
              label,
              const CircleBorder(),
              square: true,
            ),
            onPressed: actionsDisabled ? null : onSetGroup,
            child: const Icon(Icons.folder_outlined, size: 18),
          ),
        ),
      if ((showMessage || showSetGroup) && showFollow) const SizedBox(width: 4),
      if (showFollow)
        FilledButton(
          key: const ValueKey('profile-follow'),
          style: FilledButton.styleFrom(
            shape: const StadiumBorder(),
            backgroundColor:
                following ? colors.surfaceContainerHigh : colors.onSurface,
            foregroundColor: following ? colors.onSurface : colors.surface,
            side: BorderSide.none,
            elevation: 0,
            minimumSize: const Size(0, _primaryActionHeight),
            maximumSize: const Size(double.infinity, _primaryActionHeight),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            tapTargetSize: MaterialTapTargetSize.padded,
            visualDensity: VisualDensity.standard,
            textStyle: label,
          ),
          onPressed: actionsDisabled ? null : onChangeFollow,
          child: isMutual
              ? const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.swap_horiz_rounded, size: 16),
                    SizedBox(width: 4),
                    UiText(Copy.mutualFollows),
                  ],
                )
              : following
                  ? const UiText(Copy.followingUser)
                  : followsMeOnly
                      ? Text(followBackLabel)
                      : const UiText(Copy.followUser),
        ),
    ]);
  }
}

/// Circular overlapping profile avatar with ring border and placeholder fallback.
class ProfileHeaderAvatar extends StatelessWidget {
  const ProfileHeaderAvatar({
    super.key,
    required this.avatarUrl,
    this.onTap,
  });

  final String? avatarUrl;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const ringSize = profileAvatarSize + avatarRing * 2;
    final placeholder = Icon(
      Icons.person_outline,
      color: colors.onSurfaceVariant,
      size: profileAvatarSize * .5,
    );
    return GestureDetector(
      onTap: avatarUrl == null ? null : onTap,
      child: Container(
        key: const ValueKey('profile-avatar'),
        width: ringSize,
        height: ringSize,
        padding: const EdgeInsets.all(avatarRing),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: theme.scaffoldBackgroundColor,
        ),
        child: ClipOval(
          child: ColoredBox(
            color: colors.surfaceContainerHighest,
            child: avatarUrl == null
                ? placeholder
                : CachedImage(
                    avatarUrl!,
                    width: profileAvatarSize,
                    height: profileAvatarSize,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => placeholder,
                  ),
          ),
        ),
      ),
    );
  }
}

/// Single tappable metric entry (following, followers, interactions) in the header.
class ProfileMetricButton extends StatelessWidget {
  const ProfileMetricButton({
    super.key,
    required this.value,
    required this.label,
    required this.semanticsLabel,
    this.valueStyle,
    this.labelStyle,
    this.onTap,
    this.badge = false,
  });

  final String value;
  final String label;
  final String semanticsLabel;
  final TextStyle? valueStyle;
  final TextStyle? labelStyle;
  final VoidCallback? onTap;
  final bool badge;

  @override
  Widget build(BuildContext context) {
    final errorColor = Theme.of(context).colorScheme.error;
    return Semantics(
      label: semanticsLabel,
      button: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(appBadgeRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(value, style: valueStyle),
            const SizedBox(width: 4),
            Text(label, style: labelStyle),
            if (badge)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 4),
                child: Container(
                  key: const ValueKey('profile-new-followers-dot'),
                  width: 8,
                  height: 8,
                  decoration:
                      BoxDecoration(color: errorColor, shape: BoxShape.circle),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Builds a [ProfileMetricEntry] while measuring each text fragment once.
ProfileMetricEntry buildProfileMetricEntry(
  BuildContext context,
  Copy label,
  Object? count, {
  required AppLocalizations strings,
  VoidCallback? onTap,
  bool badge = false,
}) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final value = uiCount(context, count);
  final labelText = ui(context, label, ['']).trim();
  final baseSemantics = ui(context, label, [value]);
  final semantics =
      badge ? '$baseSemantics, ${strings.newFollowers}' : baseSemantics;
  final valueStyle = theme.textTheme.bodyMedium
      ?.copyWith(color: colors.onSurface, fontWeight: FontWeight.w700);
  final labelStyle =
      theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant);
  final estimatedWidth = 4.0 +
      ProfileStatsWrap.measureTextWidth(context, value, valueStyle) +
      4.0 +
      ProfileStatsWrap.measureTextWidth(context, labelText, labelStyle) +
      (badge ? 12.0 : 0.0);
  return ProfileMetricEntry(
    estimatedWidth: estimatedWidth,
    child: ProfileMetricButton(
      value: value,
      label: labelText,
      semanticsLabel: semantics,
      valueStyle: valueStyle,
      labelStyle: labelStyle,
      onTap: onTap,
      badge: badge,
    ),
  );
}

/// Displays overlapping followed-by-following avatars and relationship summary text.
class ProfileCommonFollowsSummary extends StatelessWidget {
  const ProfileCommonFollowsSummary({
    super.key,
    required this.relation,
    required this.strings,
    required this.onTap,
  });

  final ProfileDetailRelation relation;
  final AppLocalizations strings;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final group = relation.followedByFollowing;
    final users = group.users;
    final previewCount = math.min(3, users.length);
    final total = group.total ?? previewCount;
    final separator =
        Localizations.localeOf(context).languageCode == 'zh' ? '、' : ', ';
    final names =
        users.take(previewCount).map((user) => '@${user.name}').join(separator);
    final summary = previewCount > 0
        ? (total > previewCount
            ? strings.followedByFollowingSummary(names, total)
            : strings.followedByFollowingSummaryExact(names))
        : relation.friendInfo;
    if (summary.isEmpty) return const SizedBox.shrink();
    final stackWidth = previewCount == 0
        ? 0.0
        : _commonAvatarSize + (previewCount - 1) * _commonAvatarOverlap;
    final smallAvatarFallback =
        Icon(Icons.person_outline, size: 12, color: colors.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: InkWell(
        key: const ValueKey('profile-common-follows'),
        borderRadius: BorderRadius.circular(appMediaThumbRadius),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(
            children: [
              if (previewCount > 0) ...[
                SizedBox(
                  width: stackWidth,
                  height: _commonAvatarSize,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (var i = previewCount - 1; i >= 0; i--)
                        PositionedDirectional(
                          start: i * _commonAvatarOverlap,
                          top: 0,
                          child: Container(
                            width: _commonAvatarSize,
                            height: _commonAvatarSize,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: colors.surfaceContainerHighest,
                              border: Border.all(
                                color: theme.scaffoldBackgroundColor,
                                width: 1.5,
                              ),
                            ),
                            child: ClipOval(
                              child: users[i].avatar == null
                                  ? smallAvatarFallback
                                  : CachedImage(
                                      users[i].avatar!,
                                      width: _commonAvatarSize,
                                      height: _commonAvatarSize,
                                      fit: BoxFit.cover,
                                      cacheWidth: 60,
                                      errorBuilder: (_, __, ___) =>
                                          smallAvatarFallback,
                                    ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
              ] else ...[
                Icon(Icons.people_outline_rounded,
                    size: 16, color: colors.onSurfaceVariant),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: SafeEmojiText(
                  summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Icon(Icons.chevron_right_rounded,
                  size: 16, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
