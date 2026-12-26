import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../../feed/feed_data.dart';
import '../../performance/background_work.dart';
import '../../performance/fast_patterns.dart';
import '../media_cache.dart';
import '../offline_database.dart';
import 'storage_helpers.dart';
import 'store_queue.dart';

export 'storage_helpers.dart';

/// Account lifetime, serialized I/O, file leases and storage quota.
abstract class StoreStorage {
  StoreStorage({Future<Directory> Function()? directory})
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
  final owner = ValueNotifier<String?>(null);
  final audiences = ValueNotifier<Map<String, PostAudience>>(const {});
  final pins = ValueNotifier<Map<String, PostPin>>(const {});
  final favorites = ValueNotifier<Map<String, PostFavorite>>(const {});
  @protected
  final queue = StoreQueue();
  final _cacheRevision = ValueNotifier(0);
  final _historyRevision = ValueNotifier(0);
  final _imageIndex = StoreImageIndex();
  final _mediaAccess = StoreMediaAccessTracker();

  int get _cacheGeneration => _cacheRevision.value;
  int get generation => _cacheGeneration;
  ValueListenable<int> get cacheRevision => _cacheRevision;
  ValueListenable<int> get historyRevision => _historyRevision;
  Object get imageCacheKey => _imageIndex.cacheKey;

  @protected
  void notifyHistoryChanged() {
    if (!storeDisposed) _historyRevision.value++;
  }

  void _invalidateImageCache() {
    _imageIndex.invalidate();
    if (!storeDisposed) _cacheRevision.value++;
  }

  /// Only the current account's recently resolved image files are kept here.
  File? knownImageFile(String uid, String url) {
    if (!isCurrent(uid, generation)) return null;
    return _imageIndex.knownFile(url, onTouch: touchMedia);
  }

  void rememberImageFile(String uid, String url, int generation, File file) {
    if (!isCurrent(uid, generation)) return;
    _imageIndex.rememberFile(url, file, onTouch: touchMedia);
  }

  void forgetImageUrl(String url) => _imageIndex.forgetUrl(url);

  bool isCurrent(String uid, int generation) =>
      !storeDisposed && owner.value == uid && generation == _cacheGeneration;

  @protected
  final reservations = <String, int>{};
  @protected
  final temporary = <String>{};
  final _mediaReaders = <String, int>{};
  @protected
  final deleteAfterRead = <String>{};

  final _mediaDeleting = <String>{};

