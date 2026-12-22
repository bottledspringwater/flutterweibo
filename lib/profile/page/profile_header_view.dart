import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../feed/ip_location_settings.dart';
import '../../identity/user_identity.dart';
import '../../identity/user_name.dart';
import '../../l10n/ui_text.dart';
import '../../reading/cached_image.dart';
import '../../ui/app_ui.dart';
import '../profile_api.dart';
import '../profile_chrome.dart';
import '../profile_cover_slideshow.dart';
import '../profile_page.dart';
import '../profile_people_page.dart';
import 'profile_filter_and_menus.dart';
import 'profile_page_controller.dart';
import 'profile_pinned_sliver.dart';
import 'profile_relationship_actions.dart';
import 'profile_scroll_controller.dart';
import 'profile_tab_body.dart';

extension ProfileHeaderView on ProfilePageController {
  List<Widget> otherTopActions(BuildContext context) => [
        PositionedDirectional(
          top: MediaQuery.paddingOf(context).top + 8,
          start: 8,
          child: const GlassCircleButton.back(),
        ),
        PositionedDirectional(
          top: MediaQuery.paddingOf(context).top + 8,
          end: 8,
          child: GlassActionGroup(actions: [
            if (Theme.of(context).platform != TargetPlatform.iOS)
              ProfileBackToTopAction(
                canScroll: canScrollToTop,
                tooltip: profileStrings(context).profileBackToTop,
                onPressed: scrollToTop,
              ),
            GlassTopAction(
              key: const ValueKey('profile-search'),
              tooltip: ui(context, Copy.searchProfilePosts),
              onPressed: openProfileSearch,
              icon: const Icon(Icons.search),
            ),
            profileMenu(context),
          ]),
        ),
      ];
  double _coverHeightOf(BuildContext context) =>
      coverBaseHeight + MediaQuery.paddingOf(context).top;

