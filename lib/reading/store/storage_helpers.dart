import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

/// Bounded LRU plus weak-reference cache for resolved account media files.
class StoreImageIndex {
  static const _maxKnownImages = 128;

  final _knownImages = <String, File>{};
  final _imageFiles = <String, WeakReference<File>>{};
  var _imagesSincePrune = 0;
  Object _cacheKey = Object();

  Object get cacheKey => _cacheKey;

  File? knownFile(String url, {required void Function(String path) onTouch}) {
    final recent = _knownImages.remove(url);
    if (recent != null) _knownImages[url] = recent;
    final file = recent ?? _imageFiles[url]?.target;
    if (file == null) {
      _imageFiles.remove(url);
    } else {
      onTouch(file.path);
    }
    return file;
  }

  void rememberFile(
    String url,
    File file, {
    required void Function(String path) onTouch,
  }) {
    final previous = _imageFiles[url]?.target;
    final remembered =
        previous != null && previous.path == file.path ? previous : file;
    _knownImages.remove(url);
    _knownImages[url] = remembered;
    onTouch(file.path);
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

  void forgetUrl(String url) {
    _knownImages.remove(url);
    _imageFiles.remove(url);
  }

  void forgetFile(String path) {
    _knownImages.removeWhere((_, file) => file.path == path);
    _imageFiles.removeWhere((_, reference) {
      final file = reference.target;
      return file == null || file.path == path;
    });
  }

  void invalidate() {
    clear();
    _cacheKey = Object();
  }

  void clear() {
    _knownImages.clear();
    _imageFiles.clear();
  }
}

/// Debounced media access-time tracker with dirty flush and prefix cleanup.
class StoreMediaAccessTracker {
  static const _delay = Duration(seconds: 1);

  final _times = <String, int>{};
  final _dirty = <String>{};
  Timer? _timer;
  int _latest = 0;
  bool _disposed = false;

  Map<String, int> get times => _times;
  bool get hasDirty => _dirty.isNotEmpty;

  void touch(
    String path, {
    required bool canSchedule,
    required void Function() onFlush,
  }) {
    if (_disposed) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    _times[path] = _latest = now;
    _dirty.add(path);
    scheduleFlush(canSchedule: canSchedule, onFlush: onFlush);
  }

  void remove(
    String path, {
    required bool canSchedule,
    required void Function() onFlush,
  }) {
    if (_times.remove(path) != null) {
      _dirty.add(path);
      scheduleFlush(canSchedule: canSchedule, onFlush: onFlush);
    }
  }

  void removePrefix(String prefix) {
    _times.removeWhere((path, _) => path.startsWith(prefix));
    _dirty.removeWhere((path) => path.startsWith(prefix));
  }

  void scheduleFlush({
    required bool canSchedule,
    required void Function() onFlush,
  }) {
    if (!_disposed && canSchedule) {
      _timer ??= Timer(_delay, () => _flushIdle(onFlush));
    }
  }

  void _flushIdle(void Function() onFlush) {
    if (_disposed) {
      _timer = null;
      return;
    }
    final elapsed = DateTime.now().millisecondsSinceEpoch - _latest;
    final remaining = _delay.inMilliseconds - elapsed;
    if (remaining > 0 && remaining <= _delay.inMilliseconds) {
      _timer = Timer(Duration(milliseconds: remaining), () => _flushIdle(onFlush));
      return;
    }
    _timer = null;
    onFlush();
  }

  void reconcile({
    required Map<String, int> accesses,
    required Map<String, FileStat> indexedFiles,
    required bool canSchedule,
    required void Function() onFlush,
  }) {
    var removedStale = false;
    for (final MapEntry(:key, :value) in accesses.entries) {
      if (indexedFiles.containsKey(key)) {
        _times.putIfAbsent(key, () => value);
      } else {
        _times.remove(key);
        _dirty.add(key);
        removedStale = true;
      }
    }
    if (removedStale) {
      scheduleFlush(canSchedule: canSchedule, onFlush: onFlush);
    }
  }

  Future<void> flush(
    Future<void> Function(Map<String, int?> changes) writeChanges,
  ) async {
    if (_dirty.isEmpty) return;
    final changes = {
      for (final path in _dirty) path: _times[path],
    };
    _dirty.clear();
    try {
      await writeChanges(changes);
    } catch (_) {
      if (!_disposed) _dirty.addAll(changes.keys);
      rethrow;
    }
  }

