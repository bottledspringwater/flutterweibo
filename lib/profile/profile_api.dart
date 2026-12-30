import '../feed/feed_data.dart';
import '../identity/user_identity.dart';
import '../l10n/copy.dart';
import '../performance/fast_patterns.dart';
import 'api/profile_memory_cache.dart';
import 'api/profile_models.dart';
import 'api/profile_relation_parsing.dart' as relations;
import 'api/profile_section_parsing.dart';
import 'profile_sections.dart';

export 'api/profile_memory_cache.dart';
export 'api/profile_models.dart';
export 'api/profile_section_parsing.dart'
    show
        canonicalProfileFilter,
        canonicalProfileSection,
        mergeProfileSections,
        parseIpLocation,
        parseMobileProfileSections;

final RegExp _desktopTabNamePattern = RegExp(r'^[A-Za-z0-9_-]{1,80}$');
final RegExp _containerIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,300}$');
final RegExp _playlistIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,100}$');
final RegExp _mutualSectionPattern = RegExp(
  r'共同关注|同关注|in_common|same_follow|common',
  caseSensitive: false,
);
final RegExp _knownFollowersSectionPattern = RegExp(
  r'也关注|共同|followersrecomm|same_follow',
  caseSensitive: false,
);
final RegExp _squareCropPattern =
    RegExp(r'/crop\.0\.0\.640\.640\.640/', caseSensitive: false);
final RegExp _countDisplayPattern = RegExp(r'^\d+(?:\.\d+)?(?:万|亿)?$');

class ProfileApi {
  ProfileApi({required this.getJson, this.viewerUid});
  final String? viewerUid;
  final Future<Map<String, dynamic>> Function(Uri) getJson;

  Future<T> cached<T extends Object>(
          String uid, Object key, Future<T> Function() load) =>
      ProfileMemoryCache.forTarget(viewerUid, uid)?.read(key, load) ?? load();

  Future<UserProfile> fetch(String uid) =>
      cached(uid, 'profile', () => _fetch(uid));

  Future<UserProfile> _fetch(String uid) async {
    if (!isAsciiDigits(uid)) throw const FeedException(Copy.invalidUserId);
    final json = await getJson(Uri.https('m.weibo.cn',
        '/api/container/getIndex', {'type': 'uid', 'value': uid}));
    requireSuccess(json);
    final data = asMap(json['data']);
    final user = asMap(data['userInfo']);
    if ('${user['idstr'] ?? user['id'] ?? ''}' != uid ||
        user['screen_name'] is! String) {
      throw const FeedException(Copy.unableToLoadThisProfileTryAgain);
    }
    String? container;
    final tabs = asMap(data['tabsInfo'])['tabs'];
    if (tabs is List) {
      for (final raw in tabs) {
        final tab = asMap(raw);
        if (tab['tab_type'] == 'weibo' &&
            '${tab['containerid'] ?? ''}'.isNotEmpty) {
          container = '${tab['containerid']}';
          break;
        }
      }
    }
    return UserProfile(
        uid: uid,
        sections: parseMobileProfileSections(tabs),
        isFollowing: weiboFlag(user['following']),
        followMe: weiboFlag(user['follow_me']),
        name: plainText(user['screen_name'] as String),
        identity: UserIdentity.fromJson(user),
        description: plainText('${user['description'] ?? ''}'),
        ipLocation: parseIpLocation(user),
        containerId: container,
        avatar:
            imageUrl(user['avatar_hd']) ?? imageUrl(user['profile_image_url']),
        covers: _coverUrls(user['cover_image_phone']),
        followers: integer(user['followers_count']),
        followersDisplay: _countDisplay(user['followers_count']),
        following: integer(user['follow_count']),
        postsCount: integer(user['statuses_count']),
        verifiedReason: user['verified'] == true
            ? plainText('${user['verified_reason'] ?? ''}')
            : null);
  }

  Future<DesktopProfileInfo> fetchDesktop(String uid) =>
      cached(uid, 'desktop', () => _fetchDesktop(uid));

