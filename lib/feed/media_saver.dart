import 'dart:io';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../reading/media_cache.dart';
import '../reading/reading_store.dart';
import 'stream_transfer.dart';

/// Downloads complete resources before asking the platform to publish an asset.
/// A failed Live Photo never falls back to a still-only success.
class MediaSaver {
  MediaSaver(
      {HttpClient Function()? client,
      Future<Directory> Function()? directory,
      ReadingStore? store,
      bool Function()? isActive,
      void Function(double)? onProgress,
      void Function()? onPublishing,
      StreamTransfer? streamTransfer})
      : _onPublishing = onPublishing,
        _streams = streamTransfer ?? StreamTransfer(client: client),
        _onProgress = onProgress,
        _client = client ?? HttpClient.new,
        _directory = directory ?? getTemporaryDirectory,
        _store = store,
        _owner = store?.owner.value,
        _generation = store?.generation,
        _isActive = isActive;
  final HttpClient Function() _client;
  final StreamTransfer _streams;
  final void Function()? _onPublishing;
  final void Function(double)? _onProgress;
  final Future<Directory> Function() _directory;
  final ReadingStore? _store;
  final String? _owner;
  final int? _generation;
  final bool Function()? _isActive;
  void _ensureCurrent() {
    if (_isActive?.call() == false ||
        (_store != null &&
            (_store.generation != _generation ||
                _store.owner.value != _owner ||
                (_owner != null && !_store.isCurrent(_owner, _generation!)))))
      throw const MediaCacheCancelled();
  }

  static const _gallery = MethodChannel('weibo/media_save');
  static const _formats = {
    'image/jpeg': 'jpg',
    'image/png': 'png',
    'image/gif': 'gif',
    'image/webp': 'webp',
    'image/heic': 'heic',
    'video/mp4': 'mp4',
    'video/quicktime': 'mov',
  };

  /// Android's share plugin copies to its FileProvider cache before returning;
  /// iOS completes after the activity controller releases the source file.
  Future<T> withDownloadedFile<T>(
      String url, Future<T> Function(File file, String mime) use,
      {bool video = false}) async {
    final client = _client()..connectionTimeout = const Duration(seconds: 20);
    Directory? temporary;
    try {
      _ensureCurrent();
      temporary = await (await _directory()).createTemp('weibo-share-');
      final downloaded = await _download(client, temporary, url, video: video);
      _ensureCurrent();
      _onPublishing?.call();
      return await use(downloaded.file, downloaded.mime);
    } finally {
      client.close(force: true);
      try {
        await temporary?.delete(recursive: true);
      } on FileSystemException {
        /* Temporary directory cleanup can retry later. */
      }
    }
  }

  /// Creates a platform Live Photo representation without adding it to Photos.
  /// The complete pair/container is leased until the share sheet has closed.
  Future<T> withDownloadedLivePhoto<T>(String imageUrl, String videoUrl,
      Future<T> Function(LivePhotoShareAsset asset) use) async {
    final client = _client()..connectionTimeout = const Duration(seconds: 20);
    Directory? temporary;
    try {
      _ensureCurrent();
      temporary = await (await _directory()).createTemp('weibo-share-live-');
      final image = await _download(client, temporary, imageUrl, video: false);
      final video = await _download(client, temporary, videoUrl, video: true);
      _ensureCurrent();
      final prepared =
          await _gallery.invokeMapMethod<String, dynamic>('prepareLivePhoto', {
        'imagePath': image.file.path,
        'videoPath': video.file.path,
      });
      _ensureCurrent();
      final kind = switch (prepared?['kind']) {
        'livePhoto' => MediaSaveResult.livePhoto,
        'motionPhoto' => MediaSaveResult.motionPhoto,
        _ => throw PlatformException(code: 'live_photo_failed'),
      };
      Future<File> resource(String key) async {
        final path = prepared?[key];
        if (path is! String || !path.startsWith('/')) {
          throw PlatformException(code: 'live_photo_failed');
        }
        final file = File(path);
        if (!await file.exists() ||
            await file.length() == 0 ||
            !(await file.resolveSymbolicLinks())
                .startsWith('${await temporary!.resolveSymbolicLinks()}/')) {
          throw PlatformException(code: 'live_photo_failed');
        }
        return file;
      }

      final asset = LivePhotoShareAsset._(
          kind,
          await resource('imagePath'),
          kind == MediaSaveResult.livePhoto
              ? await resource('videoPath')
              : null);
      _ensureCurrent();
      _onPublishing?.call();
      return await use(asset);
    } finally {
      client.close(force: true);
      try {
        if (temporary != null) {
          try {
            await _gallery.invokeMethod<void>('releaseLivePhoto', {
              'directory': temporary.path,
            });
          } on PlatformException {
            /* Android retains no decoded Photos object. */
          } on MissingPluginException {/* Older/unsupported platform. */}
        }
      } finally {
        try {
          await temporary?.delete(recursive: true);
        } on FileSystemException {/* System cache cleanup can retry later. */}
      }
    }
  }

