import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import '../../performance/fast_patterns.dart';
import '../../feed/feed_data.dart';
import '../../feed/post_snapshot.dart';
import '../../feed/stream_transfer.dart';
import '../../performance/background_work.dart';
import '../db/document_codec.dart';
import '../media_cache.dart';
import '../offline_library.dart';
import '../reading_query.dart';
import 'media_storage.dart';
import 'storage.dart';

final _unsafeKeyCharacter = RegExp(r'[^A-Za-z0-9_-]');

class ReadingStore extends MediaStorage {
  ReadingStore(
      {Future<Directory> Function()? directory,
      this.attachmentFetch,
      this.mediaFetch,
      this.streamTransfer})
      : super(directory: directory);

  static const bytesPerMb = StoreStorage.bytesPerMb;
  static const storageChoicesMb = StoreStorage.storageChoicesMb;
  static const defaultStorageMb = StoreStorage.defaultStorageMb;
  final Future<MediaResponse> Function(Uri, String)? attachmentFetch;
  final Future<MediaResponse> Function(Uri)? mediaFetch;
  final StreamTransfer? streamTransfer;
  late final media = MediaCache(this,
      attachmentFetch: attachmentFetch,
      fetch: mediaFetch,
      streamTransfer: streamTransfer);
  OfflineLibrary? _library;
  OfflineLibrary get library => _library ??= OfflineLibrary(this);

  @override
  void dispose() {
    if (storeDisposed) return;
    super.dispose();
    _library?.dispose();
  }

  static const _maxBytes = 12 * 1024 * 1024;

  Future<File> _file(String uid, String name) async {
    if (!isPositiveNumericId(uid)) throw ArgumentError.value(uid);
    return File('${(await mediaRoot()).path}/$uid/$name.json');
  }

