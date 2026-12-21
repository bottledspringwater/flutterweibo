import 'package:clock/clock.dart';

import '../l10n/copy.dart';
import '../identity/user_identity.dart';
import 'profile_sections.dart';
import '../feed/feed_data.dart';

class UserProfile {
  const UserProfile(
      {required this.uid,
      required this.name,
      required this.description,
      required this.containerId,
      this.avatar,
      this.covers = const [],
      this.followers,
      this.followersDisplay,
      this.following,
      this.postsCount,
      this.verifiedReason,
      this.ipLocation = '',
      this.identity = const UserIdentity(),
      this.isFollowing,
      this.followMe,
      this.sections = const []});
  final String uid, name, description, ipLocation;
  final UserIdentity identity;
  final String? containerId, avatar, verifiedReason;
  final List<String> covers;
  String? get cover => covers.firstOrNull;
  final int? followers, following, postsCount;
  final String? followersDisplay;
  final bool? isFollowing;
  final bool? followMe;
  final List<ProfileSection> sections;

  bool get isMutualFollow => isFollowing == true && followMe == true;
  bool get followsMeOnly => isFollowing == false && followMe == true;
}

class ProfileRelationUser {
  const ProfileRelationUser({
    required this.uid,
    required this.name,
    this.avatar,
    this.description = '',
    this.identity = const UserIdentity(),
  });

  final String uid;
  final String name;
  final String? avatar;
  final String description;
  final UserIdentity identity;
}

class ProfileRelationGroup {
  const ProfileRelationGroup({
    this.users = const [],
    this.total,
    this.moreContainerId,
    this.hasMore = false,
  });

  final List<ProfileRelationUser> users;
  final int? total;
  final String? moreContainerId;
  final bool hasMore;

  bool get isEmpty => users.isEmpty;
  bool get isNotEmpty => users.isNotEmpty;
}

class ProfileDetailRelation {
  const ProfileDetailRelation({
    this.followedByFollowing = const ProfileRelationGroup(),
    this.friendInfo = '',
  });

  final ProfileRelationGroup followedByFollowing;
  final String friendInfo;

  bool get hasSummary =>
      followedByFollowing.isNotEmpty || friendInfo.isNotEmpty;
}

class ProfileCommonFollowsOverview {
  const ProfileCommonFollowsOverview({
    this.mutualFollowing = const ProfileRelationGroup(),
    this.followedByFollowing = const ProfileRelationGroup(),
  });

  final ProfileRelationGroup mutualFollowing;
  final ProfileRelationGroup followedByFollowing;

  bool get isEmpty => mutualFollowing.isEmpty && followedByFollowing.isEmpty;
}

/// Short-lived in-memory cache for profile mutual/common relationship summaries
/// and lists, keyed by `(ownerUid, targetUid)` so sessions stay isolated.
abstract final class ProfileRelationCache {
  static ProfileDetailRelation? readDetail(
          String? ownerUid, String targetUid) =>
      ProfileMemoryCache.forTarget(ownerUid, targetUid)?._values['detail']
          as ProfileDetailRelation?;

  static void writeDetail(
      String? ownerUid, String targetUid, ProfileDetailRelation value) {
    ProfileMemoryCache.forTarget(ownerUid, targetUid)?._values['detail'] =
        value;
  }

  static ProfileCommonFollowsOverview? readCommon(
          String? ownerUid, String targetUid) =>
      ProfileMemoryCache.forTarget(ownerUid, targetUid)?._values['common']
          as ProfileCommonFollowsOverview?;

  static void writeCommon(
      String? ownerUid, String targetUid, ProfileCommonFollowsOverview value) {
    ProfileMemoryCache.forTarget(ownerUid, targetUid)?._values['common'] =
        value;
  }

  static void clear() => ProfileMemoryCache.clear();
}

/// Entries expire together. Removing an entry also detaches in-flight writes.
class ProfileMemoryCache {
  ProfileMemoryCache._() : created = clock.now();
  static const ttl = Duration(minutes: 3);
  static final _entries = <(String, String), ProfileMemoryCache>{};
  final DateTime created;
  final _values = <Object, Object>{};

  static ProfileMemoryCache? forTarget(String? viewer, String uid) {
    if (viewer == null || viewer.isEmpty) return null;
    final key = (viewer, uid);
    var entry = _entries.remove(key);
    final age = entry == null ? null : clock.now().difference(entry.created);
    if (age == null || age.isNegative || age >= ttl)
      entry = ProfileMemoryCache._();
    if (_entries.length >= 30) _entries.remove(_entries.keys.first);
    return _entries[key] = entry!;
  }

  static void invalidate(String? viewer, [String? uid]) {
    if (viewer == null) return;
    _entries.removeWhere(
        (key, _) => key.$1 == viewer && (uid == null || key.$2 == uid));
  }

