import 'dart:async';

import '../ui/app_ui.dart';
import '../navigation/tab_swipe_pages.dart';
import '../reading/cached_image.dart';
import '../widgets/auto_pagination.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;

import '../emoji/safe_emoji_text.dart';
import '../feed/feed_data.dart';
import '../identity/user_identity.dart';
import '../identity/user_name.dart';
import 'profile_api.dart';
import 'profile_page.dart';

enum ProfilePeopleKind {
  following(Copy.following),
  fans(Copy.followers),
  common(null),
  newFollowers(Copy.newFollowers);

  const ProfilePeopleKind(this.label);
  final Copy? label;
}

class ProfilePeoplePage extends StatefulWidget {
  const ProfilePeoplePage({
    super.key,
    required this.uid,
    required this.getJson,
    required this.initialKind,
    this.showCommon = false,
    this.initialRelation,
    this.cacheOwner,
    this.newFollowersBuilder,
    this.newFollowersUnread,
  });

  final String uid;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final ProfilePeopleKind initialKind;
  final bool showCommon;
  final ProfileDetailRelation? initialRelation;
  final String? cacheOwner;
  final Widget Function(BuildContext, bool active)? newFollowersBuilder;
  final ValueListenable<int?>? newFollowersUnread;

  @override
  State<ProfilePeoplePage> createState() => _ProfilePeoplePageState();
}

typedef _ProfilePerson = ({
  String name,
  String? avatar,
  UserIdentity identity,
});

class _PeopleList {
  final users = <String, _ProfilePerson>{};
  int nextPage = 1;
  bool loading = false;
  bool more = true;
  bool retryRefresh = false;
  Object? error;
}

class _CommonSectionState {
  final users = <String, ProfileRelationUser>{};
  int? total;
  String? moreContainerId;
  int nextPage = 2;
  bool hasMore = false;
  bool loadingMore = false;
  Object? loadMoreError;

  void apply(ProfileRelationGroup group, {required bool reset}) {
    if (reset) users.clear();
    for (final u in group.users) {
      users.putIfAbsent(u.uid, () => u);
    }
    total = group.total;
    moreContainerId = group.moreContainerId;
    hasMore = group.moreContainerId != null && group.hasMore;
    nextPage = 2;
    loadMoreError = null;
  }

  ProfileRelationGroup toGroup() => ProfileRelationGroup(
        users: List<ProfileRelationUser>.unmodifiable(users.values),
        total: total,
        moreContainerId: moreContainerId,
        hasMore: hasMore,
      );
}

class _ProfilePeoplePageState extends State<ProfilePeoplePage> {
  late var _kind = widget.initialKind;
  final _tabPageProgress = ValueNotifier<double?>(null);
  final _lists = {
    for (final kind in [ProfilePeopleKind.following, ProfilePeopleKind.fans])
      kind: _PeopleList(),
  };

  final _mutualSection = _CommonSectionState();
  final _knownFollowersSection = _CommonSectionState();
  int _commonRequest = 0;
  bool _commonLoaded = false;
  bool _commonLoading = false;
  Object? _commonError;

  bool get _showCommon =>
      (widget.showCommon || widget.initialKind == ProfilePeopleKind.common) &&
      widget.newFollowersBuilder == null;

  @override
  void initState() {
    super.initState();
    final cached =
        ProfileRelationCache.readCommon(widget.cacheOwner, widget.uid);
    if (cached != null) {
      _mutualSection.apply(cached.mutualFollowing, reset: true);
      _knownFollowersSection.apply(cached.followedByFollowing, reset: true);
      _commonLoaded = true;
    } else if (widget.initialRelation?.followedByFollowing
        case final initialGroup? when initialGroup.isNotEmpty) {
      _knownFollowersSection.apply(initialGroup, reset: true);
    }
    if (_kind == ProfilePeopleKind.newFollowers) {
      if (widget.newFollowersBuilder == null) {
        _kind = ProfilePeopleKind.following;
      }
    } else if (_kind == ProfilePeopleKind.common && !_showCommon) {
      _kind = ProfilePeopleKind.following;
    }
    if (_kind == ProfilePeopleKind.common) {
      if (!_commonLoaded) unawaited(_loadCommon());
    } else if (_kind != ProfilePeopleKind.newFollowers) {
      unawaited(_load(_kind));
    }
  }

