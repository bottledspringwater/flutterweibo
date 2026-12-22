import 'dart:collection';
import 'package:clock/clock.dart';
import 'package:html/parser.dart' as html;

import '../diagnostics/diagnostic_log.dart';
import '../l10n/copy.dart';
import '../identity/user_identity.dart';
import '../supertopics/supertopic_link.dart';
import '../text/mention_links.dart';
import '../feed/feed_data.dart';
import 'edit_history.dart';
import '../feed/post_snapshot.dart';

enum DetailOrder { time, hot }

enum DetailTab { reposts, comments, likes }

extension DetailTabLabel on DetailTab {
  Copy get label => switch (this) {
        DetailTab.reposts => Copy.repost,
        DetailTab.comments => Copy.comment,
        DetailTab.likes => Copy.likes,
      };
}

class PostDetail {
  const PostDetail(this.post,
      {this.visibility,
      this.canRepost,
      this.liked,
      this.favorited,
      this.warning});
  final WeiboPost post;
  final String? visibility;
  // null means unknown, not permission granted or denied.
  final bool? canRepost;
  final bool? liked, favorited;
  final Object? warning;
}

class ReplyTargetSummary {
  const ReplyTargetSummary({
    required this.id,
    this.author = '',
    this.uid,
    this.avatar,
    this.text = '',
    this.time = '',
    this.images = const [],
    this.emojiImages = const {},
    this.mentionLinks = const {},
    this.superTopicLinks = const {},
    this.webLinks = const {},
    this.parentReplyId,
  });

  final String id;
  final String author;
  final String? uid, avatar;
  final String text, time;
  final List<PostImage> images;
  final Map<String, String> emojiImages,
      mentionLinks,
      superTopicLinks,
      webLinks;
  final String? parentReplyId;
}

class DetailEntry {
  const DetailEntry(
      {required this.id,
      required this.author,
      this.identity = const UserIdentity(),
      required this.text,
      this.avatar,
      this.uid,
      this.time = '',
      this.region = '',
      this.replyCount,
      this.liked,
      this.likeCount,
      this.emojiImages = const {},
      this.mentionLinks = const {},
      this.superTopicLinks = const {},
      this.webLinks = const {},
      this.images = const [],
      this.hasOwnPhotoText = false,
      this.replies = const [],
      this.replyToId,
      this.replyTarget,
      this.folded = false,
      this.post});
  final Map<String, String> emojiImages,
      mentionLinks,
      superTopicLinks,
      webLinks;
  final List<PostImage> images;
  final bool hasOwnPhotoText;

  /// Preview sub-comments (楼中楼) embedded in the comment row, if any.
  final List<DetailEntry> replies;
  final String? replyToId;
  final ReplyTargetSummary? replyTarget;
  final String id, author, text, time, region;
  final UserIdentity identity;
  final String? avatar, uid;
  final WeiboPost? post;
  final int? replyCount, likeCount;
  final bool? liked;
  final bool folded;

  DetailEntry copyWith({
    int? replyCount,
    List<DetailEntry>? replies,
    List<PostImage>? images,
    bool? liked,
    int? likeCount,
    String? replyToId,
    ReplyTargetSummary? replyTarget,
  }) =>
      DetailEntry(
        id: id,
        author: author,
        identity: identity,
        text: text,
        avatar: avatar,
        uid: uid,
        time: time,
        region: region,
        post: post,
        folded: folded,
        emojiImages: emojiImages,
        mentionLinks: mentionLinks,
        superTopicLinks: superTopicLinks,
        webLinks: webLinks,
        images: images ?? this.images,
        hasOwnPhotoText: hasOwnPhotoText,
        replies: replies ?? this.replies,
        replyToId: replyToId ?? this.replyToId,
        replyTarget: replyTarget ?? this.replyTarget,
        replyCount: replyCount ?? this.replyCount,
        liked: liked ?? this.liked,
        likeCount: likeCount ?? this.likeCount,
      );

  DetailEntry withFolded(bool value) => folded == value
      ? this
      : DetailEntry(
          id: id,
          author: author,
          identity: identity,
          text: text,
          avatar: avatar,
          uid: uid,
          time: time,
          region: region,
          replyCount: replyCount,
          liked: liked,
          likeCount: likeCount,
          emojiImages: emojiImages,
          mentionLinks: mentionLinks,
          superTopicLinks: superTopicLinks,
          webLinks: webLinks,
          images: images,
          hasOwnPhotoText: hasOwnPhotoText,
          replies: replies,
          replyToId: replyToId,
          replyTarget: replyTarget,
          folded: value,
          post: post,
        );
}

class DetailEntries {
  const DetailEntries(
    this.entries, {
    required this.hasMore,
    this.cursor,
    this.trendsText,
    this.totalNumber,
    this.source,
    this.maxIdType,
    this.rootComment,
  });
  final DetailEntry? rootComment;
  final List<DetailEntry> entries;
  final bool hasMore;
  final FeedCursor? cursor;
  final String? trendsText;
  final int? totalNumber;
  final String? source;
  final String? maxIdType;
}

/// Short-lived, account-scoped LRU of post details and first-page comments.
///
/// Entries are keyed by `(scope, postId)`; callers must pass a non-null
/// account scope so accounts never share entries. Any mutation of a post
/// calls [invalidatePost], which also defeats in-flight fetches that began
/// before the mutation.
class PostDetailCache {
  PostDetailCache(
      {this.maxEntries = 40, this.ttl = const Duration(minutes: 3)});
  static final shared = PostDetailCache();
  final int maxEntries;
  final Duration ttl;
  final _entries = LinkedHashMap<String, _CachedPost>();
  final _epochs = <String, int>{};
  int _globalEpoch = 0;

  static String _key(String scope, String id) => '$scope\u0000$id';

  /// Token to pass back to [putDetail]/[putComments]; changes on invalidation.
  int epoch(String id) => _globalEpoch * 1000003 + (_epochs[id] ?? 0);

  _CachedPost? _fresh(String scope, String id) {
    final key = _key(scope, id);
    final entry = _entries.remove(key);
    if (entry == null) return null;
    entry.prune(clock.now(), ttl);
    if (entry.detail == null && entry.comments == null) return null;
    _entries[key] = entry;
    return entry;
  }

  PostDetail? detail(String scope, String id) => _fresh(scope, id)?.detail;
  DetailEntries? comments(String scope, String id) =>
      _fresh(scope, id)?.comments;

  _CachedPost _slot(String scope, String id) {
    final key = _key(scope, id);
    final entry = _entries.remove(key) ?? _CachedPost();
    _entries[key] = entry;
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    return entry;
  }

  void putDetail(String scope, String id, PostDetail detail, int token) {
    if (token != epoch(id)) return;
    _slot(scope, id)
      ..detail = detail
      ..detailAt = clock.now();
  }

  void putComments(String scope, String id, DetailEntries comments, int token) {
    if (token != epoch(id)) return;
    _slot(scope, id)
      ..comments = comments
      ..commentsAt = clock.now();
  }

  /// Drops [id] for every account scope.
  void invalidatePost(String id) {
    _epochs[id] = (_epochs[id] ?? 0) + 1;
    final suffix = '\u0000$id';
    _entries.removeWhere((key, _) => key.endsWith(suffix));
  }

  void clear() {
    _globalEpoch++;
    _entries.clear();
  }
}

class _CachedPost {
  PostDetail? detail;
  DetailEntries? comments;
  DateTime? detailAt, commentsAt;
  void prune(DateTime now, Duration ttl) {
    if (detailAt == null || now.difference(detailAt!) >= ttl) detail = null;
    if (commentsAt == null || now.difference(commentsAt!) >= ttl) {
      comments = null;
    }
  }
}

