import 'package:html/parser.dart' as html;

import 'post_image_media.dart';
import 'post_video_tracks.dart';
import 'weibo_primitives_and_text.dart';

export 'post_video_tracks.dart';

final _videoObjectIdPattern = RegExp(r'^\d+:\d+$');
final _videoUrlPattern = RegExp(r'https?://[^\s<>"\x27]+');
final _resolutionPattern = RegExp(r'(\d{3,4})\s*p');

class PostVideo {
  const PostVideo({
    required this.title,
    this.pageUrl,
    this.streamUrl,
    this.qualities = const [],
    this.subtitles = const [],
    this.streamCandidates = const [],
    this.coverUrl,
    this.duration,
    this.objectId,
    this.coverPicId,
    this.isLive = false,
    this.liveId,
  });

  final String title;
  final String? pageUrl;
  final String? streamUrl;
  final List<String> streamCandidates;
  final List<PostVideoQualityOption> qualities;
  final List<PostVideoSubtitleTrack> subtitles;
  final String? coverUrl;
  final Duration? duration;
  final String? objectId;
  final String? coverPicId;
  final bool isLive;
  final String? liveId;

  List<String> get effectiveStreamCandidates {
    final result = <String>[];
    final seen = <String>{};
    void add(String? url) {
      if (url == null || url.isEmpty) return;
      if (seen.add(url)) result.add(url);
    }

    add(streamUrl);
    for (final candidate in streamCandidates) {
      add(candidate);
    }
    return List.unmodifiable(result);
  }

  bool get hasSource =>
      pageUrl != null ||
      streamUrl != null ||
      (objectId != null && _videoObjectIdPattern.hasMatch(objectId!));

  bool matchesCover(PostImage image) =>
      !image.isLivePhoto &&
      ((coverPicId != null && coverPicId == image.picId) ||
          sameMediaAsset(coverUrl, image.thumbnailUrl) ||
          sameMediaAsset(coverUrl, image.fullUrl));

  bool matches(PostVideo other) {
    final id = objectId ?? _videoObjectId(pageUrl);
    final otherId = other.objectId ?? _videoObjectId(other.pageUrl);
    if (id != null && otherId != null) return id == otherId;
    return (pageUrl != null && pageUrl == other.pageUrl) ||
        (streamUrl != null && streamUrl == other.streamUrl) ||
        (coverPicId != null && coverPicId == other.coverPicId) ||
        sameMediaAsset(coverUrl, other.coverUrl);
  }

  PostVideo withCover(String url) =>
      withFallback(PostVideo(title: '微博视频', coverUrl: url));

  PostVideo withFallback(PostVideo other) {
    final merged = <String>[];
    final seen = <String>{};
    for (final candidate in effectiveStreamCandidates) {
      if (seen.add(candidate)) merged.add(candidate);
    }
    for (final candidate in other.effectiveStreamCandidates) {
      if (seen.add(candidate)) merged.add(candidate);
    }
    return PostVideo(
      title: title == '微博视频' ? other.title : title,
      pageUrl: pageUrl ?? other.pageUrl,
      streamUrl: merged.firstOrNull,
      streamCandidates: List.unmodifiable(merged),
      qualities: PostVideoQualityOption.mergeAll(qualities, other.qualities),
      subtitles:
          PostVideoSubtitleTrack.mergeAll([...subtitles, ...other.subtitles]),
      coverUrl: coverUrl ?? other.coverUrl,
      duration: duration ?? other.duration,
      objectId: objectId ?? other.objectId,
      coverPicId: coverPicId ?? other.coverPicId,
      isLive: isLive || other.isLive,
      liveId: liveId ?? other.liveId,
    );
  }
}