  /// Self-profile controls over the cover.
  Widget selfTopActions(BuildContext context) {
    final strings = profileStrings(context);
    return PositionedDirectional(
      top: MediaQuery.paddingOf(context).top + 8,
      end: 10,
      child: ValueListenableBuilder<double>(
        valueListenable: selfChromeOpacity,
        builder: (context, opacity, child) => IgnorePointer(
          ignoring: opacity == 0,
          child: Opacity(opacity: opacity, child: child),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (widget.onSwitchAccount != null) ...[
            GlassPillButton(
              key: const ValueKey('profile-switch-account'),
              label: strings.switchAccount,
              icon: Icons.arrow_drop_down_rounded,
              onPressed: widget.onSwitchAccount,
            ),
            const SizedBox(width: 8),
          ],
          GlassActionGroup(actions: [
            if (Theme.of(context).platform != TargetPlatform.iOS)
              ProfileBackToTopAction(
                canScroll: canScrollToTop,
                tooltip: strings.profileBackToTop,
                onPressed: scrollToTop,
              ),
            GlassTopAction(
              key: const ValueKey('profile-search'),
              tooltip: ui(context, Copy.searchProfilePosts),
              onPressed: openProfileSearch,
              icon: const Icon(Icons.search),
            ),
            if (widget.onOpenSettings != null)
              GlassTopAction(
                key: const ValueKey('profile-settings'),
                tooltip: ui(context, Copy.settings),
                onPressed: widget.onOpenSettings,
                icon: const Icon(Icons.settings_outlined),
              ),
          ]),
        ]),
      ),
    );
  }

  /// Right-aligned controls across from the overlapping avatar.
  Widget _primaryActions(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = profileStrings(context);
    final label =
        theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700);
    const actionHeight = 36.0;
    ButtonStyle tonalStyle(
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
              ? const Size.square(actionHeight)
              : const Size(0, actionHeight),
          fixedSize: square ? const Size.square(actionHeight) : null,
          maximumSize: square
              ? const Size.square(actionHeight)
              : const Size(double.infinity, actionHeight),
          padding: padding,
          tapTargetSize: MaterialTapTargetSize.padded,
          visualDensity: VisualDensity.standard,
          textStyle: label,
        );
    if (widget.embedded) {
      final offlineTabId = offlineSelfTabId;
      final canOpenOffline =
          widget.onOpenOfflineSaves != null || offlineTabId != null;
      if (!canOpenOffline && widget.onEditProfile == null) {
        return const SizedBox.shrink();
      }
      return Row(mainAxisSize: MainAxisSize.min, children: [
        if (canOpenOffline)
          FilledButton.tonalIcon(
            key: const ValueKey('profile-offline-saves'),
            style: tonalStyle(
              const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            onPressed:
                widget.onOpenOfflineSaves ?? () => selectSelfTab(offlineTabId!),
            icon: const Icon(Icons.download_done_rounded, size: 16),
            label: Text(strings.offlineLibrary),
          ),
        if (canOpenOffline && widget.onEditProfile != null)
          const SizedBox(width: 8),
        if (widget.onEditProfile != null)
          FilledButton.tonal(
            key: const ValueKey('profile-edit'),
            style: tonalStyle(
              const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: widget.onEditProfile,
            child: Text(strings.settingsEditProfileShort),
          ),
      ]);
    }
    final owner = blockState?.owner ?? currentFollowState?.owner;
    final follow = currentFollowState;
    final showFollow = follow != null &&
        follow.owner != widget.uid &&
        follow.profile.isFollowing != null &&
        !restricted;
    final message = ProfileDirectMessageScope.maybeOf(context);
    final showMessage =
        message != null && owner != null && owner != widget.uid && !restricted;
    final following = follow?.profile.isFollowing == true;
    final showSetGroup = showFollow && following && canEditUserGroups(context);
    final followMe = followsViewer;
    final isMutual = following && followMe == true;
    final followsMeOnly = !following && followMe == true;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (showMessage)
        Tooltip(
          message: strings.chatTab,
          child: FilledButton.tonal(
            key: const ValueKey('profile-message'),
            style: tonalStyle(const CircleBorder(), square: true),
            onPressed: () => message.onOpen(
                context,
                widget.uid,
                userProfile?.name ??
                    widget.initialName ??
                    ui(context, Copy.weiboUser),
                userProfile?.avatar ?? widget.initialAvatar),
            child: const Icon(Icons.mail_outline, size: 18),
          ),
        ),
      if (showSetGroup)
        Tooltip(
          message: strings.followGroupsSetGroup,
          child: FilledButton.tonal(
            key: const ValueKey('profile-set-group'),
            style: tonalStyle(const CircleBorder(), square: true),
            onPressed: changingFollow || blocking || loading
                ? null
                : openSetFollowGroups,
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
            minimumSize: const Size(0, actionHeight),
            maximumSize: const Size(double.infinity, actionHeight),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            tapTargetSize: MaterialTapTargetSize.padded,
            visualDensity: VisualDensity.standard,
            textStyle: label,
          ),
          onPressed:
              changingFollow || blocking || loading ? null : changeFollow,
          child: isMutual
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.swap_horiz_rounded, size: 16),
                    const SizedBox(width: 4),
                    const UiText(Copy.mutualFollows),
                  ],
                )
              : following
                  ? const UiText(Copy.followingUser)
                  : followsMeOnly
                      ? Text(strings.followBackUser)
                      : const UiText(Copy.followUser),
        ),
    ]);
  }

  Widget buildHeader(BuildContext context) {
    final profile = userProfile;
    final avatar = profile?.avatar ?? widget.initialAvatar;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = profileStrings(context);
    final coverHeight = _coverHeightOf(context);
    const ringSize = profileAvatarSize + avatarRing * 2;
    final muted =
        theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant);
    final placeholder = Icon(Icons.person_outline,
        color: colors.onSurfaceVariant, size: profileAvatarSize * .5);
    final self = widget.embedded;
    final newFollowers = self && widget.newFollowers > 0;
    final owner = blockState?.owner ?? currentFollowState?.owner;
    final isOwnProfile = self || (owner != null && owner == widget.uid);
    final following =
        currentFollowState?.profile.isFollowing ?? userProfile?.isFollowing;
    final followMe = followsViewer;
    final showFollowsYou =
        !isOwnProfile && !restricted && followMe == true && following != true;
    final relation = !isOwnProfile && !restricted ? detailRelation : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: coverHeight + math.max(ringSize / 2 + 2, 44.0),
        child: Stack(clipBehavior: Clip.none, children: [
          PositionedDirectional(
            top: 0,
            start: 0,
            end: 0,
            height: coverHeight,
            child: coverUrls.isEmpty
                ? ColoredBox(
                    key: const ValueKey('profile-banner'),
                    color: Color.alphaBlend(
                        colors.primary.withValues(alpha: .2),
                        theme.scaffoldBackgroundColor))
                : ProfileCoverSlideshow(
                    key: ValueKey((widget.uid, loadGeneration)),
                    images: coverUrls,
                    height: coverHeight,
                    scroll: outerScroll,
                    onImageChanged: (cover) => activeCover.value = cover,
                  ),
          ),
          PositionedDirectional(
            start: 16,
            top: coverHeight - ringSize / 2,
            child: GestureDetector(
              onTap: avatar == null ? null : openAvatar,
              child: Container(
                key: const ValueKey('profile-avatar'),
                width: ringSize,
                height: ringSize,
                padding: const EdgeInsets.all(avatarRing),
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: theme.scaffoldBackgroundColor),
                child: ClipOval(
                  child: ColoredBox(
                    color: colors.surfaceContainerHighest,
                    child: avatar == null
                        ? placeholder
                        : CachedImage(avatar,
                            width: profileAvatarSize,
                            height: profileAvatarSize,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => placeholder),
                  ),
                ),
              ),
            ),
          ),
          PositionedDirectional(
            end: 16,
            top: coverHeight - 4,
            child: _primaryActions(context),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 2, 16, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 4,
            children: [
              UserName(
                  name: profile?.name ??
                      widget.initialName ??
                      ui(context, Copy.weiboUser),
                  identity: profile?.identity ?? const UserIdentity(),
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800)),
            ],
          ),
          if (profile?.verifiedReason case final reason? when reason.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: UiText(Copy.verified0,
                  args: [reason],
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: colors.onSurfaceVariant)),
            ),
          if (profile != null && profile.description.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 5),
                child: SelectionArea(
                    child: SafeEmojiText(profile.description,
                        style: theme.textTheme.bodyMedium))),
          if (ipLocation.isNotEmpty)
            ValueListenableBuilder<bool>(
                valueListenable: IpLocationSettings.enabled,
                builder: (context, show, _) => show
                    ? Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(children: [
                          Icon(Icons.place_outlined,
                              size: 15, color: colors.onSurfaceVariant),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(strings.profileIpLocation(ipLocation),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall
                                    ?.copyWith(color: colors.onSurfaceVariant)),
                          ),
                        ]))
                    : const SizedBox.shrink()),
          const SizedBox(height: 4),
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              child: ProfileStatsWrap(
                separatorStyle: muted,
                runSpacing: 2,
                entries: [
                  _metricEntry(
                    context,
                    Copy.following0,
                    profile?.following,
                    () => _openPeople(ProfilePeopleKind.following),
                  ),
                  _metricEntry(
                    context,
                    Copy.followers0,
                    profile?.followersDisplay ?? profile?.followers,
                    () => _openPeople(
                      newFollowers && widget.onOpenPeople != null
                          ? ProfilePeopleKind.newFollowers
                          : ProfilePeopleKind.fans,
                    ),
                    newFollowers,
                  ),
                  if (engagement case final total?)
                    _metricEntry(context, Copy.interactions0, total),
                ],
              ),
            ),
            if (showFollowsYou)
              AppBadge(
                  key: const ValueKey('profile-follows-you'),
                  label: strings.followsYouBadge,
                  pill: true,
                  backgroundColor: colors.primary.withValues(alpha: .12),
                  foregroundColor: colors.primary),
            if (self && widget.onFollowGroups != null)
              InkWell(
                key: const ValueKey('profile-follow-groups'),
                onTap: widget.onFollowGroups,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                  child: Text('${strings.followGroupsTitle} ›',
                      style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.primary, fontWeight: FontWeight.w600)),
                ),
              ),
          ]),
          if (relation != null && relation.hasSummary)
            _commonFollowsSummary(context, relation),
        ]),
      ),
    ]);
  }

  Widget _commonFollowsSummary(
      BuildContext context, ProfileDetailRelation relation) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = profileStrings(context);
    final group = relation.followedByFollowing;
    final preview = group.users.take(3).toList();
    final total = group.total ?? preview.length;
    final separator =
        Localizations.localeOf(context).languageCode == 'zh' ? '、' : ', ';
    final names = preview.map((user) => '@${user.name}').join(separator);
    final summary = preview.isNotEmpty
        ? (total > preview.length
            ? strings.followedByFollowingSummary(names, total)
            : strings.followedByFollowingSummaryExact(names))
        : relation.friendInfo;
    if (summary.isEmpty) return const SizedBox.shrink();
    const avatarSize = 20.0;
    const overlap = 13.0;
    final stackWidth =
        preview.isEmpty ? 0.0 : avatarSize + (preview.length - 1) * overlap;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: InkWell(
        key: const ValueKey('profile-common-follows'),
        borderRadius: BorderRadius.circular(8),
        onTap: () => _openPeople(ProfilePeopleKind.common),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(
            children: [
              if (preview.isNotEmpty) ...[
                SizedBox(
                  width: stackWidth,
                  height: avatarSize,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (var i = preview.length - 1; i >= 0; i--)
                        PositionedDirectional(
                          start: i * overlap,
                          top: 0,
                          child: Container(
                            width: avatarSize,
                            height: avatarSize,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: colors.surfaceContainerHighest,
                              border: Border.all(
                                color: theme.scaffoldBackgroundColor,
                                width: 1.5,
                              ),
                            ),
                            child: ClipOval(
                              child: preview[i].avatar == null
                                  ? Icon(Icons.person_outline,
                                      size: 12, color: colors.onSurfaceVariant)
                                  : CachedImage(
                                      preview[i].avatar!,
                                      width: avatarSize,
                                      height: avatarSize,
                                      fit: BoxFit.cover,
                                      cacheWidth: 60,
                                      errorBuilder: (_, __, ___) => Icon(
                                        Icons.person_outline,
                                        size: 12,
                                        color: colors.onSurfaceVariant,
                                      ),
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

  ProfileMetricEntry _metricEntry(
    BuildContext context,
    Copy label,
    Object? count, [
    VoidCallback? onTap,
    bool badge = false,
  ]) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final value = uiCount(context, count);
    final labelText = ui(context, label, ['']).trim();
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
      child: _metric(context, label, count, onTap, badge),
    );
  }

  Widget _metric(BuildContext context, Copy label, Object? count,
      [VoidCallback? onTap, bool badge = false]) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final value = uiCount(context, count);
    final semantics = ui(context, label, [value]);
    return Semantics(
      label: badge
          ? '$semantics, ${profileStrings(context).newFollowers}'
          : semantics,
      button: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(value,
                style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurface, fontWeight: FontWeight.w700)),
            const SizedBox(width: 4),
            Text(ui(context, label, ['']).trim(),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: colors.onSurfaceVariant)),
            if (badge)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 4),
                child: Container(
                  key: const ValueKey('profile-new-followers-dot'),
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                      color: colors.error, shape: BoxShape.circle),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  void _openPeople(ProfilePeopleKind kind) {
    if (widget.onOpenPeople case final open?) {
      open(kind);
      return;
    }
    final owner = blockState?.owner ?? currentFollowState?.owner;
    final showCommon =
        !widget.embedded && (owner == null || owner != widget.uid);
    Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => ProfilePeoplePage(
              uid: widget.uid,
              getJson: sessionJson,
              initialKind: kind,
              showCommon: showCommon,
              initialRelation: detailRelation,
              cacheOwner: relationCacheOwner,
            )));
  }
}