class PostDetailApi {
  PostDetailApi({required this.getJson, this.canReadDesktopMedia});
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final bool Function()? canReadDesktopMedia;

  void _success(
    Map<String, dynamic> json, {
    String? endpoint,
    String? source,
  }) {
    if (json['ok'] == 1 || json['ok'] == true) return;
    final errno = integer(json['errno'] ?? json['error_code']);
    final ok = DiagnosticLog.numericCode(json['ok']);
    final code = errno ?? ok;
    final data = json['data'];
    final dataUrl = data is Map ? data['url'] : null;
    final rateLimited =
        const {418, 429, 432, 100005, 100006, 20003}.contains(errno) ||
            (json['ok'] == 0 && dataUrl is String && dataUrl.isNotEmpty);
    final message = plainText('${json['msg'] ?? json['message'] ?? ''}');
    final needsSession = json['ok'] == -100 ||
        json['ok'] == '-100' ||
        json['url'] != null ||
        message.contains('登录');
    final safeEndpoint = DiagnosticLog.sanitizePath(endpoint);
    if (message.isNotEmpty) {
      throw FeedException(
        message,
        needsSession: needsSession,
        rateLimited: rateLimited,
        kind: rateLimited
            ? FeedErrorKind.rateLimited
            : needsSession
                ? FeedErrorKind.sessionExpired
                : FeedErrorKind.invalidResponse,
        weiboCode: code,
        endpoint: safeEndpoint,
        source: source,
      );
    }
    requireSuccess(json, endpoint: safeEndpoint, source: source);
  }

  static bool _isEmptyMobileListResponse(Map<String, dynamic> json) {
    if (json['ok'] != 0 ||
        json['url'] != null ||
        json['errno'] != null ||
        json['error_code'] != null) {
      return false;
    }
    final data = json['data'];
    if (data is List && data.isNotEmpty) return false;
    final nested = data is Map ? data['data'] : null;
    if (nested is List && nested.isNotEmpty) return false;
    final hasExplicitEmptyList = (data is List && data.isEmpty) ||
        (nested is List && nested.isEmpty);
    final msg = plainText('${json['msg'] ?? json['message'] ?? ''}').trim();
    if (msg.isEmpty) return hasExplicitEmptyList;
    const emptyPrefixes = [
      '这里还没有内容',
      '还没有人转发',
      '还没有人赞',
      '还没有人评论',
    ];
    if (!emptyPrefixes.any(msg.startsWith)) {
      return false;
    }
    if (data == null) return true;
    if (data is List) return data.isEmpty;
    if (data is Map) {
      if (nested == null && data.isEmpty) return true;
      if (nested is List) return nested.isEmpty;
    }
    return false;
  }

  Future<PostDetail> fetchPost(
    String id, {
    WeiboPost? initial,
    bool skipDesktop = false,
    bool reuseFresh = false,
  }) async {
    final age = initial?.receivedAt == null
        ? null
        : DateTime.now().difference(initial!.receivedAt!);
    if (reuseFresh &&
        initial != null &&
        initial.id == id &&
        age != null &&
        !age.isNegative &&
        age < const Duration(minutes: 1) &&
        initial.authorUid != null &&
        (initial.identity.membership != Membership.vip ||
            initial.identity.svipKnown) &&
        (initial.retweet == null ||
            initial.retweet!.identity.membership != Membership.vip ||
            initial.retweet!.identity.svipKnown) &&
        initial.text.trim().isNotEmpty &&
        !initial.isLongText &&
        initial.retweet?.isLongText != true &&
        initial.canRepost != null &&
        initial.liked != null &&
        initial.favorited != null &&
        (initial.favorited == true || canReadDesktopMedia?.call() != true) &&
        !_mayHaveMoreMedia(initial)) {
      return PostDetail(initial,
          visibility: initial.visibilityLabel,
          canRepost: initial.canRepost,
          liked: initial.liked,
          favorited: initial.favorited);
    }
    final json =
        await getJson(Uri.https('m.weibo.cn', '/statuses/show', {'id': id}));
    _success(json, endpoint: '/statuses/show', source: 'mobile');
    final data = Map<String, dynamic>.from(asMap(json['data']));
    if ('${data['idstr'] ?? data['id'] ?? ''}' != id) {
      throw const FeedException(Copy.unableToLoadTheRequestedPostTry);
    }
    Copy? warning;
    bool stopExtras = false;
    Future<void> expand(Map<String, dynamic> post) async {
      if (stopExtras || weiboFlag(post['isLongText']) != true) return;
      final embedded = asMap(post['longText'])['longTextContent'];
      try {
        final content =
            embedded ?? await _longText('${post['idstr'] ?? post['id']}');
        if (content is! String || content.isEmpty)
          throw const FeedException(Copy.fullTextUnavailable);
        post.remove('text_raw');
        post['text'] = content;
        post['isLongText'] = false;
      } catch (error) {
        stopExtras = stopsFetch(error);
        warning = Copy.couldNotLoadTheFullPostShowing;
      }
    }

    await expand(data);
    final retweet = asMap(data['retweeted_status']);
    if (retweet.isNotEmpty) {
      await expand(retweet);
      data['retweeted_status'] = retweet;
    }
    final visible = asMap(data['visible']);
    final label = visible['text'] ?? visible['label'];
    final mobile = WeiboPost.fromJson(data);
    var post = reconcilePostMedia(mobile, initial);
    bool? liked = post.liked;
    bool? favorited = mobile.favorited;
    if (!skipDesktop &&
        !stopExtras &&
        canReadDesktopMedia?.call() == true &&
        // Only media completeness justifies the extra cross-site request.
        _mayHaveMoreMedia(mobile)) {
      WeiboPost? desktop;
      try {
        desktop = await _desktopPost(id);
      } on FeedException catch (error) {
        if (error.effectiveKind == FeedErrorKind.accountChanged) rethrow;
      }
      if (desktop != null) {
        post = reconcilePostMedia(post, desktop);
        liked ??= desktop.liked;
        favorited = desktop.favorited ?? favorited;
      }
    }
    favorited ??= initial?.favorited;
    if (post.favorited != favorited || post.favoritedObservedAt != null) {
      post = postFromSnapshot({
        ...postToSnapshot(post),
        'favorited': favorited,
        'favoritedObservedAt': null,
      }, createdAt: post.createdAt);
    }
    return PostDetail(post,
        visibility:
            label is String && label.isNotEmpty ? plainText(label) : null,
        canRepost: post.canRepost,
        liked: liked,
        favorited: favorited,
        warning: warning);
  }

  /// Resolves the authoritative like state for [id], preferring desktop
  /// `weibo.com/ajax/statuses/show` (which reliably includes `attitudes_status`)
  /// before falling back to mobile `m.weibo.cn/statuses/show`.
  Future<({bool? liked, int? likes})> fetchLikeStatus(String id) async {
    final desktop = await _desktopPost(id);
    if (desktop?.liked != null) {
      return (liked: desktop!.liked, likes: desktop.likes);
    }
    try {
      final detail = await fetchPost(id, skipDesktop: true);
      return (liked: detail.liked, likes: detail.post.likes);
    } catch (error) {
      if (stopsFetch(error)) rethrow;
      return (liked: desktop?.liked, likes: desktop?.likes);
    }
  }

  Future<bool?> fetchFavoriteStatus(String id) async {
    final desktop = await _desktopPost(id);
    if (desktop?.favorited case final favorite?) return favorite;
    try {
      final detail = await fetchPost(id, skipDesktop: true);
      return detail.favorited;
    } catch (error) {
      if (stopsFetch(error)) rethrow;
      return desktop?.favorited;
    }
  }

