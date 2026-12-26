import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';

import '../performance/background_work.dart';
import 'feed_data.dart';

export 'feed_data.dart' show upgradeWeiboImageToLarge;

Object? _decodeJson(String source) => jsonDecode(source);

String _encodeJson(Object? value) => jsonEncode(value);

String resolveOriginalImageUrl(PostImage image) {
  final resolved = image.withLargeFallback();
  return upgradeWeiboImageToLarge(resolved.fullUrl) ?? resolved.fullUrl;
}

List<String> originalImageCandidates(PostImage image) {
  final resolved = image.withLargeFallback();
  return {
    for (final url in [
      resolveOriginalImageUrl(resolved),
      resolved.fullUrl,
      resolved.viewerUrl,
      if (resolved.fullUrl == resolved.thumbnailUrl) resolved.thumbnailUrl,
    ])
      if (webUrl(url) case final valid?) valid,
  }.toList();
}

String canonicalImageKey(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return 'url:${url.split('#').first}';
  final query = uri.hasQuery ? '?${uri.query}' : '';
  if (uri.host.endsWith('.sinaimg.cn') || uri.host.endsWith('.sinaimg.com')) {
    final last = uri.path.split('/').last;
    if (uri.hasQuery && !last.contains('.') && last.length < 16) {
      return 'sinaimg:${uri.path}$query';
    }
    return 'sinaimg:${last.split('&').first.split('.').first}';
  }
  return 'url:${uri.host.toLowerCase()}${uri.path}$query';
}

List<PostImage> collectPostOriginalImages(WeiboPost post) {
  final seen = <String>{};
  return [
    for (final image in [...post.images, ...?post.retweet?.images])
      if (seen.add(canonicalImageKey(resolveOriginalImageUrl(image)))) image,
  ];
}

List<String> videoSaveCandidates(PostVideo video) => {
      for (final url in video.effectiveStreamCandidates)
        if (webUrl(mediaUrl(url) ?? url) case final valid?) valid,
    }.toList();

String resolveVideoTrackUrl(PostVideo video) {
  if (video.objectId case final objectId? when objectId.isNotEmpty) {
    return 'https://video.weibo.com/object/$objectId';
  }
  final first = videoSaveCandidates(video).firstOrNull;
  if (first == null) return '';
  final uri = Uri.tryParse(first);
  return (uri?.toString() ?? first).split('?').first.split('#').first;
}

sealed class SaveablePostMedia {
  const SaveablePostMedia();
  String get trackingUrl;
}

final class SaveableMediaImage extends SaveablePostMedia {
  const SaveableMediaImage(this.image);
  final PostImage image;
  @override
  String get trackingUrl => resolveOriginalImageUrl(image);
}

final class SaveableMediaVideo extends SaveablePostMedia {
  const SaveableMediaVideo(this.video);
  final PostVideo video;
  @override
  String get trackingUrl => resolveVideoTrackUrl(video);
}

List<SaveablePostMedia> collectPostSaveableMedia(WeiboPost post) {
  final seen = <String>{};
  final result = <SaveablePostMedia>[];
  for (final media in [...post.mediaItems, ...?post.retweet?.mediaItems]) {
    final SaveablePostMedia item;
    switch (media) {
      case PostMediaImage(:final image):
        item = SaveableMediaImage(image);
      case PostMediaVideo(:final video):
        if (video.isLive || videoSaveCandidates(video).isEmpty) continue;
        item = SaveableMediaVideo(video);
    }
    final track = item.trackingUrl;
    if (track.isNotEmpty && seen.add(canonicalImageKey(track)))
      result.add(item);
  }
  return result;
}

/// Best-effort history of successful album writes, shared across accounts.
class SavedImageTracker {
  static final instance = SavedImageTracker();
  final _keys = LinkedHashSet<String>();
  Future<Directory?> Function()? _directoryOverride;
  Directory? _pinnedDirectory;
  Future<void>? _serial;

  bool hasSavedSync(String url) => _keys.contains(canonicalImageKey(url));

  void _remember(String key) {
    _keys
      ..remove(key)
      ..add(key);
    if (_keys.length > 5000) _keys.remove(_keys.first);
  }

  Future<void> preload() async {
    if (_pinnedDirectory != null ||
        (_directoryOverride == null &&
            Platform.environment.containsKey('FLUTTER_TEST'))) return;
    try {
      final directory =
          await (_directoryOverride ?? getApplicationSupportDirectory)();
      if (directory == null) return;
      _pinnedDirectory = directory;
      final file = File('${directory.path}/saved_images_v1.json');
      if (!await file.exists()) return;
      final source = await file.readAsString();
      final data = await decodeInBackground<String, Object?>(
        source,
        _decodeJson,
        large: source.length >= largeJsonThreshold,
      );
      if (data is List) {
        for (final key in data.whereType<String>()) {
          _remember(key);
        }
      }
    } catch (_) {
      // Missing plugins or corrupt history must not block startup.
    }
  }

  Future<void> recordSaved(String url) => recordAllSaved([url]);

  Future<void> recordAllSaved(Iterable<String> urls) {
    for (final url in urls) {
      _remember(canonicalImageKey(url));
    }
    if (_directoryOverride == null && _pinnedDirectory == null)
      return Future.value();
    Future<void> persist() async {
      try {
        final directory = _pinnedDirectory ?? await _directoryOverride?.call();
        if (directory == null) return;
        await directory.create(recursive: true);
        final path = '${directory.path}/saved_images_v1.json';
        final temp = File('$path.tmp');
        final keys = _keys.toList();
        final encoded = await decodeInBackground<Object?, String>(
          keys,
          _encodeJson,
          // Keys average well over 16 bytes, so this crosses the 16KB mark.
          large: keys.length * 24 >= largeJsonThreshold,
        );
        await temp.writeAsString(encoded, flush: true);
        await temp.rename(path);
      } catch (_) {
        // An album write remains successful even if history cannot be persisted.
      }
    }

    final previous = _serial;
    return _serial =
        previous == null ? persist() : previous.then((_) => persist());
  }

  @visibleForTesting
  void configureForTest({Future<Directory?> Function()? directory}) {
    resetForTest();
    _directoryOverride = directory;
  }

  @visibleForTesting
  void resetForTest() {
    _keys.clear();
    _directoryOverride = null;
    _pinnedDirectory = null;
    _serial = null;
  }
}
