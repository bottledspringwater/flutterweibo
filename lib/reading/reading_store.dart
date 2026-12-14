import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import '../feed/feed_data.dart';
import '../feed/stream_transfer.dart';
import '../feed/post_snapshot.dart';
import '../performance/background_work.dart';
import 'offline_database.dart';
import 'media_cache.dart';
import 'offline_library.dart';
import 'reading_query.dart';
import 'package:flutter/services.dart';

int _encodedJsonByteLength(Map<String, dynamic> value) =>
    utf8.encode(jsonEncode(value)).length;

class ReadingStore {
  ReadingStore(
      {Future<Directory> Function()? directory,
      this.attachmentFetch,
      this.mediaFetch,
      this.streamTransfer})
      : _directory = directory ?? getApplicationSupportDirectory {
    owner.addListener(_ownerChanged);
  }

  void _ownerChanged() {
    _invalidateImageCache();
    audiences.value = const {};
    pins.value = const {};
    favorites.value = const {};
  }

  final Future<Directory> Function() _directory;
  final Future<MediaResponse> Function(Uri, String)? attachmentFetch;
  final Future<MediaResponse> Function(Uri)? mediaFetch;
  final StreamTransfer? streamTransfer;
  final owner = ValueNotifier<String?>(null);
  final audiences = ValueNotifier<Map<String, PostAudience>>(const {});
  final pins = ValueNotifier<Map<String, PostPin>>(const {});
  final favorites = ValueNotifier<Map<String, PostFavorite>>(const {});
  Future<void> _pending = Future.value();
  final _cacheRevision = ValueNotifier(0);
  final _historyRevision = ValueNotifier(0);
  final _knownImages = <String, File>{};
  // Flutter's decoded image key keeps its File alive after the recent-file
  // lookup evicts it. A weak reference can still find that exact provider.
  final _imageFiles = <String, WeakReference<File>>{};
  static const _maxKnownImages = 128;
  var _imagesSincePrune = 0;
  Object _imageCacheKey = Object();

  int get _cacheGeneration => _cacheRevision.value;
  int get generation => _cacheGeneration;
  ValueListenable<int> get cacheRevision => _cacheRevision;
  ValueListenable<int> get historyRevision => _historyRevision;
  Object get imageCacheKey => _imageCacheKey;

  void _notifyHistoryChanged() {
    if (!_disposed) _historyRevision.value++;
  }

  void _invalidateImageCache() {
    _knownImages.clear();
    _imageFiles.clear();
    _imageCacheKey = Object();
    if (!_disposed) _cacheRevision.value++;
  }

  /// Only the current account's recently resolved image files are kept here.
  File? knownImageFile(String uid, String url) {
    if (!isCurrent(uid, generation)) return null;
    final recent = _knownImages.remove(url);
    if (recent != null) _knownImages[url] = recent;
    final file = recent ?? _imageFiles[url]?.target;
    if (file == null) {
      _imageFiles.remove(url);
    } else {
      _touchMedia(file.path);
    }
    return file;
  }

  void rememberImageFile(String uid, String url, int generation, File file) {
    if (!isCurrent(uid, generation)) return;
    final previous = _imageFiles[url]?.target;
    final remembered =
        previous != null && previous.path == file.path ? previous : file;
    _knownImages.remove(url);
    _knownImages[url] = remembered;
    _touchMedia(file.path);
    if (!identical(remembered, previous)) {
      _imageFiles[url] = WeakReference(remembered);
    }
    if (_knownImages.length > _maxKnownImages) {
      _knownImages.remove(_knownImages.keys.first);
    }
    if (++_imagesSincePrune >= _maxKnownImages) {
      _imagesSincePrune = 0;
      _imageFiles.removeWhere((_, reference) => reference.target == null);
    }
  }

  void forgetImageUrl(String url) {
    _knownImages.remove(url);
    _imageFiles.remove(url);
  }

  Future<void> evictCachedMedia(String uid, String url) {
    forgetImageUrl(url);
    final expected = generation;
    return _enqueue(() async {
      if (!isCurrent(uid, expected)) return;
      await _indexFiles();
      final root = await _root(), key = _mediaKey(url);
      final db = _db;
      final alias = await db?.aliasPath(uid, key);
      if (db != null) _protectedFiles = await db.protectedMedia();
      if (!isCurrent(uid, expected)) return;
      final prefix = '${root.path}/$uid/';
      String? aliasFile;
      if (alias != null) {
        await db!.removeAlias(uid, key);
        if (alias.startsWith(prefix) && await File(alias).exists()) {
          // Aliases are persisted absolute paths. Reject traversal and links
          // before using one as an owner-scoped deletion target.
          final relative = alias.substring(prefix.length);
          final resolved = await File(alias).resolveSymbolicLinks();
          if (!relative.split('/').contains('..') &&
              resolved ==
                  '${await root.resolveSymbolicLinks()}/$uid/$relative') {
            aliasFile = alias;
          }
        }
      }
      var removed = false;
      for (final path in {
        '${prefix}media/$key.img',
        '${prefix}media/$key.mp4',
        '${prefix}media/$key.bin',
        '${prefix}thumbnails/$key.img',
        if (aliasFile != null) aliasFile,
      }) {
        final file = File(path);
        if (_protectedFiles.contains(file.path)) continue;
        if (await file.exists()) {
          await _deleteFile(file);
          removed = true;
        }
      }
      if (removed) await _publishUsage();
    });
  }

  void _forgetImageFile(String path) {
    _knownImages.removeWhere((_, file) => file.path == path);
    _imageFiles.removeWhere((_, reference) {
      final file = reference.target;
      return file == null || file.path == path;
    });
  }