  bool _mayHaveMoreMedia(WeiboPost post) =>
      (!post.hasStructuredMedia &&
          post.videos.isNotEmpty &&
          post.mediaItems.length > 1) ||
      post.images.any((image) =>
          image.mediaType?.toLowerCase() == 'livephoto' &&
          webUrl(image.liveVideoUrl) == null) ||
      post.videos.any((video) =>
          !video.isLive &&
          video.hasSource &&
          video.effectiveStreamCandidates.isEmpty) ||
      (post.retweet != null && _mayHaveMoreMedia(post.retweet!));

  Future<WeiboPost?> _desktopPost(String id) async {
    try {
      final response = await getJson(
          Uri.https('weibo.com', '/ajax/statuses/show', {'id': id}));
      if (response.containsKey('ok')) {
        _success(response, endpoint: '/ajax/statuses/show', source: 'desktop');
      }
      final row = response.containsKey('id') || response.containsKey('idstr')
          ? response
          : asMap(response['data']);
      if ('${row['idstr'] ?? row['id'] ?? ''}' == id)
        return WeiboPost.fromJson(row);
    } catch (error) {
      if (error is FeedException &&
          error.needsSession &&
          !error.rateLimited &&
          error.effectiveKind != FeedErrorKind.accountChanged &&
          error.effectiveKind != FeedErrorKind.rateLimited &&
          error.effectiveKind != FeedErrorKind.wafChallenge) return null;
      if (stopsFetch(error)) rethrow;
      // Keep the mobile response usable when desktop media is unavailable.
    }
    return null;
  }

  Future<Object?> _longText(String id) async {
    final json =
        await getJson(Uri.https('m.weibo.cn', '/statuses/extend', {'id': id}));
    _success(json, endpoint: '/statuses/extend', source: 'mobile');
    return asMap(json['data'])['longTextContent'];
  }

  Future<List<EditHistoryEntry>> loadEditHistory(String id) =>
      fetchWeiboEditHistory(getJson, id);

  Future<DetailEntries> fetchEntries(String id, DetailTab tab,
      {int page = 1,
      DetailOrder? order,
      FeedCursor? cursor,
      String? authorUid}) async {
    if (tab == DetailTab.comments && order == DetailOrder.time) {
      if (authorUid == null)
        throw const FeedException(Copy.unableToSortCommentsByTimeWithout);
      return _timeComments(id, authorUid, cursor);
    }
    if (tab == DetailTab.comments && order == DetailOrder.hot) {
      final desktopCursor = cursor?.parameters['flow'] == '0';
      if (authorUid != null &&
          (cursor == null || desktopCursor) &&
          canReadDesktopMedia?.call() != false) {
        try {
          final json = await _readDesktopComments(id, authorUid, {
            ...?cursor?.parameters,
            'flow': '0',
          });
          return _cursorEntries(json, json['data'], cursor,
              extra: const {'flow': '0'}, source: 'desktop');
        } catch (error) {
          if (_isFatalDesktopFallbackError(error)) rethrow;
          // Start the mobile list from its first page if desktop is unavailable.
        }
      }
      final mobileCursor = desktopCursor ? null : cursor;
      final json = await getJson(Uri.https('m.weibo.cn', '/comments/hotflow', {
        'id': id,
        'mid': id,
        'max_id_type': '0',
        ...?mobileCursor?.parameters,
      }));
      if (_isEmptyMobileListResponse(json)) {
        return const DetailEntries([], hasMore: false, source: 'mobile');
      }
      _success(json, endpoint: '/comments/hotflow', source: 'mobile');
      final data = asMap(json['data']);
      return _cursorEntries(data, data['data'], mobileCursor, source: 'mobile');
    }
    final path = switch (tab) {
      DetailTab.reposts => '/api/statuses/repostTimeline',
      DetailTab.comments => '/api/comments/show',
      DetailTab.likes => '/api/attitudes/show',
    };
    final json = await getJson(
        Uri.https('m.weibo.cn', path, {'id': id, 'page': '$page'}));
    if (_isEmptyMobileListResponse(json)) {
      return const DetailEntries([], hasMore: false);
    }
    _success(json, endpoint: path, source: 'mobile');
    final data = asMap(json['data']);
    final entries = _parseEntries(data['data'], tab);
    final max = integer(data['max']);
    return DetailEntries(entries,
        hasMore: entries.isNotEmpty && (max == null || page < max));
  }

  Future<Map<String, dynamic>> _readDesktopComments(
      String id, String authorUid, Map<String, String> params) async {
    final json =
        await getJson(Uri.https('weibo.com', '/ajax/statuses/buildComments', {
      'id': id,
      'uid': authorUid,
      'is_mix': '0',
      'fetch_level': '0',
      'is_reload': '1',
      'is_show_bulletin': '2',
      'count': '20',
      'locale': 'zh-CN',
      ...params,
    }));
    _success(json, endpoint: '/ajax/statuses/buildComments', source: 'desktop');
    return json;
  }

  Future<DetailEntries> _timeComments(
      String id, String authorUid, FeedCursor? cursor) async {
    var flow = cursor?.parameters['flow'];
    if (flow == null) {
      final initial = await _readDesktopComments(id, authorUid, const {});
      final filters = initial['filter_group'];
      if (filters is List) {
        for (final raw in filters) {
          final filter = asMap(raw);
          final param = '${filter['param'] ?? ''}';
          if ('${filter['title'] ?? ''}'.contains('时间') &&
              RegExp(r'^flow=\d+$').hasMatch(param)) {
            flow = param.substring(5);
            break;
          }
        }
      }
      if (flow == null) {
        final initialRows = initial['data'];
        final maxId = '${initial['max_id_str'] ?? initial['max_id'] ?? '0'}';
        if (initialRows is List &&
            initialRows.isEmpty &&
            (maxId.isEmpty || maxId == '0')) {
          final rawTrends = plainText('${initial['trendsText'] ?? ''}').trim();
          return DetailEntries(
            const [],
            hasMore: false,
            trendsText: rawTrends.isEmpty ? null : rawTrends,
            totalNumber: integer(initial['total_number']),
            source: 'desktop',
            maxIdType: initial['max_id_type']?.toString(),
          );
        }
        flow = '1';
      }
    }
    final json = await _readDesktopComments(
        id, authorUid, {'flow': flow, ...?cursor?.parameters});
    return _cursorEntries(json, json['data'], cursor,
        extra: {'flow': flow}, source: 'desktop');
  }

  static bool _isFatalDesktopFallbackError(Object error) =>
      error is FeedException &&
      (error.rateLimited ||
          error.effectiveKind == FeedErrorKind.rateLimited ||
          error.effectiveKind == FeedErrorKind.accountChanged ||
          error.displayMessage == Copy.yourAccountHasChanged);

  static bool _isFatalProbeError(Object error) =>
      _isFatalDesktopFallbackError(error) ||
      (error is FeedException &&
          (error.needsSession ||
              error.effectiveKind == FeedErrorKind.wafChallenge ||
              error.effectiveKind == FeedErrorKind.sessionExpired));