  void _saveCommonCache() {
    ProfileRelationCache.writeCommon(
      widget.cacheOwner,
      widget.uid,
      ProfileCommonFollowsOverview(
        mutualFollowing: _mutualSection.toGroup(),
        followedByFollowing: _knownFollowersSection.toGroup(),
      ),
    );
  }

  Future<void> _expandMore(_CommonSectionState section, int request) async {
    final cid = section.moreContainerId;
    if (cid == null) return;
    try {
      final firstPage = await ProfileApi(getJson: widget.getJson)
          .fetchRelationContainerPage(cid, 1);
      if (!mounted || request != _commonRequest || firstPage.users.isEmpty) {
        return;
      }
      setState(() {
        final merged = ProfileApi.mergeRelationGroups(
          section.toGroup(),
          ProfileRelationGroup(
            users: firstPage.users,
            total: section.total,
            moreContainerId: cid,
            hasMore: firstPage.hasMore,
          ),
        );
        section.apply(merged, reset: true);
      });
      _saveCommonCache();
    } catch (_) {
      // Background expansion never disrupts already visible preview users.
    }
  }

  Future<void> _loadCommon({bool refresh = false}) async {
    if (_commonLoading || (!refresh && _commonLoaded)) return;
    final request = ++_commonRequest;
    final wasLoaded = _commonLoaded;
    setState(() {
      _commonLoading = true;
      _commonError = null;
      if (refresh) _commonLoaded = false;
    });
    final api = ProfileApi(getJson: widget.getJson);
    Object? firstError;
    var succeeded = 0;
    // A refresh accumulates into fresh temporary groups and commits them only
    // once, so stale cached users are never merged into new results and a
    // failed refresh never half-replaces visible sections.
    ProfileRelationGroup? freshMutual, freshDetailKnown, freshMobileKnown;

    Future<void> runDesktopDetail() async {
      if (!refresh && widget.initialRelation != null) {
        succeeded++;
        return;
      }
      try {
        final detail = await api.fetchDesktopDetail(widget.uid);
        succeeded++;
        if (!mounted || request != _commonRequest) return;
        if (refresh) {
          freshDetailKnown = detail.followedByFollowing;
          return;
        }
        if (detail.followedByFollowing.isNotEmpty) {
          setState(() {
            final merged = ProfileApi.mergeRelationGroups(
              detail.followedByFollowing,
              _knownFollowersSection.toGroup(),
            );
            _knownFollowersSection.apply(merged, reset: true);
          });
        }
      } catch (e) {
        firstError ??= e;
      }
    }

    Future<void> runMobileMutual() async {
      try {
        final group = await api.fetchMobileMutualFollowing(widget.uid);
        succeeded++;
        if (!mounted || request != _commonRequest) return;
        if (refresh) {
          freshMutual = group;
          return;
        }
        setState(() {
          _mutualSection.apply(group, reset: true);
        });
        if (group.moreContainerId != null) {
          unawaited(_expandMore(_mutualSection, request));
        }
      } catch (e) {
        firstError ??= e;
      }
    }

    Future<void> runMobileKnownFollowers() async {
      try {
        final group = await api.fetchMobileKnownFollowers(widget.uid);
        succeeded++;
        if (!mounted || request != _commonRequest) return;
        if (refresh) {
          freshMobileKnown = group;
          return;
        }
        if (group.isNotEmpty || group.moreContainerId != null) {
          setState(() {
            final base = _knownFollowersSection.toGroup();
            final merged = base.isEmpty
                ? group
                : ProfileApi.mergeRelationGroups(base, group);
            _knownFollowersSection.apply(merged, reset: true);
          });
          if (group.moreContainerId != null) {
            unawaited(_expandMore(_knownFollowersSection, request));
          }
        }
      } catch (e) {
        firstError ??= e;
      }
    }

    try {
      await Future.wait([
        runDesktopDetail(),
        runMobileMutual(),
        runMobileKnownFollowers(),
      ]);
      if (!mounted || request != _commonRequest) return;
      if (refresh && succeeded > 0) {
        final mutual = freshMutual;
        final detailKnown = freshDetailKnown;
        final mobileKnown = freshMobileKnown;
        ProfileRelationGroup? known;
        if (detailKnown != null && mobileKnown != null) {
          known = detailKnown.isEmpty
              ? mobileKnown
              : (mobileKnown.isEmpty && mobileKnown.moreContainerId == null)
                  ? detailKnown
                  : ProfileApi.mergeRelationGroups(detailKnown, mobileKnown);
        } else {
          known = detailKnown ?? mobileKnown;
        }
        setState(() {
          if (mutual != null) _mutualSection.apply(mutual, reset: true);
          if (known != null) _knownFollowersSection.apply(known, reset: true);
        });
        if (mutual?.moreContainerId != null) {
          unawaited(_expandMore(_mutualSection, request));
        }
        if (known?.moreContainerId != null) {
          unawaited(_expandMore(_knownFollowersSection, request));
        }
      }
      final hasAny = _mutualSection.users.isNotEmpty ||
          _knownFollowersSection.users.isNotEmpty;
      if (succeeded == 0 && (refresh || !hasAny) && firstError != null) {
        setState(() {
          _commonError = firstError is FeedException
              ? (firstError as FeedException).displayMessage
              : Copy.unableToLoadTryAgain;
          // Keep previously visible results usable after a failed refresh.
          if (refresh && hasAny) _commonLoaded = wasLoaded;
        });
      } else {
        setState(() => _commonLoaded = true);
        _saveCommonCache();
      }
    } finally {
      if (mounted && request == _commonRequest) {
        setState(() => _commonLoading = false);
      }
    }
  }