  bool isCurrent(String uid, int generation) =>
      !_disposed && owner.value == uid && generation == _cacheGeneration;
  late final media = MediaCache(this,
      attachmentFetch: attachmentFetch,
      fetch: mediaFetch,
      streamTransfer: streamTransfer);
  final _reservations = <String, int>{};
  final _temporary = <String>{};
  final _mediaReaders = <String, int>{};
  final _deleteAfterRead = <String>{};

  final _mediaDeleting = <String>{};

  MediaFileLease? leaseImageFile(File file, Object cacheKey) {
    if (_disposed ||
        !identical(cacheKey, _imageCacheKey) ||
        _mediaDeleting.contains(file.path) ||
        _deleteAfterRead.contains(file.path)) {
      return null;
    }
    // Image resolution begins synchronously. The old provider can finish its
    // read even if the account changes before decoding returns.
    return retainMedia(file);
  }

  MediaFileLease retainMedia(File file) {
    final path = file.path;
    _mediaReaders.update(path, (count) => count + 1, ifAbsent: () => 1);
    return MediaFileLease(file, () {
      final remaining = _mediaReaders[path]! - 1;
      if (remaining > 0) {
        _mediaReaders[path] = remaining;
        return;
      }
      _mediaReaders.remove(path);
      if (_deleteAfterRead.contains(path)) {
        _enqueue(() async {
          if (_mediaReaders.containsKey(path) ||
              !_deleteAfterRead.remove(path) ||
              _protectedFiles.contains(path)) return;
          await _deleteFile(file);
          await _publishUsage();
        }).catchError((Object _) {});
      }
    });
  }

  final _mediaAccessTimes = <String, int>{};
  final _dirtyMediaAccess = <String>{};
  Timer? _mediaAccessTimer;
  int _latestMediaAccess = 0;
  static const _mediaAccessDelay = Duration(seconds: 1);

