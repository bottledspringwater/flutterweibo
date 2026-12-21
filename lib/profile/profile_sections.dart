import '../messages/chat_links.dart' show sharedWeiboPostId;
import '../detail/post_detail_api.dart' show parseCommentImages;
import '../feed/feed_data.dart';
import '../l10n/copy.dart';

/// A destination discovered from the current user's server response.
class ProfileSection {
  const ProfileSection({
    required this.id,
    required this.label,
    this.container,
    this.fallbackContainer,
    this.desktopName,
    this.filters = const [],
  });

  final String id, label;
  final String? container, fallbackContainer, desktopName;
  final List<ProfileSection> filters;

  bool get isPosts => desktopName == 'feed' || id == 'weibo' || id == 'feed';
  bool get isSupported =>
      (container?.isNotEmpty ?? false) ||
      (fallbackContainer?.isNotEmpty ?? false) ||
      const {
        'feed',
        'home',
        'select',
        'album',
        'article',
        'audio',
        'superTopic',
        'video',
        'miniVideo',
        'newVideo',
        'videoLikes',
        'videoCollection',
        'albumDetail'
      }.contains(desktopName ?? id);
}

/// Synthetic native sub-sections are not top-level website tab names.
Uri profileSectionWebUri(String uid, ProfileSection section) {
  final parent = switch (section.desktopName) {
    'videoLikes' || 'videoCollection' => 'newVideo',
    'albumDetail' => 'album',
    final String name => name,
    null => 'feed',
  };
  return Uri.https('weibo.com', '/u/$uid', {'tabtype': parent});
}

class ProfileSectionLink {
  const ProfileSectionLink(
      {required this.title, required this.url, this.image});
  final String title, url;
  final String? image;
}

class ProfileSectionPage {
  const ProfileSectionPage({
    this.posts = const [],
    this.images = const [],
    this.links = const [],
    this.next,
  });
  final List<WeiboPost> posts;
  final List<PostImage> images;
  final List<ProfileSectionLink> links;
  final FeedCursor? next;
}

class ProfileSectionsApi {
  ProfileSectionsApi({required this.getJson});
  final Future<Map<String, dynamic>> Function(Uri) getJson;

  static bool _isAccountChanged(Object error) =>
      error is FeedException &&
      (error.effectiveKind == FeedErrorKind.accountChanged ||
          error.displayMessage == Copy.yourAccountHasChanged ||
          error.displayMessage == Copy.yourLoginHasChangedTryAgain2 ||
          error.displayMessage == Copy.yourLoginHasChangedRefreshToCheck2 ||
          error.displayMessage == Copy.yourLoginHasChangedRefreshToCheck ||
          error.displayMessage == Copy.yourLoginHasChangedTryAgain);

  Future<ProfileSectionPage> _fetchMobileContainer(
    String uid,
    String containerId,
    _SectionContent content, {
    FeedCursor? cursor,
    bool tagFallbackContainer = false,
  }) async {
    final data = await _request('m.weibo.cn', '/api/container/getIndex', {
      'type': 'uid',
      'value': uid,
      'containerid': containerId,
      'openApp': '0',
      ...?cursor?.parameters,
    });
    content.collect(data['cards']);
    final info = asMap(data['cardlistInfo'] ?? data['pageInfo']);
    content.addLink('', info['scheme']);
    final since = _continuation(info['since_id'], zeroEnds: true);
    final page = integer(info['page']);
    final rawNext = since != null
        ? {'since_id': since}
        : page != null && page > 0
            ? {'page': '$page'}
            : null;
    final next = rawNext == null
        ? null
        : FeedCursor({
            ...rawNext,
            if (tagFallbackContainer) 'containerid': containerId,
          });
    return content.page(_progress(next, cursor));
  }

