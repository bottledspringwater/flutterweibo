import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../feed/filterable_selection.dart';
import '../../feed/ip_location_settings.dart';
import '../../identity/user_identity.dart';
import '../../identity/user_name.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import '../profile_chrome.dart';
import '../profile_cover_slideshow.dart';
import '../profile_page.dart';
import '../profile_people_page.dart';
import 'profile_filter_and_menus.dart';
import 'profile_header_sections.dart';
import 'profile_page_controller.dart';
import 'profile_pinned_sliver.dart';
import 'profile_relationship_actions.dart';
import 'profile_scroll_controller.dart';
import 'profile_tab_body.dart';

export 'profile_header_sections.dart';

extension ProfileHeaderView on ProfilePageController {
  List<Widget> otherTopActions(BuildContext context) => [
        PositionedDirectional(
          top: TopBarMetrics.of(context).floatingActionTop,
          start: 8,
          child: const GlassCircleButton.back(),
        ),
        PositionedDirectional(
          top: TopBarMetrics.of(context).floatingActionTop,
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
      top: TopBarMetrics.of(context).floatingActionTop,
      end: 10,
      child: ProfileSelfTopActionsBar(
        selfChromeOpacity: selfChromeOpacity,
        canScrollToTop: canScrollToTop,
        switchAccountLabel: strings.switchAccount,
        backToTopTooltip: strings.profileBackToTop,
        onScrollToTop: scrollToTop,
        onOpenSearch: openProfileSearch,
        onSwitchAccount: widget.onSwitchAccount,
        onOpenSettings: widget.onOpenSettings,
      ),
    );
  }

  /// Right-aligned controls across from the overlapping avatar.
  Widget _primaryActions(BuildContext context) {
    final strings = profileStrings(context);
    if (widget.embedded) {
      final offlineTabId = offlineSelfTabId;
      final VoidCallback? onOpenOffline = widget.onOpenOfflineSaves ??
          (offlineTabId == null ? null : () => selectSelfTab(offlineTabId));
      return ProfileEmbeddedPrimaryActions(
        offlineLabel: strings.offlineLibrary,
        editLabel: strings.settingsEditProfileShort,
        onOpenOffline: onOpenOffline,
        onEditProfile: widget.onEditProfile,
      );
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
    return ProfileVisitorPrimaryActions(
      showMessage: showMessage,
      showSetGroup: showSetGroup,
      showFollow: showFollow,
      following: following,
      isMutual: following && followMe == true,
      followsMeOnly: !following && followMe == true,
      actionsDisabled: changingFollow || blocking || loading,
      chatLabel: strings.chatTab,
      setGroupLabel: strings.followGroupsSetGroup,
      followBackLabel: strings.followBackUser,
      onMessage: showMessage
          ? () => message.onOpen(
                context,
                widget.uid,
                userProfile?.name ??
                    widget.initialName ??
                    ui(context, Copy.weiboUser),
                userProfile?.avatar ?? widget.initialAvatar,
              )
          : null,
      onSetGroup: openSetFollowGroups,
      onChangeFollow: changeFollow,
    );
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
    final self = widget.embedded;
    final newFollowers = self && widget.newFollowers > 0;
    final owner = blockState?.owner ?? currentFollowState?.owner;
    final isOwnProfile = self || (owner != null && owner == widget.uid);
    final following =
        currentFollowState?.profile.isFollowing ?? userProfile?.isFollowing;
    final showFollowsYou = !isOwnProfile &&
        !restricted &&
        followsViewer == true &&
        following != true;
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
            child: ProfileHeaderAvatar(
              avatarUrl: avatar,
              onTap: openAvatar,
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
                child: FilterableSelection(
                    enableTranslation: true,
                    child: SafeEmojiText(profile.description,
                        style: theme.textTheme.bodyMedium))),
          if (ipLocation.isNotEmpty)
            ProfileIpLocationRow(
              locationText: strings.profileIpLocation(ipLocation),
            ),
          const SizedBox(height: 4),
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              child: ProfileStatsWrap(
                separatorStyle: muted,
                runSpacing: 2,
                entries: [
                  buildProfileMetricEntry(
                    context,
                    Copy.following0,
                    profile?.following,
                    strings: strings,
                    onTap: () => _openPeople(ProfilePeopleKind.following),
                  ),
                  buildProfileMetricEntry(
                    context,
                    Copy.followers0,
                    profile?.followersDisplay ?? profile?.followers,
                    strings: strings,
                    onTap: () => _openPeople(
                      newFollowers && widget.onOpenPeople != null
                          ? ProfilePeopleKind.newFollowers
                          : ProfilePeopleKind.fans,
                    ),
                    badge: newFollowers,
                  ),
                  if (engagement case final total?)
                    buildProfileMetricEntry(
                      context,
                      Copy.interactions0,
                      total,
                      strings: strings,
                    ),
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
            ProfileCommonFollowsSummary(
              relation: relation,
              strings: strings,
              onTap: () => _openPeople(ProfilePeopleKind.common),
            ),
        ]),
      ),
    ]);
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

