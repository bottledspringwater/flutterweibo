import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../feed/post_snapshot.dart';
import '../../identity/user_identity.dart';
import '../../l10n/copy.dart';
import '../../performance/fast_patterns.dart';
import '../edit_history.dart';
import 'detail_models.dart';
import 'entry_parser.dart';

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
    final hasExplicitEmptyList =
        (data is List && data.isEmpty) || (nested is List && nested.isEmpty);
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
        post.remove('longText');
        post.remove('continue_tag');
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
        _mayHaveMoreMedia(post)) {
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
    final dropPhantomPicNum =
        (!mobile.hasTruncatedMedia && post.hasTruncatedMedia) ||
            (!stopExtras &&
                !skipDesktop &&
                post.mediaItems.length < 9 &&
                post.hasTruncatedMedia);
    favorited ??= initial?.favorited;
    if (dropPhantomPicNum ||
        post.favorited != favorited ||
        post.favoritedObservedAt != null) {
      post = postFromSnapshot({
        ...postToSnapshot(post),
        if (dropPhantomPicNum) 'picNum': null,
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
      post.hasTruncatedMedia ||
      postMayHaveRicherDesktopInlineLinks(post) ||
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
          return parseCursorEntries(json, json['data'], cursor,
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
      return parseCursorEntries(data, data['data'], mobileCursor,
          source: 'mobile');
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
    final entries = parseDetailEntries(data['data'], tab);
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
              param.startsWith('flow=') &&
              isAsciiDigits(param.substring(5))) {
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
    return parseCursorEntries(json, json['data'], cursor,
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
            parseCursorEntries(json, json['data'], null, source: 'desktop');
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
            parseCursorEntries(data, data['data'], null, source: 'mobile');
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
        mobileEntries = parseDetailEntries(data['data'], DetailTab.comments);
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
        return parseCursorEntries(json, json['data'], cursor,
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
    return parseCursorEntries(json, json['data'], mobileCursor,
        extra: const {'_source': 'mobile'},
        sortByTimeDesc: byTime,
        subComment: true);
  }
}