  Future<ProfileSectionPage> fetch(String uid, ProfileSection section,
      {FeedCursor? cursor}) async {
    if (!RegExp(r'^\d+$').hasMatch(uid)) {
      throw const FeedException(Copy.invalidUserId);
    }
    final name = section.desktopName ?? section.id;
    final content = _SectionContent(
        album: const {'album', 'albumDetail'}.contains(name) ||
            const {'相册', 'album', 'photos'}
                .contains(section.label.trim().toLowerCase()));
    // Server containers take precedence over equivalent desktop renderers.
    if ((section.container?.isNotEmpty ?? false) &&
        !const {'albumDetail', 'videoCollection'}
            .contains(section.desktopName)) {
      return _fetchMobileContainer(uid, section.container!, content,
          cursor: cursor);
    }
    final fallback = section.fallbackContainer;
    if (cursor != null &&
        fallback != null &&
        fallback.isNotEmpty &&
        cursor.parameters['containerid'] == fallback) {
      return _fetchMobileContainer(uid, fallback, content,
          cursor: cursor, tagFallbackContainer: true);
    }

    late final ProfileSectionPage desktopPage;
    try {
      desktopPage =
          await _fetchDesktop(uid, section, name, content, cursor: cursor);
    } catch (desktopError) {
      final expired = desktopError is FeedException &&
          desktopError.needsSession &&
          !desktopError.rateLimited &&
          desktopError.effectiveKind == FeedErrorKind.sessionExpired;
      if (stopsFetch(desktopError) &&
          !(expired &&
              cursor == null &&
              fallback != null &&
              fallback.isNotEmpty)) rethrow;
      if (cursor == null &&
          !_isAccountChanged(desktopError) &&
          fallback != null &&
          fallback.isNotEmpty) {
        try {
          return await _fetchMobileContainer(
            uid,
            fallback,
            _SectionContent(album: content.album),
            tagFallbackContainer: true,
          );
        } catch (mobileError) {
          if (stopsFetch(mobileError) || _isAccountChanged(mobileError))
            rethrow;
          if (content.posts.isNotEmpty ||
              content.images.isNotEmpty ||
              content.links.isNotEmpty) {
            return content.page(null);
          }
        }
      }
      rethrow;
    }
    if (cursor == null &&
        (name == 'home' || name == 'select') &&
        desktopPage.posts.isEmpty &&
        desktopPage.images.isEmpty &&
        desktopPage.links.isEmpty &&
        fallback != null &&
        fallback.isNotEmpty) {
      try {
        return await _fetchMobileContainer(
          uid,
          fallback,
          _SectionContent(album: content.album),
          tagFallbackContainer: true,
        );
      } catch (mobileError) {
        if (stopsFetch(mobileError) || _isAccountChanged(mobileError))
          rethrow;
      }
    }
    return desktopPage;
  }

