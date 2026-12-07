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
      this.sections = const []});
  final String uid, name, description, ipLocation;
  final UserIdentity identity;
  final String? containerId, avatar, verifiedReason;
  final List<String> covers;
  String? get cover => covers.firstOrNull;
  final int? followers, following, postsCount;
  final String? followersDisplay;
  final bool? isFollowing;
  final List<ProfileSection> sections;
}

class ProfileApi {
  ProfileApi({required this.getJson});
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  Future<UserProfile> fetch(String uid) async {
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

  Future<
      ({
        int? engagement,
        List<ProfileSection> sections,
        List<String> covers,
        String ipLocation
      })> fetchDesktop(String uid) async {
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
      ipLocation: parseIpLocation(user)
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

  Future<FeedPage> posts(
          String uid, String container, FeedCursor? cursor) async =>
      FeedPage.fromJson(
          await getJson(Uri.https('m.weibo.cn', '/api/container/getIndex', {
        'type': 'uid',
        'value': uid,
        'containerid': container,
        'openApp': '0',
        ...?cursor?.parameters,
      })));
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
    result.add(ProfileSection(
        id: section.id,
        label: section.label,
        desktopName: section.desktopName,
        container:
            section.id == 'newVideo' || !section.isSupported ? container : null,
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
