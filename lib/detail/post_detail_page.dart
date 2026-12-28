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
import '../ui/app_ui.dart';
import '../widgets/auto_pagination.dart';
import '../widgets/status_bar_scroll_to_top.dart';

import 'page/detail_action_bar.dart';
import 'page/detail_menus_and_sheets.dart';
import 'page/detail_mutations.dart';
import 'page/detail_page_slivers.dart';
import 'page/detail_post_header.dart';
import 'page/post_detail_controller.dart';
import 'post_actions.dart';
import 'post_detail_api.dart';

export 'page/detail_page_slivers.dart';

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
  static const _actionsPadding = EdgeInsetsDirectional.only(end: 8);
  static const _moreIcon = Icon(Icons.more_vert);

  late final PostDetailController controller;
  late final Listenable _detailChanges =
      Listenable.merge([controller.deletedCommentIds, controller.commentLikes]);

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

  void _handleDeferredTargetReady(VoidCallback? jump) {
    if (!mounted) return;
    setState(() {
      controller.deferredTargetTab = jump == null ? null : DetailTab.comments;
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
  }

  List<DetailEntry> _hotComments() {
    final comments = controller.lists[DetailTab.comments]!;
    return comments.order == DetailOrder.hot
        ? List<DetailEntry>.of(comments.entries)
        : const [];
  }

  @override
  Widget build(BuildContext context) {
    if (controller.localStore == null) return _buildDetail(context);
    return ValueListenableBuilder(
      valueListenable: controller.localStore!.owner,
      builder: (context, owner, _) => owner == controller.localOwner
          ? _buildDetail(context)
          : Scaffold(
              appBar: AppPageBar(
                allowGlass: false,
                showBottomDivider: false,
                automaticallyImplyLeading: false,
                leading: GlassCircleButton.maybeLeadingOf(context),
              ),
            ),
    );
  }

  Widget _buildDetail(BuildContext context) => ListenableBuilder(
        listenable: _detailChanges,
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
    final strings = localizations ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final interactionSlivers = buildDetailInteractionSlivers(
      controller: controller,
      state: state,
      actions: actions,
      postId: widget.initial.id,
      getJson: widget.api.getJson,
      fetchReplies: widget.api.fetchReplies,
      focusCommentId: widget.focusCommentId,
      focusParentCommentId: widget.focusParentCommentId,
      focusParent: widget.focusParent,
      focusComment: widget.focusComment,
      notificationTab: widget.notificationTarget?.tab,
      notificationEntry: widget.notificationTarget?.entry,
      strings: strings,
      isMounted: () => mounted,
      onOpenPost: _openPost,
      onDeferredTargetReady: _handleDeferredTargetReady,
    );
    return StatusBarScrollToTop(
      controller: () => controller.scroll,
      child: Scaffold(
        extendBody: true,
        bottomNavigationBar: DetailActionBar(
          onRepost: enabled && controller.detail?.canRepost != false
              ? () => controller.compose(actions, repost: true)
              : null,
          onComment:
              enabled ? () => controller.compose(actions, repost: false) : null,
          onLike: actions != null && !controller.mutating
              ? () => controller.toggleLike(actions)
              : null,
          liked: controller.liked == true,
        ),
        appBar: AppPageBar(
          allowGlass: false,
          showBottomDivider: false,
          automaticallyImplyLeading: false,
          leading: GlassCircleButton.maybeLeadingOf(context),
          actionsPadding: _actionsPadding,
          actions: [
            GlassActionGroup(
              actions: [
                ShareButton(
                  inGlassGroup: true,
                  getJson: widget.api.getJson,
                  hotComments: _hotComments,
                  content: ShareContent.validId(controller.post.id)
                      ? ShareContent.post(controller.post)
                      : null,
                ),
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
                    icon: _moreIcon,
                    onPressed: actions != null ||
                            localEnabled ||
                            controller.isPostEdited ||
                            controller.post.text.trim().isNotEmpty ||
                            collectPostSaveableMedia(controller.post).isNotEmpty
                        ? () => controller.openPostMenu(
                              actions,
                              enabled: enabled,
                              localEnabled: localEnabled,
                            )
                        : null,
                  ),
              ],
            ),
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
                onSelected: (tab) => controller.select(tab, haptic: false),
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
                        physics: const AlwaysScrollableScrollPhysics(),
                        slivers: [
                          ...DetailPostHeader(controller, _openPost)
                              .slivers(context),
                          SliverHorizontalSlide(
                            progress: controller.tabSwipeProgress,
                            activeIndex: controller.selected.index,
                            sliver: SliverMainAxisGroup(
                              slivers: interactionSlivers,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (controller.deferredTargetJump != null &&
                  controller.deferredTargetTab == controller.selected)
                DetailDeferredTargetOverlay(
                  label: strings.detailJumpToTargetComment,
                  onPressed: controller.deferredTargetJump!,
                ),
            ],
          ),
        ),
      ),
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