  /// User-initiated one-shot probe for folded comments, capped at 1 desktop +
  /// 1 mobile request with spacing and immediate abort on rate-limit/WAF/auth.
  Future<DetailEntries> fetchFoldedComments(
    String id, {
    String? authorUid,
    required DetailOrder order,
    required Set<String> existingIds,
    required bool desktopTried,
    String? lastDesktopMaxIdType,
    String? lastMobileMaxIdType,
    Duration probeSpacing = const Duration(milliseconds: 350),
  }) async {
    String? latestTrendsText;
    int? latestTotalNumber;
    var ranDesktopProbe = false;

    void captureMetadata(DetailEntries page) {
      if (page.trendsText != null && page.trendsText!.isNotEmpty) {
        latestTrendsText = page.trendsText;
      }
      if (page.totalNumber != null) {
        latestTotalNumber = page.totalNumber;
      }
    }

    List<DetailEntry> freshFolded(List<DetailEntry> entries) => [
          for (final entry in entries)
            if (!existingIds.contains(entry.id)) entry.withFolded(true),
        ];

    if (authorUid != null &&
        authorUid.isNotEmpty &&
        canReadDesktopMedia?.call() != false) {
      ranDesktopProbe = true;
      final desktopParams = !desktopTried
          ? <String, String>{
              'flow': order == DetailOrder.time ? '1' : '0',
            }
          : lastDesktopMaxIdType == '1'
              ? <String, String>{
                  'flow': order == DetailOrder.time ? '1' : '0',
                  'max_id': '0',
                  'max_id_type': '1',
                  'is_reload': '0',
                }
              : order == DetailOrder.hot
                  ? const <String, String>{'flow': '1'}
                  : const <String, String>{
                      'flow': '1',
                      'max_id': '0',
                      'max_id_type': '1',
                      'is_reload': '0',
                    };
      try {
        final json = await _readDesktopComments(id, authorUid, desktopParams);
        final parsed =
            _cursorEntries(json, json['data'], null, source: 'desktop');
        captureMetadata(parsed);
        final fresh = freshFolded(parsed.entries);
        if (fresh.isNotEmpty) {
          return DetailEntries(
            fresh,
            hasMore: false,
            trendsText: latestTrendsText,
            totalNumber: latestTotalNumber,
            source: 'desktop',
            maxIdType: parsed.maxIdType,
          );
        }
      } catch (error) {
        if (_isFatalProbeError(error)) rethrow;
      }
    }

    if (ranDesktopProbe && probeSpacing > Duration.zero) {
      await Future<void>.delayed(probeSpacing);
    }

    List<DetailEntry> mobileEntries = const [];
    String? mobileMaxIdType;
    if (lastMobileMaxIdType == '1') {
      final json = await getJson(Uri.https('m.weibo.cn', '/comments/hotflow', {
        'id': id,
        'mid': id,
        'max_id': '0',
        'max_id_type': '1',
      }));
      if (!_isEmptyMobileListResponse(json)) {
        _success(json, endpoint: '/comments/hotflow', source: 'mobile');
        final data = asMap(json['data']);
        final parsed =
            _cursorEntries(data, data['data'], null, source: 'mobile');
        captureMetadata(parsed);
        mobileEntries = parsed.entries;
        mobileMaxIdType = parsed.maxIdType;
      }
    } else {
      final json = await getJson(Uri.https(
          'm.weibo.cn', '/api/comments/show', {'id': id, 'page': '1'}));
      if (!_isEmptyMobileListResponse(json)) {
        _success(json, endpoint: '/api/comments/show', source: 'mobile');
        final data = asMap(json['data']);
        mobileEntries = _parseEntries(data['data'], DetailTab.comments);
        final rawTrends = plainText('${data['trendsText'] ?? ''}').trim();
        if (rawTrends.isNotEmpty) latestTrendsText = rawTrends;
        final total = integer(data['total_number']);
        if (total != null) latestTotalNumber = total;
        mobileMaxIdType = data['max_id_type']?.toString();
      }
    }

    return DetailEntries(
      freshFolded(mobileEntries),
      hasMore: false,
      trendsText: latestTrendsText,
      totalNumber: latestTotalNumber,
      source: 'mobile',
      maxIdType: mobileMaxIdType,
    );
  }

  Future<DetailEntries> fetchReplies(String commentId,
      {String? authorUid,
      FeedCursor? cursor,
      DetailOrder order = DetailOrder.hot}) async {
    final byTime = order == DetailOrder.time;
    final source = cursor?.parameters['_source'];
    final useDesktop = authorUid != null &&
        authorUid.isNotEmpty &&
        canReadDesktopMedia?.call() != false &&
        source != 'mobile';
    if (useDesktop) {
      try {
        final desktopParams = <String, String>{
          'is_mix': '1',
          'fetch_level': '1',
          ...?cursor?.parameters,
          'flow': byTime ? '1' : '0',
        }..remove('_source');
        final json =
            await _readDesktopComments(commentId, authorUid, desktopParams);
        return _cursorEntries(json, json['data'], cursor,
            extra: const {'_source': 'desktop'},
            sortByTimeDesc: byTime,
            subComment: true);
      } on FeedException catch (error) {
        if (_isFatalDesktopFallbackError(error)) rethrow;
        // Fall back to mobile replies if desktop buildComments rejects.
      } catch (error) {
        if (_isFatalDesktopFallbackError(error)) rethrow;
        // Fall back to mobile replies.
      }
    }
    // The mobile reply endpoint uses its own cursor and exposes no order flag.
    final mobileCursor = source == 'desktop' ? null : cursor;
    final mobileParams = <String, String>{
      'cid': commentId,
      'max_id': '0',
      'max_id_type': '0',
      ...?mobileCursor?.parameters,
    }..remove('_source');
    final json = await getJson(
        Uri.https('m.weibo.cn', '/comments/hotFlowChild', mobileParams));
    _success(json, endpoint: '/comments/hotFlowChild', source: 'mobile');
    return _cursorEntries(json, json['data'], mobileCursor,
        extra: const {'_source': 'mobile'},
        sortByTimeDesc: byTime,
        subComment: true);
  }

  DetailEntries _cursorEntries(
      Map<String, dynamic> data, Object? rows, FeedCursor? previous,
      {Map<String, String> extra = const {},
      bool sortByTimeDesc = false,
      bool subComment = false,
      String? source}) {
    DetailEntry? rootComment;
    String? parentId;
    String? parentAuthor;
    var parentImages = const <PostImage>[];
    if (subComment) {
      final rawRoot = data['rootComment'];
      final rootMap = rawRoot is List && rawRoot.isNotEmpty
          ? asMap(rawRoot.first)
          : asMap(rawRoot);
      if (rootMap.isNotEmpty) {
        parentId = '${rootMap['idstr'] ?? rootMap['id'] ?? ''}'.trim();
        parentAuthor =
            plainText('${asMap(rootMap['user'])['screen_name'] ?? ''}').trim();
        parentImages = parseCommentImages(rootMap);
        try {
          rootComment =
              _parseEntries([rootMap], DetailTab.comments).firstOrNull;
        } catch (_) {
          // A malformed optional root must not discard valid replies.
        }
      }
    }
    final parsed = _parseEntries(
      rows,
      DetailTab.comments,
      subComment: subComment,
      parentId: parentId,
      parentAuthor: parentAuthor,
      parentImages: parentImages,
    );
    final entries = sortByTimeDesc ? sortRepliesByTime(parsed) : parsed;
    final max = '${data['max_id_str'] ?? data['max_id'] ?? '0'}';
    final next = FeedCursor({
      ...extra,
      'max_id': max,
      if (data['max_id_type'] != null) 'max_id_type': '${data['max_id_type']}',
    });
    final more = max.isNotEmpty && max != '0' && !next.sameAs(previous);
    final rawTrends = plainText('${data['trendsText'] ?? ''}').trim();
    return DetailEntries(
      entries,
      hasMore: more,
      rootComment: rootComment,
      cursor: more ? next : null,
      trendsText: rawTrends.isEmpty ? null : rawTrends,
      totalNumber: integer(data['total_number']),
      source: source,
      maxIdType: data['max_id_type']?.toString(),
    );
  }

  List<DetailEntry> _previewReplies(
    Map<String, dynamic> row, {
    required String parentId,
    required String parentAuthor,
    required List<PostImage> parentImages,
  }) {
    final rows = row['comments'];
    if (rows is! List || rows.isEmpty) return const [];
    try {
      return List.unmodifiable(_parseEntries(
        rows,
        DetailTab.comments,
        subComment: true,
        parentId: parentId,
        parentAuthor: parentAuthor,
        parentImages: parentImages,
      ));
    } catch (_) {
      // A malformed preview never hides the parent comment.
      return const [];
    }
  }