/// Self-profile cover overlay actions (account switch, back-to-top, search, settings).
class ProfileSelfTopActionsBar extends StatelessWidget {
  const ProfileSelfTopActionsBar({
    super.key,
    required this.selfChromeOpacity,
    required this.canScrollToTop,
    required this.switchAccountLabel,
    required this.backToTopTooltip,
    required this.onScrollToTop,
    required this.onOpenSearch,
    this.onSwitchAccount,
    this.onOpenSettings,
  });

  final ValueListenable<double> selfChromeOpacity;
  final ValueListenable<bool> canScrollToTop;
  final String switchAccountLabel;
  final String backToTopTooltip;
  final VoidCallback onScrollToTop;
  final VoidCallback onOpenSearch;
  final VoidCallback? onSwitchAccount;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
        valueListenable: selfChromeOpacity,
        builder: (context, opacity, child) => IgnorePointer(
          ignoring: opacity == 0,
          child: Opacity(opacity: opacity, child: child),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (onSwitchAccount != null) ...[
            GlassPillButton(
              key: const ValueKey('profile-switch-account'),
              label: switchAccountLabel,
              icon: Icons.arrow_drop_down_rounded,
              onPressed: onSwitchAccount,
            ),
            const SizedBox(width: 8),
          ],
          GlassActionGroup(actions: [
            if (Theme.of(context).platform != TargetPlatform.iOS)
              ProfileBackToTopAction(
                canScroll: canScrollToTop,
                tooltip: backToTopTooltip,
                onPressed: onScrollToTop,
              ),
            GlassTopAction(
              key: const ValueKey('profile-search'),
              tooltip: ui(context, Copy.searchProfilePosts),
              onPressed: onOpenSearch,
              icon: const Icon(Icons.search),
            ),
            if (onOpenSettings != null)
              GlassTopAction(
                key: const ValueKey('profile-settings'),
                tooltip: ui(context, Copy.settings),
                onPressed: onOpenSettings,
                icon: const Icon(Icons.settings_outlined),
              ),
          ]),
        ]),
      );
}

/// Conditionally displays the profile's IP location when the user setting is enabled.
class ProfileIpLocationRow extends StatelessWidget {
  const ProfileIpLocationRow({
    super.key,
    required this.locationText,
  });

  final String locationText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ValueListenableBuilder<bool>(
      valueListenable: IpLocationSettings.enabled,
      builder: (context, show, _) => show
          ? Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(children: [
                Icon(Icons.place_outlined,
                    size: 15, color: colors.onSurfaceVariant),
                const SizedBox(width: 3),
                Flexible(
                  child: Text(
                    locationText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ),
              ]),
            )
          : const SizedBox.shrink(),
    );
  }
}
