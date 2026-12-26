import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/emoji/safe_emoji_text.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/identity/user_name.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/profile/people/people_models.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/widgets/auto_pagination.dart';

class ProfilePersonRow extends StatelessWidget {
  const ProfilePersonRow({
    super.key,
    required this.uid,
    required this.name,
    required this.avatar,
    required this.identity,
    required this.getJson,
    this.description,
  });

  final String uid;
  final String name;
  final String? avatar;
  final UserIdentity identity;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final bio = description;
    return AppRow(
      leading: CachedAvatar(
        url: avatar,
        child: const Icon(Icons.person_outline),
      ),
      titleWidget: UserName(name: name, identity: identity),
      subtitleWidget: bio == null || bio.isEmpty
          ? null
          : SafeEmojiText(
              bio,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ProfilePage(
            uid: uid,
            getJson: getJson,
            initialName: name,
            initialAvatar: avatar,
          ),
        ),
      ),
    );
  }
}

class CommonFollowsView extends StatelessWidget {
  const CommonFollowsView({
    super.key,
    required this.strings,
    required this.mutualSection,
    required this.knownFollowersSection,
    required this.commonLoading,
    required this.commonLoaded,
    required this.commonError,
    required this.getJson,
    required this.onRefresh,
    required this.onLoadMoreSection,
  });

  final AppLocalizations strings;
  final CommonSectionState mutualSection;
  final CommonSectionState knownFollowersSection;
  final bool commonLoading;
  final bool commonLoaded;
  final Object? commonError;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final Future<void> Function() onRefresh;
  final Future<void> Function(CommonSectionState section) onLoadMoreSection;

  @override
  Widget build(BuildContext context) {
    final hasAny = mutualSection.users.isNotEmpty ||
        knownFollowersSection.users.isNotEmpty;
    return AppRefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        key: const PageStorageKey(ProfilePeopleKind.common),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: appPagePadding(context, top: 0),
        children: [
          if (mutualSection.users.isNotEmpty)
            CommonFollowsSection(
              title: strings.commonFollowsSectionMutual,
              state: mutualSection,
              getJson: getJson,
              onLoadMore: () => onLoadMoreSection(mutualSection),
            ),
          if (mutualSection.users.isNotEmpty &&
              knownFollowersSection.users.isNotEmpty)
            const SizedBox(height: appSectionGap),
          if (knownFollowersSection.users.isNotEmpty)
            CommonFollowsSection(
              title: strings.commonFollowsSectionKnownFollowers,
              state: knownFollowersSection,
              getJson: getJson,
              onLoadMore: () => onLoadMoreSection(knownFollowersSection),
            ),
          if (commonLoading && !hasAny)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurfaceVariant
                        .withValues(alpha: 0.55),
                  ),
                ),
              ),
            )
          else if (commonError != null)
            PaginationFooter(
              loading: false,
              hasMore: false,
              error: commonError,
              onLoadMore: onRefresh,
              onRetry: onRefresh,
              endLabel: strings.commonFollowsEmpty,
            )
          else if (commonLoaded && !hasAny)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: Text(
                  strings.commonFollowsEmpty,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class CommonFollowsSection extends StatelessWidget {
  const CommonFollowsSection({
    super.key,
    required this.title,
    required this.state,
    required this.getJson,
    required this.onLoadMore,
  });

  final String title;
  final CommonSectionState state;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final total = state.total ?? state.users.length;
    final header = '$title ($total)';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSection(
          title: header,
          children: [
            for (final user in state.users.values)
              ProfilePersonRow(
                uid: user.uid,
                name: user.name,
                avatar: user.avatar,
                identity: user.identity,
                description: user.description,
                getJson: getJson,
              ),
          ],
        ),
        if (state.loadMoreError != null)
          PaginationFooter(
            loading: state.loadingMore,
            hasMore: state.hasMore,
            error: state.loadMoreError,
            onLoadMore: onLoadMore,
            onRetry: onLoadMore,
            endLabel: Copy.youReAllCaughtUp,
          )
        else if (state.hasMore)
          Center(
            child: TextButton(
              onPressed: state.loadingMore ? null : onLoadMore,
              child: state.loadingMore
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const UiText(Copy.loadMore),
            ),
          ),
      ],
    );
  }
}

class PeopleListView extends StatelessWidget {
  const PeopleListView({
    super.key,
    required this.strings,
    required this.kind,
    required this.activeKind,
    required this.list,
    required this.getJson,
    required this.onRefresh,
    required this.onLoadMore,
    required this.onRetry,
  });

  final AppLocalizations strings;
  final ProfilePeopleKind kind;
  final ProfilePeopleKind activeKind;
  final PeopleListState list;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onLoadMore;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return AppRefreshIndicator(
      onRefresh: onRefresh,
      child: AutoPagination(
        key: ValueKey(kind),
        enabled: kind == activeKind &&
            !list.loading &&
            list.error == null &&
            list.more,
        progress: list.users.length,
        onLoadMore: onLoadMore,
        child: ListView(
          key: PageStorageKey(kind),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: appPagePadding(context, top: 0),
          children: [
            if (list.users.isNotEmpty)
              AppSection(children: [
                for (final entry in list.users.entries)
                  ProfilePersonRow(
                    uid: entry.key,
                    name: entry.value.name,
                    avatar: entry.value.avatar,
                    identity: entry.value.identity,
                    getJson: getJson,
                  ),
              ]),
            PaginationFooter(
              loading: list.loading,
              hasMore: list.more,
              error: list.error,
              onLoadMore: onLoadMore,
              onRetry: onRetry,
              endLabel: list.users.isEmpty
                  ? switch (kind) {
                      ProfilePeopleKind.following => strings.noFollowingYet,
                      ProfilePeopleKind.fans => strings.noFollowersYet,
                      ProfilePeopleKind.newFollowers => strings.noNewFollowers,
                      ProfilePeopleKind.common => strings.commonFollowsEmpty,
                    }
                  : Copy.youReAllCaughtUp,
            ),
          ],
        ),
      ),
    );
  }
}
