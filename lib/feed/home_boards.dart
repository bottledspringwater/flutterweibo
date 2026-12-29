import 'package:flutter/foundation.dart' show mapEquals;

import '../l10n/copy.dart';
import '../session/weibo_site.dart';
import '../supertopics/followed_topic_feed.dart';
import 'feed_data.dart';

final _boardIdPattern = RegExp(r'^[0-9][0-9A-Za-z_-]{0,119}$');

enum HomeSource {
  core,
  mobileGroup,
  circle,
  secret,
  desktopGroup,
  subscriptions,
}

class HomeBoard {
  const HomeBoard(this.key, this.label, this.source, [this.target = '']);

  final String key, label, target;
  final HomeSource source;

  bool get usesDesktop => source == HomeSource.desktopGroup;
  bool get needsLogin => source != HomeSource.core;
  String get _scopeKey => 'board:$key';

  bool continuesMobileGroup(FeedCursor? cursor) =>
      cursor != null &&
      (cursor.site == WeiboSite.mobile ||
          (cursor.site == null &&
              cursor.parameters.containsKey('gid') &&
              !cursor.parameters.containsKey('list_id')));

  bool get isFollowingGroup =>
      source == HomeSource.secret ||
      key.startsWith('mobile-group:') ||
      key.startsWith('desktop-group:');
}

const subscriptionsHomeBoardId = 31;
const superTopicHomeBoardId = 28;

const homeBoards = <int, HomeBoard>{
  3: HomeBoard('latest', '最新微博', HomeSource.core),
  2: HomeBoard('following', '全部关注', HomeSource.core),
  0: HomeBoard('recommended', '推荐', HomeSource.core),
  1: HomeBoard('hot', '热点', HomeSource.core),
  4: HomeBoard('special', '特别关注', HomeSource.mobileGroup),
  5: HomeBoard('circle', '好友圈', HomeSource.circle),
  7: HomeBoard('original', '原创', HomeSource.desktopGroup),
  8: HomeBoard('videos', '关注视频', HomeSource.desktopGroup),
  superTopicHomeBoardId:
      HomeBoard('super-topic', '超话社区', HomeSource.desktopGroup, '超话社区'),
  29: HomeBoard('subscription', 'V+微博', HomeSource.desktopGroup, 'V+微博'),
  30: HomeBoard('group-posts', '群微博', HomeSource.desktopGroup, '群微博'),
  6: HomeBoard('secret', '悄悄关注', HomeSource.secret),
  subscriptionsHomeBoardId:
      HomeBoard('subscriptions', '', HomeSource.subscriptions),
};

bool isPersistableHomeBoardKey(String key) {
  if (homeBoards.values.any((board) => board.key == key)) return true;
  final parts = key.split(':');
  return parts.length == 2 &&
      (parts.first == 'mobile-group' || parts.first == 'desktop-group') &&
      HomeBoardsApi.isGroupId(parts.last);
}

class FollowGroup {
  const FollowGroup(this.board, {required this.isDefault, this.memberId});

  final HomeBoard board;
  final bool isDefault;
  final String? memberId;
}

class HomeBoardsApi {
  const HomeBoardsApi(this.getJson);
  final Future<Map<String, dynamic>> Function(Uri) getJson;

  Future<Map<String, dynamic>> mobileConfig() async {
    final json = await getJson(Uri.https('m.weibo.cn', '/api/config/list'));
    requireSuccess(json);
    return asMap(json['data']);
  }

  Future<List<HomeBoard>> discoverMobile({required bool signedIn}) async =>
      signedIn ? _customBoards(await mobileFollowGroups()) : const [];

  Future<List<HomeBoard>> discoverDesktop(String uid) async =>
      await desktopUidMatches(uid)
          ? _customBoards(await desktopFollowGroups())
          : const [];

  static List<HomeBoard> _customBoards(List<FollowGroup> groups) {
    final reserved = {for (final board in homeBoards.values) board.label};
    return [
      for (final group in groups)
        if (!group.isDefault && !reserved.contains(group.board.label))
          group.board,
    ];
  }