  Future<DesktopProfileInfo> _fetchDesktop(String uid) async {
    if (!isAsciiDigits(uid)) throw const FeedException(Copy.invalidUserId);
    final json = await getJson(
        Uri.https('weibo.com', '/ajax/profile/info', {'uid': uid}));
    requireSuccess(json);
    final data = asMap(json['data']);
    final user = asMap(data['user']);
    if ('${user['idstr'] ?? user['id'] ?? ''}' != uid) {
      throw const FeedException(Copy.theReturnedProfileDoesNotMatchThis);
    }
    final counter = asMap(user['status_total_counter']);
    final total =
        integer(counter['total_cnt']) ?? integer(counter['total_cnt_format']);
    final sections = <ProfileSection>[];
    final seen = <String>{};
    for (final raw
        in (data['tabList'] is List ? data['tabList'] as List : const [])) {
      final row = asMap(raw), name = asMap(raw)['name'];
      final title = row['tabName'];
      if (name is! String ||
          title is! String ||
          !_desktopTabNamePattern.hasMatch(name) ||
          plainText(title).isEmpty ||
          weiboFlag(row['hidden']) == true) continue;
      final id = canonicalProfileSection(name);
      if (seen.add(id)) {
        sections.add(
            ProfileSection(id: id, label: plainText(title), desktopName: name));
      }
    }
    return (
      engagement: total != null && total >= 0 ? total : null,
      sections: List<ProfileSection>.unmodifiable(sections),
      covers: _coverUrls(user['cover_image_phone']),
      ipLocation: parseIpLocation(user),
      isFollowing: weiboFlag(user['following']),
      followMe: weiboFlag(user['follow_me']),
    );
  }

  /// Fetches desktop extended relationship info (`followers` you follow and `friend_info`).
  Future<ProfileDetailRelation> fetchDesktopDetail(String uid) =>
      cached(uid, 'detail', () => _fetchDesktopDetail(uid));

  Future<ProfileDetailRelation> _fetchDesktopDetail(String uid) async {
    if (!isAsciiDigits(uid)) {
      throw const FeedException(Copy.invalidUserId);
    }
    final json = await getJson(
        Uri.https('weibo.com', '/ajax/profile/detail', {'uid': uid}));
    requireSuccess(json);
    final data = asMap(json['data']);
    final followers = asMap(data['followers']);
    final users = <String, ProfileRelationUser>{};
    final rawUsers = followers['users'];
    if (rawUsers is List) {
      for (final raw in rawUsers) {
        final parsed = relations.parseRelationUser(asMap(raw));
        if (parsed != null) {
          users.putIfAbsent(parsed.uid, () => parsed);
        }
      }
    }
    final list = List<ProfileRelationUser>.unmodifiable(users.values);
    final total = integer(followers['total_number']) ??
        (list.isEmpty ? null : list.length);
    return ProfileDetailRelation(
      followedByFollowing: ProfileRelationGroup(users: list, total: total),
      friendInfo: plainText('${data['friend_info'] ?? ''}').trim(),
    );
  }

  /// Fetches one page of a mobile Weibo relation container (`getIndex`).
  Future<({List<ProfileRelationUser> users, bool hasMore})>
      fetchRelationContainerPage(String containerId, int page) async {
    if (!_containerIdPattern.hasMatch(containerId) || page < 1) {
      throw const FeedException(Copy.unableToLoadUsers);
    }
    final json = await getJson(Uri.https(
        'm.weibo.cn',
        '/api/container/getIndex',
        {'containerid': containerId, 'page': '$page'}));
    requireSuccess(json);
    final data = asMap(json['data']);
    final cards = data['cards'];
    final users = <String, ProfileRelationUser>{};
    if (cards is List) {
      for (final rawCard in cards) {
        final card = asMap(rawCard);
        relations.collectRelationCardUsers(card, users);
        final group = card['card_group'];
        if (group is List) {
          for (final rawSub in group) {
            relations.collectRelationCardUsers(asMap(rawSub), users);
          }
        }
      }
    }
    final list = List<ProfileRelationUser>.unmodifiable(users.values);
    final cardlistInfo = asMap(data['cardlistInfo']);
    final nextPage = integer(cardlistInfo['page']);
    final hasMore = list.isNotEmpty &&
        ((nextPage != null && nextPage > page) ||
            cardlistInfo['since_id'] != null ||
            list.length >= 15);
    return (users: list, hasMore: hasMore);
  }