  Future<void> _loadMoreCommon(_CommonSectionState section) async {
    final containerId = section.moreContainerId;
    if (containerId == null || section.loadingMore || !section.hasMore) return;
    final request = _commonRequest;
    setState(() {
      section.loadingMore = true;
      section.loadMoreError = null;
    });
    try {
      final page = await ProfileApi(getJson: widget.getJson)
          .fetchRelationContainerPage(containerId, section.nextPage);
      // A refresh started meanwhile owns the section; drop this stale page.
      if (!mounted ||
          request != _commonRequest ||
          section.moreContainerId != containerId) {
        return;
      }
      setState(() {
        final before = section.users.length;
        for (final user in page.users) {
          section.users.putIfAbsent(user.uid, () => user);
        }
        section.hasMore = page.hasMore && section.users.length > before;
        section.nextPage++;
      });
      _saveCommonCache();
    } catch (error) {
      // Allow retrying on user tap without dropping already loaded entries.
      if (mounted &&
          request == _commonRequest &&
          section.moreContainerId == containerId) {
        setState(() {
          section.loadMoreError = error is FeedException
              ? error.displayMessage
              : Copy.unableToLoadTryAgain;
        });
      }
    } finally {
      if (mounted) setState(() => section.loadingMore = false);
    }
  }

