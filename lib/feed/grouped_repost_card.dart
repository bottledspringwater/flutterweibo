import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../detail/edit_history.dart';
import '../identity/user_name.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../profile/profile_navigation.dart';
import '../reading/cached_image.dart';
import '../ui/app_ui.dart';
import 'feed_data.dart';
import 'filtered_content.dart';
import 'keyword_filters.dart';
import 'post_card.dart';

class GroupedRepostCard extends StatefulWidget {
  const GroupedRepostCard({
    super.key,
    required this.posts,
    required this.buildPost,
    required this.readingKey,
    this.onOpen,
    this.postFooter,
    this.getJson,
  });

  final List<WeiboPost> posts;
  final Widget Function(WeiboPost) buildPost;
  final Key Function(String) readingKey;
  final ValueChanged<WeiboPost>? onOpen;
  final Widget Function(BuildContext, WeiboPost)? postFooter;
  final Future<Map<String, dynamic>> Function(Uri)? getJson;

  @override
  State<GroupedRepostCard> createState() => _GroupedRepostCardState();
}

class _GroupedRepostCardState extends State<GroupedRepostCard> {
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    EditHistoryStore.instance.addListener(_editHistoryChanged);
  }

  void _editHistoryChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    EditHistoryStore.instance.removeListener(_editHistoryChanged);
    super.dispose();
  }

  Widget _reposter(BuildContext context, WeiboPost post) {
    final theme = Theme.of(context);
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    final edited = post.editCount > 0 ||
        EditHistoryStore.instance.hasLocalHistory(post.id);
    final reposterMeta = [
      if (post.rawTime.isNotEmpty)
        ui(context, formatWeiboTime(post.rawTime, parsed: post.createdAt)),
      if (edited) strings.postEdited,
    ].join(' · ');
    final open = widget.onOpen;
    final openAuthor = profileTap(context,
        uid: post.authorUid,
        name: post.author,
        avatar: post.avatarUrl,
        getJson: widget.getJson);
    return KeyedSubtree(
      key: widget.readingKey(post.id),
      child: FilteredContent(
        identity: post.id,
        match: (filters) => filters.match(post),
        child: AppPressable(
          enableFeedback: false,
          onPressed: open == null ? null : () => open(post),
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: appPageGutter, vertical: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: openAuthor,
                child: CachedAvatar(
                    url: post.avatarUrl,
                    radius: 16,
                    child: const Icon(Icons.person_outline, size: 16)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                            child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: openAuthor,
                            child: UserName(
                              name: post.author,
                              identity: post.identity,
                              style: theme.textTheme.labelLarge,
                            ),
                          ),
                        )),
                        if (reposterMeta.isNotEmpty)
                          Flexible(
                            child: Text(reposterMeta,
                                textAlign: TextAlign.end,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant)),
                          ),
                      ]),
                      if (post.text.isNotEmpty || post.isLongText)
                        PostBodyText(
                            showFullTextLink: true,
                            post: post,
                            onOpen: open == null ? null : () => open(post),
                            style: theme.textTheme.bodyMedium),
                      if (widget.postFooter case final footer?)
                        footer(context, post),
                    ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filters = KeywordFilterScope.of(context);
    final visiblePosts = filters == null
        ? widget.posts
        : widget.posts.where((post) => !filters.hides(post)).toList();
    if (visiblePosts.isEmpty && filters?.showPlaceholder == false) {
      return const SizedBox.shrink();
    }

    final strings = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final headerTextStyle =
        (theme.textTheme.labelMedium ?? const TextStyle()).copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      letterSpacing: 0,
      height: 1.25,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final first = visiblePosts.firstOrNull ?? widget.posts.first;
    final original = first.retweet!;
    final open = widget.onOpen;
    final count =
        visiblePosts.isEmpty ? widget.posts.length : visiblePosts.length;
    final content = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
            bottom: BorderSide(
                color: appCardDividerColor(theme),
                width: appCardDividerThickness)),
      ),
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  appPageGutter, 10, appPageGutter, 6),
              child: OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: 8,
                overflowSpacing: 4,
                children: [
                  Text(
                    strings.groupedRepostCount(count),
                    style: headerTextStyle.copyWith(
                        color: colors.onSurfaceVariant),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      textStyle: headerTextStyle,
                      foregroundColor: colors.primary,
                      backgroundColor: colors.primary.withValues(
                        alpha: theme.brightness == Brightness.dark ? .16 : .10,
                      ),
                      shape: const StadiumBorder(),
                      minimumSize: const Size(48, 28),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 5),
                      visualDensity: VisualDensity.standard,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () {
                      unawaited(AppHaptics.tap(context));
                      setState(() => _expanded = !_expanded);
                    },
                    child: Text(_expanded
                        ? strings.groupedRepostCollapse
                        : strings.groupedRepostExpand),
                  ),
                ],
              ),
            ),
            if (_expanded)
              for (final post in widget.posts) widget.buildPost(post)
            else ...[
              for (final post in widget.posts) _reposter(context, post),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    appPageGutter, 6, appPageGutter, 14),
                child: Material(
                  color: colors.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    side: BorderSide(
                        color: appIsAmoled(colors)
                            ? colors.outlineVariant
                            : appCardDividerColor(theme),
                        width: appDividerThickness),
                    borderRadius: BorderRadius.circular(appInnerRadius),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: PostCard(
                    post: original,
                    showBottomDivider: false,
                    showMetrics: false,
                    timelineImages: true,
                    showFullTextLink: true,
                    getJson: widget.getJson,
                    onOpen: open == null ? null : () => open(original),
                    onOpenRetweet: open,
                  ),
                ),
              ),
            ],
          ]),
    );
    if (visiblePosts.isNotEmpty) return content;
    return FilteredContent(
      identity: first.id,
      match: (filters) => filters.match(first),
      child: content,
    );
  }
}