  /// Fetches preview cards of accounts both the viewer and [uid] follow.
  Future<ProfileRelationGroup> fetchMobileMutualFollowing(String uid) async {
    if (!isAsciiDigits(uid)) {
      throw const FeedException(Copy.invalidUserId);
    }
    final json = await getJson(Uri.https(
        'm.weibo.cn',
        '/api/container/getIndex',
        {'containerid': '231051_-_followers_-_$uid'}));
    requireSuccess(json);
    final data = asMap(json['data']);
    return relations.extractMobileRelationSection(
      data['cards'],
      _mutualSectionPattern,
    );
  }

  /// Fetches preview cards of viewer-followed accounts who also follow [uid].
  Future<ProfileRelationGroup> fetchMobileKnownFollowers(String uid) async {
    if (!isAsciiDigits(uid)) {
      throw const FeedException(Copy.invalidUserId);
    }
    final json = await getJson(Uri.https('m.weibo.cn',
        '/api/container/getIndex', {'containerid': '231051_-_fans_-_$uid'}));
    requireSuccess(json);
    final data = asMap(json['data']);
    return relations.extractMobileRelationSection(
      data['cards'],
      _knownFollowersSectionPattern,
    );
  }

  /// Fetches both "accounts you both follow" and "followed by people you follow".
  Future<ProfileCommonFollowsOverview> fetchCommonFollowsOverview(
    String uid, {
    ProfileDetailRelation? initialDetail,
  }) async {
    if (!isAsciiDigits(uid)) {
      throw const FeedException(Copy.invalidUserId);
    }
    Object? firstError;

    Future<ProfileDetailRelation?> loadDesktopDetail() async {
      if (initialDetail != null) return initialDetail;
      try {
        return await fetchDesktopDetail(uid);
      } catch (e) {
        if (e is FeedException &&
            (e.effectiveKind == FeedErrorKind.accountChanged ||
                e.displayMessage == Copy.yourAccountHasChanged)) rethrow;
        firstError ??= e;
        return null;
      }
    }

    Future<ProfileRelationGroup?> wrapGroup(
        Future<ProfileRelationGroup> Function() call) async {
      try {
        return await call();
      } catch (e) {
        if (stopsFetch(e)) rethrow;
        firstError ??= e;
        return null;
      }
    }

    final results = await Future.wait([
      loadDesktopDetail(),
      wrapGroup(() => fetchMobileMutualFollowing(uid)),
      wrapGroup(() => fetchMobileKnownFollowers(uid)),
    ]);

    final desktopDetail = results[0] as ProfileDetailRelation?;
    var mutual =
        results[1] as ProfileRelationGroup? ?? const ProfileRelationGroup();
    var knownFollowers =
        results[2] as ProfileRelationGroup? ?? const ProfileRelationGroup();

    if (desktopDetail == null && results[1] == null && results[2] == null) {
      if (firstError case final error?) throw error;
    }

    if (desktopDetail != null && desktopDetail.followedByFollowing.isNotEmpty) {
      knownFollowers = mergeRelationGroups(
          desktopDetail.followedByFollowing, knownFollowers);
    }

    Future<ProfileRelationGroup> hydrateMore(ProfileRelationGroup group) async {
      final cid = group.moreContainerId;
      if (cid == null) return group;
      try {
        final firstPage = await fetchRelationContainerPage(cid, 1);
        if (firstPage.users.isEmpty) return group;
        final merged = mergeRelationGroups(
          group,
          ProfileRelationGroup(
            users: firstPage.users,
            total: group.total,
            moreContainerId: cid,
            hasMore: firstPage.hasMore,
          ),
        );
        return ProfileRelationGroup(
          users: merged.users,
          total: merged.total,
          moreContainerId: cid,
          hasMore: firstPage.hasMore,
        );
      } catch (_) {
        return group;
      }
    }

    if (mutual.moreContainerId != null ||
        knownFollowers.moreContainerId != null) {
      final hydrated = await Future.wait([
        hydrateMore(mutual),
        hydrateMore(knownFollowers),
      ]);
      mutual = hydrated[0];
      knownFollowers = hydrated[1];
    }

    return ProfileCommonFollowsOverview(
      mutualFollowing: mutual,
      followedByFollowing: knownFollowers,
    );
  }

  static ProfileRelationGroup mergeRelationGroups(
    ProfileRelationGroup primary,
    ProfileRelationGroup secondary,
  ) =>
      relations.mergeRelationGroups(primary, secondary);

