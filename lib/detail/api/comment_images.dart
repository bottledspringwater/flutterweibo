import 'package:html/parser.dart' as html;

import '../../feed/feed_data.dart';

final _photoIdSeparator = RegExp(r'[\s,]+');

/// Labels Weibo puts in comment text where a comment photo was attached.
const commentImageLabels = ['评论配图', '查看图片'];
const _extraCommentImageLabels = ['图片', '图片评论', '查看动图', '实况图片', '动图'];
final _countedCommentImageLabel = RegExp(r'^查看\s*\d+\s*张图片$');
const _commentLabel = r'评论配图|查看图片|查看\s*\d+\s*张图片|查看动图|实况图片|图片评论';
final _commentLabelAnchor = RegExp(
    '<a\\b[^>]*>(?:(?!</a>)[\\s\\S])*?(?:$_commentLabel)(?:(?!</a>)[\\s\\S])*?</a>',
    caseSensitive: false);
final _commentLabelTail = RegExp('(?:\\s*(?:$_commentLabel))+\\s*\$');

bool _isCommentImageLabel(String label) {
  final trimmed = label.trim();
  if (trimmed.isEmpty) return false;
  if (_countedCommentImageLabel.hasMatch(trimmed) ||
      commentImageLabels.contains(trimmed) ||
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

String stripBareCommentLabel(String text) =>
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

bool _isPhotoUrlStructEntity(Map<String, dynamic> entity) {
  final label = plainText('${entity['url_title'] ?? entity['title'] ?? ''}');
  final objectType = '${entity['object_type'] ?? ''}'.toLowerCase();
  final isPhotoEntity = isPhotoUrlStructEntity(entity, label) ||
      _isCommentImageLabel(label) ||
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
        anchor.attributes['pic_ids'],
        anchor.attributes['pids'],
        anchor.attributes['pic-id'],
        anchor.attributes['pic_id'],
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
      final isPhotoEntity = isPhotoUrlStructEntity(entity, label) ||
          _isCommentImageLabel(label) ||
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
  for (final pid in _commentAnchorPhotoIds(rawMarkup)) {
    addFromInfo(pid, infos[pid]);
  }
  for (final url in _commentAnchorImageUrls(rawMarkup)) {
    final id = weiboImagesFromInlineUri(Uri.parse(url)).firstOrNull?.picId;
    if (id != null && images.any((image) => image.picId == id)) continue;
    add(PostImage(thumbnailUrl: url, fullUrl: url));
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
      anchor.attributes['pic_ids'],
      anchor.attributes['pids'],
      anchor.attributes['pic-id'],
      anchor.attributes['pic_id'],
    ]) {
      if (attr == null || attr.trim().isEmpty) continue;
      for (final rawId in attr.split(_photoIdSeparator)) {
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