  Future<ProfileSectionPage> _fetchDesktop(
    String uid,
    ProfileSection section,
    String name,
    _SectionContent content, {
    FeedCursor? cursor,
  }) async {
    final page = integer(cursor?.parameters['page']) ?? 1;
    final value = cursor?.parameters['cursor'] ?? '0';
    switch (name) {
      case 'home':
      case 'select':
        if (cursor == null) {
          try {
            final featured = await _request(
                'weibo.com', '/ajax/profile/featuredetail', {'uid': uid});
            for (final type in ['mblog', 'video', 'topic']) {
              final block = asMap(featured[type]);
              content.collect(block['list']);
              final rows = block['list'];
              if (weiboFlag(block['hasMore']) == true ||
                  (rows is List &&
                      (integer(block['total']) ?? 0) > rows.length)) {
                content.addLink(
                    plainText('${block['title'] ?? ''}'),
                    Uri.https('weibo.com', '/u/page/feature/$uid/$type')
                        .toString());
              }
            }
          } catch (error) {
            if (stopsFetch(error) || _isAccountChanged(error)) rethrow;
          }
        }
        try {
          final data = await _request('weibo.com', '/ajax/profile/myhot',
              {'uid': uid, 'page': '$page', 'feature': '2'});
          content.collect(data['list']);
          return content.page(_pageNext(data['list'], page, cursor));
        } catch (error) {
          if (stopsFetch(error) || _isAccountChanged(error)) rethrow;
          if (cursor == null &&
              (section.fallbackContainer?.isEmpty ?? true) &&
              (content.posts.isNotEmpty ||
                  content.images.isNotEmpty ||
                  content.links.isNotEmpty)) {
            return content.page(null);
          }
          rethrow;
        }
      case 'feed':
      case 'article':
        final data = await _request('weibo.com', '/ajax/statuses/mymblog', {
          'uid': uid,
          'page': '$page',
          'feature': name == 'article' ? '10' : '0',
          if (cursor?.parameters['since_id'] != null)
            'since_id': cursor!.parameters['since_id']!,
        });
        content.collect(data['list']);
        if (weiboFlag(data['bottom_tips_visible']) == true)
          return content.page(null);
        final since = _continuation(data['since_id'], zeroEnds: true);
        final rows = data['list'];
        if (rows is! List)
          throw const FeedException(Copy.noUsableContentReturnedTryAgainLater);
        if (rows.isEmpty && since == null) return content.page(null);
        // Filtered pages may be empty while the server still has older matches.
        if (rows.isEmpty && since == cursor?.parameters['since_id'])
          return content.page(null);
        return content.page(FeedCursor(
            {'page': '${page + 1}', if (since != null) 'since_id': since}));
      case 'audio':
      case 'newVideo':
      case 'videoLikes':
      case 'miniVideo':
      case 'video':
        final endpoint = switch (name) {
          'audio' => '/ajax/profile/getAudioList',
          'newVideo' => '/ajax/profile/getWaterFallContent',
          'videoLikes' => '/ajax/profile/getLikeList',
          'miniVideo' => '/ajax/profile/gettinyvideo',
          _ => '/ajax/profile/getprofilevideolist',
        };
        final data = await _request('weibo.com', endpoint, {
          name == 'audio' ? 'profile_uid' : 'uid': uid,
          'cursor': value,
          if (name == 'miniVideo') 'count': '20',
        });
        final rows = data['list'];
        if (rows is List) {
          for (final raw in rows) {
            final row = asMap(raw);
            content.collect(name == 'video' ? row['video_detail_vo'] : row);
          }
        }
        final nextValue = _continuation(data['next_cursor']);
        return content.page(_progress(
            nextValue == null ? null : FeedCursor({'cursor': nextValue}),
            cursor));
      case 'albumDetail':
        final data =
            await _request('weibo.com', '/ajax/profile/getAlbumDetail', {
          'containerid': section.container!,
          'since_id': cursor?.parameters['since_id'] ?? '0'
        });
        content.collect(data['list']);
        final nextValue = _continuation(data['since_id'], zeroEnds: true);
        return content.page(_progress(
            nextValue == null ? null : FeedCursor({'since_id': nextValue}),
            cursor));
      case 'videoCollection':
        final data =
            await _request('weibo.com', '/ajax/profile/getCollectionList', {
          'cid': section.container!,
          'cursor': cursor?.parameters['cursor'] ?? '',
          'tab_code': '0',
          'has_header': '${cursor == null}'
        });
        content.collect(data['list']);
        // The official default collection view is a single chapter overview.
        return content.page(null);
      case 'album':
        final since = cursor?.parameters['sinceid'] ?? '0';
        final data = await _request('weibo.com', '/ajax/profile/getImageWall', {
          'uid': uid,
          'sinceid': since,
          'has_album': '${since == '0'}',
        });
        for (final raw in (data['album_list'] is List
            ? data['album_list'] as List
            : const [])) {
          final album = asMap(raw);
          final rawId = album['containerid'];
          final id = rawId is String
              ? rawId.replaceFirst('&background=ffffff', '')
              : rawId;
          if (id is String && RegExp(r'^[A-Za-z0-9_-]{1,300}$').hasMatch(id)) {
            content.addLink(
                plainText('${album['pic_title'] ?? album['title'] ?? ''}'),
                Uri.https('weibo.com', '/ajax/profile/getAlbumDetail',
                    {'containerid': id}).toString(),
                imageUrl(album['pic']));
          } else {
            content.collect(raw);
          }
        }
        content.collect(data['list']);
        final nextValue = _continuation(data['since_id'], zeroEnds: true);
        return content.page(_progress(
            nextValue == null ? null : FeedCursor({'sinceid': nextValue}),
            cursor));
      case 'superTopic':
        final data = await _request(
            'weibo.com', '/ajax/profile/getSuperTopicInfo', {'owner_uid': uid});
        content.collect(asMap(data['soul'])['statuses']);
        final hot = asMap(data['hot']);
        content.collect(hot['statuses']);
        content.addLink('', hot['url']);
        return content.page(null);
      default:
        throw const FeedException(Copy.noUsableContentReturnedTryAgainLater);
    }
  }

