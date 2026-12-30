import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../detail/post_actions.dart';
import '../../feed/feed_data.dart';
import '../../feed/image_viewer.dart';
import '../../feed/keyword_filters.dart';
import '../../feed/media_viewer_surface.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../search/search_api.dart';
import '../../search/search_page.dart';
import '../../sharing/share_content.dart';
import '../../sharing/share_menu.dart';
import '../../ui/app_ui.dart';
import '../follow_group_editor.dart';
import '../follow_groups.dart';
import '../profile_liked_posts_page.dart';
import '../profile_reading.dart';
import 'profile_page_controller.dart';
import 'profile_reading_controller.dart';
import 'profile_relationship_actions.dart';
import 'profile_section_coordinator.dart';

extension ProfileFilterAndMenus on ProfilePageController {
  Future<bool?> confirmBlock(AppLocalizations strings, bool unblock) {
    final label = unblock ? strings.unblockUser : strings.blockOnWeibo;
    return showAppConfirmDialog(
      context,
      title: label,
      message: unblock
          ? strings.unblockUserConfirm(
              userProfile?.name ?? widget.initialName ?? widget.uid)
          : strings.blockOnWeiboConfirm,
      cancelLabel: ui(context, Copy.cancel),
      confirmLabel: label,
      destructive: !unblock,
    );
  }

  bool canEditUserGroups(BuildContext context) {
    if (widget.embedded || restricted) return false;
    if (currentFollowState?.profile.isFollowing != true) return false;
    final groups = FollowGroupsScope.maybeOf(context);
    final owner = groups?.owner;
    return groups != null &&
        groups.canEdit &&
        owner != null &&
        owner.$1 != widget.uid;
  }

  Future<void> openSetFollowGroups() async {
    if (!isSessionCurrent) return;
    final groups = FollowGroupsScope.maybeOf(context);
    final owner = groups?.owner;
    if (groups == null ||
        !groups.canEdit ||
        owner == null ||
        owner.$1 == widget.uid) {
      return;
    }
    await showUserFollowGroupsSheet(
      context,
      groups: groups,
      owner: owner,
      targetUid: widget.uid,
      targetName: userProfile?.name ??
          widget.initialName ??
          ui(context, Copy.weiboUser),
    );
  }

  String? get _avatarUrl => userProfile?.avatar ?? widget.initialAvatar;

  void openAvatar() {
    final avatar = _avatarUrl;
    if (avatar == null || avatar.isEmpty) return;
    Navigator.of(context).push(MediaViewerRoute<void>(
        builder: (_) => ImageViewer(images: [
              PostImage(thumbnailUrl: avatar, fullUrl: avatar)
                  .withLargeFallback(),
            ], initialIndex: 0)));
  }

  void _openCovers() {
    final covers = List<String>.of(coverUrls);
    if (covers.isEmpty) return;
    final active = covers.indexOf(activeCover.value ?? '');
    Navigator.of(context).push(MediaViewerRoute<void>(
        builder: (_) => ImageViewer(images: [
              for (final url in covers)
                PostImage(thumbnailUrl: url, fullUrl: url),
            ], initialIndex: active < 0 ? 0 : active)));
  }