  List<DetailEntry> _parseEntries(
    Object? rows,
    DetailTab tab, {
    bool subComment = false,
    String? parentId,
    String? parentAuthor,
    List<PostImage> parentImages = const [],
  }) {
    if (rows is! List)
      throw const FeedException(Copy.unableToReadTheListPleaseTry);
    if (tab == DetailTab.comments && subComment) {
      return _parseSubCommentEntries(
        rows,
        parentId: parentId,
        parentAuthor: parentAuthor,
        parentImages: parentImages,
      );
    }
    final entries = <DetailEntry>[];
    var inFoldedSection = false;
    var sawNoticeRow = false;
    for (final raw in rows) {
      final row = asMap(raw);
      var user = asMap(row['user']);
      if (user.isEmpty && tab == DetailTab.likes) user = row;
      final entryId = '${row['idstr'] ?? row['id'] ?? user['id'] ?? ''}'.trim();
      if (entryId.isEmpty || user.isEmpty) {
        final looksLikeNotice = tab == DetailTab.comments &&
            !subComment &&
            (row['text'] != null ||
                row['title'] != null ||
                row['tips'] != null ||
                row['type'] != null ||
                row['card_type'] != null);
        if (looksLikeNotice) {
          sawNoticeRow = true;
          final marker =
              plainText('${row['text'] ?? row['title'] ?? row['tips'] ?? ''}');
          if (marker.contains('折叠')) {
            inFoldedSection = true;
          }
          continue;
        }
        throw const FeedException(
            Copy.theResponseIsMissingRequiredInformationTry);
      }
      final isFolded = tab == DetailTab.comments &&
          !subComment &&
          (inFoldedSection ||
              weiboFlag(row['is_folded']) == true ||
              weiboFlag(row['folded']) == true ||
              integer(row['fold']) == 1);
      final emojiImages = <String, String>{};
      final hasOwnPhotoText =
          tab == DetailTab.comments && hasOwnCommentPhotoTextSignal(row);
      final rawImages = tab == DetailTab.comments
          ? parseCommentImages(row)
          : const <PostImage>[];
      final images =
          rawImages.isNotEmpty && !hasOwnPhotoText && row['status'] is Map
              ? stripInheritedCommentImages(
                  rawImages, [parsePostImages(asMap(row['status']))])
              : rawImages;
      // The photo is rendered below the text, so drop its link placeholder.
      final markup = images.isEmpty
          ? '${row['text'] ?? ''}'
          : stripCommentImageLabel('${row['text'] ?? ''}');
      final imageAnchors = <(int, int), String>{};
      final webAnchors = <(int, int), String>{};
      var text = plainText(
        markup,
        emojiImages: emojiImages,
        imageAnchors: imageAnchors,
        webAnchors: webAnchors,
      );
      if (images.isNotEmpty) text = _stripBareCommentLabel(text);
      final webLinks = combineTextLinks(
        text,
        imageAnchors: imageAnchors,
        webAnchors: webAnchors,
      );
      final author = '${user['screen_name'] ?? '微博用户'}';
      final post = tab == DetailTab.reposts ? WeiboPost.fromJson(row) : null;
      final parsedSuperTopicLinks = parseSuperTopicLinks(markup);
      final superTopicLinks = post != null && post.superTopicLinks.isNotEmpty
          ? Map<String, String>.unmodifiable({
              ...parsedSuperTopicLinks,
              ...post.superTopicLinks,
            })
          : parsedSuperTopicLinks;
      entries.add(DetailEntry(
          id: entryId,
          uid: RegExp(r'^[1-9]\d*$')
                  .hasMatch('${user['idstr'] ?? user['id'] ?? ''}')
              ? '${user['idstr'] ?? user['id']}'
              : null,
          author: author,
          identity: UserIdentity.fromJson(user),
          avatar: imageUrl(user['profile_image_url']) ??
              imageUrl(user['avatar_hd']),
          text: text,
          emojiImages: Map.unmodifiable(emojiImages),
          mentionLinks: parseMentionLinks(markup),
          superTopicLinks: superTopicLinks,
          webLinks: webLinks,
          images: images,
          hasOwnPhotoText: hasOwnPhotoText,
          liked: weiboFlag(row['liked']),
          likeCount: integer(row['like_count']) ?? integer(row['like_counts']),
          time: '${row['created_at'] ?? ''}',
          region: normalizeRegion(
              row['region_name'] ?? row['ip_location'] ?? row['source']),
          replyCount: integer(row['total_number']) ??
              integer(row['reply_count']) ??
              (row['comments'] is List
                  ? (row['comments'] as List).length
                  : null),
          replies: tab == DetailTab.comments
              ? _previewReplies(
                  row,
                  parentId: entryId,
                  parentAuthor: author,
                  parentImages: images,
                )
              : const [],
          folded: isFolded,
          post: post));
    }
    if (rows.isNotEmpty && entries.isEmpty && !sawNoticeRow) {
      throw const FeedException(
          Copy.theResponseIsMissingRequiredInformationTry);
    }
    return entries;
  }