  Future<void> _load(ProfilePeopleKind kind, {bool refresh = false}) async {
    final list = _lists[kind];
    if (list == null || list.loading || (!refresh && !list.more)) return;
    final page = refresh ? 1 : list.nextPage;
    setState(() {
      list.loading = true;
      list.error = null;
      list.retryRefresh = refresh;
    });
    try {
      final json = await widget
          .getJson(Uri.https('weibo.com', '/ajax/friendships/friends', {
        'uid': widget.uid,
        'page': '$page',
        if (kind == ProfilePeopleKind.fans) ...{
          'relate': 'fans',
          'type': page == 1 ? 'all' : 'fans',
          'newFollowerCount': '0',
        },
      }));
      requireSuccess(json);
      final rows = json['users'];
      if (rows is! List) throw const FeedException(Copy.unableToLoadUsers);
      final users = <String, _ProfilePerson>{};
      for (final raw in rows) {
        final user = asMap(raw);
        final uid = '${user['idstr'] ?? user['id'] ?? ''}';
        final name = user['screen_name'];
        if (RegExp(r'^[1-9]\d*$').hasMatch(uid) && name is String) {
          users[uid] = (
            name: plainText(name),
            avatar: imageUrl(user['avatar_hd']) ??
                imageUrl(user['profile_image_url']),
            identity: UserIdentity.fromJson(user).supplementFrom(
                users[uid]?.identity ??
                    (refresh ? null : list.users[uid]?.identity)),
          );
        }
      }
      if (rows.isNotEmpty && users.isEmpty) {
        throw const FeedException(Copy.unableToReadUserDetails);
      }
      if (!mounted) return;
      setState(() {
        if (refresh) list.users.clear();
        final before = list.users.length;
        list.users.addAll(users);
        final next = integer(json['next_page']) ?? page + 1;
        list.more = list.users.length > before &&
            integer(json['next_cursor']) != 0 &&
            next > page;
        list.nextPage = next;
      });
    } catch (error) {
      if (mounted) {
        setState(() => list.error = error is FeedException
            ? error.displayMessage
            : Copy.unableToLoadTryAgain);
      }
    } finally {
      if (mounted) setState(() => list.loading = false);
    }
  }

  void _select(ProfilePeopleKind kind) {
    if (kind == _kind) return;
    setState(() => _kind = kind);
    if (kind == ProfilePeopleKind.common) {
      if (!_commonLoaded && _commonError == null) _loadCommon();
      return;
    }
    final list = _lists[kind];
    if (list == null) return;
    if (list.nextPage == 1 && list.error == null) _load(kind);
  }