  void _touchMedia(String path) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _mediaAccessTimes[path] = _latestMediaAccess = now;
    _dirtyMediaAccess.add(path);
    _scheduleMediaAccessFlush();
  }

  void _scheduleMediaAccessFlush() {
    if (!_disposed && useBackgroundWork) {
      _mediaAccessTimer ??= Timer(_mediaAccessDelay, _flushIdleMediaAccess);
    }
  }

  void _flushIdleMediaAccess() {
    final elapsed = DateTime.now().millisecondsSinceEpoch - _latestMediaAccess;
    final remaining = _mediaAccessDelay.inMilliseconds - elapsed;
    if (remaining > 0 && remaining <= _mediaAccessDelay.inMilliseconds) {
      _mediaAccessTimer =
          Timer(Duration(milliseconds: remaining), _flushIdleMediaAccess);
      return;
    }
    _mediaAccessTimer = null;
    unawaited(_enqueue(_flushMediaAccess).catchError((Object _) {}));
  }

  Future<void> _flushMediaAccess() async {
    if (_dirtyMediaAccess.isEmpty) return;
    final changes = {
      for (final path in _dirtyMediaAccess) path: _mediaAccessTimes[path],
    };
    _dirtyMediaAccess.clear();
    try {
      await (_db ?? await _database).writeMediaAccess(changes);
    } catch (_) {
      if (!_disposed) _dirtyMediaAccess.addAll(changes.keys);
      rethrow;
    }
  }

  Future<void> _deleteFile(File file) async {
    _forgetImageFile(file.path);
    if (_mediaReaders.containsKey(file.path)) {
      _deleteAfterRead.add(file.path);
      return;
    }
    _mediaDeleting.add(file.path);
    try {
      if (await file.exists()) await file.delete();
      _usedBytes -= _files.remove(file.path)?.size ?? 0;
      if (_mediaAccessTimes.remove(file.path) != null) {
        _dirtyMediaAccess.add(file.path);
        _scheduleMediaAccessFlush();
      }
    } finally {
      _mediaDeleting.remove(file.path);
    }
  }

  Set<String> _protectedFiles = {};
  static const bytesPerMb = 1024 * 1024;
  static const storageChoicesMb = [32, 64, 128, 256, 512, 1024];
  static const defaultStorageMb = 64;
  final _usage = ValueNotifier((usedBytes: 0, limitMb: defaultStorageMb));
  ValueListenable<({int usedBytes, int limitMb})> get usage => _usage;
  final _files = <String, FileStat>{};
  int _usedBytes = 0;
  int _limitMb = defaultStorageMb;
  bool _indexed = false;
  bool _disposed = false;
  OfflineDatabase? _db;
  OfflineLibrary? _library;
  OfflineLibrary get library => _library ??= OfflineLibrary(this);
  final _categories = ValueNotifier<Map<String, int>>(const {});
  ValueListenable<Map<String, int>> get categories => _categories;
  Future<OfflineDatabase> get _database async {
    if (_disposed) throw const MediaCacheCancelled();
    if (_db != null) return _db!;
    final folder = Directory('${(await _directory()).path}/offline-v2');
    await folder.create(recursive: true);
    if (_disposed) throw const MediaCacheCancelled();
    return _db ??= OfflineDatabase('${folder.path}/content.db');
  }

  Future<void>? _closing;

  void dispose() {
    if (_closing != null) return;
    _mediaAccessTimer?.cancel();
    if (_db != null && _dirtyMediaAccess.isNotEmpty) {
      unawaited(_enqueue(_flushMediaAccess).catchError((Object _) {}));
    }
    _closing = _pending
        .then<void>((_) async => _db?.close())
        .catchError((Object _) {});
    _disposed = true;
    owner.removeListener(_ownerChanged);
    _knownImages.clear();
    _imageFiles.clear();
    _cacheRevision.dispose();
    _historyRevision.dispose();
    _library?.dispose();
    _usage.dispose();
    owner.dispose();
    audiences.dispose();
    pins.dispose();
    favorites.dispose();
    _categories.dispose();
  }

  Future<void> close() {
    dispose();
    return _closing!;
  }

  Future<Directory> _root() async =>
      Directory('${(await _directory()).path}/reading-v1');

  Future<File> _limitsFile() async =>
      File('${(await _directory()).path}/reading-storage-limit.json');

  bool _loadedStorageLimit = false;

  Future<void> _loadStorageLimit() async {
    if (_loadedStorageLimit) return;
    final settings = await _limitsFile();
    if (await settings.exists()) {
      try {
        final value = jsonDecode(await settings.readAsString());
        if (storageChoicesMb.contains(value)) _limitMb = value as int;
      } on FormatException {
        // Keep the default if the preference could not be decoded.
      }
    }
    _loadedStorageLimit = true;
  }

  Future<void> initializeStorage() => _enqueue(() async {
        await _indexFiles();
        final existing =
            File('${(await _directory()).path}/offline-v2/content.db');
        if (await existing.exists()) await _database;
        await _trim();
        if (Platform.isIOS) {
          try {
            await const MethodChannel('weibo/offline_storage')
                .invokeMethod<void>('excludeCacheFromBackup');
          } catch (_) {/* Platform setup is retried next launch. */}
        }
      });

  Future<void> setStorageLimit(int megabytes) {
    if (!storageChoicesMb.contains(megabytes)) {
      throw ArgumentError.value(megabytes, 'megabytes');
    }
    return _enqueue(() async {
      await _indexFiles();
      if (_db != null) _protectedFiles = await _db!.protectedMedia();
      final protectedBytes = _files.entries
          .where((e) => _protectedFiles.contains(e.key))
          .fold<int>(0, (n, e) => n + e.value.size);
      if (protectedBytes > megabytes * bytesPerMb)
        throw const OfflineStorageFull();
      final previousLimit = _limitMb;
      _limitMb = megabytes;
      try {
        await _trim();
        if (_usage.value.usedBytes > megabytes * bytesPerMb)
          throw const OfflineStorageFull();
        final settings = await _limitsFile();
        await _replace(settings, utf8.encode(jsonEncode(megabytes)));
      } catch (_) {
        _limitMb = previousLimit;
        await _publishUsage();
        rethrow;
      }
    });
  }

  Future<void> _indexFiles() async {
    if (_disposed) return;
    await _loadStorageLimit();
    if (_disposed || _indexed) return;
    final roots = [
      await _root(),
      Directory('${(await _directory()).path}/message-cache-v1')
    ];
    if (_disposed) return;
    _files.clear();
    _usedBytes = 0;
    for (final root in roots) {
      if (_disposed) return;
      if (!await root.exists()) continue;
      await for (final entity
          in root.list(recursive: true, followLinks: false)) {
        if (_disposed) return;
        if (entity is! File) continue;
        if (entity.path.endsWith('.tmp')) {
          if (!_temporary.contains(entity.path)) await entity.delete();
        } else {
          final stat = await entity.stat();
          if (_disposed) return;
          _files[entity.path] = stat;
          _usedBytes += stat.size;
        }
      }
    }
    if (_disposed) return;
    final existing = File('${(await _directory()).path}/offline-v2/content.db');
    if (_disposed) return;
    if (_db != null || await existing.exists()) {
      if (_disposed) return;
      final accesses = await (await _database).mediaAccessTimes();
      if (_disposed) return;
      for (final MapEntry(:key, :value) in accesses.entries) {
        if (_files.containsKey(key)) {
          _mediaAccessTimes.putIfAbsent(key, () => value);
        } else {
          _mediaAccessTimes.remove(key);
          _dirtyMediaAccess.add(key);
          _scheduleMediaAccessFlush();
        }
      }
    }
    if (!_disposed) _indexed = true;
  }

  bool _isThumbnail(String path) => path.endsWith('.img');

  bool _canEvictFile(String path) =>
      !_protectedFiles.contains(path) &&
      !_mediaReaders.containsKey(path) &&
      !path.endsWith('/anchor.json');

  Future<void> _trim() async {
    if (!_indexed || !_loadedStorageLimit) await _indexFiles();
    if (_disposed) return;
    final budget = _limitMb * bytesPerMb -
        _reservations.values.fold<int>(0, (a, b) => a + b);
    if (_db != null) _protectedFiles = await _db!.protectedMedia();
    try {
      final dbBytes =
          (await _db?.usage())?.values.fold<int>(0, (a, b) => a + b) ?? 0;
      if (_usedBytes + dbBytes <= budget) return;
      final candidates = _files.entries.toList()
        ..removeWhere((entry) => !_canEvictFile(entry.key))
        ..sort((a, b) {
          final priority = (_isThumbnail(a.key) ? 0 : 1)
              .compareTo(_isThumbnail(b.key) ? 0 : 1);
          return priority != 0
              ? priority
              : (_mediaAccessTimes[a.key] ??
                      a.value.modified.millisecondsSinceEpoch)
                  .compareTo(_mediaAccessTimes[b.key] ??
                      b.value.modified.millisecondsSinceEpoch);
        });
      for (final entry in candidates) {
        if (_usedBytes + dbBytes <= budget) break;
        if (_mediaReaders.containsKey(entry.key)) continue;
        await _deleteFile(File(entry.key));
      }
      if (_usedBytes + dbBytes > budget) {
        await _db?.trimDocuments(budget - _usedBytes);
      }
    } finally {
      await _publishUsage();
    }
  }

  Future<void> _publishUsage() async {
    if (_disposed) return;
    final parts = {...?await _db?.usage()};
    for (final entry in _files.entries) {
      final category = _protectedFiles.contains(entry.key)
          ? 'downloads'
          : entry.key.contains('/message-cache-v1/')
              ? 'messages'
              : entry.key.endsWith('.img') || entry.key.contains('/media/')
                  ? 'media'
                  : 'reading';
      parts[category] = (parts[category] ?? 0) + entry.value.size;
    }
    if (_reservations.isNotEmpty)
      parts['pending'] = _reservations.values.fold<int>(0, (a, b) => a + b);
    if (!_disposed) {
      _categories.value = Map.unmodifiable(parts);
      _usage.value = (
        usedBytes: parts.values.fold<int>(0, (a, b) => a + b),
        limitMb: _limitMb
      );
    }
  }

  static const _maxBytes = 12 * 1024 * 1024;

  Future<File> _file(String uid, String name) async {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(uid)) throw ArgumentError.value(uid);
    return File('${(await _root()).path}/$uid/$name.json');
  }

  Future<Map<String, dynamic>> _read(String uid, String name) async {
    Map<String, dynamic>? legacy;
    try {
      final db = await _database;
      final stored = await db.read(uid, name);
      if (stored != null) return stored;
      final file = await _file(uid, name);
      if (!await file.exists() || await file.length() > _maxBytes) return {};
      legacy = await _decodeLegacy(file);
      await db.write(uid, name, legacy,
          protect: name == 'anchor' ||
              name.startsWith('anchor_') ||
              name == 'history');
      final verified = await db.read(uid, name);
      if (verified == null) return legacy;
      // Keep the original until a committed document can be reconstructed.
      await file.delete();
      _usedBytes -= _files.remove(file.path)?.size ?? 0;
      await _publishUsage();
      return verified;
    } catch (_) {
      if (legacy != null) return legacy;
      try {
        final file = await _file(uid, name);
        return await file.exists() && await file.length() <= _maxBytes
            ? await _decodeLegacy(file)
            : {};
      } catch (_) {
        return {};
      }
    }
  }

  Future<Map<String, dynamic>> _decodeLegacy(File file) async {
    final source = await file.readAsString();
    return asMap(await decodeInBackground(source, jsonDecode,
        large: source.length >= largeJsonThreshold));
  }

  static bool _isLargeSnapshot(Map<String, dynamic> value) {
    final posts = value['posts'];
    if (posts is List && posts.length >= 8) return true;
    final rows = value['rows'];
    if (rows is List && rows.length >= 16) return true;
    return value.length >= 16;
  }

  Future<void> _write(String uid, String name, Map<String, dynamic> value,
      {int? generation}) async {
    final size = await decodeInBackground(value, _encodedJsonByteLength,
        large: _isLargeSnapshot(value));
    if (size > _maxBytes) return;
    await _indexFiles();
    final db = await _database;
    if (generation != null && !isCurrent(uid, generation)) {
      throw const MediaCacheCancelled();
    }
    await db.write(uid, name, value,
        protect: name == 'anchor' ||
            name.startsWith('anchor_') ||
            name == 'history');
    await _trim();
  }

  Future<void> _replace(File file, List<int> bytes) async {
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    try {
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<T> _enqueue<T>(Future<T> Function() work) {
    final next = _pending.then((_) => work());
    _pending = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<Map<String, dynamic>> loadFeatureSnapshot(String uid, String key) {
    final expected = generation;
    return _enqueue(() async {
      if (!isCurrent(uid, expected)) return {};
      final name = 'feature-${sha256.convert(utf8.encode(key))}';
      final result = await _read(uid, name);
      return isCurrent(uid, expected) ? result : {};
    });
  }

  Future<void> saveFeatureSnapshot(
      String uid, String key, Map<String, dynamic> value,
      {int? expectedGeneration}) {
    final expected = expectedGeneration ?? generation;
    return _enqueue(() async {
      if (!isCurrent(uid, expected)) return;
      final name = 'feature-${sha256.convert(utf8.encode(key))}';
      await _write(uid, name, value, generation: expected);
    });
  }

  Future<void> saveSharedSnapshot(
          String uid, String key, Map<String, dynamic> value,
          {String category = 'reading',
          bool protect = false,
          bool authoritative = false,
          int? expectedGeneration}) =>
      _saveSharedSnapshot(uid, key, value,
          category: category,
          protect: protect,
          authoritative: authoritative,
          expectedGeneration: expectedGeneration);

  Future<void> advanceSharedSnapshot(
          String uid, String key, Map<String, dynamic> value,
          {required bool Function(Map<String, dynamic>?) shouldReplace,
          required int expectedGeneration}) =>
      _saveSharedSnapshot(uid, key, value,
          shouldReplace: shouldReplace, expectedGeneration: expectedGeneration);

  Future<void> _saveSharedSnapshot(
          String uid, String key, Map<String, dynamic> value,
          {String category = 'reading',
          bool protect = false,
          bool authoritative = false,
          bool Function(Map<String, dynamic>?)? shouldReplace,
          int? expectedGeneration}) =>
      _enqueue(() async {
        if (_disposed ||
            owner.value != uid ||
            (expectedGeneration != null && generation != expectedGeneration))
          return;
        await _indexFiles();
        final db = await _database;
        if (expectedGeneration != null && !isCurrent(uid, expectedGeneration))
          return;
        final previous =
            protect || shouldReplace != null ? await db.read(uid, key) : null;
        if (expectedGeneration != null && !isCurrent(uid, expectedGeneration))
          return;
        if (shouldReplace?.call(previous) == false) return;
        await db.write(uid, key, value,
            category: category, protect: protect, authoritative: authoritative);
        await _trim();
        if (protect && _usage.value.usedBytes > _limitMb * bytesPerMb) {
          if (previous == null) {
            await db.remove(uid, key);
          } else {
            await db.write(uid, key, previous,
                category: category, protect: true);
          }
          await db.compact();
          await _publishUsage();
          throw const OfflineStorageFull();
        }
      });

  Future<Set<String>> sharedDocumentKeys(String uid, String prefix) {
    final expected = generation;
    return _enqueue(() async {
      if (!isCurrent(uid, expected)) return {};
      final keys = await (await _database).documentKeys(uid, prefix);
      return isCurrent(uid, expected) ? keys : {};
    });
  }

  Future<Map<String, dynamic>> loadSharedSnapshot(String uid, String key) {
    final expected = generation;
    return _enqueue(() async {
      if (!isCurrent(uid, expected)) return {};
      final result = await (await _database).read(uid, key);
      return isCurrent(uid, expected) ? result ?? {} : {};
    });
  }

  Future<void> saveSharedBatch(
          String uid, Map<String, Map<String, dynamic>?> documents,
          {bool protect = false,
          String category = 'reading',
          int? generation,
          bool enforceQuota = true}) =>
      _enqueue(() async {
        if (_disposed || owner.value != uid) throw const MediaCacheCancelled();
        if (!_indexed || !_loadedStorageLimit) await _indexFiles();
        if (_disposed ||
            owner.value != uid ||
            (generation != null && !isCurrent(uid, generation))) {
          throw const MediaCacheCancelled();
        }
        final db = await _database;
        final previous = <String, Map<String, dynamic>?>{};
        var protectedBefore = 0;
        if (protect) {
          protectedBefore = await db.protectedDocumentBytes();
          for (final key in documents.keys) {
            previous[key] = await db.read(uid, key);
          }
        }
        if (generation != null && !isCurrent(uid, generation)) {
          throw const MediaCacheCancelled();
        }
        await db.writeBatch(uid, documents,
            protect: protect, category: category);
        await _trim();
        if (protect && _usage.value.usedBytes > _limitMb * bytesPerMb) {
          final protectedAfter = await db.protectedDocumentBytes();
          if (enforceQuota && protectedAfter > protectedBefore) {
            await db.writeBatch(uid, previous,
                protect: true, category: category);
            await db.compact();
            await _publishUsage();
            throw const OfflineStorageFull();
          }
          if (protectedAfter < protectedBefore) {
            await db.compact();
            await _publishUsage();
          }
        }
      });

  Future<void> removeSharedSnapshot(String uid, String key) =>
      _enqueue(() async {
        if (_disposed || owner.value != uid) return;
        await (await _database).remove(uid, key);
        await _publishUsage();
      });

  Future<void> clearCategory(String category) => _enqueue(() async {
        await (await _database).clear(category: category);
        await _publishUsage();
      });

  Future<void> updatePost(String uid, WeiboPost post) async {
    final expected = generation;
    if (post.pin case final pin?) {
      _publishPins(uid, {post.id: pin.pinned}, pin.observedAt);
    }
    if (post.favorite case final favorite?) {
      recordFavorite(uid, post.id, favorite.favorited,
          observedAt: favorite.observedAt);
    }
    final audience = post.audience;
    if (!_disposed &&
        owner.value == uid &&
        audience != null &&
        audience.observedAt >= (audiences.value[post.id]?.observedAt ?? 0)) {
      final updated = Map<String, PostAudience>.of(audiences.value)
        ..remove(post.id);
      updated[post.id] = audience;
      while (updated.length > 300) {
        updated.remove(updated.keys.first);
      }
      audiences.value = Map.unmodifiable(updated);
    }
    await saveSharedSnapshot(
        uid,
        'post:${post.id}',
        {
          'posts': [postToSnapshot(post)]
        },
        authoritative: true,
        expectedGeneration: expected);
    if (_isOwnPost(uid, post)) {
      await _enqueue(() async {
        if (!isCurrent(uid, expected)) return;
        final saved = await _read(uid, 'history');
        final existing = decodePosts(saved['posts']);
        if (!existing
            .any((item) => item.id == post.id || _isOwnPost(uid, item))) {
          return;
        }
        await _write(
            uid,
            'history',
            {
              'posts': [
                for (final item in existing)
                  if (item.id != post.id && !_isOwnPost(uid, item))
                    postToSnapshot(item),
              ],
            },
            generation: expected);
        if (isCurrent(uid, expected)) _notifyHistoryChanged();
      }).catchError((Object _) {});
    }
  }

  void recordFavorite(String uid, String postId, bool favorited,
      {int? observedAt}) {
    recordFavorites(uid, {postId: favorited}, observedAt: observedAt);
  }

  void recordFavorites(String uid, Map<String, bool> values,
      {int? observedAt}) {
    _publishFavorites(
        uid, values, observedAt ?? DateTime.now().microsecondsSinceEpoch);
  }

  void _publishFavorites(String uid, Map<String, bool> values, int observedAt) {
    if (_disposed || owner.value != uid || observedAt <= 0) return;
    final updated = Map<String, PostFavorite>.of(favorites.value);
    final validId = RegExp(r'^[1-9]\d*$');
    for (final entry in values.entries) {
      if (!validId.hasMatch(entry.key) ||
          observedAt < (updated[entry.key]?.observedAt ?? 0)) continue;
      updated.remove(entry.key);
      updated[entry.key] = (favorited: entry.value, observedAt: observedAt);
    }
    while (updated.length > 500) {
      updated.remove(updated.keys.first);
    }
    favorites.value = Map.unmodifiable(updated);
  }

  void _publishPins(String uid, Map<String, bool> values, int observedAt) {
    if (_disposed || owner.value != uid || observedAt <= 0) return;
    final updated = Map<String, PostPin>.of(pins.value);
    for (final entry in values.entries.take(300)) {
      if (!RegExp(r'^[1-9]\d*$').hasMatch(entry.key) ||
          observedAt < (updated[entry.key]?.observedAt ?? 0)) continue;
      updated.remove(entry.key);
      updated[entry.key] = (pinned: entry.value, observedAt: observedAt);
    }
    while (updated.length > 300) {
      updated.remove(updated.keys.first);
    }
    pins.value = Map.unmodifiable(updated);
  }

  Future<void> updatePins(String uid, Map<String, bool> values,
      {required int observedAt}) {
    final generation = _cacheGeneration;
    final safe = <String, bool>{
      for (final e in values.entries.take(300))
        if (RegExp(r'^[1-9]\d*$').hasMatch(e.key)) e.key: e.value
    };
    _publishPins(uid, safe, observedAt);
    return _enqueue(() async {
      if (!isCurrent(uid, generation) || observedAt <= 0) return;
      if (!_indexed || !_loadedStorageLimit) await _indexFiles();
      if (!isCurrent(uid, generation)) return;
      await (await _database).patchPins(uid, safe, observedAt: observedAt);
      if (isCurrent(uid, generation)) await _trim();
    });
  }

  Future<void> updateProfilePins(String uid, Set<String> pinned,
      {required int observedAt}) {
    final generation = _cacheGeneration;
    final values = <String, bool>{
      for (final id in pins.value.keys) id: false,
      for (final id in pinned)
        if (RegExp(r'^[1-9]\d*$').hasMatch(id)) id: true,
    };
    _publishPins(uid, values, observedAt);
    return _enqueue(() async {
      if (!isCurrent(uid, generation) || observedAt <= 0) return;
      if (!_indexed || !_loadedStorageLimit) await _indexFiles();
      if (!isCurrent(uid, generation)) return;
      final changes = await (await _database).patchPins(uid, values,
          observedAt: observedAt, completeOwnProfile: true);
      if (!isCurrent(uid, generation)) return;
      _publishPins(uid, changes, observedAt);
      await _trim();
    });
  }

  Future<void> refreshStorage() => _enqueue(() async {
        _indexed = false;
        await _indexFiles();
        final existing =
            File('${(await _directory()).path}/offline-v2/content.db');
        if (await existing.exists()) {
          await _database;
          _protectedFiles = await _db!.protectedMedia();
        }
        await _trim();
      });

  String _mediaKey(String url) => sha256.convert(utf8.encode(url)).toString();
  Future<File?> cachedMedia(String uid, String url,
      {void Function(File)? onFound}) {
    final generation = _cacheGeneration;
    return _enqueue(() async {
      if (!isCurrent(uid, generation)) return null;
      final root = await _root(), key = _mediaKey(url);
      Future<File?> ready(File file) async {
        if (_deleteAfterRead.contains(file.path)) return null;
        if (!await file.exists() || await file.length() == 0) return null;
        if (!isCurrent(uid, generation)) return null;
        _touchMedia(file.path);
        onFound?.call(file);
        return file;
      }

      for (final path in [
        '$uid/media/$key.img',
        '$uid/media/$key.mp4',
        '$uid/media/$key.bin',
        '$uid/thumbnails/$key.img'
      ]) {
        final file = await ready(File('${root.path}/$path'));
        if (file != null) return file;
      }
      if (!isCurrent(uid, generation)) return null;
      final alias = await (await _database).aliasPath(uid, key);
      if (alias != null && alias.startsWith('${root.path}/$uid/')) {
        return ready(File(alias));
      }
      return null;
    });
  }

  Future<void> linkImageVariants(String uid, PostImage image) async {
    final generation = _cacheGeneration;
    final file = await cachedMedia(uid, image.fullUrl);
    if (file == null) return;
    await _enqueue(() async {
      if (!isCurrent(uid, generation)) throw const MediaCacheCancelled();
      final db = await _database;
      for (final url in {image.thumbnailUrl, image.viewerUrl}) {
        if (url != image.fullUrl)
          await db.alias(uid, _mediaKey(url), file.path);
      }
    });
  }

  Future<File> temporaryMedia(String uid, String job, int generation) =>
      _enqueue(() async {
        if (!isCurrent(uid, generation)) throw const MediaCacheCancelled();
        await _database;
        final file = File('${(await _root()).path}/$uid/media/$job.tmp');
        await file.parent.create(recursive: true);
        if (!isCurrent(uid, generation)) throw const MediaCacheCancelled();
        _temporary.add(file.path);
        return file;
      });

  Future<void> reserveMedia(
          String uid, String job, int bytes, int generation) =>
      _enqueue(() async {
        if (!isCurrent(uid, generation)) throw const MediaCacheCancelled();
        await _indexFiles();
        final old = _reservations[job];
        final other = _reservations.entries
            .where((e) => e.key != job)
            .fold<int>(0, (n, e) => n + e.value);
        final remaining = _limitMb * bytesPerMb - other - bytes;
        if (remaining < 0) throw const OfflineStorageFull();
        final db = _db;
        final dbBytes =
            (await db?.usage())?.values.fold<int>(0, (a, b) => a + b) ?? 0;
        if (db != null) _protectedFiles = await db.protectedMedia();
        if (!isCurrent(uid, generation)) throw const MediaCacheCancelled();
        if (_usedBytes + dbBytes > remaining) {
          final fixedBytes = _files.entries
              .where((entry) => !_canEvictFile(entry.key))
              .fold<int>(0, (n, entry) => n + entry.value.size);
          if (fixedBytes > remaining) throw const OfflineStorageFull();
          // Only if even evicting every disposable file would fall short,
          // check the database's remaining pages transactionally. This also
          // accounts for canonical posts shared with protected documents.
          final dbBudget = remaining - fixedBytes;
          if (db != null &&
              dbBytes > dbBudget &&
              !await db.trimDocuments(dbBudget, requireFit: true)) {
            throw const OfflineStorageFull();
          }
        }
        if (!isCurrent(uid, generation)) throw const MediaCacheCancelled();
        _reservations[job] = bytes;
        try {
          if (_usedBytes + dbBytes > remaining) {
            await _trim();
            if (_usage.value.usedBytes > _limitMb * bytesPerMb) {
              throw const OfflineStorageFull();
            }
          } else {
            await _publishUsage();
          }
        } catch (_) {
          if (old == null) {
            _reservations.remove(job);
          } else {
            _reservations[job] = old;
          }
          await _publishUsage();
          rethrow;
        }
      });
  Future<File> commitMedia(
          String uid, String url, File temporary, String job, int generation,
          {required bool video,
          bool attachment = false,
          bool Function()? isActive,
          void Function(File)? onCommit}) =>
      _enqueue(() async {
        void check() {
          if (!isCurrent(uid, generation) || isActive?.call() == false) {
            throw const MediaCacheCancelled();
          }
        }

        check();
        final target = File(
            '${(await _root()).path}/$uid/media/${_mediaKey(url)}.${attachment ? 'bin' : video ? 'mp4' : 'img'}');
        final exists = await target.exists() && await target.length() > 0;
        check();
        if (!exists) await temporary.rename(target.path);
        _deleteAfterRead.remove(target.path);
        _reservations.remove(job);
        final stat = await target.stat();
        _usedBytes += stat.size - (_files[target.path]?.size ?? 0);
        _files[target.path] = stat;
        onCommit?.call(target);
        await _publishUsage();
        return target;
      });

  Future<void> releaseMedia(String job, File? temporary) => _enqueue(() async {
        _reservations.remove(job);
        if (temporary != null) {
          _temporary.remove(temporary.path);
          if (await temporary.exists()) await temporary.delete();
        }
        await _publishUsage();
      });
  Future<void> protectMedia(String uid, File file, String tag, int generation,
          {bool Function()? isActive}) =>
      _enqueue(() async {
        if (!isCurrent(uid, generation) || isActive?.call() == false)
          throw const MediaCacheCancelled();
        if (!await file.exists())
          throw FileSystemException(
              'Offline media is no longer available', file.path);
        await (await _database).pin(file.path, tag);
        _protectedFiles.add(file.path);
        _deleteAfterRead.remove(file.path);
        await _publishUsage();
      });
  Future<void> removeDownloadMedia(String uid, String tag) =>
      _enqueue(() async {
        // An already detached download must release its own pin even after a
        // switch. Only keys issued for this account are eligible.
        if (_disposed || !tag.startsWith('download:$uid:')) return;
        final paths = await (await _database).unpin(tag);
        for (final path in paths) {
          _protectedFiles.remove(path);
          await _deleteFile(File(path));
        }
        await _publishUsage();
      });

  static String _sanitizeTimelineKey(String key) =>
      key.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  static String _timelineDocName(String key) =>
      key == 'latest' ? 'latest' : 'timeline_${_sanitizeTimelineKey(key)}';

  static String _anchorDocName(String key) =>
      key == 'latest' ? 'anchor' : 'anchor_${_sanitizeTimelineKey(key)}';

  Future<Map<String, dynamic>> loadLatest(String uid) => _enqueue(() async {
        final data = await _read(uid, 'latest');
        final anchor = await _read(uid, 'anchor');
        if (anchor.containsKey('id')) data['anchor'] = anchor['id'];
        return data;
      });

  Future<void> saveLatest(String uid, Map<String, dynamic> snapshot) =>
      _saveTimelineDocument(uid, 'latest', snapshot);

  Future<void> saveAnchor(String uid, String id) =>
      _saveTimelineDocument(uid, 'anchor', {'id': id});

  Future<void> _saveTimelineDocument(
      String uid, String name, Map<String, dynamic> value) {
    final expected = generation;
    return _enqueue(() async {
      if (!isCurrent(uid, expected)) return;
      await _write(uid, name, value, generation: expected);
    }).catchError((Object _) {});
  }

  Future<Map<String, dynamic>> loadTimeline(String uid, String key) {
    if (key == 'latest') return loadLatest(uid);
    return _enqueue(() async {
      final data = await _read(uid, _timelineDocName(key));
      final anchor = await _read(uid, _anchorDocName(key));
      if (anchor.containsKey('id')) data['anchor'] = anchor['id'];
      return data;
    });
  }

  Future<void> saveTimeline(
      String uid, String key, Map<String, dynamic> snapshot) {
    if (key == 'latest') return saveLatest(uid, snapshot);
    return _saveTimelineDocument(uid, _timelineDocName(key), snapshot);
  }

  Future<void> saveTimelineAnchor(String uid, String key, String id) {
    if (key == 'latest') return saveAnchor(uid, id);
    return _saveTimelineDocument(uid, _anchorDocName(key), {'id': id});
  }

  Future<List<WeiboPost>> history(String uid) =>
      _enqueue(() => _readHistory(uid));

  Future<List<WeiboPost>> searchHistory(String uid,
      {ReadingQuery? query}) async {
    final expected = generation;
    if (!isCurrent(uid, expected)) return [];
    final posts = await history(uid);
    if (!isCurrent(uid, expected)) return [];
    return query == null || !query.active
        ? posts
        : posts.where(query.matches).toList();
  }

  bool _isOwnPost(String uid, WeiboPost post) => post.authorUid?.trim() == uid;

  Future<List<WeiboPost>> _readHistory(String uid) async {
    final saved = await _read(uid, 'history');
    return decodePosts(saved['posts'])
        .where((post) => !_isOwnPost(uid, post))
        .toList();
  }

  Future<void> record(String uid, WeiboPost post) {
    final expected = generation;
    if (_isOwnPost(uid, post)) return Future.value();
    return _enqueue(() async {
      if (!isCurrent(uid, expected)) return;
      await _indexFiles();
      final db = await _database;
      if (!isCurrent(uid, expected)) return;
      final updated = await db.recordHistoryPost(
        uid,
        postToSnapshot(post),
        maxEntries: 300,
      );
      if (!isCurrent(uid, expected)) return;
      if (updated) {
        await _trim();
      } else {
        final recent = await _readHistory(uid);
        await _write(
            uid,
            'history',
            {
              'posts': [
                postToSnapshot(post),
                for (final item
                    in recent.where((p) => p.id != post.id).take(299))
                  postToSnapshot(item),
              ],
            },
            generation: expected);
      }
      if (isCurrent(uid, expected)) _notifyHistoryChanged();
    }).catchError((Object _) {});
  }

  Future<void> clearHistory(String uid, {int? generation}) {
    final expected = generation ?? this.generation;
    return _enqueue(() async {
      if (!isCurrent(uid, expected)) return;
      await _write(uid, 'history', {'posts': []}, generation: expected);
      if (isCurrent(uid, expected)) _notifyHistoryChanged();
    });
  }

  Future<void> removeHistory(String uid, Set<String> ids, {int? generation}) {
    final selected = Set<String>.of(ids);
    final expected = generation ?? this.generation;
    return _enqueue(() async {
      if (!isCurrent(uid, expected)) throw const MediaCacheCancelled();
      final recent = await _readHistory(uid);
      await _write(
          uid,
          'history',
          {
            'posts': [
              for (final post in recent)
                if (!selected.contains(post.id)) postToSnapshot(post),
            ],
          },
          generation: expected);
      _notifyHistoryChanged();
    });
  }

  Future<void> clearAccount(String uid) {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(uid)) {
      throw ArgumentError.value(uid, 'uid');
    }
    if (_disposed) return Future.value();
    if (owner.value == uid) _invalidateImageCache();
    return _enqueue(() async {
      if (_disposed) return;
      final db = await _database;
      final folder = Directory('${(await _root()).path}/$uid');
      if (_disposed) return;
      final mediaPrefix = '${folder.path}/';
      await db.clearOwner(uid, mediaPrefix: mediaPrefix);
      _mediaAccessTimes.removeWhere((path, _) => path.startsWith(mediaPrefix));
      _dirtyMediaAccess.removeWhere((path) => path.startsWith(mediaPrefix));
      if (_disposed) return;
      _protectedFiles = await db.protectedMedia();
      if (_disposed) return;
      if (await folder.exists()) {
        await for (final entry
            in folder.list(recursive: true, followLinks: false)) {
          if (_disposed) return;
          if (entry is File && !_temporary.contains(entry.path)) {
            await _deleteFile(entry);
          }
        }
      }
      if (_disposed) return;
      _indexed = false;
      await _indexFiles();
      if (_disposed) return;
      await _publishUsage();
      _notifyHistoryChanged();
    });
  }

  Future<void> clearAll({bool includeSaved = false}) {
    if (_disposed) return Future.value();
    _invalidateImageCache();
    return _enqueue(() async {
      if (_disposed) return;
      await _database;
      if (_disposed) return;
      _protectedFiles = await _db!.protectedMedia();
      if (_disposed) return;
      final folder = await _root();
      if (_disposed) return;
      if (await folder.exists()) {
        await for (final entry in folder.list(recursive: true)) {
          if (_disposed) return;
          if (entry is File &&
              (includeSaved || !_protectedFiles.contains(entry.path)) &&
              !_temporary.contains(entry.path)) await _deleteFile(entry);
        }
      }
      if (_disposed) return;
      final legacyMessages =
          Directory('${(await _directory()).path}/message-cache-v1');
      if (_disposed) return;
      if (await legacyMessages.exists())
        await legacyMessages.delete(recursive: true);
      if (_disposed) return;
      await _flushMediaAccess().catchError((Object _) {});
      if (_disposed) return;
      await _db?.clear(includeProtected: includeSaved);
      if (_disposed) return;
      if (includeSaved) _protectedFiles.clear();
      await _db?.compact();
      if (_disposed) return;
      if (await _db?.isEmpty == true) {
        if (_disposed) return;
        final path = _db!.path;
        await _db!.close();
        _db = null;
        for (final suffix in ['', '-wal', '-shm', '-journal']) {
          final file = File('$path$suffix');
          if (await file.exists()) await file.delete();
        }
      }
      if (_disposed) return;
      _indexed = false;
      await _indexFiles();
      if (_disposed) return;
      await _publishUsage();
    });
  }

  static Uri? thumbnailUri(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        (uri.host != 'sinaimg.cn' && !uri.host.endsWith('.sinaimg.cn'))) {
      return null;
    }
    return uri;
  }

  Future<File?> thumbnail(String uid, Uri uri) {
    if (_disposed || owner.value != uid || thumbnailUri(uri.toString()) == null)
      return Future.value();
    return media
        .obtain(uid, uri.toString(), thumbnail: true)
        .catchError((Object _) => null);
  }

  static List<WeiboPost> decodePosts(Object? value) {
    if (value is! List) return [];
    final posts = <String, WeiboPost>{};
    for (final row in value) {
      try {
        final post = postFromSnapshot(asMap(row));
        if (post.id.isNotEmpty) posts.putIfAbsent(post.id, () => post);
      } catch (_) {
        // A damaged entry should not hide the rest of the timeline.
      }
    }
    return posts.values.toList();
  }
}