  static void clear() {
    _entries.clear();
  }

  Future<T> read<T extends Object>(
      Object key, Future<T> Function() load) async {
    final hit = _values[key];
    if (hit != null) return hit as T;
    final value = await load();
    _values[key] = value;
    return value;
  }
}

typedef DesktopProfileInfo = ({
  int? engagement,
  List<ProfileSection> sections,
  List<String> covers,
  String ipLocation,
  bool? isFollowing,
  bool? followMe,
});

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
    if (!RegExp(r'^\d+$').hasMatch(uid))
      throw const FeedException(Copy.invalidUserId);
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
    if (!RegExp(r'^\d+$').hasMatch(uid))
      throw const FeedException(Copy.invalidUserId);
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
          !RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(name) ||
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
    if (!RegExp(r'^\d+$').hasMatch(uid)) {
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
        final parsed = _parseRelationUser(asMap(raw));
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
    if (!RegExp(r'^[A-Za-z0-9_-]{1,300}$').hasMatch(containerId) || page < 1) {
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
        _collectCardUsers(card, users);
        final group = card['card_group'];
        if (group is List) {
          for (final rawSub in group) {
            _collectCardUsers(asMap(rawSub), users);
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
    if (!RegExp(r'^\d+$').hasMatch(uid)) {
      throw const FeedException(Copy.invalidUserId);
    }
    final json = await getJson(Uri.https(
        'm.weibo.cn',
        '/api/container/getIndex',
        {'containerid': '231051_-_followers_-_$uid'}));
    requireSuccess(json);
    final data = asMap(json['data']);
    return _extractMobileRelationSection(
      data['cards'],
      RegExp(r'共同关注|同关注|in_common|same_follow|common', caseSensitive: false),
    );
  }

  /// Fetches preview cards of viewer-followed accounts who also follow [uid].
  Future<ProfileRelationGroup> fetchMobileKnownFollowers(String uid) async {
    if (!RegExp(r'^\d+$').hasMatch(uid)) {
      throw const FeedException(Copy.invalidUserId);
    }
    final json = await getJson(Uri.https('m.weibo.cn',
        '/api/container/getIndex', {'containerid': '231051_-_fans_-_$uid'}));
    requireSuccess(json);
    final data = asMap(json['data']);
    return _extractMobileRelationSection(
      data['cards'],
      RegExp(r'也关注|共同|followersrecomm|same_follow', caseSensitive: false),
    );
  }

  /// Fetches both "accounts you both follow" and "followed by people you follow".
  Future<ProfileCommonFollowsOverview> fetchCommonFollowsOverview(
    String uid, {
    ProfileDetailRelation? initialDetail,
  }) async {
    if (!RegExp(r'^\d+$').hasMatch(uid)) {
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

  static ProfileRelationUser? _parseRelationUser(Map<String, dynamic> raw) {
    final uid = '${raw['idstr'] ?? raw['id'] ?? ''}'.trim();
    final name = raw['screen_name'];
    if (!RegExp(r'^[1-9]\d*$').hasMatch(uid) || name is! String) return null;
    final cleanName = plainText(name).trim();
    if (cleanName.isEmpty) return null;
    final desc = raw['verified'] == true &&
            '${raw['verified_reason'] ?? ''}'.trim().isNotEmpty
        ? plainText('${raw['verified_reason']}')
        : plainText('${raw['description'] ?? ''}');
    return ProfileRelationUser(
      uid: uid,
      name: cleanName,
      avatar: imageUrl(raw['avatar_hd']) ??
          imageUrl(raw['avatar_large']) ??
          imageUrl(raw['profile_image_url']),
      description: desc.trim(),
      identity: UserIdentity.fromJson(raw),
    );
  }

  static void _collectCardUsers(
    Map<String, dynamic> card,
    Map<String, ProfileRelationUser> out,
  ) {
    final userMap = asMap(card['user']);
    if (userMap.isEmpty) return;
    final parsed = _parseRelationUser(userMap);
    if (parsed != null) {
      out.putIfAbsent(parsed.uid, () => parsed);
    }
  }

  static String? _extractContainerIdFromScheme(Object? scheme) {
    if (scheme is! String || scheme.trim().isEmpty) return null;
    final uri = Uri.tryParse(scheme.trim());
    String? paramContainer;
    try {
      paramContainer = uri?.queryParameters['containerid'];
    } on FormatException {
      paramContainer = null;
    } on ArgumentError {
      paramContainer = null;
    }
    final raw = paramContainer ??
        RegExp(r'containerid=([A-Za-z0-9_-]{1,300})')
            .firstMatch(scheme)
            ?.group(1);
    if (raw == null || !RegExp(r'^[A-Za-z0-9_-]{1,300}$').hasMatch(raw)) {
      return null;
    }
    return raw;
  }

  static int? _extractTitleCount(String text) {
    final match = RegExp(r'(\d+)').firstMatch(text);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  static ProfileRelationGroup _extractMobileRelationSection(
    Object? rawCards,
    RegExp sectionPattern,
  ) {
    if (rawCards is! List) return const ProfileRelationGroup();
    final users = <String, ProfileRelationUser>{};
    int? total;
    String? moreContainerId;

    for (final rawCard in rawCards) {
      final card = asMap(rawCard);
      final title = plainText('${card['title'] ?? ''}');
      final desc = plainText('${card['desc'] ?? ''}');
      final itemId = '${card['itemid'] ?? ''}';
      final group = card['card_group'];
      final subMatches = group is List &&
          group.any((sub) {
            final row = asMap(sub);
            final subTitle = plainText('${row['title'] ?? ''}');
            final subDesc = plainText('${row['desc'] ?? ''}');
            return sectionPattern.hasMatch(subTitle) ||
                sectionPattern.hasMatch(subDesc);
          });
      if (!sectionPattern.hasMatch(title) &&
          !sectionPattern.hasMatch(desc) &&
          !sectionPattern.hasMatch(itemId) &&
          !subMatches) {
        continue;
      }
      total ??= _extractTitleCount(title) ?? _extractTitleCount(desc);
      moreContainerId ??= _extractContainerIdFromScheme(card['scheme']);
      _collectCardUsers(card, users);
      if (group is List) {
        for (final rawSub in group) {
          final sub = asMap(rawSub);
          _collectCardUsers(sub, users);
          final subTitle = plainText('${sub['title'] ?? ''}');
          final subDesc = plainText('${sub['desc'] ?? ''}');
          total ??= _extractTitleCount(subTitle) ?? _extractTitleCount(subDesc);
          if (sub['user'] == null) {
            moreContainerId ??= _extractContainerIdFromScheme(sub['scheme']);
          }
        }
      }
    }
    final list = List<ProfileRelationUser>.unmodifiable(users.values);
    return ProfileRelationGroup(
      users: list,
      total: total ?? (list.isEmpty ? null : list.length),
      moreContainerId: moreContainerId,
    );
  }

  static ProfileRelationGroup mergeRelationGroups(
    ProfileRelationGroup primary,
    ProfileRelationGroup secondary,
  ) {
    final users = <String, ProfileRelationUser>{
      for (final u in primary.users) u.uid: u,
      for (final u in secondary.users) u.uid: u,
    };
    final list = List<ProfileRelationUser>.unmodifiable(users.values);
    int? total = primary.total;
    if (secondary.total != null &&
        (total == null || secondary.total! > total)) {
      total = secondary.total;
    }
    total ??= list.isEmpty ? null : list.length;
    return ProfileRelationGroup(
      users: list,
      total: total,
      moreContainerId: secondary.moreContainerId ?? primary.moreContainerId,
      hasMore: primary.hasMore || secondary.hasMore,
    );
  }

  /// Optional video metadata is independent of the main catalogue request.
  Future<List<ProfileSection>> fetchVideoFilters(String uid) async {
    if (!RegExp(r'^\d+$').hasMatch(uid))
      throw const FeedException(Copy.invalidUserId);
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
          RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(cid) &&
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
          RegExp(r'/crop\.0\.0\.640\.640\.640/', caseSensitive: false),
          '/mw690/',
        ))
        .toString();
  }

  static String? _countDisplay(Object? value) {
    final text = value?.toString().trim();
    return text != null && RegExp(r'^\d+(?:\.\d+)?(?:万|亿)?$').hasMatch(text)
        ? text
        : null;
  }

  Future<FeedPage> posts(String uid, String container, FeedCursor? cursor) {
    Future<FeedPage> load() async => FeedPage.fromJson(
            await getJson(Uri.https('m.weibo.cn', '/api/container/getIndex', {
          'type': 'uid',
          'value': uid,
          'containerid': container,
          'openApp': '0',
          ...?cursor?.parameters,
        })));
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

String canonicalProfileSection(String key,
    {String? label, String? desktopVideoLabel}) {
  final normalized = key.trim().toLowerCase();
  final normalizedLabel = _sectionLabel(label ?? '');
  if (const {'video', 'weibo_video', 'krvideo', 'newvideo'}
          .contains(normalized) ||
      normalized.startsWith('video_') ||
      normalized.startsWith('231567') ||
      normalized.startsWith('231522') ||
      const {'视频', 'video'}.contains(normalizedLabel) ||
      (normalizedLabel.isNotEmpty &&
          desktopVideoLabel != null &&
          normalizedLabel == _sectionLabel(desktopVideoLabel))) {
    return 'newVideo';
  }
  return switch (normalized) {
    'profile' || 'select' => 'home',
    'weibo' => 'feed',
    'super_topic' || 'chaohua' => 'superTopic',
    _ => key,
  };
}

String _sectionLabel(String label) => plainText(label).trim().toLowerCase();

List<ProfileSection> parseMobileProfileSections(Object? tabs) {
  if (tabs is! List) return const [];
  final sections = <ProfileSection>[];
  final seen = <String>{};
  for (final raw in tabs) {
    final row = asMap(raw);
    final container = row['containerid'];
    final title = row['title'];
    if (weiboFlag(row['hidden']) == true ||
        title is! String ||
        plainText(title).isEmpty ||
        container is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{1,300}$').hasMatch(container)) continue;
    final key =
        '${row['tabKey'] ?? (row['tab_type'] == 'cardlist' ? container : row['tab_type']) ?? container}';
    final id = canonicalProfileSection(container) == 'newVideo' ||
            canonicalProfileSection('${row['tab_type']}') == 'newVideo'
        ? 'newVideo'
        : canonicalProfileSection(key, label: title);
    if (!seen.add(id)) continue;
    final filters = <ProfileSection>[];
    final filterIds = <String>{};
    for (final value in (row['filter_group'] is List
        ? row['filter_group'] as List
        : const [])) {
      final filter = asMap(value), target = asMap(value)['containerid'];
      final label = filter['title'] ?? filter['name'];
      if (target is String &&
          RegExp(r'^[A-Za-z0-9_-]{1,300}$').hasMatch(target) &&
          label is String &&
          plainText(label).isNotEmpty &&
          filterIds.add(target)) {
        filters.add(ProfileSection(
            id: '$id:filter:$target',
            label: plainText(label),
            container: target));
      }
    }
    sections.add(ProfileSection(
        id: id,
        label: plainText(title),
        container: container,
        filters: List.unmodifiable(filters)));
  }
  return List.unmodifiable(sections);
}

List<ProfileSection> mergeProfileSections(
    List<ProfileSection> mobile, List<ProfileSection> desktop) {
  final desktopVideo =
      desktop.where((section) => section.id == 'newVideo').firstOrNull;
  final groups = <String, List<ProfileSection>>{};
  for (final section in mobile) {
    final id = canonicalProfileSection(section.id,
        label: section.label, desktopVideoLabel: desktopVideo?.label);
    (groups[id] ??= []).add(section);
  }

  List<ProfileSection> filters(String id, Iterable<ProfileSection> sections) =>
      {
        for (final section in sections)
          for (final filter in section.filters)
            canonicalProfileFilter(id, filter.id)!: filter,
      }.entries.map((entry) {
        final filter = entry.value;
        return entry.key == filter.id
            ? filter
            : ProfileSection(
                id: entry.key,
                label: filter.label,
                container: filter.container,
                fallbackContainer: filter.fallbackContainer,
                desktopName: filter.desktopName,
                filters: filter.filters,
              );
      }).toList();

  final result = <ProfileSection>[];
  for (final section in desktop) {
    final matches = groups.remove(section.id) ?? const <ProfileSection>[];
    final container = matches
        .map((mobileSection) => mobileSection.container)
        .whereType<String>()
        .firstOrNull;
    final useMobilePrimary = section.id == 'newVideo' || !section.isSupported;
    result.add(ProfileSection(
        id: section.id,
        label: section.label,
        desktopName: section.desktopName,
        container: useMobilePrimary ? container : null,
        fallbackContainer: useMobilePrimary ? null : container,
        filters: filters(section.id, [section, ...matches])));
  }
  for (final MapEntry(key: id, value: matches) in groups.entries) {
    final section = matches.first;
    final container = id == 'newVideo'
        ? matches
            .map((match) => match.container)
            .whereType<String>()
            .firstOrNull
        : section.container;
    result.add(ProfileSection(
        id: id,
        label: section.label,
        container: container,
        fallbackContainer: section.fallbackContainer,
        desktopName: section.desktopName,
        filters: filters(id, matches)));
  }
  return List.unmodifiable(result);
}

String? canonicalProfileFilter(String section, String? filter) {
  if (section != 'newVideo' || filter == null) return filter;
  final legacy = filter.indexOf(':filter:');
  return legacy < 0 ? filter : 'newVideo${filter.substring(legacy)}';
}

/// Extracts a clean IP location ("IP属地：北京" -> "北京") from a user payload.
String parseIpLocation(Map<String, dynamic> user) {
  final value = user['ip_location'] ?? user['region_name'];
  return plainText('${value ?? ''}')
      .replaceFirst(RegExp(r'^IP\s*属地\s*[:：]?\s*'), '')
      .trim();
}
