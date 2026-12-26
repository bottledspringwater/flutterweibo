import 'package:material_ui/material_ui.dart';

import '../../feed/feed_data.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_theme_data.dart'
    show appCardDividerColor, appCardDividerThickness;
import '../../ui/app_ui.dart';
import '../../widgets/auto_pagination.dart';
import '../post_actions.dart';
import '../post_detail_api.dart';

import 'detail_interaction_row.dart';
import 'detail_mutations.dart';
import 'post_detail_controller.dart';

class DetailDeferredTargetOverlay extends StatelessWidget {
  const DetailDeferredTargetOverlay({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  static const _bottomPadding = EdgeInsets.only(bottom: 12);
  static const _pillKey = ValueKey('detail-jump-to-target-comment');

  @override
  Widget build(BuildContext context) => Positioned(
        left: 16,
        right: 16,
        bottom: 0,
        child: SafeArea(
          top: false,
          left: false,
          right: false,
          child: Padding(
            padding: _bottomPadding,
            child: Align(
              alignment: Alignment.bottomCenter,
              heightFactor: 1,
              widthFactor: 1,
              child: AppPillButton(
                key: _pillKey,
                compact: true,
                icon: Icons.arrow_downward_rounded,
                label: Text(label),
                onPressed: onPressed,
              ),
            ),
          ),
        ),
      );
}

class DetailNotificationHighlight extends StatelessWidget {
  const DetailNotificationHighlight({
    super.key,
    required this.notificationKey,
    required this.highlight,
    required this.showSourceLabel,
    required this.sourceLabel,
    required this.child,
  });

  final GlobalKey notificationKey;
  final bool highlight;
  final bool showSourceLabel;
  final String sourceLabel;
  final Widget child;

  static const _highlightDuration = Duration(milliseconds: 280);
  static const _labelPadding = EdgeInsets.fromLTRB(16, 8, 16, 0);

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        key: notificationKey,
        duration: appReduceMotion(context) ? Duration.zero : _highlightDuration,
        color: highlight
            ? Theme.of(context).colorScheme.primary.withValues(alpha: .16)
            : Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showSourceLabel)
              Padding(
                padding: _labelPadding,
                child: Text(
                  sourceLabel,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
            child,
          ],
        ),
      );
}

class DetailFoldedCommentsDivider extends StatelessWidget {
  const DetailFoldedCommentsDivider({
    super.key,
    required this.label,
  });

  final String label;

  static const _key = ValueKey('folded-comments-divider');
  static const _outerPadding = EdgeInsets.fromLTRB(16, 12, 16, 4);
  static const _labelPadding = EdgeInsets.symmetric(horizontal: 10);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final line = Expanded(
      child: Divider(
        height: 1,
        thickness: appCardDividerThickness,
        color: appCardDividerColor(theme),
      ),
    );
    return Padding(
      key: _key,
      padding: _outerPadding,
      child: Row(
        children: [
          line,
          Padding(
            padding: _labelPadding,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          line,
        ],
      ),
    );
  }
}

class DetailFoldedCommentsFooter extends StatelessWidget {
  const DetailFoldedCommentsFooter({
    super.key,
    required this.state,
    required this.strings,
    required this.trendsText,
    required this.onLoadFoldedComments,
  });

  final DetailEntryState state;
  final AppLocalizations strings;
  final String? trendsText;
  final VoidCallback? onLoadFoldedComments;

  static const _padding = EdgeInsets.fromLTRB(24, 0, 24, 20);
  static const _loadingKey = ValueKey('folded-comments-loading');
  static const _errorKey = ValueKey('folded-comments-error');
  static const _retryKey = ValueKey('retry-folded-comments');
  static const _loadKey = ValueKey('load-folded-comments');
  static const _emptyKey = ValueKey('folded-comments-empty');
  static const _spinner = SizedBox.square(
    dimension: 16,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
  static const _spinnerGap = SizedBox(width: 8);
  static const _buttonGap = SizedBox(height: 10);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mutedStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final Widget body;
    if (state.foldedLoading) {
      body = Row(
        key: _loadingKey,
        mainAxisSize: MainAxisSize.min,
        children: [
          _spinner,
          _spinnerGap,
          Flexible(
            child: Text(strings.detailLoadingFoldedComments, style: mutedStyle),
          ),
        ],
      );
    } else if (state.foldedError != null) {
      body = Column(
        key: _errorKey,
        mainAxisSize: MainAxisSize.min,
        children: [
          UiText(state.foldedError!,
              textAlign: TextAlign.center, style: mutedStyle),
          _buttonGap,
          AppPillButton(
            key: _retryKey,
            compact: true,
            icon: Icons.refresh_rounded,
            label: Text(strings.detailFoldedLoadFailedRetry),
            onPressed: onLoadFoldedComments,
          ),
        ],
      );
    } else if (!state.foldedChecked) {
      final status = trendsText ??
          (state.entries.isEmpty ? strings.detailPossibleFoldedComments : null);
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (status != null) ...[
            Text(status, textAlign: TextAlign.center, style: mutedStyle),
            _buttonGap,
          ],
          AppPillButton(
            key: _loadKey,
            compact: true,
            label: Text(strings.detailLoadFoldedComments),
            onPressed: onLoadFoldedComments,
          ),
        ],
      );
    } else if (state.foldedAddedCount == 0) {
      body = Text(
        trendsText ?? strings.detailNoFoldedCommentsFound,
        key: _emptyKey,
        textAlign: TextAlign.center,
        style: mutedStyle,
      );
    } else {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: _padding,
      child: Center(child: body),
    );
  }
}

