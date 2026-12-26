import 'dart:async';

import '../../reading/cached_image.dart';
import '../../widgets/auto_pagination.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import '../../ui/app_theme_data.dart' show appCapsuleRadius, appInputRadius;
import 'package:material_ui/material_ui.dart';
import '../../emoji/safe_emoji_text.dart';
import '../../feed/post_card.dart';
import '../../identity/user_name.dart';
import '../search_api.dart';
import '../search_controller.dart';
import 'collapsible_wrap.dart';
import 'search_page_actions.dart';
import 'search_page_base.dart';

final numericUidPattern = RegExp(r'^\d{5,15}$');

mixin SearchPageResults on SearchPageStateBase, SearchPageActions {
  void setRecentOverflow(bool overflows) {
    if (!mounted) return;
    if (recentOverflows == overflows && (overflows || !recentExpanded)) {
      return;
    }
    setState(() {
      recentOverflows = overflows;
      if (!overflows) recentExpanded = false;
    });
  }

  Widget recentSearches(BuildContext context) {
    final strings = l10n(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(appPageGutter, 4, appPageGutter, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.searchRecent,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              if (recentOverflows) ...[
                Semantics(
                  expanded: recentExpanded,
                  child: AppPillButton(
                    key: const ValueKey('search-recent-toggle'),
                    icon:
                        recentExpanded ? Icons.expand_less : Icons.expand_more,
                    label: Text(recentExpanded
                        ? strings.searchCollapseRecent
                        : strings.searchExpandRecent),
                    onPressed: () {
                      setState(() => recentExpanded = !recentExpanded);
                    },
                  ),
                ),
                const SizedBox(width: 8),
              ],
              AppPillButton(
                  destructive: true,
                  onPressed: confirmClearRecent,
                  label: Text(strings.clear)),
            ],
          ),
          const SizedBox(height: 4),
          AnimatedSize(
            duration: appReduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: CollapsibleWrap(
              key: const ValueKey('search-recent-wrap'),
              spacing: 8,
              runSpacing: 6,
              collapseRuns: 2,
              expanded: recentExpanded,
              textDirection: Directionality.of(context),
              onOverflowChanged: setRecentOverflow,
              children: [
                for (final term in recentTerms)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(appCapsuleRadius),
                      border: Border.fromBorderSide(
                          appSurfaceBorder(theme.colorScheme)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: AppPillButton(
                            showBorder: false,
                            label: SafeEmojiText(term,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            onPressed: () => submitKeyword(term),
                          ),
                        ),
                        iconAction(
                          tooltip: strings.searchRemoveRecent(term),
                          onPressed: () => editRecent(
                              (store, uid) => store.remove(uid, term)),
                          icon: const Icon(Icons.close, size: 16),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget suggestionList(BuildContext context) {
    final suggestions = suggestionData;
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      controller: suggestionScroll,
      padding: EdgeInsets.only(top: 4, bottom: bottomPadding(context)),
      itemCount: suggestions.users.length + suggestions.keywords.length,
      itemBuilder: (context, index) {
        if (index < suggestions.users.length) {
          final user = suggestions.users[index];
          return userRow(user, onTap: () {
            if (!suggestionsVisible || !identical(suggestions, suggestionData))
              return;
            FocusScope.of(context).unfocus();
            unawaited(openUser(user.uid));
          });
        }
        final keyword = suggestions.keywords[index - suggestions.users.length];
        return AppRow(
          padding: const EdgeInsets.symmetric(
              horizontal: appPageGutter, vertical: 8),
          icon: Icons.search,
          title: keyword,
          onTap: () {
            if (suggestionsVisible && identical(suggestions, suggestionData)) {
              submitKeyword(keyword);
            }
          },
        );
      },
    );
  }

  Widget userRow(SearchUser user, {required VoidCallback onTap}) {
    final theme = Theme.of(context);
    return AppRow(
      padding:
          const EdgeInsets.symmetric(horizontal: appPageGutter, vertical: 8),
      onTap: onTap,
      leading: CachedAvatar(url: user.avatar),
      titleWidget: UserName(name: user.name, identity: user.identity),
      subtitleWidget: SafeEmojiText(
        user.description.isEmpty ? 'UID ${user.uid}' : user.description,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }

  Widget relatedUsers(List<SearchUser> users) {
    final theme = Theme.of(context);
    final labelHeight = MediaQuery.textScalerOf(context)
        .scale(theme.textTheme.labelMedium?.fontSize ?? 12);
    return SizedBox(
      height: 66 + labelHeight * 1.3,
      child: ListView.separated(
        key: const ValueKey('search-related-users'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: appPageGutter),
        itemCount: users.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final user = users[index];
          return Semantics(
            button: true,
            child: AppPressable(
              onPressed: () => openUser(user.uid),
              borderRadius: BorderRadius.circular(appInputRadius),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: SizedBox(
                  width: 64 + labelHeight,
                  child: Column(
                    spacing: 4,
                    children: [
                      CachedAvatar(url: user.avatar, radius: 22),
                      SafeEmojiText(user.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget uidLookupCard(BuildContext context, String uid) {
    final strings = l10n(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(appPageGutter, 0, appPageGutter, 12),
      child: AppSection(
        children: [
          AppRow(
            key: ValueKey('search-uid-lookup-$uid'),
            icon: Icons.person_search_rounded,
            title: strings.searchLookupByUidTitle(uid),
            onTap: () => openUser(uid),
          ),
        ],
      ),
    );
  }

  Widget resultsFor(SearchKind kind) {
    final state = search.states[kind]!;
    final query = search.queryFor(kind);
    final trimmedQuery = query.trim();
    final count = switch (kind) {
      SearchKind.users => state.users.length,
      SearchKind.topics ||
      SearchKind.superTopics =>
        state.topics.length + state.posts.length,
      _ => state.posts.length,
    };
    final isCurrent = kind == search.kind;
    final showRecent = recentVisible && isCurrent;
    final uidLookup =
        kind == SearchKind.posts && numericUidPattern.hasMatch(trimmedQuery)
            ? trimmedQuery
            : null;
    final showRelated = kind == SearchKind.posts && state.users.isNotEmpty;
    return AppRefreshIndicator(
        controller: resultRefresh(kind),
        attachToSlot: false,
        onRefresh: search.refresh,
        child: AutoPagination(
            enabled: !suggestionsVisible &&
                isCurrent &&
                state.attempted &&
                !state.loading &&
                state.error == null &&
                state.hasMore,
            progress: (state, state.filterTime, state.page),
            onLoadMore: search.loadMore,
            child: ListView.builder(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                controller: resultScroll(kind),
                key: kind == SearchKind.history
                    ? ValueKey((kind, query, search.advancedFilter))
                    : PageStorageKey((kind, query, search.advancedFilter)),
                physics: const AlwaysScrollableScrollPhysics(),
                padding:
                    EdgeInsets.only(top: 12, bottom: bottomPadding(context)),
                itemCount: count +
                    1 +
                    (showRecent ? 1 : 0) +
                    (uidLookup != null ? 1 : 0) +
                    (showRelated ? 1 : 0),
                itemBuilder: (context, index) {
                  if (showRecent) {
                    if (index == 0) return recentSearches(context);
                    index--;
                  }
                  if (uidLookup != null) {
                    if (index == 0) return uidLookupCard(context, uidLookup);
                    index--;
                  }
                  if (showRelated) {
                    if (index == 0) return relatedUsers(state.users);
                    index--;
                  }
                  if (index == count) return resultsFooter(kind, state, count);
                  if (kind == SearchKind.users) {
                    final user = state.users[index];
                    return userRow(user, onTap: () => openUser(user.uid));
                  }
                  if (kind.showsTopics && index < state.topics.length) {
                    final topic = state.topics[index];
                    return AppRow(
                      padding: const EdgeInsets.symmetric(
                          horizontal: appPageGutter, vertical: 8),
                      leading: CachedAvatar(
                          url: topic.avatar,
                          child: const Icon(Icons.forum_outlined)),
                      title: topic.name,
                      subtitle:
                          topic.description.isEmpty ? null : topic.description,
                      onTap: kind == SearchKind.topics
                          ? () => searchHotWord(topic.name)
                          : widget.onOpenSuperTopic == null
                              ? null
                              : () => openSuperTopic(topic.id),
                    );
                  }
                  final post = state.posts[index - state.topics.length];
                  return PostCard(
                      post: post,
                      getJson: widget.api.getJson,
                      onOpen: () => openPost(post),
                      onOpenRetweet: openPost);
                })));
  }

  Widget resultsFooter(SearchKind kind, SearchState state, int count) {
    if (kind != SearchKind.history &&
        !state.attempted &&
        !state.loading &&
        state.error == null) {
      return const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: UiText(Copy.enterASearchTerm)));
    }
    return PaginationFooter(
      loading: state.loading,
      hasMore: state.hasMore,
      error: state.error?.displayMessage,
      diagnosticTag: state.error?.diagnosticTag,
      onLoadMore: search.loadMore,
      onRetry: search.retry,
      endLabel: count == 0 ? Copy.noResultsFound : Copy.youReAllCaughtUp,
      actions: [
        if (state.error?.needsSession == true && widget.onOpenSession != null)
          AppPillButton(
              onPressed: openLogin, label: const UiText(Copy.logInOrVerify))
      ],
    );
  }
}