  Future<Map<String, dynamic>> _read(String uid, String name) async {
    Map<String, dynamic>? legacy;
    try {
      final db = await databaseForStore;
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
      forgetLegacyFile(file);
      await publishUsage();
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

  Future<void> _write(String uid, String name, Map<String, dynamic> value,
      {int? generation}) async {
    final document = await prepareDocument(value, maxBytes: _maxBytes);
    if (document == null) return;
    await indexFiles();
    final db = await databaseForStore;
    if (generation != null && !isCurrent(uid, generation)) {
      throw const MediaCacheCancelled();
    }
    await db.writePrepared(uid, name, document,
        protect: name == 'anchor' ||
            name.startsWith('anchor_') ||
            name == 'history');
    await trimStorage(idle: true);
  }

  Future<Map<String, dynamic>> loadFeatureSnapshot(String uid, String key) {
    final expected = generation;
    return enqueue(() async {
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
    return enqueue(() async {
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
      enqueue(() async {
        if (storeDisposed ||
            owner.value != uid ||
            (expectedGeneration != null && generation != expectedGeneration))
          return;
        await indexFiles();
        final db = await databaseForStore;
        if (expectedGeneration != null && !isCurrent(uid, expectedGeneration))
          return;
        final previous =
            protect || shouldReplace != null ? await db.read(uid, key) : null;
        if (expectedGeneration != null && !isCurrent(uid, expectedGeneration))
          return;
        if (shouldReplace?.call(previous) == false) return;
        await db.write(uid, key, value,
            category: category, protect: protect, authoritative: authoritative);
        await trimStorage(idle: !protect);
        if (protect && usage.value.usedBytes > storageLimitMb * bytesPerMb) {
          if (previous == null) {
            await db.remove(uid, key);
          } else {
            await db.write(uid, key, previous,
                category: category, protect: true);
          }
          await db.compact();
          await publishUsage();
          throw const OfflineStorageFull();
        }
      });

  Future<Set<String>> sharedDocumentKeys(String uid, String prefix) {
    final expected = generation;
    return enqueue(() async {
      if (!isCurrent(uid, expected)) return {};
      final keys = await (await databaseForStore).documentKeys(uid, prefix);
      return isCurrent(uid, expected) ? keys : {};
    });
  }

  Future<Map<String, dynamic>> loadSharedSnapshot(String uid, String key) {
    final expected = generation;
    return enqueue(() async {
      if (!isCurrent(uid, expected)) return {};
      final result = await (await databaseForStore).read(uid, key);
      return isCurrent(uid, expected) ? result ?? {} : {};
    });
  }

  Future<void> saveSharedBatch(
          String uid, Map<String, Map<String, dynamic>?> documents,
          {bool protect = false,
          String category = 'reading',
          int? generation,
          bool enforceQuota = true}) =>
      enqueue(() async {
        if (storeDisposed || owner.value != uid)
          throw const MediaCacheCancelled();
        await indexFiles();
        if (storeDisposed ||
            owner.value != uid ||
            (generation != null && !isCurrent(uid, generation))) {
          throw const MediaCacheCancelled();
        }
        final db = await databaseForStore;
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
        await trimStorage(idle: !protect);
        if (protect && usage.value.usedBytes > storageLimitMb * bytesPerMb) {
          final protectedAfter = await db.protectedDocumentBytes();
          if (enforceQuota && protectedAfter > protectedBefore) {
            await db.writeBatch(uid, previous,
                protect: true, category: category);
            await db.compact();
            await publishUsage();
            throw const OfflineStorageFull();
          }
          if (protectedAfter < protectedBefore) {
            await db.compact();
            await publishUsage();
          }
        }
      });

  Future<void> removeSharedSnapshot(String uid, String key) =>
      enqueue(() async {
        if (storeDisposed || owner.value != uid) return;
        await (await databaseForStore).remove(uid, key);
        await publishUsage();
      });

  Future<void> clearCategory(String category) => enqueue(() async {
        await (await databaseForStore).clear(category: category);
        await publishUsage();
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
    if (!storeDisposed &&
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
      await enqueue(() async {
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
        if (isCurrent(uid, expected)) notifyHistoryChanged();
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
    if (storeDisposed || owner.value != uid || observedAt <= 0) return;
    final updated = Map<String, PostFavorite>.of(favorites.value);

    for (final entry in values.entries) {
      if (!isPositiveNumericId(entry.key) ||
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
    if (storeDisposed || owner.value != uid || observedAt <= 0) return;
    final updated = Map<String, PostPin>.of(pins.value);
    for (final entry in values.entries.take(300)) {
      if (!isPositiveNumericId(entry.key) ||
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
    final generation = this.generation;
    final safe = <String, bool>{
      for (final e in values.entries.take(300))
        if (isPositiveNumericId(e.key)) e.key: e.value
    };
    _publishPins(uid, safe, observedAt);
    return enqueue(() async {
      if (!isCurrent(uid, generation) || observedAt <= 0) return;
      await indexFiles();
      if (!isCurrent(uid, generation)) return;
      await (await databaseForStore)
          .patchPins(uid, safe, observedAt: observedAt);
      if (isCurrent(uid, generation)) await trimStorage(idle: true);
    });
  }

  Future<void> updateProfilePins(String uid, Set<String> pinned,
      {required int observedAt}) {
    final generation = this.generation;
    final values = <String, bool>{
      for (final id in pins.value.keys) id: false,
      for (final id in pinned)
        if (isPositiveNumericId(id)) id: true,
    };
    _publishPins(uid, values, observedAt);
    return enqueue(() async {
      if (!isCurrent(uid, generation) || observedAt <= 0) return;
      await indexFiles();
      if (!isCurrent(uid, generation)) return;
      final changes = await (await databaseForStore).patchPins(uid, values,
          observedAt: observedAt, completeOwnProfile: true);
      if (!isCurrent(uid, generation)) return;
      _publishPins(uid, changes, observedAt);
      await trimStorage(idle: true);
    });
  }

  static String _sanitizeTimelineKey(String key) =>
      key.replaceAll(_unsafeKeyCharacter, '_');

  static String _timelineDocName(String key) =>
      key == 'latest' ? 'latest' : 'timeline_${_sanitizeTimelineKey(key)}';

  static String _anchorDocName(String key) =>
      key == 'latest' ? 'anchor' : 'anchor_${_sanitizeTimelineKey(key)}';

  Future<Map<String, dynamic>> loadLatest(String uid) => enqueue(() async {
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
    return queue.queueTimeline(generation, uid, name, value,
        (latest, expected) async {
      if (isCurrent(uid, expected)) {
        await _write(uid, name, latest, generation: expected);
      }
    });
  }

  Future<Map<String, dynamic>> loadTimeline(String uid, String key) {
    if (key == 'latest') return loadLatest(uid);
    return enqueue(() async {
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
      enqueue(() => _readHistory(uid));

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
    return enqueue(() async {
      if (!isCurrent(uid, expected)) return;
      await indexFiles();
      final db = await databaseForStore;
      if (!isCurrent(uid, expected)) return;
      final updated = await db.recordHistoryPost(
        uid,
        postToSnapshot(post),
        maxEntries: 300,
      );
      if (!isCurrent(uid, expected)) return;
      if (updated) {
        await trimStorage(idle: true);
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
      if (isCurrent(uid, expected)) notifyHistoryChanged();
    }).catchError((Object _) {});
  }

  Future<void> clearHistory(String uid, {int? generation}) {
    final expected = generation ?? this.generation;
    return enqueue(() async {
      if (!isCurrent(uid, expected)) return;
      await _write(uid, 'history', {'posts': []}, generation: expected);
      if (isCurrent(uid, expected)) notifyHistoryChanged();
    });
  }

  Future<void> removeHistory(String uid, Set<String> ids, {int? generation}) {
    final selected = Set<String>.of(ids);
    final expected = generation ?? this.generation;
    return enqueue(() async {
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
      notifyHistoryChanged();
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
    if (storeDisposed ||
        owner.value != uid ||
        thumbnailUri(uri.toString()) == null) return Future.value();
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
