import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import '../../widgets/auto_pagination.dart';
import '../post_detail_api.dart';
import '../reply_chain.dart';
import '../sub_comments/thread_rows.dart';

class SubCommentSheetHeader extends StatelessWidget {
  const SubCommentSheetHeader({
    super.key,
    required this.isChainView,
    required this.title,
    required this.backTooltip,
    required this.closeTooltip,
    required this.onBack,
    required this.onClose,
  });

  final bool isChainView;
  final String title;
  final String backTooltip;
  final String closeTooltip;
  final VoidCallback onBack;
  final VoidCallback onClose;

  static const _chainPadding = EdgeInsetsDirectional.only(start: 4, end: 4);
  static const _repliesPadding = EdgeInsetsDirectional.only(start: 16, end: 4);
  static const _backKey = ValueKey('sub-comment-chain-back');
  static const _closeKey = ValueKey('sub-comment-sheet-close');
  static const _backIcon = Icon(Icons.arrow_back_rounded);
  static const _closeIcon = Icon(Icons.close_rounded);

  @override
  Widget build(BuildContext context) => Padding(
        padding: isChainView ? _chainPadding : _repliesPadding,
        child: Row(
          children: [
            if (isChainView)
              IconButton(
                key: _backKey,
                icon: _backIcon,
                tooltip: backTooltip,
                onPressed: onBack,
              ),
            Expanded(
              child: Text(
                title,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(
              key: _closeKey,
              icon: _closeIcon,
              tooltip: closeTooltip,
              onPressed: onClose,
            ),
          ],
        ),
      );
}

class SubCommentInputBar extends StatelessWidget {
  const SubCommentInputBar({
    super.key,
    required this.strings,
    required this.inputController,
    required this.inputFocus,
    required this.sending,
    required this.replyTargetAuthor,
    required this.hintAuthor,
    required this.hasPhotoComposer,
    required this.onClearReplyTarget,
    required this.onOpenPhotoComposer,
    required this.onSubmit,
  });

  final AppLocalizations strings;
  final TextEditingController inputController;
  final FocusNode inputFocus;
  final bool sending;
  final String? replyTargetAuthor;
  final String hintAuthor;
  final bool hasPhotoComposer;
  final VoidCallback onClearReplyTarget;
  final VoidCallback onOpenPhotoComposer;
  final VoidCallback onSubmit;

  static const _divider = Divider(height: 1);
  static const _replyChipPadding =
      EdgeInsetsDirectional.only(start: 16, end: 16);
  static const _actionSize = Size(44, 44);
  static final _actionStyle = IconButton.styleFrom(
    minimumSize: _actionSize,
    maximumSize: _actionSize,
    shape: const CircleBorder(),
    padding: EdgeInsets.zero,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );
  static const _borderRadius =
      BorderRadius.all(Radius.circular(appComposerRadius));
  static const _paddingWithPhoto = EdgeInsetsDirectional.fromSTEB(8, 4, 8, 4);
  static const _paddingWithoutPhoto =
      EdgeInsetsDirectional.fromSTEB(16, 4, 8, 4);
  static const _photoIcon = Icon(Icons.add_photo_alternate_outlined);
  static const _inputConstraints = BoxConstraints(minHeight: 44);
  static const _inputContentPadding =
      EdgeInsets.symmetric(horizontal: 14, vertical: 10);
  static const _sendGap = SizedBox(width: 6);
  static const _sendKey = ValueKey('sub-comment-send');
  static const _sendIcon = Icon(Icons.arrow_upward_rounded, size: 22);
  static const _sendingIndicator = SizedBox.square(
    dimension: 18,
    child: CircularProgressIndicator(strokeWidth: 2),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final border = OutlineInputBorder(
      borderRadius: _borderRadius,
      borderSide: appSurfaceBorder(colors),
    );
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _divider,
          if (replyTargetAuthor case final targetAuthor?)
            Padding(
              padding: _replyChipPadding,
              child: Tooltip(
                message: MaterialLocalizations.of(context).deleteButtonTooltip,
                child: AppPillButton(
                  compact: true,
                  icon: Icons.close_rounded,
                  label: SafeEmojiText(
                    strings.replyingToTarget(targetAuthor),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: sending ? null : onClearReplyTarget,
                ),
              ),
            ),
          Padding(
            padding:
                hasPhotoComposer ? _paddingWithPhoto : _paddingWithoutPhoto,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (hasPhotoComposer)
                  IconButton(
                    style: _actionStyle,
                    icon: _photoIcon,
                    tooltip: strings.composerAddPhotos,
                    onPressed: sending ? null : onOpenPhotoComposer,
                  ),
                Expanded(
                  child: TextField(
                    controller: inputController,
                    focusNode: inputFocus,
                    enabled: !sending,
                    minLines: 1,
                    maxLines: 3,
                    textAlignVertical: TextAlignVertical.center,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => onSubmit(),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: colors.surfaceContainerLow,
                      border: border,
                      enabledBorder: border,
                      focusedBorder: border.copyWith(
                        borderSide: BorderSide(
                          color: colors.primary.withValues(alpha: .45),
                        ),
                      ),
                      disabledBorder: border,
                      hintText: strings.replyInputHint(hintAuthor),
                      isDense: true,
                      constraints: _inputConstraints,
                      contentPadding: _inputContentPadding,
                    ),
                  ),
                ),
                _sendGap,
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: inputController,
                  child: sending ? _sendingIndicator : _sendIcon,
                  builder: (context, value, icon) => IconButton.filled(
                    key: _sendKey,
                    style: _actionStyle,
                    tooltip: ui(context, Copy.send),
                    onPressed:
                        sending || value.text.trim().isEmpty ? null : onSubmit,
                    icon: icon!,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SubCommentFocusHighlight extends StatelessWidget {
  const SubCommentFocusHighlight({
    super.key,
    required this.focusKey,
    required this.highlight,
    required this.showSourceLabel,
    required this.sourceLabel,
    required this.child,
  });

  final GlobalKey focusKey;
  final bool highlight;
  final bool showSourceLabel;
  final String sourceLabel;
  final Widget child;

  static const _duration = Duration(milliseconds: 280);
  static const _labelPadding = EdgeInsetsDirectional.only(start: 16, top: 6);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedContainer(
      key: focusKey,
      duration: appReduceMotion(context) ? Duration.zero : _duration,
      color: highlight
          ? theme.colorScheme.primary.withValues(alpha: 0.16)
          : Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showSourceLabel)
            Padding(
              padding: _labelPadding,
              child: Text(sourceLabel, style: theme.textTheme.labelSmall),
            ),
          child,
        ],
      ),
    );
  }
}

class SubCommentChainScrollView extends StatelessWidget {
  const SubCommentChainScrollView({
    super.key,
    required this.chain,
    required this.cacheHasMore,
    required this.loading,
    required this.canReply,
    required this.loadError,
    required this.postAuthorUid,
    required this.strings,
    required this.buildRow,
    required this.onLoadMore,
    required this.onRetry,
  });

  final ReplyChain chain;
  final bool cacheHasMore;
  final bool loading;
  final bool canReply;
  final Object? loadError;
  final String? postAuthorUid;
  final AppLocalizations strings;
  final Widget Function(DetailEntry entry, {bool root, bool allowViewChain})
      buildRow;
  final VoidCallback onLoadMore;
  final VoidCallback onRetry;

  static const _connectorPadding = EdgeInsetsDirectional.only(start: 31);
  static const _footerPadding = EdgeInsets.fromLTRB(16, 8, 16, 16);
  static const _loadMoreKey = ValueKey('sub-comment-chain-load-more');
  static const _loadMoreSpinner = SizedBox.square(
    dimension: 14,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
  static const _loadMoreIcon = Icon(Icons.unfold_more_rounded, size: 18);
  static const _footnoteGap = SizedBox(height: 4);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final focusColor = colors.primary.withValues(alpha: 0.10);
    final connectorColor = colors.outlineVariant.withValues(alpha: 0.6);
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      key: ValueKey('sub-comment-chain-${chain.focusId}'),
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverList.builder(
          itemCount: chain.nodes.length,
          itemBuilder: (_, index) {
            final node = chain.nodes[index];
            final Widget item = switch (node) {
              LoadedReplyChainNode() => node.isFocus
                  ? ColoredBox(
                      color: focusColor,
                      child: buildRow(
                        node.entry,
                        root: node.isRoot,
                        allowViewChain: false,
                      ),
                    )
                  : buildRow(
                      node.entry,
                      root: node.isRoot,
                      allowViewChain: true,
                    ),
              MissingReplyChainNode() =>
                buildMissingChainNode(context, node, strings, postAuthorUid),
            };
            if (index == 0) return item;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: _connectorPadding,
                  child: SizedBox(
                    width: 2,
                    height: 10,
                    child: ColoredBox(color: connectorColor),
                  ),
                ),
                item,
              ],
            );
          },
        ),
        SliverSafeArea(
          top: false,
          bottom: !canReply,
          sliver: SliverToBoxAdapter(
            child: Padding(
              padding: _footerPadding,
              child: Column(
                children: [
                  if (chain.hasUnloadedAncestor && cacheHasMore)
                    TextButton.icon(
                      key: _loadMoreKey,
                      onPressed: loading ? null : onLoadMore,
                      icon: loading ? _loadMoreSpinner : _loadMoreIcon,
                      label: Text(strings.replyChainLoadMoreContext),
                    ),
                  if (loadError != null)
                    TextButton(
                      onPressed: onRetry,
                      child: const UiText(Copy.retryLoadingReplies),
                    ),
                  _footnoteGap,
                  Text(
                    strings.replyChainFootnote,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class SubCommentRepliesScrollView extends StatelessWidget {
  const SubCommentRepliesScrollView({
    super.key,
    required this.rootId,
    required this.showRoot,
    required this.count,
    required this.order,
    required this.pendingOrder,
    required this.loading,
    required this.silent,
    required this.hasMore,
    required this.loadError,
    required this.canReply,
    required this.rowsLength,
    required this.prefix,
    required this.scrollController,
    required this.buildRootRow,
    required this.buildReplyAt,
    required this.onDragStarted,
    required this.onOrderChanged,
    required this.onLoadMore,
    required this.onRetry,
  });

  final String rootId;
  final bool showRoot;
  final int count;
  final DetailOrder order;
  final DetailOrder? pendingOrder;
  final bool loading;
  final bool silent;
  final bool hasMore;
  final Object? loadError;
  final bool canReply;
  final int rowsLength;
  final int prefix;
  final ScrollController scrollController;
  final Widget Function() buildRootRow;
  final Widget Function(int index) buildReplyAt;
  final VoidCallback onDragStarted;
  final ValueChanged<DetailOrder> onOrderChanged;
  final VoidCallback onLoadMore;
  final VoidCallback onRetry;

  static const _orderRowPadding = EdgeInsetsDirectional.fromSTEB(16, 4, 8, 4);
  static const _orderProgress = LinearProgressIndicator(minHeight: 2);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final activeOrder = pendingOrder ?? order;
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth == 0 &&
            notification is ScrollStartNotification &&
            notification.dragDetails != null) {
          onDragStarted();
        }
        return false;
      },
      child: CustomScrollView(
        controller: scrollController,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        key: PageStorageKey<String>('sub-comment-sheet-$rootId'),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (showRoot) SliverToBoxAdapter(child: buildRootRow()),
          SliverToBoxAdapter(
            child: Column(
              children: [
                SizedBox(
                  height: 8,
                  width: double.infinity,
                  child: ColoredBox(
                    color:
                        colors.surfaceContainerHighest.withValues(alpha: 0.45),
                  ),
                ),
                if (count > 2)
                  Padding(
                    padding: _orderRowPadding,
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: ReplyOrderToggle(
                        order: activeOrder,
                        onChanged: (next) {
                          if (next != activeOrder) onOrderChanged(next);
                        },
                      ),
                    ),
                  ),
                if (pendingOrder != null) _orderProgress,
              ],
            ),
          ),
          if (prefix > 0)
            SliverToBoxAdapter(
              child: Column(
                children: [for (var i = 0; i < prefix; i++) buildReplyAt(i)],
              ),
            ),
          SliverList.builder(
            itemCount: rowsLength - prefix,
            itemBuilder: (_, index) => buildReplyAt(index + prefix),
          ),
          SliverSafeArea(
            top: false,
            bottom: !canReply,
            sliver: SliverToBoxAdapter(
              child: PaginationFooter(
                loading: loading && pendingOrder == null && !silent,
                hasMore: hasMore,
                error: loadError,
                onLoadMore: onLoadMore,
                onRetry: onRetry,
                endLabel: rowsLength == 0
                    ? Copy.noRepliesAvailable
                    : Copy.youReAllCaughtUp,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
