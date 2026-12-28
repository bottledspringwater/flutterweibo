import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/navigation/tab_swipe_pages.dart';
import 'package:flutterweibo/profile/people/people_list_views.dart';
import 'package:flutterweibo/profile/people/people_models.dart';
import 'package:flutterweibo/profile/people/people_parsers.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/ui/app_ui.dart';

export 'people/people_models.dart' show ProfilePeopleKind;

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

class _ProfilePeoplePageState extends State<ProfilePeoplePage> {
  late var _kind = widget.initialKind;
  final _tabPageProgress = ValueNotifier<double?>(null);
  final _lists = {
    for (final kind in [ProfilePeopleKind.following, ProfilePeopleKind.fans])
      kind: PeopleListState(),
  };

  final _mutualSection = CommonSectionState();
  final _knownFollowersSection = CommonSectionState();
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

  Future<void> _expandMore(CommonSectionState section, int request) async {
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
        setState(() => _mutualSection.apply(group, reset: true));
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
        final known = mergeDetailAndMobileKnownFollowers(
          freshDetailKnown,
          freshMobileKnown,
        );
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

  Future<void> _loadMoreCommon(CommonSectionState section) async {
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
      final json = await widget.getJson(
        Uri.https('weibo.com', '/ajax/friendships/friends', {
          'uid': widget.uid,
          'page': '$page',
          if (kind == ProfilePeopleKind.fans) ...{
            'relate': 'fans',
            'type': page == 1 ? 'all' : 'fans',
            'newFollowerCount': '0',
          },
        }),
      );
      final parsed = parsePeopleListResponse(
        json,
        page: page,
        refresh: refresh,
        existing: list.users,
      );
      if (!mounted) return;
      setState(() {
        if (refresh) list.users.clear();
        final before = list.users.length;
        list.users.addAll(parsed.users);
        list.more = list.users.length > before &&
            parsed.nextCursor != 0 &&
            parsed.nextPage > page;
        list.nextPage = parsed.nextPage;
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
      appBar: AppPageBar(title: const UiText(Copy.followingAndFollowers)),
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
                builder: (_, count, child) => AppUnreadBadge(
                    isLabelVisible: (count ?? 0) > 0, child: child),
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
              ProfilePeopleKind.common => CommonFollowsView(
                  strings: strings,
                  mutualSection: _mutualSection,
                  knownFollowersSection: _knownFollowersSection,
                  commonLoading: _commonLoading,
                  commonLoaded: _commonLoaded,
                  commonError: _commonError,
                  getJson: widget.getJson,
                  onRefresh: () => _loadCommon(refresh: true),
                  onLoadMoreSection: _loadMoreCommon,
                ),
              _ => PeopleListView(
                  strings: strings,
                  kind: kind,
                  activeKind: _kind,
                  list: _lists[kind]!,
                  getJson: widget.getJson,
                  onRefresh: () => _load(kind, refresh: true),
                  onLoadMore: () => _load(kind),
                  onRetry: () => _load(
                    kind,
                    refresh: _lists[kind]!.retryRefresh,
                  ),
                ),
            },
          ),
        ),
      ]),
    );
  }
}