  List<DetailEntry> _parseSubCommentEntries(
    List<dynamic> rows, {
    String? parentId,
    String? parentAuthor,
    List<PostImage> parentImages = const [],
  }) {
    final normalizedParentId = parentId?.trim() ?? '';
    final normalizedParentAuthor = parentAuthor?.trim() ?? '';
    final staged = <({
      Map<String, dynamic> row,
      Map<String, dynamic> user,
      String id,
      String author,
      List<PostImage> rawImages,
      bool hasOwnPhotoText,
      String replyTargetId,
      String replyTargetAuthor,
      Map<String, dynamic> replyComment,
      Map<String, dynamic> replyCommentUser,
      String replyTargetUserName,
      List<PostImage> replyCommentImages,
    })>[];

    for (final raw in rows) {
      final row = asMap(raw);
      final user = asMap(row['user']);
      final entryId = '${row['idstr'] ?? row['id'] ?? user['id'] ?? ''}'.trim();
      if (entryId.isEmpty || user.isEmpty)
        throw const FeedException(
            Copy.theResponseIsMissingRequiredInformationTry);
      final author = '${user['screen_name'] ?? '微博用户'}';
      final rawImages = parseCommentImages(row, subComment: true);
      final replyComment = asMap(row['reply_comment']);
      final replyTargetId =
          '${replyComment['idstr'] ?? replyComment['id'] ?? ''}'.trim();
      final replyCommentUser = asMap(replyComment['user']);
      final replyTargetUserName =
          plainText('${replyCommentUser['screen_name'] ?? ''}').trim();
      final replyTargetAuthor = replyTargetUserName.isNotEmpty
          ? replyTargetUserName
          : _extractReplyTargetAuthor(plainText('${row['text'] ?? ''}'));
      final replyCommentImages = replyComment.isNotEmpty
          ? parseCommentImages(replyComment)
          : const <PostImage>[];
      staged.add((
        row: row,
        user: user,
        id: entryId,
        author: author,
        rawImages: rawImages,
        hasOwnPhotoText: hasOwnCommentPhotoTextSignal(row),
        replyTargetId: replyTargetId,
        replyTargetAuthor: replyTargetAuthor,
        replyComment: replyComment,
        replyCommentUser: replyCommentUser,
        replyTargetUserName: replyTargetUserName,
        replyCommentImages: replyCommentImages,
      ));
    }

    final entries = <DetailEntry>[];
    for (final item in staged) {
      var images = item.rawImages;
      if (images.isNotEmpty && !item.hasOwnPhotoText) {
        final targets = <List<PostImage>>[];
        if (item.replyCommentImages.isNotEmpty) {
          targets.add(item.replyCommentImages);
        }
        if (item.replyTargetId.isNotEmpty) {
          if (item.replyTargetId == normalizedParentId &&
              parentImages.isNotEmpty) {
            targets.add(parentImages);
          }
          for (final other in staged) {
            if (other.id != item.id &&
                other.id == item.replyTargetId &&
                other.rawImages.isNotEmpty) {
              targets.add(other.rawImages);
            }
          }
        }
        if (item.replyTargetAuthor.isNotEmpty) {
          if (item.replyTargetAuthor == normalizedParentAuthor &&
              parentImages.isNotEmpty) {
            targets.add(parentImages);
          }
          for (final other in staged) {
            if (other.id != item.id &&
                other.author.trim() == item.replyTargetAuthor &&
                other.rawImages.isNotEmpty) {
              targets.add(other.rawImages);
            }
          }
        }
        if (item.replyTargetId.isEmpty &&
            item.replyTargetAuthor.isEmpty &&
            parentImages.isNotEmpty) {
          targets.add(parentImages);
        }
        images = stripInheritedCommentImages(images, targets);
      }

      final row = item.row;
      final user = item.user;
      final emojiImages = <String, String>{};
      final rawText = '${row['text'] ?? ''}';
      final markup = images.isEmpty ? rawText : stripCommentImageLabel(rawText);
      final imageAnchors = <(int, int), String>{};
      final webAnchors = <(int, int), String>{};
      var text = plainText(
        markup,
        emojiImages: emojiImages,
        imageAnchors: imageAnchors,
        webAnchors: webAnchors,
      );
      if (images.isNotEmpty) text = _stripBareCommentLabel(text);
      final webLinks = combineTextLinks(
        text,
        imageAnchors: imageAnchors,
        webAnchors: webAnchors,
      );
      final strongReplyToId = (item.replyTargetId.isNotEmpty &&
              item.replyTargetId != '0' &&
              item.replyTargetId != item.id)
          ? item.replyTargetId
          : null;
      ReplyTargetSummary? replyTarget;
      if (strongReplyToId != null) {
        final rawSummaryUid =
            '${item.replyCommentUser['idstr'] ?? item.replyCommentUser['id'] ?? ''}'
                .trim();
        final rawReplyMarkup =
            '${item.replyComment['text'] ?? row['reply_original_text'] ?? ''}';
        final summaryImages =
            List<PostImage>.unmodifiable(item.replyCommentImages);
        final summaryMarkup = summaryImages.isEmpty
            ? rawReplyMarkup
            : stripCommentImageLabel(rawReplyMarkup);
        final summaryEmojiImages = <String, String>{};
        final summaryImageAnchors = <(int, int), String>{};
        final summaryWebAnchors = <(int, int), String>{};
        var summaryText = plainText(
          summaryMarkup,
          emojiImages: summaryEmojiImages,
          imageAnchors: summaryImageAnchors,
          webAnchors: summaryWebAnchors,
        );
        if (summaryImages.isNotEmpty) {
          summaryText = _stripBareCommentLabel(summaryText);
        }
        final summaryWebLinks = combineTextLinks(
          summaryText,
          imageAnchors: summaryImageAnchors,
          webAnchors: summaryWebAnchors,
        );
        final nestedReply = asMap(item.replyComment['reply_comment']);
        final nestedId =
            '${nestedReply['idstr'] ?? nestedReply['id'] ?? ''}'.trim();
        final parentReplyId = (nestedId.isNotEmpty &&
                nestedId != '0' &&
                nestedId != strongReplyToId &&
                nestedId != item.id)
            ? nestedId
            : null;
        replyTarget = ReplyTargetSummary(
          id: strongReplyToId,
          author: item.replyTargetUserName,
          uid: RegExp(r'^[1-9]\d*$').hasMatch(rawSummaryUid)
              ? rawSummaryUid
              : null,
          avatar: imageUrl(item.replyCommentUser['profile_image_url']) ??
              imageUrl(item.replyCommentUser['avatar_hd']),
          text: summaryText,
          time: '${item.replyComment['created_at'] ?? ''}',
          images: summaryImages,
          emojiImages: Map.unmodifiable(summaryEmojiImages),
          mentionLinks: parseMentionLinks(summaryMarkup),
          superTopicLinks: parseSuperTopicLinks(summaryMarkup),
          webLinks: summaryWebLinks,
          parentReplyId: parentReplyId,
        );
      }
      entries.add(DetailEntry(
          id: item.id,
          uid: RegExp(r'^[1-9]\d*$')
                  .hasMatch('${user['idstr'] ?? user['id'] ?? ''}')
              ? '${user['idstr'] ?? user['id']}'
              : null,
          author: item.author,
          identity: UserIdentity.fromJson(user),
          avatar: imageUrl(user['profile_image_url']) ??
              imageUrl(user['avatar_hd']),
          text: text,
          emojiImages: Map.unmodifiable(emojiImages),
          mentionLinks: parseMentionLinks(markup),
          superTopicLinks: parseSuperTopicLinks(markup),
          webLinks: webLinks,
          images: images,
          hasOwnPhotoText: item.hasOwnPhotoText,
          replyToId: strongReplyToId,
          replyTarget: replyTarget,
          liked: weiboFlag(row['liked']),
          likeCount: integer(row['like_count']) ?? integer(row['like_counts']),
          time: '${row['created_at'] ?? ''}',
          region: normalizeRegion(
              row['region_name'] ?? row['ip_location'] ?? row['source']),
          replyCount: integer(row['total_number']) ??
              integer(row['reply_count']) ??
              (row['comments'] is List
                  ? (row['comments'] as List).length
                  : null)));
    }
    return entries;
  }
}

/// Labels Weibo puts in comment text where a comment photo was attached.
const commentImageLabels = ['评论配图', '查看图片'];
const _extraCommentImageLabels = ['图片', '图片评论', '查看动图', '实况图片', '动图'];
final _commentLabel = commentImageLabels.map(RegExp.escape).join('|');
final _commentLabelAnchor = RegExp(
    '<a\\b[^>]*>(?:(?!</a>)[\\s\\S])*?(?:$_commentLabel)(?:(?!</a>)[\\s\\S])*?</a>',
    caseSensitive: false);
final _commentLabelTail = RegExp('(?:\\s*(?:$_commentLabel))+\\s*\$');

bool _isCommentImageLabel(String label) {
  final trimmed = label.trim();
  if (trimmed.isEmpty) return false;
  if (commentImageLabels.contains(trimmed) ||
      _extraCommentImageLabels.contains(trimmed)) {
    return true;
  }
  return commentImageLabels.any(trimmed.startsWith);
}

bool _isCommentPhotoUrl(Uri uri) {
  if (!isPostImageUrl(uri)) return false;
  if (uri.host == 'h5.sinaimg.cn' &&
      (uri.path.startsWith('/upload/') ||
          uri.path.startsWith('/m/emoticon/'))) {
    return false;
  }
  return true;
}

/// Comment text without the photo placeholder, once the photo itself is shown.
String stripCommentImageLabel(String markup) =>
    markup.replaceAll(_commentLabelAnchor, '');

String _stripBareCommentLabel(String text) =>
    text.replaceFirst(_commentLabelTail, '');

const _singlePicInfoKeys = {
  'thumbnail',
  'bmiddle',
  'large',
  'largest',
  'original',
  'mw2000',
  'orj360',
  'orj480',
  'wap360',
  'wap720',
  'mw690',
  'pic_small',
  'pic_middle',
  'pic_large',
  'pic_big',
  'pic_ori',
  'url',
  'pic_url',
  'image_url',
  'large_url',
  'thumb_url',
};