List<PostVideo> parsePostVideos(Map<String, dynamic> json) {
  final markup = '${json['text'] ?? ''}';
  final rawText = '${json['text_raw'] ?? ''}';
  final anchors = html.parseFragment(markup).querySelectorAll('a[href]');
  final shortVideoLinks = anchors
      .where((anchor) => plainText(anchor.innerHtml).contains('微博视频'))
      .map((anchor) => webUrl(anchor.attributes['href']))
      .whereType<String>()
      .where((url) => Uri.parse(url).host == 't.cn')
      .toSet();
  final videos = <PostVideo>[];
  void add(PostVideo video) {
    if (!video.hasSource) return;
    final index = videos.indexWhere((old) =>
        old.matches(video) ||
        (video.objectId == null &&
            video.pageUrl != null &&
            shortVideoLinks.length == 1 &&
            old.streamUrl != null &&
            old.objectId != null &&
            Uri.parse(video.pageUrl!).host == 't.cn' &&
            video.title != '微博视频' &&
            video.title == old.title &&
            videos.where((item) => item.title == video.title).length == 1));
    if (index < 0) {
      videos.add(video);
    } else {
      videos[index] = videos[index].withFallback(video);
    }
  }

  final page = asMap(json['page_info']);
  if (page['type'] == 'video' || page['object_type'] == 'video') {
    add(parsePageVideo(page));
  }
  final mixed = asMap(json['mix_media_info'])['items'];
  if (mixed is List) {
    for (final raw in mixed) {
      final item = asMap(raw);
      if (item['type'] == 'video') add(parsePageVideo(asMap(item['data'])));
    }
  }

  final expandedLinks = <String, PostVideo>{};
  final entities = json['url_struct'];
  if (entities is List) {
    for (final raw in entities) {
      final entity = asMap(raw);
      final short = webUrl(entity['short_url']);
      if (short == null ||
          ![
            short,
            Uri.parse(short).replace(scheme: 'http').toString(),
            Uri.parse(short).replace(scheme: 'https').toString()
          ].any((url) => markup.contains(url) || rawText.contains(url))) {
        continue;
      }
      final target = webUrl(entity['long_url']) ??
          webUrl(entity['h5_target_url']) ??
          short;
      final title = _videoTitle(entity['url_title'] ?? entity['title']);
      if (entity['object_type'] == 'video' ||
          isVideoPage(target) ||
          title.contains('微博视频')) {
        final video = PostVideo(
            title: title, pageUrl: target, objectId: _videoObjectId(target));
        expandedLinks[short] = video;
        add(video);
      }
    }
  }
  for (final anchor in anchors) {
    final url = webUrl(anchor.attributes['href']);
    if (url == null) continue;
    if (expandedLinks[url] case final expanded?) {
      add(expanded);
      continue;
    }
    final title = _videoTitle(anchor.innerHtml);
    if (isVideoPage(url) ||
        (Uri.parse(url).host == 't.cn' && title.contains('微博视频'))) {
      add(PostVideo(title: title, pageUrl: url, objectId: _videoObjectId(url)));
    }
  }
  // Some responses provide only text_raw; recognize explicit video page URLs.
  for (final match in _videoUrlPattern.allMatches(rawText)) {
    final url = webUrl(match[0]);
    if (url != null && isVideoPage(url)) {
      add(PostVideo(
          title: '微博视频', pageUrl: url, objectId: _videoObjectId(url)));
    }
  }
  return List.unmodifiable(videos.map((video) => PostVideo(
      title: video.title,
      pageUrl: video.pageUrl ??
          (video.objectId != null &&
                  _videoObjectIdPattern.hasMatch(video.objectId!)
              ? Uri.https('video.weibo.com', '/show', {'fid': video.objectId!})
                  .toString()
              : null),
      streamUrl: video.streamUrl,
      streamCandidates: video.streamCandidates,
      qualities: video.qualities,
      subtitles: video.subtitles,
      coverUrl: video.coverUrl,
      duration: video.duration,
      objectId: video.objectId,
      coverPicId: video.coverPicId,
      isLive: video.isLive,
      liveId: video.liveId)));
}

