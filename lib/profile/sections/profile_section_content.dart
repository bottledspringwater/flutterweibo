import '../../detail/post_detail_api.dart' show parseCommentImages;
import '../../feed/feed_data.dart';
import '../../messages/chat_links.dart' show sharedWeiboPostId;
import 'profile_section_models.dart';

final _decimalId20Pattern = RegExp(r'^[1-9]\d{0,19}$');
final _base62SlugPattern = RegExp(r'^[a-zA-Z0-9]{1,11}$');

const _collectChildKeys = [
  'card_group',
  'cards',
  'group',
  'pics',
  'pic_items',
  'items',
  'feeds',
  'list',
  'statuses',
];

const _liveVideoKeys = [
  'video',
  'videoSrc',
  'video_src',
  'livephoto',
  'live_photo',
];

/// Cards can contain pictures or links without containing a single mblog.
/// Keep their content visible and retain the server's navigation destination.
class ProfileSectionContent {
  ProfileSectionContent(
      {required this.album, this.filterLikedActivity = false});
  final bool filterLikedActivity;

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
    if (isWeiboCommercialAd(row) ||
        integer(row['deleted']) == 1 ||
        (filterLikedActivity && isWeiboLikedActivityRow(row))) return;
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
      collect(
          row['title'] != null && mblog['title'] == null
              ? <String, dynamic>{...mblog, 'title': row['title']}
              : mblog,
          inheritedPostId: postId);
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
    for (final key in _collectChildKeys) {
      collect(row[key], inheritedPostId: postId);
    }
  }

  static String? _decimalId(Object? value) {
    final text = value is int || value is String ? '$value' : '';
    return _decimalId20Pattern.hasMatch(text) ? text : null;
  }

  static String? _mblogIdOrigin(Object? value) {
    if (_decimalId(value) case final id?) return id;
    if (value is String && _base62SlugPattern.hasMatch(value)) {
      if (sharedWeiboPostId('https://m.weibo.cn/detail/$value')
          case final id?) {
        return id;
      }
    }
    return null;
  }

  static String? _origin(Map<String, dynamic> row, Map<String, dynamic> mblog) {
    return _decimalId(row['mid']) ??
        _decimalId(mblog['mid']) ??
        _decimalId(mblog['idstr']) ??
        _decimalId(mblog['id']) ??
        _mblogIdOrigin(row['mblogid']) ??
        _mblogIdOrigin(mblog['mblogid']);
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

  static String? _mapLiveVideo(Map<String, dynamic> map) {
    for (final key in _liveVideoKeys) {
      if (mediaUrl(map[key]) case final url?) return url;
    }
    return null;
  }

  static String? _rowLiveVideo(Map<String, dynamic> row,
          [Map<String, dynamic>? info]) =>
      _mapLiveVideo(row) ?? (info != null ? _mapLiveVideo(info) : null);

  static String? _rowMediaType(Map<String, dynamic> row,
      {Map<String, dynamic>? info,
      String? liveVideo,
      bool isGif = false,
      String? fallback}) {
    final rowType = normalizePostMediaType(row['type']);
    final infoType = info != null ? normalizePostMediaType(info['type']) : null;
    final fallbackType = normalizePostMediaType(fallback);
    if (rowType == 'livephoto' ||
        infoType == 'livephoto' ||
        fallbackType == 'livephoto') {
      return 'livephoto';
    }
    final first = rowType ?? infoType ?? fallbackType;
    if (first != null) return first;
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