bool _looksLikeSinglePicInfo(Map<String, dynamic> map) {
  for (final key in _singlePicInfoKeys) {
    final value = map[key];
    if (imageUrl(value) != null) return true;
    if (value is Map && imageUrl(asMap(value)['url']) != null) return true;
  }
  return false;
}

final _commentImagePath = RegExp(
  r'(?:\.(?:avif|gif|heic|jpeg|jpg|png|webp)|/[0-9a-f]{20,64}&\d+)$',
  caseSensitive: false,
);

String? _directCommentPhotoUrl(Object? value) {
  final url = imageUrl(value);
  if (url == null) return null;
  final uri = Uri.parse(url);
  final sinaimg = uri.host == 'sinaimg.cn' || uri.host.endsWith('.sinaimg.cn');
  return sinaimg &&
          _commentImagePath.hasMatch(uri.path) &&
          _isCommentPhotoUrl(uri)
      ? url
      : null;
}

final _replyTargetPrefix = RegExp(r'^回复\s*@([^\s:：]+)\s*[:：]');

String _extractReplyTargetAuthor(String text) =>
    _replyTargetPrefix.firstMatch(text.trimLeft())?.group(1)?.trim() ?? '';

bool _isPhotoUrlStructEntity(Map<String, dynamic> entity) {
  final label = plainText('${entity['url_title'] ?? entity['title'] ?? ''}');
  final objectType = '${entity['object_type'] ?? ''}'.toLowerCase();
  final isPhotoEntity = _isCommentImageLabel(label) ||
      const {'pic', 'picture', 'image'}.contains(objectType);
  // Allow untyped pic-only url_struct entries (desktop comments sometimes
  // omit url_title/object_type and carry only pic_ids/pic_infos), but skip
  // explicitly non-photo entities so quoted/link metadata never leaks into
  // text-only replies.
  return isPhotoEntity || (objectType.isEmpty && label.isEmpty);
}

bool _urlStructShortInText(
    Map<String, dynamic> entity, String markup, String rawText) {
  final short = webUrl(entity['short_url']);
  if (short == null) return false;
  final uri = Uri.parse(short);
  final candidates = [
    short,
    uri.replace(scheme: 'http').toString(),
    uri.replace(scheme: 'https').toString(),
  ];
  return candidates.any((url) => markup.contains(url) || rawText.contains(url));
}

bool _urlStructHasPhotoPayload(Map<String, dynamic> entity) {
  final picIds = entity['pic_ids'];
  if (picIds is List &&
      picIds.any((id) => '$id'.trim().isNotEmpty && '$id'.trim() != '0')) {
    return true;
  }
  final picInfos = entity['pic_infos'];
  if (picInfos is List && picInfos.isNotEmpty) return true;
  if (asMap(picInfos).isNotEmpty) return true;
  if (entity['pic'] != null || entity['pics'] != null) return true;
  for (final source in [
    entity['long_url'],
    entity['h5_target_url'],
    entity['ori_url'],
    entity['short_url'],
  ]) {
    if (_directCommentPhotoUrl(source) != null) return true;
  }
  return false;
}

bool _hasCommentPhotoTextLabel(String markup, String rawText) {
  final allLabels = [...commentImageLabels, ..._extraCommentImageLabels];
  if (allLabels.any(markup.contains)) {
    for (final anchor in html.parseFragment(markup).querySelectorAll('a')) {
      final label =
          (anchor.querySelector('.surl-text')?.text ?? anchor.text).trim();
      if (!_isCommentImageLabel(label)) continue;
      final hasRef = [
        anchor.attributes['href'],
        anchor.attributes['data-url'],
        anchor.attributes['data-pid'],
        anchor.attributes['data-pids'],
      ].any((attr) {
        final trimmed = (attr ?? '').trim();
        return trimmed.isNotEmpty && trimmed != '#';
      });
      if (hasRef) return true;
    }
  }
  return _commentLabelTail.hasMatch(plainText(markup)) ||
      _commentLabelTail.hasMatch(rawText.trim());
}

bool hasOwnCommentPhotoTextSignal(Map<String, dynamic> row) {
  final markup = '${row['text'] ?? ''}';
  final rawText = '${row['text_raw'] ?? ''}';
  if (_hasCommentPhotoTextLabel(markup, rawText)) return true;
  final entities = row['url_struct'];
  if (entities is List) {
    for (final raw in entities) {
      final entity = asMap(raw);
      if (!_isPhotoUrlStructEntity(entity)) continue;
      if (_urlStructHasPhotoPayload(entity) &&
          _urlStructShortInText(entity, markup, rawText)) {
        return true;
      }
    }
  }
  return false;
}

/// Drops the attachment only when one target accounts for every image.
List<PostImage> stripInheritedCommentImages(
        List<PostImage> images, Iterable<List<PostImage>> targets) =>
    images.isNotEmpty &&
            targets.any((target) => _allImagesMatchTarget(images, target))
        ? const <PostImage>[]
        : images;

bool _allImagesMatchTarget(List<PostImage> candidate, List<PostImage> target) =>
    candidate.isNotEmpty &&
    target.isNotEmpty &&
    candidate.every((img) => target.any(img.matches));