  Future<Map<String, dynamic>> _request(
      String host, String path, Map<String, String> parameters) async {
    final json = await getJson(Uri.https(host, path, parameters));
    requireSuccess(json);
    if (json['data'] is! Map)
      throw const FeedException(Copy.noUsableContentReturnedTryAgainLater);
    return asMap(json['data']);
  }

  static FeedCursor? _pageNext(Object? rows, int page, FeedCursor? previous) =>
      rows is List && rows.isNotEmpty
          ? _progress(FeedCursor({'page': '${page + 1}'}), previous)
          : null;

  static String? _continuation(Object? raw, {bool zeroEnds = false}) {
    if (raw != null && raw is! String && raw is! int)
      throw const FeedException(Copy.noUsableContentReturnedTryAgainLater);
    final text = raw?.toString() ?? '';
    return text.isEmpty || text == '-1' || (zeroEnds && text == '0')
        ? null
        : text;
  }

  static FeedCursor? _progress(FeedCursor? next, FeedCursor? previous) =>
      next?.sameAs(previous) == true ? null : next;
}

/// Cards can contain pictures or links without containing a single mblog.
/// Keep their content visible and retain the server's navigation destination.
class _SectionContent {
  _SectionContent({required this.album});

  final bool album;
  final posts = <String, WeiboPost>{};
  final images = <String, PostImage>{};
  final links = <String, ProfileSectionLink>{};
  Object? firstParseError;