PostVideo parsePageVideo(Map<String, dynamic> page) {
  final media = asMap(page['media_info']);
  final goto =
      media['goto'] == true || media['goto'] == 1 || media['goto'] == '1';
  final options = <PostVideoQualityOption>[];
  final subtitles = <PostVideoSubtitleTrack>[];
  final candidates = <String>[];
  final seenCandidates = <String>{};
  void addCandidate(Object? raw, {List<String>? into}) {
    final url = mediaUrl(raw);
    if (url == null || isVideoPage(url) || isFlvUrl(url)) return;
    if (seenCandidates.add(url)) {
      (into ?? candidates).add(url);
    }
  }

  if (!goto) {
    for (final key in [
      'mp4_720p_mp4',
      'mp4_hd_url',
      'mp4_sd_url',
      'stream_url_hd',
      'stream_url',
    ]) {
      addCandidate(media[key]);
    }
    final urlsMap = asMap(media['urls']);
    if (urlsMap.isNotEmpty) {
      for (final key in ['mp4_720p_mp4', 'mp4_hd_mp4', 'mp4_ld_mp4']) {
        addCandidate(urlsMap[key]);
      }
      for (final entry in urlsMap.entries) {
        if (entry.key.toLowerCase().contains('mp4')) {
          addCandidate(entry.value);
        }
      }
    }
    final playbackList = media['playback_list'];
    if (playbackList is List) {
      final avcCandidates = <String>[];
      final hevcCandidates = <String>[];
      for (final raw in playbackList) {
        final playInfo = asMap(asMap(raw)['play_info']);
        if (playInfo.isEmpty) continue;
        final mime = '${playInfo['mime'] ?? ''}'.trim().toLowerCase();
        final url = mediaUrl(playInfo['url']);
        if (url == null) continue;
        final label = (playInfo['label'] ?? '').toString().trim().toLowerCase();
        if (label.startsWith('zh_media_subtitle') ||
            mime.contains('srt') ||
            mime.contains('subrip') ||
            Uri.parse(url).path.toLowerCase().endsWith('.srt')) {
          final code =
              PostVideoSubtitleTrack.translatedLanguageCodeForLabel(label);
          subtitles.add(PostVideoSubtitleTrack(
              label: label.isEmpty ? 'zh_media_subtitle' : label,
              url: url,
              isTranslated: code != null,
              sourceLanguageCode: code));
          continue;
        }
        final meta = {...asMap(asMap(raw)['meta']), ...asMap(playInfo['meta'])};
        if (meta['type'].toString() == '3' || isFlvUrl(url) || isVideoPage(url))
          continue;
        if (mime.isNotEmpty &&
            !mime.startsWith('video/') &&
            !mime.contains('mpegurl')) {
          continue;
        }
        if (mime.contains('flv')) continue;
        final codecMeta =
            '${playInfo['video_codecs'] ?? ''} ${playInfo['label'] ?? ''}'
                .toLowerCase();
        final isHevc = codecMeta.contains('hev') ||
            codecMeta.contains('hvc') ||
            codecMeta.contains('265');
        if (mime.isNotEmpty) {
          final option = _qualityOption(meta, playInfo, url, isHevc);
          if (option != null) options.add(option);
        }
        addCandidate(
          playInfo['url'],
          into: isHevc ? hevcCandidates : avcCandidates,
        );
      }
      candidates.addAll(avcCandidates);
      candidates.addAll(hevcCandidates);
    }
    if (options.map((q) => q.id).toSet().length <= 1) {
      final used = options.expand((q) => q.urls).toSet();
      for (final (id, key, nested) in const [
        ('720p', 'mp4_720p_mp4', 'mp4_720p_mp4'),
        ('480p', 'mp4_hd_url', 'mp4_hd_mp4'),
        ('360p', 'mp4_sd_url', 'mp4_ld_mp4'),
      ]) {
        for (final raw in [media[key], urlsMap[nested]]) {
          final url = mediaUrl(raw);
          if (url == null || !seenCandidates.contains(url) || !used.add(url))
            continue;
          options.add(PostVideoQualityOption(
              id: id,
              label: id.toUpperCase(),
              displayLabel: id.toUpperCase(),
              urls: [url]));
        }
      }
    }
  }
  final stream = candidates.firstOrNull;
  final pageUrl = webUrl(page['page_url']) ??
      webUrl(media['h5_url']) ??
      (goto ? webUrl(media['stream_url']) : null);
  final rawId = page['object_id'] is String
      ? (page['object_id'] as String).trim()
      : _videoObjectId(pageUrl);
  final id = rawId != null && rawId.isNotEmpty ? rawId : null;
  final pic = page['page_pic'];
  final picInfo = asMap(page['pic_info']);
  final bigPic = asMap(asMap(media['big_pic_info'])['pic_big']);
  final titles = media['titles'];
  final title = media['video_title'] ??
      (titles is List && titles.isNotEmpty
          ? asMap(titles.first)['title']
          : null) ??
      page['page_title'] ??
      page['content1'];
  final seconds = num.tryParse(
      '${media['duration'] ?? page['video_duration'] ?? page['duration']}');
  return PostVideo(
    title: _videoTitle(title),
    pageUrl: pageUrl,
    streamUrl: stream,
    streamCandidates: List.unmodifiable(candidates),
    qualities: PostVideoQualityOption.mergeAll(options, const []),
    subtitles: PostVideoSubtitleTrack.mergeAll(subtitles),
    coverUrl: imageUrl(pic is String ? pic : asMap(pic)['url']) ??
        imageUrl(asMap(picInfo['pic_middle'])['url']) ??
        imageUrl(asMap(picInfo['pic_small'])['url']) ??
        imageUrl(bigPic['url']),
    duration: seconds != null && seconds.isFinite && seconds > 0
        ? Duration(milliseconds: (seconds * 1000).round())
        : null,
    objectId: id,
    coverPicId: parseMediaPicId(page['pic_id'] ??
        page['pid'] ??
        asMap(pic)['pid'] ??
        asMap(pic)['pic_id'] ??
        picInfo['pic_id'] ??
        bigPic['pid']),
  );
}