/// Reads every comment photo shape: mobile `pic`/`pics`, desktop
/// `pic_ids` + `pic_infos`, `url_struct` entities, `mix_media_info`,
/// bare `pid`s and links to the photo inside the comment text.
List<PostImage> parseCommentImages(Map<String, dynamic> row,
    {bool subComment = false}) {
  final rawMarkup = '${row['text'] ?? ''}';
  final rawText = '${row['text_raw'] ?? ''}';
  final hasPhotoLabel = _hasCommentPhotoTextLabel(rawMarkup, rawText);
  final images = <PostImage>[];
  final synthesizedFlags = <bool>[];
  void add(PostImage? image, {bool synthesized = false}) {
    if (image == null) return;
    final normalized = image.withLargeFallback();
    final existingIndex = images.indexWhere(normalized.matches);
    if (existingIndex >= 0) {
      final existing = images[existingIndex];
      if (synthesizedFlags[existingIndex] && !synthesized) {
        images[existingIndex] = normalized.withFallback(existing);
        synthesizedFlags[existingIndex] = false;
      } else {
        images[existingIndex] = existing.withFallback(normalized);
      }
      return;
    }
    if (images.length >= 18) return;
    images.add(normalized);
    synthesizedFlags.add(synthesized);
  }

  void addFromInfo(String id, Object? info) {
    final data = asMap(info);
    if (data.isNotEmpty) {
      final parsed = parsePostImages({
        'pics': [
          {'pid': id}
        ],
        'pic_infos': {id: data},
      });
      if (parsed.isNotEmpty) {
        add(parsed.first);
        return;
      }
    }
    final fallback = _commentImageFromId(id);
    if (fallback != null) add(fallback, synthesized: true);
  }

  void addPicInfos(Object? rawInfos) {
    if (rawInfos is List) {
      for (final item in rawInfos) {
        final data = asMap(item);
        if (data.isEmpty) continue;
        final id = '${data['pid'] ?? data['pic_id'] ?? ''}';
        if (id.isNotEmpty) {
          addFromInfo(id, data);
        } else {
          parsePostImages({
            'pics': [data]
          }).forEach(add);
        }
      }
      return;
    }
    final map = asMap(rawInfos);
    if (map.isEmpty) return;
    if (_looksLikeSinglePicInfo(map)) {
      final id = '${map['pid'] ?? map['pic_id'] ?? ''}';
      if (id.isNotEmpty) {
        addFromInfo(id, map);
      } else {
        parsePostImages({
          'pics': [map]
        }).forEach(add);
      }
      return;
    }
    for (final entry in map.entries) {
      final key = entry.key;
      final value = entry.value;
      if (value is Map) {
        final data = asMap(value);
        final id = '${data['pid'] ?? data['pic_id'] ?? key}';
        addFromInfo(id, data);
      } else if (value is String) {
        final url = imageUrl(value);
        if (url != null && _isCommentPhotoUrl(Uri.parse(url))) {
          add(PostImage(thumbnailUrl: url, fullUrl: url));
        }
      }
    }
  }

  Iterable<String> ids(Object? value) => value is List
      ? value
          .map((id) => '$id'.trim())
          .where((id) => id.isNotEmpty && id != '0')
      : const [];

  final infos = asMap(row['pic_infos']);

  void addPicValue(Object? raw, Map<String, dynamic> lookupInfos) {
    if (raw == null) return;
    if (raw is List) {
      for (final item in raw) {
        addPicValue(item, lookupInfos);
      }
      return;
    }
    if (raw is String) {
      final url = imageUrl(raw);
      if (url != null && _isCommentPhotoUrl(Uri.parse(url))) {
        add(PostImage(thumbnailUrl: url, fullUrl: url));
      } else {
        addFromInfo(raw.trim(), lookupInfos[raw.trim()]);
      }
      return;
    }
    if (raw is Map) {
      final pic = asMap(raw);
      if (pic.isEmpty) return;
      final id = '${pic['pid'] ?? pic['pic_id'] ?? ''}'.trim();
      final hasDirectInfo = id.isNotEmpty || _looksLikeSinglePicInfo(pic);
      if (hasDirectInfo) {
        final merged = id.isNotEmpty && lookupInfos[id] is Map
            ? {...asMap(lookupInfos[id]), ...pic}
            : pic;
        final parsed = parsePostImages({
          'pics': [merged],
          if (id.isNotEmpty && lookupInfos[id] != null)
            'pic_infos': {id: lookupInfos[id]},
        });
        if (parsed.isNotEmpty) {
          parsed.forEach(add);
        } else if (id.isNotEmpty) {
          addFromInfo(id, lookupInfos[id]);
        }
        return;
      }
      // Map keyed by pic_id or numeric index.
      for (final entry in pic.entries) {
        if (entry.value is Map) {
          final nested = asMap(entry.value);
          final nestedId = '${nested['pid'] ?? nested['pic_id'] ?? entry.key}';
          addFromInfo(nestedId, nested);
        } else {
          addPicValue(entry.value, lookupInfos);
        }
      }
    }
  }

  parsePostImages(row).forEach(add);

  final mixItems = asMap(row['mix_media_info'])['items'];
  if (mixItems is List) {
    for (final raw in mixItems) {
      final item = asMap(raw);
      if (item['type'] != 'pic') continue;
      final data = asMap(item['data']);
      final id = '${data['pic_id'] ?? data['pid'] ?? item['id'] ?? ''}'.trim();
      if (id.isNotEmpty) {
        addFromInfo(id, data.isNotEmpty ? data : infos[id]);
      } else if (data.isNotEmpty) {
        addPicValue(data, infos);
      }
    }
  }

  addPicValue(row['pic'], infos);
  addPicValue(row['pics'], infos);
  addPicValue(row['comment_pic'], infos);
  addPicValue(row['comment_pics'], infos);
  addPicValue(row['pic_struct'], infos);

  for (final id in ids(row['pic_ids'])) {
    addFromInfo(id, infos[id]);
  }
  final entities = row['url_struct'];
  if (entities is List) {
    for (final raw in entities) {
      final entity = asMap(raw);
      final label =
          plainText('${entity['url_title'] ?? entity['title'] ?? ''}');
      final objectType = '${entity['object_type'] ?? ''}'.toLowerCase();
      final isPhotoEntity = _isCommentImageLabel(label) ||
          const {'pic', 'picture', 'image'}.contains(objectType);
      if (!_isPhotoUrlStructEntity(entity)) continue;
      if (subComment &&
          webUrl(entity['short_url']) != null &&
          !_urlStructShortInText(entity, rawMarkup, rawText) &&
          !hasPhotoLabel) {
        continue;
      }
      final entityInfos = asMap(entity['pic_infos']);
      final mergedInfos = {...infos, ...entityInfos};
      final entityIds = ids(entity['pic_ids']).toList();
      for (final id in entityIds) {
        addFromInfo(id, entityInfos[id] ?? infos[id]);
      }
      addPicInfos(entity['pic_infos']);
      addPicValue(entity['pic'], mergedInfos);
      addPicValue(entity['pics'], mergedInfos);
      if (isPhotoEntity) {
        final sources = [
          entity['long_url'],
          entity['h5_target_url'],
          entity['ori_url'],
          entity['short_url'],
        ];
        for (final source in sources) {
          final url = _directCommentPhotoUrl(source);
          if (url != null) {
            add(PostImage(thumbnailUrl: url, fullUrl: url));
            break;
          }
        }
      }
    }
  }
  final rawPicIds = row['pic_ids'];
  if (rawPicIds is! List || rawPicIds.isNotEmpty) {
    addPicInfos(row['pic_infos']);
  }
  for (final url in _commentAnchorImageUrls(rawMarkup)) {
    add(PostImage(thumbnailUrl: url, fullUrl: url));
  }
  for (final pid in _commentAnchorPhotoIds(rawMarkup)) {
    addFromInfo(pid, infos[pid]);
  }
  return List.unmodifiable(images);
}

Iterable<String> _commentAnchorPhotoIds(String markup) sync* {
  final allLabels = [...commentImageLabels, ..._extraCommentImageLabels];
  if (!allLabels.any(markup.contains)) return;
  for (final anchor in html.parseFragment(markup).querySelectorAll('a')) {
    final label =
        (anchor.querySelector('.surl-text')?.text ?? anchor.text).trim();
    if (!_isCommentImageLabel(label)) continue;
    for (final attr in [
      anchor.attributes['data-pid'],
      anchor.attributes['data-pids'],
    ]) {
      if (attr == null || attr.trim().isEmpty) continue;
      for (final rawId in attr.split(RegExp(r'[\s,]+'))) {
        final id = rawId.trim();
        if (id.isNotEmpty) yield id;
      }
    }
  }
}

Iterable<String> _commentAnchorImageUrls(String markup) sync* {
  final allLabels = [...commentImageLabels, ..._extraCommentImageLabels];
  if (!allLabels.any(markup.contains)) return;
  for (final anchor in html.parseFragment(markup).querySelectorAll('a')) {
    final label =
        (anchor.querySelector('.surl-text')?.text ?? anchor.text).trim();
    if (!_isCommentImageLabel(label)) continue;
    for (final attr in [
      anchor.attributes['href'],
      anchor.attributes['data-url'],
    ]) {
      final url = _directCommentPhotoUrl(attr);
      if (url != null) {
        yield url;
        break;
      }
    }
  }
}

PostImage? _commentImageFromId(String id) => weiboImageFromPicId(id);

/// Orders replies newest first, with undated replies after dated ones.
List<DetailEntry> sortRepliesByTime(Iterable<DetailEntry> replies) {
  final list = replies.toList(growable: false);
  if (list.length < 2) return list;
  final keyed = [
    for (final (index, entry) in list.indexed)
      (
        entry: entry,
        index: index,
        time: parseWeiboTime(entry.time.trim()),
        id: BigInt.tryParse(entry.id),
      ),
  ];
  keyed.sort((a, b) {
    final time = _compareNewestFirst(a.time, b.time);
    if (time != 0) return time;
    final id = _compareNewestFirst(a.id, b.id);
    if (id != 0) return id;
    return a.index.compareTo(b.index);
  });
  return [for (final item in keyed) item.entry];
}

int _compareNewestFirst<T extends Comparable<T>>(T? a, T? b) {
  if (a == null) return b == null ? 0 : 1;
  if (b == null) return -1;
  return b.compareTo(a);
}
