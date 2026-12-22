import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

import '../feed/feed_data.dart';
import '../feed/media_saver.dart';
import '../feed/saved_image_tracker.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../navigation/tab_swipe_pages.dart';
import '../reading/reading_history.dart';
import '../sharing/share_content.dart';
import '../sharing/share_menu.dart';
import '../ui/app_theme_data.dart'
    show appCardDividerColor, appCardDividerThickness;
import '../ui/app_ui.dart';
import '../widgets/auto_pagination.dart';
import '../widgets/status_bar_scroll_to_top.dart';

import 'page/detail_action_bar.dart';
import 'page/detail_interaction_row.dart';
import 'page/detail_menus_and_sheets.dart';
import 'page/detail_mutations.dart';
import 'page/detail_post_header.dart';
import 'page/post_detail_controller.dart';
import 'post_actions.dart';
import 'post_detail_api.dart';

class DetailNotificationTarget {
  const DetailNotificationTarget({
    required this.tab,
    required this.entry,
  });

  final DetailTab tab;
  final DetailEntry entry;
}

class PostDetailPage extends StatefulWidget {
  const PostDetailPage({
    super.key,
    required this.initial,
    required this.api,
    this.notificationTarget,
    this.mediaSaverFactory,
    this.focusCommentId,
    this.focusParentCommentId,
    this.focusParent,
    this.focusComment,
  });
  @visibleForTesting
  final MediaSaver Function({bool Function()? isActive})? mediaSaverFactory;
  final WeiboPost initial;
  final PostDetailApi api;
  final DetailNotificationTarget? notificationTarget;

  /// A sub-comment (楼中楼) to reveal inline under [focusParentCommentId].
  final String? focusCommentId;
  final String? focusParentCommentId;

  /// Optional seed for the parent comment while the comment list loads.
  final DetailEntry? focusParent;
  final DetailEntry? focusComment;
  @override
  State<PostDetailPage> createState() => _PostDetailPageState();
}

class _PostDetailPageState extends State<PostDetailPage> {
  late final PostDetailController controller;

  DetailInputs get _inputs => (
        initial: widget.initial,
        api: widget.api,
        notificationTab: widget.notificationTarget?.tab,
        focusParentCommentId: widget.focusParentCommentId,
        mediaSaverFactory: widget.mediaSaverFactory,
      );

  @override
  void initState() {
    super.initState();
    controller = PostDetailController(context, _inputs)..start();
    controller.addListener(_rebuild);
  }

  void _rebuild() => setState(() {});

  @override
  void didUpdateWidget(PostDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    controller.inputs = _inputs;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    controller.bindDependencies();
  }

  @override
  void dispose() {
    controller.removeListener(_rebuild);
    controller.dispose();
    super.dispose();
  }