  Widget profileMenu(BuildContext context) {
    final actions = PostActions.maybeOf(context);
    final filters = KeywordFilterScope.of(context);
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final self = isKnownSelf ||
        (blockState?.owner ?? currentFollowState?.owner) == widget.uid;
    final canSetGroup = !self && canEditUserGroups(context);
    return GlassTopAction(
      key: const ValueKey('profile-actions'),
      tooltip: ui(context, Copy.moreOptions),
      icon: const Icon(Icons.more_vert),
      onPressed: blocking || changingFollow || loading
          ? null
          : () async {
              final value = await showAppActionSheet<String>(
                context,
                title: ui(context, Copy.moreOptions),
                actions: [
                  AppSheetAction(
                      value: 'share',
                      label: strings.share,
                      icon: Icons.ios_share_outlined),
                  if (canSetGroup)
                    AppSheetAction(
                        value: 'setGroup',
                        label: strings.followGroupsSetGroup,
                        icon: Icons.folder_outlined),
                  if (_avatarUrl != null && _avatarUrl!.isNotEmpty)
                    AppSheetAction(
                        value: 'avatar',
                        label: strings.profileViewAvatar,
                        icon: Icons.account_circle_outlined),
                  if (coverUrls.isNotEmpty)
                    AppSheetAction(
                        value: 'cover',
                        label: strings.profileViewCover,
                        icon: Icons.image_outlined),
                  if (!restricted)
                    AppSheetAction(
                        value: 'likedPosts',
                        label: strings.profileLikedPosts,
                        icon: Icons.favorite_border_rounded),
                  if (profileReading?.loaded == true &&
                      profileReading!.isCurrent) ...[
                    AppSheetAction(
                        value: 'recordReading',
                        label: strings.profileRecordReading,
                        selected: profileReading!.recording),
                    AppSheetAction(
                        value: 'showReading',
                        label: strings.profileShowReading,
                        selected: profileReading!.show),
                  ],
                  if (filters != null)
                    AppSheetAction(
                        value: 'mute',
                        label: filters.accounts.containsKey(widget.uid)
                            ? strings.filterUnmuteAccount
                            : strings.filterMuteAccount,
                        icon: Icons.volume_off_outlined),
                  if (actions?.canBlock == true && !self)
                    AppSheetAction(
                        value: 'block',
                        label: blocked
                            ? strings.unblockUser
                            : strings.blockOnWeibo,
                        icon: Icons.block_outlined,
                        destructive: !blocked),
                ],
              );
              if (!context.mounted || !mounted) return;
              switch (value) {
                case 'share':
                  await showShareMenu(
                      context,
                      ShareContent.profile(
                          widget.uid,
                          userProfile?.name ??
                              widget.initialName ??
                              ui(context, Copy.weiboUser)));
                case 'setGroup':
                  await openSetFollowGroups();
                case 'avatar':
                  openAvatar();
                case 'cover':
                  _openCovers();
                case 'likedPosts':
                  openLikedPosts();
                case 'recordReading':
                  if (profileReading?.isCurrent == true)
                    await readingOption(record: !profileReading!.recording);
                case 'showReading':
                  if (profileReading?.isCurrent == true)
                    await readingOption(display: !profileReading!.show);
                case 'mute':
                  if (filters != null) await muteAccount(filters);
                case 'block':
                  if (actions != null)
                    await changeBlock(actions, unblock: blocked);
              }
            },
    );
  }

  Widget restriction(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final actions = PostActions.maybeOf(context);
    return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          const Icon(Icons.block_outlined),
          const SizedBox(height: 12),
          Text(blocked ? strings.profileBlocked : strings.profileBlockedBy,
              textAlign: TextAlign.center),
          if (blocked && actions?.canBlock == true)
            TextButton(
                onPressed: blocking
                    ? null
                    : () => changeBlock(actions!, unblock: true),
                child: Text(strings.unblockUser)),
        ]));
  }

  Widget postFilter(BuildContext context, {bool compact = false}) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    final count = userProfile?.postsCount;
    final label = switch (postFilterMode) {
      ProfilePostFilter.all => count == null
          ? strings.profileAllPosts
          : '${strings.profileAllPosts} (${uiCount(context, count)})',
      ProfilePostFilter.original => strings.profileOriginalPosts,
    };
    return AppChoiceMenuButton<ProfilePostFilter>(
      key: const ValueKey('profile-post-filter'),
      value: postFilterMode,
      displayLabel: label,
      highlighted: postFilterMode != ProfilePostFilter.all,
      compact: compact,
      maxWidth: compact ? 164 : null,
      options: [
        AppChoiceOption(
            value: ProfilePostFilter.all, label: strings.profileAllPosts),
        AppChoiceOption(
            value: ProfilePostFilter.original,
            label: strings.profileOriginalPosts),
      ],
      onChanged: selectPostFilter,
    );
  }

  void openLikedPosts() => Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => ProfileLikedPostsPage(
            uid: widget.uid, getJson: sessionJson, detailApi: detailApi),
      ));

  void openProfileSearch() =>
      Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => SearchPage(
          api: SearchApi(getJson: sessionJson, profileUid: widget.uid),
          detailApi: detailApi,
        ),
      ));
}