  Future<void> publishLocalPng(File file) async {
    _ensureCurrent();
    _onPublishing?.call();
    await _gallery
        .invokeMethod<void>('save', {'path': file.path, 'mime': 'image/png'});
  }

  Future<MediaSaveResult> save(String url,
      {bool video = false, String? livePhotoVideoUrl}) async {
    final client = _client()..connectionTimeout = const Duration(seconds: 20);
    Directory? temporary;
    try {
      _ensureCurrent();
      temporary = await (await _directory()).createTemp('weibo-media-');
      final still = await _download(client, temporary, url, video: video);
      if (livePhotoVideoUrl != null) {
        final motion =
            await _download(client, temporary, livePhotoVideoUrl, video: true);
        _ensureCurrent();
        _onPublishing?.call();
        final result = await _gallery.invokeMethod<String>('saveLivePhoto', {
          'imagePath': still.file.path,
          'videoPath': motion.file.path,
        });
        return switch (result) {
          'livePhoto' => MediaSaveResult.livePhoto,
          'motionPhoto' => MediaSaveResult.motionPhoto,
          _ => throw PlatformException(code: 'live_photo_failed'),
        };
      }
      _ensureCurrent();
      _onPublishing?.call();
      await _gallery.invokeMethod<void>(
          'save', {'path': still.file.path, 'mime': still.mime});
      return MediaSaveResult.standard;
    } finally {
      client.close(force: true);
      try {
        await temporary?.delete(recursive: true);
      } on FileSystemException {/* System cache cleanup can retry later. */}
    }
  }