  void _openPost(WeiboPost post) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => PostDetailPage(initial: post, api: widget.api)));

  @override
  Widget build(BuildContext context) {
    if (controller.localStore == null) return _buildDetail(context);
    return ValueListenableBuilder(
        valueListenable: controller.localStore!.owner,
        builder: (context, owner, _) => owner == controller.localOwner
            ? _buildDetail(context)
            : Scaffold(
                appBar: AppBar(
                  automaticallyImplyLeading: false,
                  leading: GlassCircleButton.maybeLeadingOf(context),
                ),
              ));
  }

  Widget _buildDetail(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge(
            [controller.deletedCommentIds, controller.commentLikes]),
        builder: (context, _) => _detailContent(context),
      );

  Widget _detailContent(BuildContext context) {
    final state = controller.lists[controller.selected]!;
    final actions = PostActions.maybeOf(context);
    final enabled = actions != null &&
        !controller.loading &&
        !controller.mutating &&
        controller.detail != null;
    final localizations = AppLocalizations.of(context);
    final localEnabled =
        ReadingScope.of(context)?.owner.value != null && localizations != null;
    final parentId = controller.selected == DetailTab.comments
        ? widget.focusParentCommentId
        : null;
    final deleted = controller.deletedCommentIds.value;
    final target = parentId != null ? null : widget.notificationTarget;
    final focused = target != null &&
            target.tab == controller.selected &&
            (controller.selected != DetailTab.comments ||
                !deleted.contains(target.entry.id))
        ? target
        : null;
    final focusedId = parentId ?? focused?.entry.id;
    final visible = state.entries.where((e) =>
        controller.selected != DetailTab.comments || !deleted.contains(e.id));
    final targetInList = visible.where((e) => e.id == focusedId).firstOrNull;
    final rows = visible.where((e) => e.id != focusedId).toList();

    Widget interaction(DetailEntry entry,
            {Key? key,
            bool preview = false,
            String? focusReplyId,
            ValueChanged<VoidCallback?>? onDeferredTargetReady,
            bool placeholder = false}) =>
        DetailInteractionRow(
          key: key ??
              ValueKey((controller.selected, entry.id, controller.threadEpoch)),
          postId: widget.initial.id,
          postAuthorUid: controller.post.authorUid,
          likedOverrides: controller.commentLikes,
          onLikeChanged: controller.commentLikeChanged,
          deletedIds: controller.deletedCommentIds,
          ownerUidListenable: controller.ownerUidListenable,
          actionsEnabledListenable: controller.actionsEnabledListenable,
          canDeleteEntry: controller.canDeleteComment,
          onDeleteEntry: actions == null
              ? null
              : (entry) => controller.deleteComment(actions, entry),
          onOpenReplyComposer: actions == null
              ? null
              : (target) => controller.replyToComment(actions, target,
                  refreshTopList: false),
          focusReplyFallback: focusReplyId == null ? null : widget.focusComment,
          initialCache: controller.threadCaches[entry.id],
          countOverride: controller.replyCountOverrides[entry.id],
          onCacheUpdated: (cache) {
            if (!mounted) return;
            controller.threadCaches[entry.id] = cache;
            controller.replyCountOverrides[entry.id] = cache.totalCount;
          },
          onAutoOpen: () => controller.notificationDrawerOpened = true,
          entry: entry,
          getJson: widget.api.getJson,
          comment: controller.selected == DetailTab.comments,
          repost: controller.selected == DetailTab.reposts,
          actionsEnabled: !controller.mutating,
          onOpenPost: entry.post == null ? null : () => _openPost(entry.post!),
          onRepostEntry: controller.selected == DetailTab.reposts &&
                  actions != null &&
                  !controller.mutating
              ? (post) => controller.composeForPost(actions, post, repost: true)
              : null,
          onCommentEntry: controller.selected == DetailTab.reposts &&
                  actions != null &&
                  !controller.mutating
              ? (post) =>
                  controller.composeForPost(actions, post, repost: false)
              : null,
          onReply: controller.selected == DetailTab.comments &&
                  actions != null &&
                  !controller.mutating
              ? (comment) => controller.replyToComment(actions, comment,
                  refreshTopList: false)
              : null,
          loadReplies: controller.selected == DetailTab.comments && !preview
              ? (cursor, order) => widget.api.fetchReplies(
                    entry.id,
                    authorUid: controller.post.authorUid,
                    cursor: cursor,
                    order: order,
                  )
              : null,
          focusReplyId: focusReplyId,
          userScrolls: controller.userScrolls,
          onDeferredTargetReady: onDeferredTargetReady,
          placeholder: placeholder,
        );
    final focusedThread = parentId == null || deleted.contains(parentId)
        ? null
        : interaction(
            targetInList ??
                widget.focusParent ??
                DetailEntry(id: parentId, author: '', text: ''),
            key: ValueKey(('focus-thread', parentId, controller.threadEpoch)),
            focusReplyId: controller.notificationDrawerOpened
                ? null
                : widget.focusCommentId,
            onDeferredTargetReady: (jump) {
              if (!mounted) return;
              setState(() {
                controller.deferredTargetTab =
                    jump == null ? null : DetailTab.comments;
                controller.deferredTargetJump = jump == null
                    ? null
                    : () {
                        setState(() {
                          controller.deferredTargetJump = null;
                          controller.deferredTargetTab = null;
                        });
                        jump();
                      };
              });
            },
            placeholder: targetInList == null && widget.focusParent == null,
          );
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final firstFoldedIndex = controller.selected == DetailTab.comments
        ? rows.indexWhere((entry) => entry.folded)
        : -1;
    final showFoldedPrompt = controller.hasPossibleFoldedComments(state);
    final interactionSlivers = <Widget>[
      if (focusedThread != null)
        SliverToBoxAdapter(
            child: KeyedSubtree(
                key: controller.notificationKey, child: focusedThread)),
      if (focused != null)
        SliverToBoxAdapter(
          child: AnimatedContainer(
            key: controller.notificationKey,
            duration: appReduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 280),
            color: controller.highlightNotification
                ? Theme.of(context).colorScheme.primary.withValues(alpha: .16)
                : Colors.transparent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (targetInList == null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(
                      strings.detailFromNotification,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                interaction(
                  targetInList ?? focused.entry,
                  preview: targetInList == null,
                ),
              ],
            ),
          ),
        ),
      SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (_, index) {
          final row = interaction(rows[index]);
          if (index != firstFoldedIndex) {
            return row;
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _foldedDivider(context, strings.detailFoldedCommentsDivider),
              row,
            ],
          );
        },
      ),
      if (state.loading ||
          state.error != null ||
          state.hasMore ||
          focusedId == null ||
          rows.isNotEmpty)
        SliverToBoxAdapter(
            child: PaginationFooter(
          loading: state.loading,
          hasMore: state.hasMore,
          showEnd: !(controller.selected == DetailTab.comments &&
              state.entries.isEmpty &&
              showFoldedPrompt),
          error: state.error,
          diagnosticTag: state.diagnosticTag,
          onLoadMore: () => controller.loadEntries(controller.selected),
          onRetry: () => controller.loadEntries(controller.selected,
              refresh: state.retryRefresh),
          endLabel: state.entries.isEmpty
              ? switch (controller.selected) {
                  DetailTab.reposts => Copy.noRepostsYet,
                  DetailTab.comments => Copy.noCommentsYet,
                  DetailTab.likes => Copy.noLikesYet,
                }
              : Copy.youReAllCaughtUp,
        )),
      if (controller.selected == DetailTab.comments &&
          state.attempted &&
          !state.loading &&
          !state.hasMore &&
          state.error == null &&
          (state.foldedLoading ||
              state.foldedError != null ||
              showFoldedPrompt))
        SliverToBoxAdapter(
          child: _foldedCommentsFooter(context, state, strings),
        ),
      if (controller.sortAnchorSpacer case final spacer?
          when state.loading && state.entries.isEmpty)
        SliverToBoxAdapter(child: SizedBox(height: spacer)),
      // Reserve the floating bar's height so the last row can scroll clear.
      const SliverSafeArea(
        top: false,
        left: false,
        right: false,
        sliver: SliverToBoxAdapter(child: SizedBox(height: 96)),
      ),
    ];
    return StatusBarScrollToTop(
        controller: () => controller.scroll,
        child: Scaffold(
          extendBody: true,
          bottomNavigationBar: DetailActionBar(
            onRepost: enabled && controller.detail?.canRepost != false
                ? () => controller.compose(actions, repost: true)
                : null,
            onComment: enabled
                ? () => controller.compose(actions, repost: false)
                : null,
            onLike: actions != null && !controller.mutating
                ? () => controller.toggleLike(actions)
                : null,
            liked: controller.liked == true,
          ),
          appBar: AppBar(
            automaticallyImplyLeading: false,
            leading: GlassCircleButton.maybeLeadingOf(context),
            actionsPadding: const EdgeInsetsDirectional.only(end: 8),
            actions: [
              GlassActionGroup(actions: [
                ShareButton(
                    inGlassGroup: true,
                    getJson: widget.api.getJson,
                    hotComments: () {
                      final comments = controller.lists[DetailTab.comments]!;
                      return comments.order == DetailOrder.hot
                          ? List<DetailEntry>.of(comments.entries)
                          : const [];
                    },
                    content: ShareContent.validId(controller.post.id)
                        ? ShareContent.post(controller.post)
                        : null),
                if (controller.menuActionInProgress)
                  SizedBox(
                    width: 40,
                    child: Center(
                      child: Semantics(
                        liveRegion: true,
                        child: SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            semanticsLabel: (localizations ??
                                    lookupAppLocalizations(
                                        Localizations.localeOf(context)))
                                .postActionInProgress,
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  GlassTopAction(
                    tooltip: ui(context, Copy.moreOptions),
                    icon: const Icon(Icons.more_vert),
                    onPressed: actions != null ||
                            localEnabled ||
                            controller.isPostEdited ||
                            controller.post.text.trim().isNotEmpty ||
                            collectPostSaveableMedia(controller.post).isNotEmpty
                        ? () => controller.openPostMenu(actions,
                            enabled: enabled, localEnabled: localEnabled)
                        : null,
                  ),
              ]),
            ],
          ),
          body: SafeArea(
              top: false,
              bottom: false,
              child: Stack(
                children: [
                  TabSwipeDetector<DetailTab>(
                      tabs: DetailTab.values,
                      selected: controller.selected,
                      progress: controller.tabSwipeProgress,
                      onSelected: (tab) =>
                          controller.select(tab, haptic: false),
                      child: AppRefreshIndicator(
                          controller: controller.refreshController,
                          onRefresh: controller.refresh,
                          child: AutoPagination(
                              key: ValueKey(controller.selected),
                              enabled: state.attempted &&
                                  state.hasMore &&
                                  !state.loading &&
                                  state.error == null &&
                                  !controller.mutating &&
                                  !controller.revealingNotification,
                              progress: (
                                state.entries.length,
                                state.cursor?.parameters.toString(),
                                state.page
                              ),
                              onLoadMore: () =>
                                  controller.loadEntries(controller.selected),
                              child: NotificationListener<ScrollNotification>(
                                  onNotification: _onScroll,
                                  child: CustomScrollView(
                                      controller: controller.scroll,
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      slivers: [
                                        ...DetailPostHeader(
                                                controller, _openPost)
                                            .slivers(context),
                                        SliverHorizontalSlide(
                                          progress: controller.tabSwipeProgress,
                                          activeIndex:
                                              controller.selected.index,
                                          sliver: SliverMainAxisGroup(
                                            slivers: interactionSlivers,
                                          ),
                                        ),
                                      ]))))),
                  if (controller.deferredTargetJump != null &&
                      controller.deferredTargetTab == controller.selected)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 0,
                      child: SafeArea(
                        top: false,
                        left: false,
                        right: false,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            heightFactor: 1,
                            widthFactor: 1,
                            child: AppPillButton(
                              key: const ValueKey(
                                  'detail-jump-to-target-comment'),
                              compact: true,
                              icon: Icons.arrow_downward_rounded,
                              label: Text(strings.detailJumpToTargetComment),
                              onPressed: controller.deferredTargetJump,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              )),
        ));
  }

  Widget _foldedDivider(BuildContext context, String label) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final line = Expanded(
      child: Divider(
        height: 1,
        thickness: appCardDividerThickness,
        color: appCardDividerColor(theme),
      ),
    );
    return Padding(
      key: const ValueKey('folded-comments-divider'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          line,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          line,
        ],
      ),
    );
  }

  Widget _foldedCommentsFooter(
    BuildContext context,
    DetailEntryState state,
    AppLocalizations strings,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mutedStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    Widget body;
    if (state.foldedLoading) {
      body = Row(
        key: const ValueKey('folded-comments-loading'),
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Flexible(
              child:
                  Text(strings.detailLoadingFoldedComments, style: mutedStyle)),
        ],
      );
    } else if (state.foldedError != null) {
      body = Column(
        key: const ValueKey('folded-comments-error'),
        mainAxisSize: MainAxisSize.min,
        children: [
          UiText(state.foldedError!,
              textAlign: TextAlign.center, style: mutedStyle),
          const SizedBox(height: 10),
          AppPillButton(
            key: const ValueKey('retry-folded-comments'),
            compact: true,
            icon: Icons.refresh_rounded,
            label: Text(strings.detailFoldedLoadFailedRetry),
            onPressed:
                controller.mutating ? null : controller.loadFoldedComments,
          ),
        ],
      );
    } else if (!state.foldedChecked) {
      final status = controller.meaningfulTrendsText(state.trendsText) ??
          (state.entries.isEmpty ? strings.detailPossibleFoldedComments : null);
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (status != null) ...[
            Text(status, textAlign: TextAlign.center, style: mutedStyle),
            const SizedBox(height: 10),
          ],
          AppPillButton(
            key: const ValueKey('load-folded-comments'),
            compact: true,
            label: Text(strings.detailLoadFoldedComments),
            onPressed:
                controller.mutating ? null : controller.loadFoldedComments,
          ),
        ],
      );
    } else if (state.foldedAddedCount == 0) {
      body = Text(
        controller.meaningfulTrendsText(state.trendsText) ??
            strings.detailNoFoldedCommentsFound,
        key: const ValueKey('folded-comments-empty'),
        textAlign: TextAlign.center,
        style: mutedStyle,
      );
    } else {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      child: Center(child: body),
    );
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth == 0 && notification.metrics.axis == Axis.vertical) {
      if ((notification is ScrollStartNotification &&
              notification.dragDetails != null) ||
          (notification is UserScrollNotification &&
              notification.direction != ScrollDirection.idle)) {
        controller.userScrolls.value++;
        if (controller.sortAnchorSpacer != null) {
          setState(() => controller.sortAnchorSpacer = null);
        }
      }
    }
    return false;
  }
}
