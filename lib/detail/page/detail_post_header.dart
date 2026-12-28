import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../feed/feed_data.dart';
import '../../feed/post_card.dart';
import '../../feed/post_embed_cards.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../navigation/home_board_navigation.dart' show HomeStyleTabs;
import '../../navigation/top_tab_double_tap_settings.dart';
import '../../profile/page/profile_pinned_sliver.dart'
    show PinnedBelowStatusBarSliver;
import '../../ui/app_ui.dart';
import '../../widgets/status_bar_scroll_to_top.dart';
import '../post_action_button.dart';
import '../post_detail_api.dart';
import '../sub_comment_sheet.dart';

import 'post_detail_controller.dart';

/// Uses the shared detail card so embeds, selection and metadata stay in sync.
class DetailPostHeader {
  const DetailPostHeader(this.controller, this.openPost);
  final PostDetailController controller;
  final ValueChanged<WeiboPost> openPost;

  int _count(DetailTab tab) => switch (tab) {
        DetailTab.reposts => controller.post.reposts,
        DetailTab.comments => controller.post.comments,
        DetailTab.likes => controller.post.likes,
      };

  Widget _buildTabs(BuildContext context) {
    final theme = Theme.of(context);
    final commentsState = controller.lists[DetailTab.comments]!;
    return DecoratedBox(
      key: const ValueKey('detail-tabs'),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: appCardDividerColor(theme),
            width: appCardDividerThickness,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: HomeStyleTabs<DetailTab>(
              id: 'detail',
              compact: true,
              labels: {
                for (final tab in DetailTab.values)
                  tab: resolveCopy(
                    Copy.labelWithValue,
                    AppLocalizations.of(context) ??
                        lookupAppLocalizations(Localizations.localeOf(context)),
                    [
                      ui(context, tab.label),
                      formatInteractionCount(context, _count(tab)),
                    ],
                  ),
              },
              selected: controller.selected,
              page: controller.tabSwipeProgress,
              onSelected: controller.select,
              onDoubleTapSelected: () => unawaited(performTopTabDoubleTap(
                scroll: controller.scroll,
                scrollToTop: () => scrollControllerToTop(controller.scroll),
                onRefresh: controller.refreshController.trigger,
              )),
              labelBuilder: (tab, label) => DefaultTextStyle.merge(
                style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                child: label,
              ),
            ),
          ),
          if (controller.selected == DetailTab.comments)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4, end: 8),
              child: ReplyOrderToggle(
                key: const ValueKey('detail-comment-order'),
                order: commentsState.order,
                onChanged: controller.mutating ? null : controller.changeOrder,
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> slivers(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final inputs = controller.inputs;
    return [
      if (controller.loading)
        const SliverToBoxAdapter(child: LinearProgressIndicator()),
      SliverToBoxAdapter(
        child: PostPollDetailScope(
          child: PostCard(
            post: controller.post,
            metadataFallback: inputs.initial,
            getJson: inputs.api.getJson,
            showMetrics: false,
            detailLayout: true,
            exactTimestamp: true,
            onOpenRetweet: openPost,
          ),
        ),
      ),
      if (controller.detail?.canRepost == false)
        SliverToBoxAdapter(
          child: Container(
            margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(appInputRadius),
            ),
            child: UiText(
              Copy.repostingIsUnavailableForThisPost,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
        ),
      if (controller.error ?? controller.detail?.warning case final message?)
        SliverToBoxAdapter(
            child: AppStateView(
                title: message,
                retryLabel: Copy.retry,
                onRetry: controller.mutating ? null : controller.loadPost,
                diagnosticTag: controller.error != null
                    ? controller.errorDiagnosticTag
                    : null)),
      SliverToBoxAdapter(
        child: DecoratedBox(
          key: const ValueKey('detail-section-band'),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            border: Border.symmetric(
              horizontal: BorderSide(
                color: appCardDividerColor(theme),
                width: appCardDividerThickness,
              ),
            ),
          ),
          child: const SizedBox(height: 6, width: double.infinity),
        ),
      ),
      PinnedBelowStatusBarSliver(
          topInset: 0,
          child: KeyedSubtree(
              key: controller.tabsKey, child: _buildTabs(context))),
    ];
  }
}