  /// Optional video metadata is independent of the main catalogue request.
  Future<List<ProfileSection>> fetchVideoFilters(String uid) async {
    if (!isAsciiDigits(uid)) throw const FeedException(Copy.invalidUserId);
    final response = await getJson(
        Uri.https('weibo.com', '/ajax/profile/getVideoTab', {'uid': uid}));
    requireSuccess(response);
    if (response['data'] is! Map)
      throw const FeedException(Copy.noUsableContentReturnedTryAgainLater);
    final data = asMap(response['data']);
    final filters = <ProfileSection>[];
    if (weiboFlag(data['attitude_visible']) == true)
      filters.add(const ProfileSection(
          id: 'newVideo:likes', label: '', desktopName: 'videoLikes'));
    final seen = <String>{};
    for (final raw
        in (data['playlists'] is List ? data['playlists'] as List : const [])) {
      final item = asMap(raw), cid = asMap(raw)['id_str'];
      if (cid is String &&
          _playlistIdPattern.hasMatch(cid) &&
          item['name'] is String &&
          seen.add(cid)) {
        filters.add(ProfileSection(
            id: 'newVideo:collection:$cid',
            label: plainText(item['name']),
            desktopName: 'videoCollection',
            container: cid));
      }
    }
    return List.unmodifiable(filters);
  }

  Future<int?> fetchEngagement(String uid) async =>
      (await fetchDesktop(uid)).engagement;

  // The official desktop profile consumer splits cover_image_phone on ';'.
  static List<String> _coverUrls(Object? value) {
    if (value is! String) return const [];
    return List.unmodifiable(value
        .split(';')
        .map((part) => _coverUrl(part.trim()))
        .whereType<String>()
        .toSet());
  }

  // Match PageProfileCover in the mobile website: this API variant is a
  // square crop, not the full profile background.
  static String? _coverUrl(Object? value) {
    final url = imageUrl(value);
    if (url == null) return null;
    final uri = Uri.parse(url);
    if (!uri.host.endsWith('.sinaimg.cn')) return url;
    return uri
        .replace(
            path: uri.path.replaceFirst(
          _squareCropPattern,
          '/mw690/',
        ))
        .toString();
  }

  static String? _countDisplay(Object? value) {
    final text = value?.toString().trim();
    return text != null && _countDisplayPattern.hasMatch(text) ? text : null;
  }

  Future<FeedPage> posts(String uid, String container, FeedCursor? cursor) {
    Future<FeedPage> load() async {
      final page = FeedPage.fromJson(
          await getJson(Uri.https('m.weibo.cn', '/api/container/getIndex', {
        'type': 'uid',
        'value': uid,
        'containerid': container,
        'openApp': '0',
        ...?cursor?.parameters,
      })));
      if (!page.posts.any((p) => isLikedContextLabel(p.feedContext?.label)))
        return page;
      return FeedPage(posts: [
        for (final post in page.posts)
          if (!isLikedContextLabel(post.feedContext?.label)) post
      ], next: page.next, filteredAds: page.filteredAds);
    }

    return cursor == null ? cached(uid, ('posts', container), load) : load();
  }

  /// Adapt only a matching desktop profile with an explicit posts container.
  static Map<String, dynamic>? mobileHeader(
      Map<String, dynamic> json, String uid) {
    if (weiboFlag(json['ok']) != true) return null;
    final data = asMap(json['data']), user = asMap(data['user']);
    if ('${user['idstr'] ?? user['id']}' != uid ||
        user['screen_name'] is! String ||
        (user['screen_name'] as String).trim().isEmpty) return null;
    final tabs = asMap(data['tabsInfo'])['tabs'];
    final rows = <dynamic>[
      if (tabs is List) ...tabs,
      if (data['tabList'] is List)
        for (final raw in data['tabList'] as List)
          if (const ['feed', 'weibo'].contains(asMap(raw)['name']))
            {
              ...asMap(raw),
              'tab_type': 'weibo',
              'title': asMap(raw)['tabName']
            },
    ];
    final container =
        data['statuses_containerid'] ?? user['statuses_containerid'];
    if (container != null)
      rows.add({'tab_type': 'weibo', 'containerid': container});
    if (!rows.any((raw) {
      final tab = asMap(raw);
      return tab['tab_type'] == 'weibo' &&
          '${tab['containerid'] ?? ''}'.trim().isNotEmpty;
    })) return null;
    return {
      'ok': 1,
      'data': {
        'userInfo': user,
        'tabsInfo': {'tabs': rows}
      }
    };
  }
}