const _bottomScrollSpacer = SliverSafeArea(
  top: false,
  left: false,
  right: false,
  sliver: SliverToBoxAdapter(child: SizedBox(height: 96)),
);

List<Widget> buildDetailInteractionSlivers({
  required PostDetailController controller,
  required DetailEntryState state,
  required PostActionsApi? actions,
  required String postId,
  required Future<Map<String, dynamic>> Function(Uri) getJson,
  required Future<DetailEntries> Function(
    String commentId, {
    String? authorUid,
    FeedCursor? cursor,
    DetailOrder order,
  }) fetchReplies,
  required String? focusCommentId,
  required String? focusParentCommentId,
  required DetailEntry? focusParent,
  required DetailEntry? focusComment,
  required DetailTab? notificationTab,
  required DetailEntry? notificationEntry,
  required AppLocalizations strings,
  required bool Function() isMounted,
  required ValueChanged<WeiboPost> onOpenPost,
  required ValueChanged<VoidCallback?> onDeferredTargetReady,
}) {
  final selected = controller.selected;
  final isComments = selected == DetailTab.comments;
  final isReposts = selected == DetailTab.reposts;
  final deleted = controller.deletedCommentIds.value;
  final parentId = isComments ? focusParentCommentId : null;
  final hasNotificationFocus = parentId == null &&
      notificationTab == selected &&
      notificationEntry != null &&
      (!isComments || !deleted.contains(notificationEntry.id));
  final focusedId =
      parentId ?? (hasNotificationFocus ? notificationEntry.id : null);

  DetailEntry? targetInList;
  late final List<DetailEntry> rows;
  var firstFoldedIndex = -1;
  if (!isComments && focusedId == null) {
    rows = state.entries;
  } else {
    rows = <DetailEntry>[];
    for (final entry in state.entries) {
      if (isComments && deleted.contains(entry.id)) continue;
      if (focusedId != null && entry.id == focusedId) {
        targetInList ??= entry;
        continue;
      }
      if (isComments && firstFoldedIndex == -1 && entry.folded) {
        firstFoldedIndex = rows.length;
      }
      rows.add(entry);
    }
  }

  final mutating = controller.mutating;
  final authorUid = controller.post.authorUid;
  final threadEpoch = controller.threadEpoch;
  final onDeleteEntry = actions == null
      ? null
      : (DetailEntry entry) => controller.deleteComment(actions, entry);
  final onOpenReplyComposer = actions == null
      ? null
      : (DetailEntry target) =>
          controller.replyToComment(actions, target, refreshTopList: false);
  final onRepostEntry = isReposts && actions != null && !mutating
      ? (WeiboPost post) =>
          controller.composeForPost(actions, post, repost: true)
      : null;
  final onCommentEntry = isReposts && actions != null && !mutating
      ? (WeiboPost post) =>
          controller.composeForPost(actions, post, repost: false)
      : null;
  final onReply = isComments && actions != null && !mutating
      ? (DetailEntry comment) =>
          controller.replyToComment(actions, comment, refreshTopList: false)
      : null;
  void onAutoOpen() => controller.notificationDrawerOpened = true;

  Widget buildRow(
    DetailEntry entry, {
    Key? key,
    bool preview = false,
    String? focusReplyId,
    ValueChanged<VoidCallback?>? deferredTargetReady,
    bool placeholder = false,
  }) =>
      DetailInteractionRow(
        key: key ?? ValueKey((selected, entry.id, threadEpoch)),
        postId: postId,
        postAuthorUid: authorUid,
        likedOverrides: controller.commentLikes,
        onLikeChanged: controller.commentLikeChanged,
        deletedIds: controller.deletedCommentIds,
        ownerUidListenable: controller.ownerUidListenable,
        actionsEnabledListenable: controller.actionsEnabledListenable,
        canDeleteEntry: controller.canDeleteComment,
        onDeleteEntry: onDeleteEntry,
        onOpenReplyComposer: onOpenReplyComposer,
        focusReplyFallback: focusReplyId == null ? null : focusComment,
        initialCache: controller.threadCaches[entry.id],
        countOverride: controller.replyCountOverrides[entry.id],
        onCacheUpdated: (cache) {
          if (!isMounted()) return;
          controller.threadCaches[entry.id] = cache;
          controller.replyCountOverrides[entry.id] = cache.totalCount;
        },
        onAutoOpen: onAutoOpen,
        entry: entry,
        getJson: getJson,
        comment: isComments,
        repost: isReposts,
        actionsEnabled: !mutating,
        onOpenPost: entry.post == null ? null : () => onOpenPost(entry.post!),
        onRepostEntry: onRepostEntry,
        onCommentEntry: onCommentEntry,
        onReply: onReply,
        loadReplies: isComments && !preview
            ? (cursor, order) => fetchReplies(
                  entry.id,
                  authorUid: authorUid,
                  cursor: cursor,
                  order: order,
                )
            : null,
        focusReplyId: focusReplyId,
        userScrolls: controller.userScrolls,
        onDeferredTargetReady: deferredTargetReady,
        placeholder: placeholder,
      );

  final focusedThread = parentId == null || deleted.contains(parentId)
      ? null
      : buildRow(
          targetInList ??
              focusParent ??
              DetailEntry(id: parentId, author: '', text: ''),
          key: ValueKey(('focus-thread', parentId, threadEpoch)),
          focusReplyId:
              controller.notificationDrawerOpened ? null : focusCommentId,
          deferredTargetReady: onDeferredTargetReady,
          placeholder: targetInList == null && focusParent == null,
        );
  final showFoldedPrompt = controller.hasPossibleFoldedComments(state);

  return <Widget>[
    if (focusedThread != null)
      SliverToBoxAdapter(
        child: KeyedSubtree(
          key: controller.notificationKey,
          child: focusedThread,
        ),
      ),
    if (hasNotificationFocus)
      SliverToBoxAdapter(
        child: DetailNotificationHighlight(
          notificationKey: controller.notificationKey,
          highlight: controller.highlightNotification,
          showSourceLabel: targetInList == null,
          sourceLabel: strings.detailFromNotification,
          child: buildRow(
            targetInList ?? notificationEntry,
            preview: targetInList == null,
          ),
        ),
      ),
    SliverList.builder(
      itemCount: rows.length,
      itemBuilder: (_, index) {
        final row = buildRow(rows[index]);
        if (index != firstFoldedIndex) return row;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DetailFoldedCommentsDivider(
              label: strings.detailFoldedCommentsDivider,
            ),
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
          showEnd: !(isComments && state.entries.isEmpty && showFoldedPrompt),
          error: state.error,
          diagnosticTag: state.diagnosticTag,
          onLoadMore: () => controller.loadEntries(selected),
          onRetry: () =>
              controller.loadEntries(selected, refresh: state.retryRefresh),
          endLabel: state.entries.isEmpty
              ? switch (selected) {
                  DetailTab.reposts => Copy.noRepostsYet,
                  DetailTab.comments => Copy.noCommentsYet,
                  DetailTab.likes => Copy.noLikesYet,
                }
              : Copy.youReAllCaughtUp,
        ),
      ),
    if (isComments &&
        state.attempted &&
        !state.loading &&
        !state.hasMore &&
        state.error == null &&
        (state.foldedLoading || state.foldedError != null || showFoldedPrompt))
      SliverToBoxAdapter(
        child: DetailFoldedCommentsFooter(
          state: state,
          strings: strings,
          trendsText: controller.meaningfulTrendsText(state.trendsText),
          onLoadFoldedComments: mutating ? null : controller.loadFoldedComments,
        ),
      ),
    if (controller.sortAnchorSpacer case final spacer?
        when state.loading && state.entries.isEmpty)
      SliverToBoxAdapter(child: SizedBox(height: spacer)),
    // Reserve the floating bar's height so the last row can scroll clear.
    _bottomScrollSpacer,
  ];
}