  void collect(Object? value, {String? inheritedPostId}) {
    if (value is List) {
      for (final child in value) {
        collect(child, inheritedPostId: inheritedPostId);
      }
      return;
    }
    final row = asMap(value);
    if (row.isEmpty) return;
    final mblog = asMap(row['mblog']);
    final postId = _origin(row, mblog) ?? inheritedPostId;
    // Photo-wall card47 has an associated mblog but represents one photo.
    if (row['pic_middle'] != null || row['pic_big'] != null) {
      final picId = _picId(row['pic_id'] ?? row['pid']);
      final info = {
        ..._mblogPicInfo(mblog, picId),
        ...asMap(row['pic_info']),
      };
      final full = imageUrl(row['pic_big']) ??
          imageUrl(asMap(info['large'])['url']) ??
          imageUrl(row['pic_middle']);
      final thumb = imageUrl(row['pic_middle']) ?? full;
      if (full != null && thumb != null) {
        final liveVideo = _rowLiveVideo(row, info);
        final isGif = thumb.toLowerCase().endsWith('.gif') ||
            full.toLowerCase().endsWith('.gif');
        _addImage(PostImage(
            thumbnailUrl: thumb,
            fullUrl: full,
            originPostId: postId,
            picId: picId,
            mediaType: _rowMediaType(row,
                info: info, liveVideo: liveVideo, isGif: isGif),
            liveVideoUrl: liveVideo));
      }
      return;
    }
    if (mblog.isNotEmpty) {
      collect(mblog, inheritedPostId: postId);
      return;
    }
    if ((row['id'] != null || row['idstr'] != null) &&
        (row['text'] != null || row['text_raw'] != null)) {
      try {
        final post = WeiboPost.fromJson(row);
        if (album && post.images.isNotEmpty) {
          for (final image in post.images) {
            _addImage(image, postId: postId ?? _decimalId(post.id));
          }
        } else if (post.id.isNotEmpty) {
          posts.putIfAbsent(post.id, () => post);
        }
      } catch (error) {
        if (error is FeedException) rethrow;
        firstParseError ??= error;
      }
      return;
    }
    final title = plainText(
            '${row['title'] ?? row['pic_title'] ?? row['title_sub'] ?? row['item_title'] ?? row['name'] ?? row['desc'] ?? row['content1'] ?? ''}')
        .trim();
    final destination = row['scheme'] ?? row['url'] ?? row['page_url'];
    final cover =
        _image(row['pic']) ?? _image(row['page_pic']) ?? _image(row['image']);
    var hasLink = addLink(title, destination, cover);
    final container = '${row['containerid'] ?? ''}';
    if (!hasLink && container.isNotEmpty) {
      hasLink = addLink(
          title,
          Uri.https('m.weibo.cn', '/p/index', {'containerid': container})
              .toString(),
          cover);
    }
    if (row['pid'] != null) {
      final pid = _picId(row['pid']);
      final info = {
        ..._mblogPicInfo(mblog, pid),
        if (pid != null) ...asMap(asMap(row['pic_infos'])[pid]),
        ...asMap(row['pic_info']),
      };
      final parsed = parseCommentImages({
        'pic_ids': [row['pid']],
        if (pid != null && info.isNotEmpty) 'pic_infos': {pid: info},
      });
      final rowLiveVideo = _rowLiveVideo(row, info);
      for (final image in parsed) {
        final liveVideo = rowLiveVideo ?? mediaUrl(image.liveVideoUrl);
        final mediaType = _rowMediaType(row,
                info: info,
                liveVideo: liveVideo,
                isGif: image.isGif,
                fallback: image.mediaType) ??
            image.mediaType;
        _addImage(
            PostImage(
              thumbnailUrl: image.thumbnailUrl,
              fullUrl: image.fullUrl,
              viewerUrl: image.viewerUrl,
              liveVideoUrl: liveVideo,
              mediaType: mediaType,
              width: image.width,
              height: image.height,
              picId: image.picId ?? pid,
              originPostId: image.originPostId ?? postId,
            ),
            postId: postId);
      }
    } else if (cover != null && (!hasLink || (album && postId != null))) {
      final liveVideo = _rowLiveVideo(row);
      final isGif = cover.toLowerCase().endsWith('.gif');
      _addImage(PostImage(
          thumbnailUrl: cover,
          fullUrl: cover,
          originPostId: postId,
          mediaType: _rowMediaType(row, liveVideo: liveVideo, isGif: isGif),
          liveVideoUrl: liveVideo));
    }
    for (final key in [
      'card_group',
      'cards',
      'group',
      'pics',
      'pic_items',
      'items',
      'feeds',
      'list',
      'statuses'
    ]) {
      collect(row[key], inheritedPostId: postId);
    }
  }

  static String? _decimalId(Object? value) {
    final text = value is int || value is String ? '$value' : '';
    return RegExp(r'^[1-9]\d{0,19}$').hasMatch(text) ? text : null;
  }

  static String? _origin(Map<String, dynamic> row, Map<String, dynamic> mblog) {
    for (final value in [
      row['mid'],
      mblog['mid'],
      mblog['idstr'],
      mblog['id']
    ]) {
      if (_decimalId(value) case final id?) return id;
    }
    for (final value in [row['mblogid'], mblog['mblogid']]) {
      if (_decimalId(value) case final id?) return id;
      if (value is String && RegExp(r'^[a-zA-Z0-9]{1,11}$').hasMatch(value)) {
        if (sharedWeiboPostId('https://m.weibo.cn/detail/$value')
            case final id?) {
          return id;
        }
      }
    }
    return null;
  }

  static String? _picId(Object? value) {
    if (value == null) return null;
    final text = '$value'.trim();
    return text.isEmpty || text == '0' ? null : text;
  }

