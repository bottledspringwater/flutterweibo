import '../ui/app_ui.dart';
import '../reading/cached_image.dart';
import '../widgets/auto_pagination.dart';
import '../l10n/ui_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;

import '../feed/feed_data.dart';
import '../identity/user_identity.dart';
import '../identity/user_name.dart';
import 'profile_page.dart';

enum ProfilePeopleKind {
  following(Copy.following),
  fans(Copy.followers),
  newFollowers(Copy.newFollowers);

  const ProfilePeopleKind(this.label);
  final Copy label;
}

class ProfilePeoplePage extends StatefulWidget {
  const ProfilePeoplePage({
    super.key,
    required this.uid,
    required this.getJson,
    required this.initialKind,
    this.newFollowersBuilder,
    this.newFollowersUnread,
  });

  final String uid;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final ProfilePeopleKind initialKind;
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

class _ProfilePeoplePageState extends State<ProfilePeoplePage> {
  late var _kind = widget.initialKind;
  bool _openedNewFollowers = false;
  final _lists = {
    for (final kind in [ProfilePeopleKind.following, ProfilePeopleKind.fans])
      kind: _PeopleList(),
  };

  @override
  void initState() {
    super.initState();
    if (_kind == ProfilePeopleKind.newFollowers) {
      if (widget.newFollowersBuilder == null) {
        _kind = ProfilePeopleKind.following;
      } else {
        _openedNewFollowers = true;
      }
    }
    if (!_openedNewFollowers) _load(_kind);
  }

  Future<void> _load(ProfilePeopleKind kind, {bool refresh = false}) async {
    final list = _lists[kind]!;
    if (list.loading || (!refresh && !list.more)) return;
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
    setState(() {
      _kind = kind;
      if (kind == ProfilePeopleKind.newFollowers) _openedNewFollowers = true;
    });
    final list = _lists[kind];
    if (list == null) return;
    if (list.nextPage == 1 && list.error == null) _load(kind);
  }

  @override
  Widget build(BuildContext context) {
    final newFollowers = widget.newFollowersBuilder;
    final viewingNewFollowers = _kind == ProfilePeopleKind.newFollowers;
    return Scaffold(
      appBar: AppBar(title: const UiText(Copy.followingAndFollowers)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: AppSegmentedControl<ProfilePeopleKind>(
            segments: {
              for (final item in _lists.keys) item: ui(context, item.label),
              if (newFollowers != null)
                ProfilePeopleKind.newFollowers: ui(context, Copy.newFollowers),
            },
            value: _kind,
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
          child: IndexedStack(
            sizing: StackFit.expand,
            index: viewingNewFollowers ? 1 : 0,
            children: [
              if (viewingNewFollowers)
                const SizedBox.shrink()
              else
                _peopleList(context, _kind, _lists[_kind]!),
              if (_openedNewFollowers && newFollowers != null)
                TickerMode(
                  enabled: viewingNewFollowers,
                  child: newFollowers(context, viewingNewFollowers),
                ),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _peopleList(
          BuildContext context, ProfilePeopleKind kind, _PeopleList list) =>
      AppRefreshIndicator(
        onRefresh: () => _load(kind, refresh: true),
        child: AutoPagination(
            key: ValueKey(kind),
            enabled: !list.loading && list.error == null && list.more,
            progress: list.users.length,
            onLoadMore: () => _load(kind),
            child: ListView(
              key: PageStorageKey(kind),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                if (list.users.isNotEmpty)
                  AppSection(children: [
                    for (final entry in list.users.entries)
                      ListTile(
                        leading: CachedAvatar(
                          url: entry.value.avatar,
                          child: const Icon(Icons.person_outline),
                        ),
                        title: UserName(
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
                      ? CopyMessage(
                          Copy.emptyCategory, [ui(context, kind.label)])
                      : Copy.youReAllCaughtUp,
                ),
              ],
            )),
      );
}