  Future<Map<String, dynamic>> _desktopIdentity() async {
    final identity = await getJson(
        Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
    requireSuccess(identity);
    return identity;
  }

  Future<bool> desktopUidMatches(String uid) async {
    final identity = await _desktopIdentity();
    return '${identity['data']}' == uid;
  }

  Future<void> _requireDesktopUid(String uid) async {
    final identity = await _desktopIdentity();
    final actual = '${identity['data'] ?? ''}'.trim();
    if (actual.isEmpty || actual == 'null' || actual == '0') {
      throw const FeedException(Copy.pleaseLogInAgainOrCompleteVerification,
          needsSession: true);
    }
    if (actual != uid) {
      throw const FeedException(Copy.yourDesktopLoginBelongsToADifferent,
          needsSession: true);
    }
  }

  Future<List<FollowGroup>> desktopFollowGroups() async =>
      _desktopFollowGroups(await _desktopGroups());

  Future<List<FollowGroup>> mobileFollowGroups() async {
    final config = await mobileConfig();
    if (config['groups'] is! List) {
      throw const FeedException(Copy.unableToLoadTryAgain);
    }
    return _mobileFollowGroups(config);
  }

  static List<FollowGroup> _desktopFollowGroups(
          Iterable<Map<String, dynamic>> sections) =>
      [
        for (final section in sections)
          if (section['title'] == '默认分组' || section['title'] == '我的分组')
            for (final row in _rows(section['group']))
              if (_valid(row, 'title'))
                _followGroup(row, 'title', HomeSource.desktopGroup,
                    isDefault: section['title'] == '默认分组'),
      ];

  static List<FollowGroup> _mobileFollowGroups(Map<String, dynamic> config) => [
        for (final row in _rows(config['groups']))
          if (_valid(row, 'name'))
            _followGroup(row, 'name', HomeSource.mobileGroup,
                isDefault: const {
                  '全部关注',
                  '关注',
                  '特别关注',
                  '好友圈',
                  '悄悄关注',
                  '互相关注',
                  '原创',
                  '视频',
                  '关注视频',
                }.contains(row['name'])),
      ];

  static FollowGroup _followGroup(
      Map<String, dynamic> row, String labelKey, HomeSource source,
      {required bool isDefault}) {
    final gid = '${row['gid']}';
    final idstr = '${row['idstr'] ?? ''}';
    final prefix = source == HomeSource.desktopGroup ? 'desktop' : 'mobile';
    return FollowGroup(
      HomeBoard('$prefix-group:$gid', row[labelKey] as String, source, gid),
      isDefault: isDefault,
      memberId: isGroupId(idstr) ? idstr : null,
    );
  }

  Future<Iterable<Map<String, dynamic>>> _desktopGroups() async {
    final json = await getJson(Uri.https('weibo.com', '/ajax/feed/allGroups',
        {'is_new_segment': '1', 'fetch_hot': '1'}));
    requireSuccess(json);
    final data = asMap(json['data']);
    return _rows(json['groups'] ?? data['groups']);
  }

  static void _checkCursor(HomeBoard board, FeedCursor? cursor, String? uid,
      {bool mobileOnly = false}) {
    if (cursor == null) return;
    if (!cursor.matchesScope(expectedUid: uid)) {
      throw const FeedException(Copy.yourAccountHasChanged,
          needsSession: true, kind: FeedErrorKind.accountChanged);
    }
    if (!cursor.matchesScope(
        expectedSite:
            mobileOnly || !board.usesDesktop ? WeiboSite.mobile : null,
        expectedScope: board._scopeKey)) {
      throw const FeedException(Copy.thisFollowingFeedIsCurrentlyUnavailable);
    }
  }

  Future<FeedPage> fetch(HomeBoard board, FeedCursor? cursor,
      {String? uid}) async {
    if (board.key != 'super-topic') {
      return _fetchGroup(board, cursor, uid: uid);
    }
    _checkCursor(board, cursor, uid);
    if (uid == null) {
      throw const FeedException(Copy.logInToViewFollowingGroups,
          needsSession: true);
    }
    if (cursor is FollowedTopicCursor) {
      if (!await desktopUidMatches(uid)) {
        throw const FeedException(Copy.yourDesktopLoginBelongsToADifferent,
            needsSession: true);
      }
      return FollowedTopicFeed(getJson).fetch(uid, cursor);
    }
    if (cursor != null) return _fetchGroup(board, cursor, uid: uid);
    try {
      final group = await _fetchGroup(board, null, uid: uid);
      if (group.posts.isNotEmpty) return group;
    } on FeedException catch (error) {
      if (error.needsSession || error.rateLimited) rethrow;
    }
    return FollowedTopicFeed(getJson).fetch(uid, null);
  }

  Future<FeedPage> fetchMobileFallback(HomeBoard board, FeedCursor? cursor,
      {required String uid}) async {
    if (board.source != HomeSource.desktopGroup) {
      return _fetchGroup(board, cursor, uid: uid);
    }
    _checkCursor(board, cursor, uid, mobileOnly: true);
    var gid = cursor?.parameters['gid'] ?? '';
    if (gid.isEmpty &&
        board.key.startsWith('desktop-group:') &&
        isGroupId(board.target) &&
        board.target != board.label) {
      gid = board.target;
    }
    if (gid.isEmpty) {
      final candidates = switch (board.key) {
        'original' => const ['原创'],
        'videos' => const ['关注视频', '视频'],
        _ => [board.label, if (board.target.isNotEmpty) board.target],
      };
      try {
        final config = await mobileConfig();
        final row = _rows(config['groups'])
            .where((row) =>
                _valid(row, 'name') && candidates.contains(row['name']))
            .firstOrNull;
        if (row != null) gid = '${row['gid']}';
      } on FeedException catch (error) {
        if (error.needsSession || error.rateLimited) rethrow;
      }
      if (gid.isEmpty) {
        gid = switch (board.key) {
          'original' => '11001$uid',
          'videos' => '11002$uid',
          _ => throw const FeedException(
              Copy.thisFollowingFeedIsCurrentlyUnavailable),
        };
      }
    }
    return _requestGroupFeed('m.weibo.cn', '/feed/group',
        {...?cursor?.parameters, 'gid': gid}, cursor,
        viewerUid: uid, scopeKey: board._scopeKey);
  }

  Future<FeedPage> _fetchGroup(HomeBoard board, FeedCursor? cursor,
      {String? uid}) async {
    _checkCursor(board, cursor, uid);
    final params = <String, String>{...?cursor?.parameters};
    var host = 'm.weibo.cn';
    late String path;
    switch (board.source) {
      case HomeSource.mobileGroup:
        var id = board.target;
        if (id.isEmpty) {
          id = params['gid'] ?? '';
          if (id.isEmpty) {
            final config = await mobileConfig();
            final row = _rows(config['groups'])
                .where((row) => row['name'] == '特别关注' && _valid(row, 'name'))
                .firstOrNull;
            id = '${row?['gid'] ?? ''}';
          }
        }
        if (id.isEmpty)
          throw const FeedException(
              Copy.yourFavoritesGroupIsCurrentlyUnavailable);
        params['gid'] = id;
        path = '/feed/group';
      case HomeSource.circle:
        path = '/feed/circle';
      case HomeSource.secret:
        path = '/feed/private';
      case HomeSource.desktopGroup:
        if (board.continuesMobileGroup(cursor)) {
          path = '/feed/group';
          break;
        }
        host = 'weibo.com';
        if (uid == null) {
          throw const FeedException(Copy.logInToViewFollowingGroups,
              needsSession: true);
        }
        if (cursor == null) await _requireDesktopUid(uid);
        final builtIn = board.key == 'original' || board.key == 'videos';
        var id = builtIn
            ? '${board.key == 'original' ? '11001' : '11002'}$uid'
            : board.target;
        if (board.target == board.label) {
          final previousId = params['list_id'];
          if (previousId != null) {
            id = previousId;
          } else {
            final sections = await _desktopGroups();
            final row = sections
                .where((section) =>
                    section['title'] == '默认分组' || section['title'] == '我的分组')
                .expand((section) => _rows(section['group']))
                .where((row) =>
                    row['title'] == board.target && _valid(row, 'title'))
                .firstOrNull;
            if (row == null) {
              throw const FeedException(
                  Copy.thisFollowingFeedIsCurrentlyUnavailable);
            }
            id = '${row['gid']}';
          }
        }
        final allFollowing = id.startsWith('10001');
        final standard =
            builtIn || const ['11000', '11001', '11002'].any(id.startsWith);
        path = allFollowing
            ? '/ajax/feed/unreadfriendstimeline'
            : standard
                ? '/ajax/feed/friendstimeline'
                : '/ajax/feed/groupstimeline';
        params.addAll({
          'list_id': id,
          'refresh': '4',
          'count': '20',
          if (standard) 'fid': id,
          if (!standard && !allFollowing && cursor != null) 'fast_refresh': '1',
          if (allFollowing && cursor == null) 'since_id': '0',
          if (cursor == null) 'max_id': '0',
        });
      case HomeSource.core:
      case HomeSource.subscriptions:
        throw const FeedException(Copy.thisHomeFeedIsNoLongerAvailable);
    }
    return _requestGroupFeed(host, path, params, cursor,
        scopeKey: board._scopeKey,
        followingFeed: path == '/ajax/feed/unreadfriendstimeline',
        viewerUid: uid);
  }

  Future<FeedPage> _requestGroupFeed(
      String host, String path, Map<String, String> params, FeedCursor? cursor,
      {required String scopeKey,
      bool followingFeed = false,
      String? viewerUid}) async {
    final json = await getJson(Uri.https(host, path, params));
    requireSuccess(json);
    final data = json['data'] is Map ? asMap(json['data']) : json;
    final parsed = FeedPage.fromJson({'ok': 1, 'data': data},
        followingFeed: followingFeed, viewerUid: viewerUid);
    final next = <String, String>{...?parsed.next?.parameters};
    final max = '${data['max_id_str'] ?? data['max_id'] ?? ''}';
    if (data.containsKey('max_id_str') || data.containsKey('max_id')) {
      next.clear();
      if (max.isNotEmpty && max != '0' && '${data['max_id']}' != '0') {
        next['max_id'] = max;
      }
    }
    if (next.containsKey('page')) {
      next['page'] = '${(integer(next['page']) ?? 1) + 1}';
    }
    if (next.isEmpty || (parsed.posts.isEmpty && parsed.filteredAds == 0)) {
      return FeedPage(posts: parsed.posts, filteredAds: parsed.filteredAds);
    }
    for (final key in ['gid', 'list_id']) {
      if (params[key] case final value?) next[key] = value;
    }
    // Scope was checked on entry. A legacy cursor may lack the new metadata
    // even when the server repeated exactly the same pagination parameters.
    final continuation = mapEquals(next, cursor?.parameters)
        ? null
        : FeedCursor(Map.unmodifiable(next),
            site: host == 'weibo.com' ? WeiboSite.desktop : WeiboSite.mobile,
            ownerUid: viewerUid,
            scopeKey: scopeKey);
    return FeedPage(
        posts: parsed.posts,
        filteredAds: parsed.filteredAds,
        next: continuation);
  }

  static Iterable<Map<String, dynamic>> _rows(Object? value) =>
      value is List ? value.map(asMap) : const [];

  static bool _valid(Map<String, dynamic> row, String label) =>
      row[label] is String &&
      (row[label] as String).trim().isNotEmpty &&
      isGroupId('${row['gid'] ?? ''}');

  static bool isGroupId(String value) => _boardIdPattern.hasMatch(value);
}
