import 'dart:io';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../reading/media_cache.dart';
import '../reading/reading_store.dart';
import '../session/weibo_site.dart';
import 'stream_downloader.dart' show cancelUnusedStreamBody;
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
  bool _active() {
    try {
      return _isActive?.call() != false &&
          (_store == null ||
              (_store.generation == _generation &&
                  _store.owner.value == _owner &&
                  (_owner == null || _store.isCurrent(_owner, _generation!))));
    } catch (_) {
      return false;
    }
  }

  void _ensureCurrent() {
    if (!_active()) throw const MediaCacheCancelled();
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

  static const _mimeAliases = {
    'image/jpg': 'image/jpeg',
    'image/pjpeg': 'image/jpeg',
    'image/heif': 'image/heic',
    'video/x-quicktime': 'video/quicktime',
    'video/mov': 'video/quicktime',
    'video/qt': 'video/quicktime',
    'video/x-m4v': 'video/mp4',
    'video/mpeg4': 'video/mp4',
    'video/mp4v': 'video/mp4',
    'video/mp4v-es': 'video/mp4',
    'application/mp4': 'video/mp4',
  };

  static String? _normalizeMime(String? raw) {
    if (raw == null) return null;
    final base = raw.split(';').first.trim().toLowerCase();
    if (base.isEmpty) return null;
    return _mimeAliases[base] ?? base;
  }

  static String? _extensionMime(Uri uri) {
    String? fromPath(String path) {
      final dot = path.lastIndexOf('.');
      if (dot < 0 || dot == path.length - 1) return null;
      var ext = path.substring(dot + 1).toLowerCase();
      if (ext == 'jpeg') ext = 'jpg';
      if (ext == 'm4v') ext = 'mp4';
      if (ext == 'heif') ext = 'heic';
      for (final format in _formats.entries) {
        if (format.value == ext) return format.key;
      }
      return null;
    }

    final direct = fromPath(uri.path);
    if (direct != null) return direct;
    // Handle Weibo redirect/proxy URLs such as
    // https://video.weibo.com/media/play?livephoto=https%3A%2F%2F...mov
    try {
      for (final value in uri.queryParameters.values) {
        final nested = Uri.tryParse(value);
        final hit = nested != null ? fromPath(nested.path) : fromPath(value);
        if (hit != null) return hit;
      }
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
    return null;
  }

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
          video: video, attachment: true, isActive: _active);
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
        final mime = _signatureMime(header, video: video);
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
    Stream<List<int>> body;
    String? mime;
    if (video && MediaCache.allowed(uri)) {
      try {
        controlled = await _streams.fetch(uri);
        mime = controlled.contentType;
        body = controlled.bytes;
      } on FormatException {
        // Direct clips (e.g. Weibo Live Photo .mov/.mp4) can 302-redirect to
        // third-party edge CDN hosts or cleartext URLs rejected by the strict
        // manifest allowlist. Fall back to a direct download for non-manifests.
        final request =
            await client.getUrl(uri).timeout(const Duration(seconds: 30));
        request.headers.set(HttpHeaders.refererHeader, 'https://m.weibo.cn/');
        request.headers
            .set(HttpHeaders.userAgentHeader, WeiboSite.mobileUserAgent);
        request.headers
            .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
        final response =
            await request.close().timeout(const Duration(seconds: 30));
        if (response.statusCode != HttpStatus.ok) {
          await cancelUnusedStreamBody(response);
          throw const HttpException('Media download failed');
        }
        mime = response.headers.contentType?.mimeType;
        body = response;
      }
    } else {
      final request =
          await client.getUrl(uri).timeout(const Duration(seconds: 30));
      request.headers.set(HttpHeaders.refererHeader, 'https://m.weibo.cn/');
      request.headers
          .set(HttpHeaders.userAgentHeader, WeiboSite.mobileUserAgent);
      request.headers
          .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
      final response =
          await request.close().timeout(const Duration(seconds: 30));
      if (response.statusCode != HttpStatus.ok) {
        await cancelUnusedStreamBody(response);
        throw const HttpException('Media download failed');
      }
      mime = response.headers.contentType?.mimeType;
      body = response;
    }
    var responseClosed = false;
    var readingBody = false;
    Future<void> closeResponse() async {
      if (responseClosed) return;
      responseClosed = true;
      if (controlled?.close case final close?) {
        close();
      } else if (!readingBody) {
        await cancelUnusedStreamBody(body);
      }
    }

    try {
      _ensureCurrent();
      if (controlled != null && controlled.statusCode != HttpStatus.ok) {
        throw const HttpException('Media download failed');
      }
      if (video && StreamTransfer.isManifest(uri, mime ?? '')) {
        StreamTransfer.validate(uri);
        final bytes = <int>[];
        readingBody = true;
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
        await closeResponse();
        return await _streamDownload(directory, url, controlled?.uri ?? uri,
            manifest: utf8.decode(bytes));
      }
      final effectiveUri = controlled?.uri ?? uri;
      var resolvedMime = _normalizeMime(mime);
      final isGenericMime = resolvedMime == null ||
          resolvedMime == 'application/octet-stream' ||
          resolvedMime == 'binary/octet-stream';
      if (isGenericMime || _formats[resolvedMime] == null) {
        final hinted = _extensionMime(effectiveUri) ?? _extensionMime(uri);
        if (hinted != null && hinted.startsWith(video ? 'video/' : 'image/')) {
          resolvedMime = hinted;
        }
      }
      final hasKnownMime = resolvedMime != null &&
          _formats[resolvedMime] != null &&
          resolvedMime.startsWith(video ? 'video/' : 'image/');
      if (!hasKnownMime && !isGenericMime && resolvedMime != null) {
        // Non-generic, definitely-wrong media type (e.g. text/html error page
        // or image/* returned for a video): reject immediately.
        if (resolvedMime.startsWith('text/') ||
            resolvedMime == 'application/json' ||
            resolvedMime == 'application/xhtml+xml' ||
            resolvedMime.startsWith(video ? 'image/' : 'video/')) {
          throw PlatformException(code: 'unsupported_format');
        }
      }
      final tempFile = File(
          '${directory.path}/weibo_${DateTime.now().microsecondsSinceEpoch}_${video ? 'motion' : 'image'}.tmp');
      final output = tempFile.openWrite();
      final maximum = (video ? 256 : 64) * 1024 * 1024;
      final header = <int>[];
      var bytes = 0;
      try {
        readingBody = true;
        await for (final chunk in body.timeout(const Duration(seconds: 30))) {
          _ensureCurrent();
          bytes += chunk.length;
          if (bytes > maximum) throw PlatformException(code: 'media_too_large');
          if (header.length < 32) {
            final need = 32 - header.length;
            header
                .addAll(chunk.length <= need ? chunk : chunk.sublist(0, need));
          }
          output.add(chunk);
        }
        await output.flush();
      } finally {
        await output.close();
      }
      if (bytes == 0) throw const HttpException('Empty media');
      final sniffed = _signatureMime(header, video: video);
      if (sniffed != null && sniffed.startsWith(video ? 'video/' : 'image/')) {
        // Prefer actual container magic bytes for videos so .mov vs .mp4
        // always matches the bytes on disk, and fill in missing/generic MIME.
        if (video || !hasKnownMime) {
          resolvedMime = sniffed;
        }
      }
      final extension = _formats[resolvedMime];
      if (extension == null ||
          resolvedMime == null ||
          !resolvedMime.startsWith(video ? 'video/' : 'image/')) {
        try {
          await tempFile.delete();
        } on FileSystemException {
          /* Best-effort cleanup of unsupported temporary file. */
        }
        throw PlatformException(code: 'unsupported_format');
      }
      final file = await tempFile.rename(
          '${directory.path}/weibo_${DateTime.now().microsecondsSinceEpoch}_${video ? 'motion' : 'image'}.$extension');
      _ensureCurrent();
      return (file: file, mime: resolvedMime);
    } finally {
      await closeResponse();
    }
  }

  Future<({File file, String mime})> _streamDownload(
      Directory directory, String url, Uri uri,
      {String? manifest}) async {
    _ensureCurrent();
    StreamTransfer.validate(uri);
    final store = _store, owner = _owner;
    // A probed playlist belongs to this export. The cache would fetch it again.
    if (manifest == null && store != null && owner != null) {
      final lease = await store.media.obtainLease(owner, url,
          video: true, isActive: _active, transferProgress: _onProgress);
      if (lease == null) throw const HttpException('Media unavailable');
      return _copyVideo(lease, directory);
    }
    final file = await _streams.run(uri, directory,
        manifest: manifest, isActive: _active, onProgress: _onProgress);
    _ensureCurrent();
    if (await file.length() > 256 * 1024 * 1024) {
      throw PlatformException(code: 'media_too_large');
    }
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
      final handle = await lease.file.open();
      final List<int> header;
      try {
        header = await handle.read(32);
      } finally {
        await handle.close();
      }
      final sniffed = _signatureMime(header, video: true);
      final mime =
          sniffed == 'video/quicktime' ? 'video/quicktime' : 'video/mp4';
      final ext = _formats[mime] ?? 'mp4';
      final file = await lease.file.copy('${directory.path}/weibo_video.$ext');
      _ensureCurrent();
      return (file: file, mime: mime);
    } finally {
      lease.release();
    }
  }

  static String? _signatureMime(List<int> bytes, {bool? video}) {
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
      if (['heic', 'heix', 'hevc', 'hevx', 'mif1', 'msf1']
          .any((brand) => starts(brand.codeUnits, 8))) return 'image/heic';
      if (starts('qt  '.codeUnits, 8)) return 'video/quicktime';
      if ([
        'isom',
        'iso2',
        'iso5',
        'iso6',
        'mp41',
        'mp42',
        'avc1',
        'M4V ',
        'mp4v',
        'hev1',
        'hvc1',
        '3gp4',
        '3gp5',
        'MSNV',
        'f4v ',
        'dash'
      ].any((brand) => starts(brand.codeUnits, 8))) return 'video/mp4';
      if (video == true &&
          !['avif', 'avis'].any((brand) => starts(brand.codeUnits, 8))) {
        return 'video/mp4';
      }
    }
    if (video == true &&
        ['moov', 'mdat', 'wide', 'free']
            .any((atom) => starts(atom.codeUnits, 4))) {
      return 'video/quicktime';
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