  Future<({File file, String mime})> _download(
      HttpClient client, Directory directory, String url,
      {required bool video}) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !['https', 'http'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw PlatformException(code: 'invalid_media');
    }
    _ensureCurrent();
    if (MediaCache.isPrivateAttachment(uri)) {
      final store = _store, owner = _owner;
      if (store == null || owner == null)
        throw const HttpException('Private attachment login unavailable');
      final lease = await store.media.obtainLease(owner, url,
          video: video, attachment: true, isActive: () {
        _ensureCurrent();
        return true;
      });
      if (lease == null) throw const HttpException('Media unavailable');
      try {
        _ensureCurrent();
        final cached = lease.file;
        final length = await cached.length();
        if (length > (video ? 256 : 64) * 1024 * 1024) {
          throw PlatformException(code: 'media_too_large');
        }
        final handle = await cached.open();
        final List<int> header;
        try {
          header = await handle.read(32);
        } finally {
          await handle.close();
        }
        final mime = _signatureMime(header);
        if (mime == null || !mime.startsWith(video ? 'video/' : 'image/')) {
          throw PlatformException(code: 'unsupported_format');
        }
        final file = await cached
            .copy('${directory.path}/weibo_private.${_formats[mime]}');
        _ensureCurrent();
        return (file: file, mime: mime);
      } finally {
        lease.release();
      }
    }
    if (video && _store != null && _owner != null && MediaCache.allowed(uri)) {
      final lease = await _store.media.cachedLease(_owner, url);
      if (lease != null) return _copyVideo(lease, directory);
      _ensureCurrent();
    }
    if (video && StreamTransfer.isManifest(uri, '')) {
      return _streamDownload(directory, url, uri);
    }
    StreamTransferResponse? controlled;
    final Stream<List<int>> body;
    String? mime;
    if (video && MediaCache.allowed(uri)) {
      controlled = await _streams.fetch(uri);
      mime = controlled.contentType;
      body = controlled.bytes;
    } else {
      final request =
          await client.getUrl(uri).timeout(const Duration(seconds: 30));
      request.headers.set(HttpHeaders.refererHeader, 'https://m.weibo.cn/');
      final response =
          await request.close().timeout(const Duration(seconds: 30));
      if (response.statusCode != HttpStatus.ok)
        throw const HttpException('Media download failed');
      mime = response.headers.contentType?.mimeType;
      body = response;
    }
    try {
      if (video && StreamTransfer.isManifest(uri, mime ?? '')) {
        StreamTransfer.validate(uri);
        // Reuse the owner cache so offline playback, gallery and sharing use the
        // same verified complete file. Guest exports own their temporary file.
        if (_owner != null) {
          controlled?.close?.call();
          return await _streamDownload(directory, url, uri);
        }
        final bytes = <int>[];
        await for (final chunk in body.timeout(const Duration(seconds: 30))) {
          _ensureCurrent();
          if (bytes.length + chunk.length > 2 * 1024 * 1024)
            throw const FormatException('Manifest too large');
          bytes.addAll(chunk);
        }
        if (controlled != null &&
            controlled.length >= 0 &&
            controlled.length != bytes.length)
          throw const HttpException('Incomplete manifest');
        return await _streamDownload(directory, url, controlled?.uri ?? uri,
            manifest: utf8.decode(bytes));
      }
      if (mime == null || mime == 'application/octet-stream') {
        final extension = uri.path.split('.').last.toLowerCase();
        for (final format in _formats.entries) {
          if (format.value == (extension == 'jpeg' ? 'jpg' : extension)) {
            mime = format.key;
            break;
          }
        }
      }
      final extension = _formats[mime];
      if (extension == null ||
          mime == null ||
          !mime.startsWith(video ? 'video/' : 'image/')) {
        throw PlatformException(code: 'unsupported_format');
      }
      final file = File(
          '${directory.path}/weibo_${DateTime.now().microsecondsSinceEpoch}_${video ? 'motion' : 'image'}.$extension');
      final output = file.openWrite();
      final maximum = (video ? 256 : 64) * 1024 * 1024;
      var bytes = 0;
      try {
        await for (final chunk in body.timeout(const Duration(seconds: 30))) {
          _ensureCurrent();
          bytes += chunk.length;
          if (bytes > maximum) throw PlatformException(code: 'media_too_large');
          output.add(chunk);
        }
        await output.flush();
      } finally {
        await output.close();
      }
      if (bytes == 0) throw const HttpException('Empty media');
      _ensureCurrent();
      return (file: file, mime: mime);
    } finally {
      controlled?.close?.call();
    }
  }

  Future<({File file, String mime})> _streamDownload(
      Directory directory, String url, Uri uri,
      {String? manifest}) async {
    _ensureCurrent();
    StreamTransfer.validate(uri);
    final store = _store, owner = _owner;
    if (store != null && owner != null) {
      final lease =
          await store.media.obtainLease(owner, url, video: true, isActive: () {
        _ensureCurrent();
        return true;
      }, transferProgress: _onProgress);
      if (lease == null) throw const HttpException('Media unavailable');
      return _copyVideo(lease, directory);
    }
    final file =
        await _streams.run(uri, directory, manifest: manifest, isActive: () {
      _ensureCurrent();
      return true;
    }, onProgress: _onProgress);
    _ensureCurrent();
    return (file: file, mime: 'video/mp4');
  }

  Future<({File file, String mime})> _copyVideo(
      MediaFileLease lease, Directory directory) async {
    try {
      _ensureCurrent();
      if (await lease.file.length() > 256 * 1024 * 1024) {
        throw PlatformException(code: 'media_too_large');
      }
      final file = await lease.file.copy('${directory.path}/weibo_video.mp4');
      _ensureCurrent();
      return (file: file, mime: 'video/mp4');
    } finally {
      lease.release();
    }
  }

  static String? _signatureMime(List<int> bytes) {
    bool starts(List<int> signature, [int offset = 0]) =>
        bytes.length >= offset + signature.length &&
        List.generate(signature.length, (i) => i)
            .every((i) => bytes[offset + i] == signature[i]);
    if (starts([255, 216, 255])) return 'image/jpeg';
    if (starts([137, 80, 78, 71, 13, 10, 26, 10])) return 'image/png';
    if (starts('GIF87a'.codeUnits) || starts('GIF89a'.codeUnits))
      return 'image/gif';
    if (starts('RIFF'.codeUnits) && starts('WEBP'.codeUnits, 8))
      return 'image/webp';
    if (starts('ftyp'.codeUnits, 4)) {
      if (['heic', 'heix', 'hevc', 'hevx', 'mif1']
          .any((brand) => starts(brand.codeUnits, 8))) return 'image/heic';
      if (starts('qt  '.codeUnits, 8)) return 'video/quicktime';
      if (['isom', 'iso2', 'mp41', 'mp42', 'avc1']
          .any((brand) => starts(brand.codeUnits, 8))) return 'video/mp4';
    }
    return null;
  }
}

enum MediaSaveResult { standard, livePhoto, motionPhoto }

/// iOS exports a validated JPEG/MOV pair; Android exports a JPEG with its MP4.
class LivePhotoShareAsset {
  const LivePhotoShareAsset._(this.kind, this.image, this.video);
  final MediaSaveResult kind;
  final File image;
  final File? video;

  Future<void> shareNative({Map<String, double>? origin}) async {
    if (kind != MediaSaveResult.livePhoto || video == null) {
      throw PlatformException(code: 'live_photo_unsupported');
    }
    await MediaSaver._gallery.invokeMethod<void>('shareLivePhoto', {
      'imagePath': image.path,
      'videoPath': video!.path,
      if (origin != null) 'origin': origin,
    });
  }
}