String _videoTitle(Object? value) {
  final title = value is String ? plainText(value) : '';
  return title.isEmpty ? '微博视频' : title;
}

String? normalizePostMediaType(Object? value) {
  if (value is! String) return null;
  final normalized = value.trim().toLowerCase();
  if (normalized.isEmpty) return null;
  if (normalized == 'live_photo') return 'livephoto';
  return normalized;
}

bool isLikelyLivePhotoVideoUrl(String? url) {
  if (url == null) return false;
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  return uri.host.toLowerCase().startsWith('livephoto.') ||
      uri.path.toLowerCase().endsWith('.mov');
}

bool isHlsUrl(String? url) =>
    url != null &&
    Uri.tryParse(url)?.path.toLowerCase().endsWith('.m3u8') == true;

bool isFlvUrl(String? url) =>
    url != null &&
    Uri.tryParse(url)?.path.toLowerCase().endsWith('.flv') == true;

bool isVideoStreamUrlExpired(
  String? rawUrl, {
  DateTime? now,
  Duration margin = const Duration(seconds: 30),
}) {
  if (rawUrl == null || rawUrl.isEmpty) return false;
  final uri = Uri.tryParse(rawUrl);
  if (uri == null) return false;
  try {
    String? rawExpires;
    for (final entry in uri.queryParameters.entries) {
      if (entry.key.toLowerCase() == 'expires') {
        rawExpires = entry.value.trim();
        break;
      }
    }
    if (rawExpires == null || rawExpires.isEmpty) return false;
    final epochSeconds = int.tryParse(rawExpires);
    if (epochSeconds == null || epochSeconds <= 0) return false;
    final currentSeconds =
        (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    return epochSeconds <= currentSeconds + margin.inSeconds;
  } on FormatException {
    return false;
  } on ArgumentError {
    return false;
  }
}

bool isVideoPage(String url) {
  final uri = Uri.parse(url);
  return (uri.host == 'video.weibo.com' && uri.path == '/show') ||
      (['weibo.com', 'www.weibo.com'].contains(uri.host) &&
          uri.path.startsWith('/tv/show/')) ||
      (uri.host == 'm.weibo.cn' && uri.path.startsWith('/s/video/'));
}

String? _videoObjectId(String? url) {
  if (url == null || !isVideoPage(url)) return null;
  final uri = Uri.parse(url);
  try {
    final value = uri.queryParameters['fid'] ??
        uri.queryParameters['object_id'] ??
        (uri.path.startsWith('/tv/show/') && uri.pathSegments.isNotEmpty
            ? uri.pathSegments.last
            : null);
    return value != null && value.isNotEmpty ? value : null;
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

PostVideoQualityOption? _qualityOption(Map<String, dynamic> meta,
    Map<String, dynamic> info, String url, bool hevc) {
  int? number(String key) => int.tryParse((meta[key] ?? info[key]).toString());
  final width = number('width'), height = number('height');
  final raw =
      (meta['quality_label'] ?? info['quality_label'] ?? info['label'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
  final match = _resolutionPattern.firstMatch(raw);
  final size = width == null
      ? height
      : height == null
          ? width
          : width < height
              ? width
              : height;
  final resolution =
      int.tryParse(match?[1] ?? raw) ?? (raw == '4k' ? 2160 : size);
  if (resolution == null || resolution <= 0) return null;
  final id = '${resolution}p', label = id.toUpperCase();
  final desc =
      (meta['quality_desc'] ?? info['quality_desc'] ?? '').toString().trim();
  return PostVideoQualityOption(
      id: id,
      label: label,
      displayLabel:
          desc.isEmpty || desc.toLowerCase() == id ? label : '$desc $label',
      urls: [url],
      hevcUrls: hevc ? [url] : const [],
      qualityIndex: number('quality_index'),
      width: width,
      height: height,
      bitrate: number('bitrate'));
}