  @override
  void dispose() {
    _tabPageProgress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final newFollowers = widget.newFollowersBuilder;
    final segments = {
      for (final item in _lists.keys) item: ui(context, item.label!),
      if (_showCommon) ProfilePeopleKind.common: strings.commonFollowsTab,
      if (newFollowers != null)
        ProfilePeopleKind.newFollowers: ui(context, Copy.newFollowers),
    };
    return Scaffold(
      appBar: AppBar(title: const UiText(Copy.followingAndFollowers)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: AppSegmentedControl<ProfilePeopleKind>(
            segments: segments,
            value: _kind,
            page: _tabPageProgress,
            onChanged: _select,
            labelBuilder: (kind, label) {
              final unread = widget.newFollowersUnread;
              if (kind != ProfilePeopleKind.newFollowers || unread == null) {
                return label;
              }
              return ValueListenableBuilder(
                valueListenable: unread,
                child: label,
                builder: (_, count, child) =>
                    Badge(isLabelVisible: (count ?? 0) > 0, child: child),
              );
            },
          ),
        ),
        Expanded(
          child: SwipeableTabPages<ProfilePeopleKind>(
            tabs: segments.keys.toList(),
            selected: _kind,
            onSelected: _select,
            pageProgress: _tabPageProgress,
            pageBuilder: (context, kind) => switch (kind) {
              ProfilePeopleKind.newFollowers =>
                newFollowers!(context, _kind == kind),
              ProfilePeopleKind.common => _commonFollowsView(context, strings),
              _ => _peopleList(context, strings, kind, _lists[kind]!),
            },
          ),
        ),
      ]),
    );
  }

  Widget _commonFollowsView(BuildContext context, AppLocalizations strings) {
    final hasAny = _mutualSection.users.isNotEmpty ||
        _knownFollowersSection.users.isNotEmpty;
    return AppRefreshIndicator(
      onRefresh: () => _loadCommon(refresh: true),
      child: ListView(
        key: const PageStorageKey(ProfilePeopleKind.common),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: appPagePadding(context, top: 0),
        children: [
          if (_mutualSection.users.isNotEmpty)
            _commonSection(
              context,
              title: strings.commonFollowsSectionMutual,
              state: _mutualSection,
            ),
          if (_mutualSection.users.isNotEmpty &&
              _knownFollowersSection.users.isNotEmpty)
            const SizedBox(height: appSectionGap),
          if (_knownFollowersSection.users.isNotEmpty)
            _commonSection(
              context,
              title: strings.commonFollowsSectionKnownFollowers,
              state: _knownFollowersSection,
            ),
          if (_commonLoading && !hasAny)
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
          else if (_commonError != null)
            PaginationFooter(
              loading: false,
              hasMore: false,
              error: _commonError,
              onLoadMore: () => _loadCommon(refresh: true),
              onRetry: () => _loadCommon(refresh: true),
              endLabel: strings.commonFollowsEmpty,
            )
          else if (_commonLoaded && !hasAny)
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

  Widget _commonSection(
    BuildContext context, {
    required String title,
    required _CommonSectionState state,
  }) {
    final total = state.total ?? state.users.length;
    final header = '$title ($total)';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSection(
          title: header,
          children: [
            for (final user in state.users.values)
              AppRow(
                leading: CachedAvatar(
                  url: user.avatar,
                  child: const Icon(Icons.person_outline),
                ),
                titleWidget: UserName(name: user.name, identity: user.identity),
                subtitleWidget: user.description.isEmpty
                    ? null
                    : SafeEmojiText(
                        user.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => ProfilePage(
                      uid: user.uid,
                      getJson: widget.getJson,
                      initialName: user.name,
                      initialAvatar: user.avatar,
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (state.loadMoreError != null)
          PaginationFooter(
            loading: state.loadingMore,
            hasMore: state.hasMore,
            error: state.loadMoreError,
            onLoadMore: () => _loadMoreCommon(state),
            onRetry: () => _loadMoreCommon(state),
            endLabel: Copy.youReAllCaughtUp,
          )
        else if (state.hasMore)
          Center(
            child: TextButton(
              onPressed:
                  state.loadingMore ? null : () => _loadMoreCommon(state),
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

  Widget _peopleList(
    BuildContext context,
    AppLocalizations strings,
    ProfilePeopleKind kind,
    _PeopleList list,
  ) =>
      AppRefreshIndicator(
        onRefresh: () => _load(kind, refresh: true),
        child: AutoPagination(
            key: ValueKey(kind),
            enabled: kind == _kind &&
                !list.loading &&
                list.error == null &&
                list.more,
            progress: list.users.length,
            onLoadMore: () => _load(kind),
            child: ListView(
              key: PageStorageKey(kind),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: appPagePadding(context, top: 0),
              children: [
                if (list.users.isNotEmpty)
                  AppSection(children: [
                    for (final entry in list.users.entries)
                      AppRow(
                        leading: CachedAvatar(
                          url: entry.value.avatar,
                          child: const Icon(Icons.person_outline),
                        ),
                        titleWidget: UserName(
                            name: entry.value.name,
                            identity: entry.value.identity),
                        onTap: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                              builder: (_) => ProfilePage(
                                    uid: entry.key,
                                    getJson: widget.getJson,
                                    initialName: entry.value.name,
                                    initialAvatar: entry.value.avatar,
                                  )),
                        ),
                      ),
                  ]),
                PaginationFooter(
                  loading: list.loading,
                  hasMore: list.more,
                  error: list.error,
                  onLoadMore: () => _load(kind),
                  onRetry: () => _load(kind, refresh: list.retryRefresh),
                  endLabel: list.users.isEmpty
                      ? switch (kind) {
                          ProfilePeopleKind.following => strings.noFollowingYet,
                          ProfilePeopleKind.fans => strings.noFollowersYet,
                          ProfilePeopleKind.newFollowers =>
                            strings.noNewFollowers,
                          ProfilePeopleKind.common =>
                            strings.commonFollowsEmpty,
                        }
                      : Copy.youReAllCaughtUp,
                ),
              ],
            )),
      );
}