  void cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() {
    _disposed = true;
    cancelTimer();
  }
}

typedef IndexedStoreFiles = ({Map<String, FileStat> files, int totalBytes});
typedef EvictableStoreFile = ({String path, int priority, int accessedAtMs});

/// Reads and validates the persisted storage limit preference in megabytes.
Future<int> readStorageLimitMb(
  File settings, {
  required List<int> choices,
  required int defaultMb,
}) async {
  if (!await settings.exists()) return defaultMb;
  try {
    final value = jsonDecode(await settings.readAsString());
    if (choices.contains(value)) return value as int;
  } on FormatException {
    // Keep the default if the preference could not be decoded.
  }
  return defaultMb;
}

/// Atomically replaces [file] contents via a sibling `.tmp` file.
Future<void> writeAtomicFileBytes(File file, List<int> bytes) async {
  await file.parent.create(recursive: true);
  final temp = File('${file.path}.tmp');
  try {
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(file.path);
  } finally {
    if (await temp.exists()) await temp.delete();
  }
}

/// Scans [roots], removes orphaned `.tmp` files, and indexes live file stats.
Future<IndexedStoreFiles> scanStoreMediaFiles({
  required List<Directory> roots,
  required Set<String> temporary,
  required bool Function() isDisposed,
}) async {
  final files = <String, FileStat>{};
  var totalBytes = 0;
  for (final root in roots) {
    if (isDisposed()) return (files: files, totalBytes: totalBytes);
    if (!await root.exists()) continue;
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (isDisposed()) return (files: files, totalBytes: totalBytes);
      if (entity is! File) continue;
      if (entity.path.endsWith('.tmp')) {
        if (!temporary.contains(entity.path)) await entity.delete();
      } else {
        final stat = await entity.stat();
        if (isDisposed()) return (files: files, totalBytes: totalBytes);
        files[entity.path] = stat;
        totalBytes += stat.size;
      }
    }
  }
  return (files: files, totalBytes: totalBytes);
}

/// Collects and sorts evictable files: thumbnails first, then least recently used.
List<EvictableStoreFile> collectEvictableStoreFiles({
  required Map<String, FileStat> indexedFiles,
  required Map<String, int> mediaAccessTimes,
  required bool Function(String path) canEvict,
}) {
  final candidates = <EvictableStoreFile>[
    for (final entry in indexedFiles.entries)
      if (canEvict(entry.key))
        (
          path: entry.key,
          priority: entry.key.endsWith('.img') ? 0 : 1,
          accessedAtMs: mediaAccessTimes[entry.key] ??
              entry.value.modified.millisecondsSinceEpoch,
        ),
  ];
  candidates.sort((a, b) {
    final priority = a.priority.compareTo(b.priority);
    return priority != 0
        ? priority
        : a.accessedAtMs.compareTo(b.accessedAtMs);
  });
  return candidates;
}

/// Classifies an indexed file path into a storage usage category.
String classifyStoreFileCategory(String path, Set<String> protectedFiles) =>
    protectedFiles.contains(path)
        ? 'downloads'
        : path.contains('/message-cache-v1/')
            ? 'messages'
            : path.endsWith('.img') || path.contains('/media/')
                ? 'media'
                : 'reading';

/// Aggregates storage category byte counts and total bytes in a single pass.
({Map<String, int> categories, int totalBytes}) buildStoreUsageBreakdown({
  required Map<String, int>? dbUsage,
  required Map<String, FileStat> indexedFiles,
  required Set<String> protectedFiles,
  required Map<String, int> reservations,
}) {
  final parts = <String, int>{...?dbUsage};
  var totalBytes = 0;
  for (final value in parts.values) {
    totalBytes += value;
  }
  for (final entry in indexedFiles.entries) {
    final size = entry.value.size;
    final category = classifyStoreFileCategory(entry.key, protectedFiles);
    parts[category] = (parts[category] ?? 0) + size;
    totalBytes += size;
  }
  if (reservations.isNotEmpty) {
    var pending = 0;
    for (final bytes in reservations.values) {
      pending += bytes;
    }
    parts['pending'] = (parts['pending'] ?? 0) + pending;
    totalBytes += pending;
  }
  return (
    categories: parts.isEmpty
        ? const <String, int>{}
        : UnmodifiableMapView<String, int>(parts),
    totalBytes: totalBytes,
  );
}

/// Deletes files in [folder] matching [shouldDelete] until empty or disposed.
Future<void> deleteMatchingStoreFiles(
  Directory folder, {
  required bool Function() isDisposed,
  required bool Function(String path) shouldDelete,
  required Future<void> Function(File file) deleteFile,
  bool followLinks = false,
}) async {
  if (!await folder.exists()) return;
  await for (final entry
      in folder.list(recursive: true, followLinks: followLinks)) {
    if (isDisposed()) return;
    if (entry is File && shouldDelete(entry.path)) {
      await deleteFile(entry);
    }
  }
}

/// Removes an empty SQLite database and any WAL/SHM/rollback sidecar files.
Future<void> deleteSqliteSidecarFiles(String dbPath) async {
  for (final suffix in const ['', '-wal', '-shm', '-journal']) {
    final file = File('$dbPath$suffix');
    if (await file.exists()) await file.delete();
  }
}
