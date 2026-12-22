import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../detail/edit_history.dart';
import '../identity/user_name.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../profile/profile_navigation.dart';
import '../reading/cached_image.dart';
import '../ui/app_ui.dart';
import '../ui/app_theme_data.dart'
    show appCardDividerColor, appCardDividerThickness, appInputRadius;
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
                horizontal: appCardInnerHorizontal, vertical: 8),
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
                      if (post.text.isNotEmpty)
                        PostBodyText(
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
    final first = visiblePosts.firstOrNull ?? widget.posts.first;
    final original = first.retweet!;
    final open = widget.onOpen;
    final count =
        visiblePosts.isEmpty ? widget.posts.length : visiblePosts.length;
    final content = Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: AppSection(children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(
              start: appCardInnerHorizontal, end: 6),
          child: OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.end,
            spacing: 6,
            children: [
              Text(strings.groupedRepostCount(count),
                  style: theme.textTheme.labelLarge),
              TextButton(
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
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Material(
              color: theme.colorScheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                side: BorderSide(
                    color: appCardDividerColor(theme),
                    width: appCardDividerThickness),
                borderRadius: BorderRadius.circular(appInputRadius),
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