  MediaFileLease? leaseImageFile(File file, Object cacheKey) {
    if (storeDisposed ||
        !identical(cacheKey, _imageIndex.cacheKey) ||
        _mediaDeleting.contains(file.path) ||
        deleteAfterRead.contains(file.path)) {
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
      final current = _mediaReaders[path];
      if (current == null) return;
      final remaining = current - 1;
      if (remaining > 0) {
        _mediaReaders[path] = remaining;
        return;
      }
      _mediaReaders.remove(path);
      if (deleteAfterRead.contains(path)) {
        if (storeDisposed) {
          deleteAfterRead.remove(path);
          return;
        }
        enqueue(() async {
          if (storeDisposed ||
              _mediaReaders.containsKey(path) ||
              !deleteAfterRead.remove(path) ||
              protectedFiles.contains(path)) return;
          await deleteFile(file);
          await publishUsage();
        }).catchError((Object _) {});
      }
    });
  }

  bool get _canScheduleFlush => !storeDisposed && useBackgroundWork;

  void _enqueueMediaAccessFlush() {
    unawaited(enqueue(_flushMediaAccess).catchError((Object _) {}));
  }

  @protected
  void touchMedia(String path) {
    if (storeDisposed) return;
    _mediaAccess.touch(
      path,
      canSchedule: _canScheduleFlush,
      onFlush: _enqueueMediaAccessFlush,
    );
  }

  Future<void> _flushMediaAccess() => _mediaAccess.flush(
        (changes) async => (openedDatabase ?? await databaseForStore)
            .writeMediaAccess(changes),
      );

  @protected
  Future<void> deleteFile(File file) async {
    _imageIndex.forgetFile(file.path);
    if (_mediaReaders.containsKey(file.path)) {
      deleteAfterRead.add(file.path);
      return;
    }
    _mediaDeleting.add(file.path);
    try {
      if (await file.exists()) await file.delete();
      indexedBytes -= indexedFiles.remove(file.path)?.size ?? 0;
      _mediaAccess.remove(
        file.path,
        canSchedule: _canScheduleFlush,
        onFlush: _enqueueMediaAccessFlush,
      );
    } finally {
      _mediaDeleting.remove(file.path);
    }
  }

  @protected
  Set<String> protectedFiles = {};
  static const bytesPerMb = 1024 * 1024;
  static const storageChoicesMb = [32, 64, 128, 256, 512, 1024];
  static const defaultStorageMb = 64;
  final _usage = ValueNotifier((usedBytes: 0, limitMb: defaultStorageMb));
  ValueListenable<({int usedBytes, int limitMb})> get usage => _usage;
  @protected
  final indexedFiles = <String, FileStat>{};
  @protected
  int indexedBytes = 0;
  @protected
  int storageLimitMb = defaultStorageMb;
  bool _indexed = false;
  @protected
  bool storeDisposed = false;
  @protected
  OfflineDatabase? openedDatabase;
  final _categories = ValueNotifier<Map<String, int>>(const {});
  ValueListenable<Map<String, int>> get categories => _categories;
  @protected
  Future<OfflineDatabase> get databaseForStore async {
    if (storeDisposed) throw const MediaCacheCancelled();
    if (openedDatabase != null) return openedDatabase!;
    final folder = Directory('${(await _directory()).path}/offline-v2');
    await folder.create(recursive: true);
    if (storeDisposed) throw const MediaCacheCancelled();
    return openedDatabase ??= OfflineDatabase('${folder.path}/content.db');
  }

  Future<void>? _closing;

  void dispose() {
    if (_closing != null) return;
    _mediaAccess.cancelTimer();
    _quotaTimer?.cancel();
    _quotaTimer = null;
    if (openedDatabase != null && _mediaAccess.hasDirty) {
      unawaited(enqueue(_flushMediaAccess).catchError((Object _) {}));
    }
    _closing = queue.drained
        .then<void>((_) async => openedDatabase?.close())
        .catchError((Object _) {});
    storeDisposed = true;
    _mediaAccess.dispose();
    owner.removeListener(_ownerChanged);
    _imageIndex.clear();
    _cacheRevision.dispose();
    _historyRevision.dispose();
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

  @protected
  Future<Directory> mediaRoot() async =>
      Directory('${(await _directory()).path}/reading-v1');

  Future<File> _limitsFile() async =>
      File('${(await _directory()).path}/reading-storage-limit.json');

  bool _loadedStorageLimit = false;

  Future<void> _loadStorageLimit() async {
    if (_loadedStorageLimit) return;
    storageLimitMb = await readStorageLimitMb(
      await _limitsFile(),
      choices: storageChoicesMb,
      defaultMb: defaultStorageMb,
    );
    _loadedStorageLimit = true;
  }

  Future<void> initializeStorage() => enqueue(() async {
        if (storeDisposed) return;
        await indexFiles();
        if (storeDisposed) return;
        final existing =
            File('${(await _directory()).path}/offline-v2/content.db');
        if (storeDisposed) return;
        if (await existing.exists()) await databaseForStore;
        if (storeDisposed) return;
        await trimStorage();
        if (storeDisposed) return;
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
    return enqueue(() async {
      if (storeDisposed) throw const MediaCacheCancelled();
      await indexFiles();
      if (storeDisposed) throw const MediaCacheCancelled();
      if (openedDatabase != null) {
        protectedFiles = await openedDatabase!.protectedMedia();
      }
      if (storeDisposed) throw const MediaCacheCancelled();
      var protectedBytes = 0;
      if (protectedFiles.isNotEmpty) {
        for (final path in protectedFiles) {
          protectedBytes += indexedFiles[path]?.size ?? 0;
        }
      }
      if (protectedBytes > megabytes * bytesPerMb) {
        throw const OfflineStorageFull();
      }
      final previousLimit = storageLimitMb;
      storageLimitMb = megabytes;
      try {
        await trimStorage();
        if (_usage.value.usedBytes > megabytes * bytesPerMb) {
          throw const OfflineStorageFull();
        }
        final settings = await _limitsFile();
        await writeAtomicFileBytes(
            settings, utf8.encode(jsonEncode(megabytes)));
      } catch (_) {
        storageLimitMb = previousLimit;
        await publishUsage();
        rethrow;
      }
    });
  }

  @protected
  Future<void> indexFiles() async {
    if (storeDisposed) return;
    await _loadStorageLimit();
    if (storeDisposed || _indexed) return;
    final baseDir = await _directory();
    final roots = [
      await mediaRoot(),
      Directory('${baseDir.path}/message-cache-v1'),
    ];
    if (storeDisposed) return;
    final scanned = await scanStoreMediaFiles(
      roots: roots,
      temporary: temporary,
      isDisposed: () => storeDisposed,
    );
    if (storeDisposed) return;
    indexedFiles
      ..clear()
      ..addAll(scanned.files);
    indexedBytes = scanned.totalBytes;
    final existing = File('${baseDir.path}/offline-v2/content.db');
    if (openedDatabase != null || await existing.exists()) {
      if (storeDisposed) return;
      final accesses = await (await databaseForStore).mediaAccessTimes();
      if (storeDisposed) return;
      _mediaAccess.reconcile(
        accesses: accesses,
        indexedFiles: indexedFiles,
        canSchedule: _canScheduleFlush,
        onFlush: _enqueueMediaAccessFlush,
      );
    }
    if (!storeDisposed) _indexed = true;
  }

  @protected
  void forgetLegacyFile(File file) {
    indexedBytes -= indexedFiles.remove(file.path)?.size ?? 0;
  }

  @protected
  bool canEvictFile(String path) =>
      !protectedFiles.contains(path) &&
      !_mediaReaders.containsKey(path) &&
      !path.endsWith('/anchor.json');

  Timer? _quotaTimer;

  // Keep explicit refresh/limit changes synchronous. Only ordinary writes
  // with ample headroom may defer the file walk and notifier publication.
  @protected
  Future<void> trimStorage({bool idle = false}) async {
    if (!_indexed || !_loadedStorageLimit) await indexFiles();
    if (storeDisposed) return;
    var reservedBytes = 0;
    for (final bytes in reservations.values) {
      reservedBytes += bytes;
    }
    final budget = storageLimitMb * bytesPerMb - reservedBytes;
    final parts = await openedDatabase?.usage();
    var dbBytes = 0;
    if (parts != null) {
      for (final bytes in parts.values) {
        dbBytes += bytes;
      }
    }
    if (storeDisposed) return;
    if (idle &&
        useBackgroundWork &&
        _usage.value.limitMb == storageLimitMb &&
        (indexedBytes + dbBytes) * 5 < budget * 4) {
      _quotaTimer?.cancel();
      _quotaTimer = Timer(const Duration(milliseconds: 450), () {
        _quotaTimer = null;
        if (!storeDisposed) {
          unawaited(enqueue(() => trimStorage()).catchError((Object _) {}));
        }
      });
      return;
    }
    _quotaTimer?.cancel();
    _quotaTimer = null;
    if (openedDatabase != null) {
      protectedFiles = await openedDatabase!.protectedMedia();
    }
    if (storeDisposed) return;
    var evicted = false;
    try {
      if (indexedBytes + dbBytes <= budget) return;
      final candidates = collectEvictableStoreFiles(
        indexedFiles: indexedFiles,
        mediaAccessTimes: _mediaAccess.times,
        canEvict: canEvictFile,
      );
      for (final candidate in candidates) {
        if (indexedBytes + dbBytes <= budget) break;
        if (_mediaReaders.containsKey(candidate.path)) continue;
        await deleteFile(File(candidate.path));
      }
      if (indexedBytes + dbBytes > budget) {
        await openedDatabase?.trimDocuments(budget - indexedBytes);
        evicted = true;
      }
    } finally {
      await publishUsage(evicted ? null : parts);
    }
  }

  @protected
  Future<void> publishUsage([Map<String, int>? known]) async {
    if (storeDisposed) return;
    final dbUsage = known ?? await openedDatabase?.usage();
    if (storeDisposed) return;
    final breakdown = buildStoreUsageBreakdown(
      dbUsage: dbUsage,
      indexedFiles: indexedFiles,
      protectedFiles: protectedFiles,
      reservations: reservations,
    );
    if (!storeDisposed) {
      _categories.value = breakdown.categories;
      _usage.value = (
        usedBytes: breakdown.totalBytes,
        limitMb: storageLimitMb,
      );
    }
  }

  @protected
  Future<T> enqueue<T>(Future<T> Function() work) => queue.enqueue(work);

  Future<void> refreshStorage() => enqueue(() async {
        if (storeDisposed) return;
        _indexed = false;
        await indexFiles();
        if (storeDisposed) return;
        final existing =
            File('${(await _directory()).path}/offline-v2/content.db');
        if (await existing.exists()) {
          await databaseForStore;
          if (storeDisposed) return;
          protectedFiles = await openedDatabase!.protectedMedia();
        }
        await trimStorage();
      });

  Future<void> clearAccount(String uid) {
    if (!isPositiveNumericId(uid)) {
      throw ArgumentError.value(uid, 'uid');
    }
    if (storeDisposed) return Future.value();
    if (owner.value == uid) _invalidateImageCache();
    return enqueue(() async {
      if (storeDisposed) return;
      final db = await databaseForStore;
      final folder = Directory('${(await mediaRoot()).path}/$uid');
      if (storeDisposed) return;
      final mediaPrefix = '${folder.path}/';
      await db.clearOwner(uid, mediaPrefix: mediaPrefix);
      _mediaAccess.removePrefix(mediaPrefix);
      if (storeDisposed) return;
      protectedFiles = await db.protectedMedia();
      if (storeDisposed) return;
      await deleteMatchingStoreFiles(
        folder,
        isDisposed: () => storeDisposed,
        shouldDelete: (path) => !temporary.contains(path),
        deleteFile: deleteFile,
      );
      if (storeDisposed) return;
      _indexed = false;
      await indexFiles();
      if (storeDisposed) return;
      await publishUsage();
      notifyHistoryChanged();
    });
  }

  Future<void> clearAll({bool includeSaved = false}) {
    if (storeDisposed) return Future.value();
    _invalidateImageCache();
    return enqueue(() async {
      if (storeDisposed) return;
      await databaseForStore;
      if (storeDisposed) return;
      protectedFiles = await openedDatabase!.protectedMedia();
      if (storeDisposed) return;
      final folder = await mediaRoot();
      if (storeDisposed) return;
      await deleteMatchingStoreFiles(
        folder,
        isDisposed: () => storeDisposed,
        shouldDelete: (path) =>
            (includeSaved || !protectedFiles.contains(path)) &&
            !temporary.contains(path),
        deleteFile: deleteFile,
      );
      if (storeDisposed) return;
      final legacyMessages =
          Directory('${(await _directory()).path}/message-cache-v1');
      if (storeDisposed) return;
      if (await legacyMessages.exists()) {
        await legacyMessages.delete(recursive: true);
      }
      if (storeDisposed) return;
      await _flushMediaAccess().catchError((Object _) {});
      if (storeDisposed) return;
      await openedDatabase?.clear(includeProtected: includeSaved);
      if (storeDisposed) return;
      if (includeSaved) protectedFiles.clear();
      await openedDatabase?.compact();
      if (storeDisposed) return;
      if (await openedDatabase?.isEmpty == true) {
        if (storeDisposed) return;
        final path = openedDatabase!.path;
        await openedDatabase!.close();
        openedDatabase = null;
        await deleteSqliteSidecarFiles(path);
      }
      if (storeDisposed) return;
      _indexed = false;
      await indexFiles();
      if (storeDisposed) return;
      await publishUsage();
    });
  }
}