  static Map<String, dynamic> _mblogPicInfo(
      Map<String, dynamic> mblog, String? picId) {
    if (mblog.isEmpty || picId == null) return const {};
    final fromInfos = asMap(asMap(mblog['pic_infos'])[picId]);
    Map<String, dynamic> fromPics = const {};
    final pics = mblog['pics'];
    if (pics is List) {
      for (final raw in pics) {
        final pic = asMap(raw);
        if (_picId(pic['pid'] ?? pic['pic_id']) == picId) {
          fromPics = pic;
          break;
        }
      }
    }
    if (fromPics.isEmpty) return fromInfos;
    if (fromInfos.isEmpty) return fromPics;
    return {...fromInfos, ...fromPics};
  }

  static String? _rowLiveVideo(Map<String, dynamic> row,
      [Map<String, dynamic>? info]) {
    for (final map in [row, if (info != null) info]) {
      for (final key in const [
        'video',
        'videoSrc',
        'video_src',
        'livephoto',
        'live_photo',
      ]) {
        if (mediaUrl(map[key]) case final url?) return url;
      }
    }
    return null;
  }

  static String? _rowMediaType(Map<String, dynamic> row,
      {Map<String, dynamic>? info,
      String? liveVideo,
      bool isGif = false,
      String? fallback}) {
    final candidates = [
      normalizePostMediaType(row['type']),
      if (info != null) normalizePostMediaType(info['type']),
      normalizePostMediaType(fallback),
    ].whereType<String>().toList();
    if (candidates.contains('livephoto')) return 'livephoto';
    if (candidates.isNotEmpty) return candidates.first;
    if (!isGif && isLikelyLivePhotoVideoUrl(liveVideo)) return 'livephoto';
    return null;
  }

  void _addImage(PostImage image, {String? postId}) {
    final old = images[image.fullUrl];
    final origin = old?.originPostId ?? image.originPostId ?? postId;
    final incoming = image.originPostId == origin
        ? image
        : PostImage(
            thumbnailUrl: image.thumbnailUrl,
            fullUrl: image.fullUrl,
            viewerUrl: image.viewerUrl,
            liveVideoUrl: image.liveVideoUrl,
            mediaType: image.mediaType,
            width: image.width,
            height: image.height,
            picId: image.picId,
            originPostId: origin,
          );
    if (old == null) {
      images[image.fullUrl] = incoming;
      return;
    }
    images[image.fullUrl] = incoming.isLivePhoto && !old.isLivePhoto
        ? incoming.withFallback(old)
        : old.withFallback(incoming);
  }

  static String? _image(Object? raw) =>
      imageUrl(raw) ?? imageUrl(asMap(raw)['url']);

  bool addLink(String title, Object? raw, [String? image]) {
    var url = webUrl(raw);
    if (url == null && raw is String) {
      final scheme = Uri.tryParse(raw);
      // The album API advertises subsequent card containers as app links.
      // Translate only this documented route, never arbitrary app actions.
      if (scheme?.scheme == 'sinaweibo' && scheme?.host == 'cardlist') {
        try {
          final params = scheme!.queryParameters;
          if (params['containerid']?.isNotEmpty ?? false) {
            url = Uri.https('m.weibo.cn', '/p/index', params).toString();
          }
        } on FormatException {
          url = null;
        } on ArgumentError {
          url = null;
        }
      }
    }
    if (url == null) return false;
    final destination = url;
    links.putIfAbsent(destination,
        () => ProfileSectionLink(title: title, url: destination, image: image));
    return true;
  }

  ProfileSectionPage page(FeedCursor? next) {
    if (posts.isEmpty &&
        images.isEmpty &&
        links.isEmpty &&
        firstParseError != null) {
      throw firstParseError!;
    }
    return ProfileSectionPage(
      posts: List.unmodifiable(posts.values),
      images: List.unmodifiable(images.values),
      links: List.unmodifiable(links.values),
      next: next,
    );
  }
}
