import 'dart:async';
import 'package:flutter/foundation.dart';
import '../feed/feed_data.dart';
import '../feed/post_snapshot.dart';
import 'reading_store.dart';
import 'reading_query.dart';
import 'media_cache.dart';

enum OfflineDownloadState { none, downloading, complete, failed, paused }

class OfflineEntry {
  const OfflineEntry(
      {required this.post,
      this.readLater = false,
      this.state = OfflineDownloadState.none,
      this.bytes = 0,
      this.reason,
      this.manifest,
      this.tag,
      this.pendingTag});
  final WeiboPost post;
  final bool readLater;
  final OfflineDownloadState state;
  final int bytes;
  final String? reason, tag, pendingTag;
  final List<String>? manifest;
  Map<String, dynamic> toJson() => {
        'post': postToSnapshot(post),
        'readLater': readLater,
        'state': state.name,
        'bytes': bytes,
        'reason': reason
      };
  OfflineEntry copy(
          {WeiboPost? post,
          bool? readLater,
          OfflineDownloadState? state,
          int? bytes,
          String? reason,
          List<String>? manifest,
          String? tag,
          String? pendingTag,
          bool clearPending = false}) =>
      OfflineEntry(
          post: post ?? this.post,
          readLater: readLater ?? this.readLater,
          state: state ?? this.state,
          bytes: bytes ?? this.bytes,
          reason: reason,
          manifest: manifest ?? this.manifest,
          tag: tag ?? this.tag,
          pendingTag: clearPending ? null : pendingTag ?? this.pendingTag);
}

/// Explicitly saved metadata survives disposable-cache cleanup. No social writes.
class OfflineLibrary extends ChangeNotifier {
  OfflineLibrary(this.store, {MediaCache? media})
      : media = media ?? store.media;
  final ReadingStore store;
  final MediaCache media;
  static const _key = 'offline-library-index';
  Future<void> _pending = Future.value();
  final _running = <(String, String), Future<void>>{};
  final _revisions = <(String, String), int>{};
  final _progress = <(String, String), int>{};
  int _activeDownloads = 0;
  final _waiting = <Completer<void>>[];
  Future<void> _acquire() {
    if (_activeDownloads < 2) {
      _activeDownloads++;
      return Future.value();
    }
    final ready = Completer<void>();
    _waiting.add(ready);
    return ready.future;
  }

  void _release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeAt(0).complete();
    } else {
      _activeDownloads--;
    }
  }

  bool _disposed = false;
  int revision = 0;
  int progress(String uid, String id) => _progress[(uid, id)] ?? 0;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<List<Map<String, dynamic>>> _index(String uid) async {
    final data = await store.loadSharedSnapshot(uid, _key);
    final items = data['items'];
    if (items is! List) return [];
    return items.map(asMap).where((row) => row['id'] is String).toList();
  }

  bool _matches(Map<String, dynamic> row, bool? downloads) =>
      switch (downloads) {
        null => true,
        false => row['readLater'] == true,
        true => _storedDownloadState(row) != OfflineDownloadState.none,
      };

  OfflineDownloadState _storedDownloadState(Map<String, dynamic> row) =>
      OfflineDownloadState.values
          .where((state) => state.name == row['state'])
          .firstOrNull ??
      OfflineDownloadState.none;

  Future<int> count(String uid, {bool? downloads}) async =>
      (await _index(uid)).where((row) => _matches(row, downloads)).length;
  Future<bool> isReadLater(String uid, String id) async => (await _index(uid))
      .any((row) => row['id'] == id && row['readLater'] == true);
  Future<OfflineDownloadState> downloadState(String uid, String id) async {
    final row = (await _index(uid)).where((row) => row['id'] == id).firstOrNull;
    if (row == null || !_matches(row, true)) return OfflineDownloadState.none;
    return (await _entry(uid, row))?.state ?? OfflineDownloadState.none;
  }

  Future<OfflineEntry?> _entry(String uid, Map<String, dynamic> row) async {
    try {
      final saved =
          await store.loadSharedSnapshot(uid, 'offline-entry:${row['id']}');
      final post = postFromSnapshot(asMap(saved['post']));
      var state = _storedDownloadState(row);
      if (state == OfflineDownloadState.downloading &&
          !_running.containsKey((uid, post.id)))
        state = OfflineDownloadState.paused;
      final manifest = (saved['manifest'] as List?)?.cast<String>();
      String? reason = row['reason'] as String?;
      if (state == OfflineDownloadState.complete) {
        try {
          if (manifest == null || !listEquals(manifest, _manifest(post))) {
            state = OfflineDownloadState.paused;
            reason = 'changed';
          }
        } catch (_) {
          state = OfflineDownloadState.paused;
          reason = 'changed';
        }
      }
      return OfflineEntry(
          post: post,
          readLater: row['readLater'] == true,
          state: state,
          bytes: row['bytes'] as int? ?? 0,
          reason: reason,
          manifest: manifest,
          tag: saved['tag'] as String?,
          pendingTag: saved['pendingTag'] as String?);
    } catch (_) {
      return null;
    }
  }

  Future<List<OfflineEntry>> entries(String uid,
      {int offset = 0, int? limit = 50, bool? downloads}) async {
    final rows = (await _index(uid))
        .where((row) => _matches(row, downloads))
        .skip(offset);
    final result = <OfflineEntry>[];
    for (final row in limit == null ? rows : rows.take(limit)) {
      final entry = await _entry(uid, row);
      if (entry != null) result.add(entry);
    }
    return result;
  }

  Future<({List<OfflineEntry> items, int total, int nextOffset})> queryPage(
    String uid, {
    required bool downloads,
    required ReadingQuery query,
    int offset = 0,
    int? limit,
    bool Function()? isActive,
  }) async {
    const empty = (items: <OfflineEntry>[], total: 0, nextOffset: 0);
    final generation = store.generation;
    bool current() =>
        store.isCurrent(uid, generation) && (isActive?.call() ?? true);
    final rows = (await _index(uid)).where((row) => _matches(row, downloads));
    if (!current()) return empty;
    final items = <OfflineEntry>[];
    var total = 0;
    if (!query.active) {
      final keys = await store.sharedDocumentKeys(uid, 'offline-entry:');
      if (!current()) return empty;
      final available =
          rows.where((row) => keys.contains("offline-entry:${row['id']}"));
      total = available.length;
      var nextOffset = offset;
      for (final row in available.skip(offset)) {
        if (!current()) return empty;
        final entry = await _entry(uid, row);
        nextOffset++;
        if (entry != null) items.add(entry);
        if (limit != null && items.length >= limit) break;
      }
      return current()
          ? (items: items, total: total, nextOffset: nextOffset)
          : empty;
    }
    for (final row in rows) {
      if (!current()) return empty;
      final entry = await _entry(uid, row);
      if (entry == null || !query.matches(entry.post)) continue;
      if (total++ >= offset && (limit == null || items.length < limit)) {
        items.add(entry);
      }
    }
    if (!current()) return empty;
    return (items: items, total: total, nextOffset: offset + items.length);
  }

  Future<void> removeSelected(String uid, Set<String> ids,
      {required bool downloads, required int generation}) async {
    bool current() => !_disposed && store.isCurrent(uid, generation);
    if (!current()) throw const MediaCacheCancelled();
    if (ids.isEmpty) return;
    final selected = Set<String>.of(ids);
    final revisions = <String, int>{};
    if (downloads) {
      for (final id in selected) {
        final key = (uid, id);
        revisions[id] =
            _revisions.update(key, (value) => value + 1, ifAbsent: () => 1);
        _running.remove(key);
      }
    }
    final tags = <String>{};
    final next = _pending.then((_) async {
      if (!current()) throw const MediaCacheCancelled();
      final rows = await _index(uid);
      final retained = <Map<String, dynamic>>[];
      final documents = <String, Map<String, dynamic>?>{};
      var changed = false;
      for (final row in rows) {
        final id = row['id'] as String;
        if (!selected.contains(id) ||
            !_matches(row, downloads) ||
            (downloads && _revisions[(uid, id)] != revisions[id])) {
          retained.add(row);
          continue;
        }
        final key = 'offline-entry:$id';
        final keep = _matches(row, !downloads);
        if (downloads) {
          final saved = await store.loadSharedSnapshot(uid, key);
          if (!current()) throw const MediaCacheCancelled();
          if (_revisions[(uid, id)] != revisions[id]) {
            retained.add(row);
            continue;
          }
          tags.addAll([saved['tag'], saved['pendingTag']].whereType<String>());
          if (keep) {
            retained.add(
                {'id': id, 'readLater': true, 'state': 'none', 'bytes': 0});
            documents[key] = {'post': saved['post']};
          }
        } else if (keep) {
          retained.add({...row, 'readLater': false});
        }
        if (!keep) documents[key] = null;
        changed = true;
      }
      if (!current()) throw const MediaCacheCancelled();
      if (!changed) return;
      await store.saveSharedBatch(
        uid,
        {
          _key: {'items': retained},
          ...documents
        },
        protect: true,
        category: 'saved',
        generation: generation,
        enforceQuota: false,
      );
      revision++;
      _notify();
    });
    _pending = next.catchError((Object _) {});
    await next;
    for (final tag in tags) {
      await store.removeDownloadMedia(uid, tag);
    }
  }

  Future<void> _edit(
      String uid, String id, OfflineEntry? Function(OfflineEntry?) change,
      {int? generation, bool? enforceQuota = true}) {
    final expectedGeneration = generation ?? store.generation;
    final next = _pending.then((_) async {
      if (_disposed || !store.isCurrent(uid, expectedGeneration))
        throw const MediaCacheCancelled();
      final rows = await _index(uid);
      final row = rows.where((r) => r['id'] == id).firstOrNull;
      final old = row == null ? null : await _entry(uid, row);
      if (_disposed || !store.isCurrent(uid, expectedGeneration))
        throw const MediaCacheCancelled();
      final changed = change(old);
      final shouldEnforceQuota =
          enforceQuota ?? (changed != null && changed.readLater && old?.readLater != true);
      rows.removeWhere((r) => r['id'] == id);
      if (changed != null)
        rows.insert(0, {
          'id': id,
          'readLater': changed.readLater,
          'state': changed.state.name,
          'bytes': changed.bytes,
          'reason': changed.reason
        });
      await store.saveSharedBatch(
          uid,
          {
            _key: {'items': rows},
            'offline-entry:$id': changed == null
                ? null
                : {
                    'post': postToSnapshot(changed.post),
                    'manifest': changed.manifest,
                    'tag': changed.tag,
                    'pendingTag': changed.pendingTag
                  },
          },
          protect: true,
          category: 'saved',
          generation: expectedGeneration,
          enforceQuota: shouldEnforceQuota);
      revision++;
      _notify();
    });
    _pending = next.catchError((Object _) {});
    return next;
  }

  Future<void> setReadLater(String uid, WeiboPost post, bool enabled) => _edit(
      uid,
      post.id,
      (entry) {
        final old = entry ?? OfflineEntry(post: post);
        return !enabled && old.state == OfflineDownloadState.none
            ? null
            : old.copy(post: post, readLater: enabled);
      },
      enforceQuota: enabled);
  Future<bool> toggleReadLater(String uid, WeiboPost post) async {
    var enabled = false;
    await _edit(
        uid,
        post.id,
        (entry) {
          final old = entry ?? OfflineEntry(post: post);
          enabled = !old.readLater;
          return !enabled && old.state == OfflineDownloadState.none
              ? null
              : old.copy(post: post, readLater: enabled);
        },
        enforceQuota: null);
    return enabled;
  }

  Future<void> download(String uid, WeiboPost post,
      {Future<WeiboPost> Function(String)? refresh}) {
    final key = (uid, post.id);
    if (_running.containsKey(key)) return _running[key]!;
    final revision = (_revisions[key] ?? 0) + 1;
    _revisions[key] = revision;
    final job = _download(uid, post, revision, refresh);
    _running[key] = job;
    return job.whenComplete(() {
      if (identical(_running[key], job)) {
        _running.remove(key);
        _progress.remove(key);
      }
      this.revision++;
      _notify();
    });
  }

  static Map<String, bool> _resources(WeiboPost post) {
    final resources = <String, bool>{};
    bool allowed(String url) {
      final uri = Uri.tryParse(url);
      return uri != null && MediaCache.allowed(uri);
    }

    void add(String? url, bool video) {
      final normalized = url == null ? '' : (mediaUrl(url) ?? url).trim();
      if (normalized.isEmpty) return;
      if (!allowed(normalized)) {
        throw const FormatException('Unsupported offline media');
      }
      resources[normalized] = video;
    }

    void collect(WeiboPost value) {
      for (final item in value.mediaItems) {
        switch (item) {
          case PostMediaImage(:final image):
            add(image.fullUrl, false);
            if (image.mediaType?.toLowerCase() == 'livephoto') {
              if (image.liveVideoUrl?.trim().isNotEmpty != true) {
                throw const FormatException('Motion resource unavailable');
              }
              add(image.liveVideoUrl, true);
            }
          case PostMediaVideo(:final video):
            if (video.isLive)
              throw const FormatException('Unsupported offline media');
            final candidates = video.effectiveStreamCandidates;
            if (candidates.isEmpty)
              throw const FormatException('Stream unavailable');
            final allowedCandidate = candidates
                .map((c) => (mediaUrl(c) ?? c).trim())
                .firstWhere(allowed,
                    orElse: () => throw const FormatException(
                        'Unsupported offline media'));
            add(video.coverUrl, false);
            add(allowedCandidate, true);
        }
      }
      if (value.retweet != null) collect(value.retweet!);
    }

    collect(post);
    return resources;
  }

  static List<String> _manifest(WeiboPost post) =>
      _resources(post).entries.map((e) => '${e.value}:${e.key}').toList();
  Future<void> _download(String uid, WeiboPost initial, int revision,
      Future<WeiboPost> Function(String)? refresh) async {
    final key = (uid, initial.id), generation = store.generation;
    final tag =
        'download:$uid:${initial.id}:${DateTime.now().microsecondsSinceEpoch}:$revision';
    bool active() =>
        !_disposed &&
        store.isCurrent(uid, generation) &&
        _revisions[key] == revision;
    if (!active()) return;
    var post = initial, downloaded = 0;
    String? oldTag, oldPending;
    await _edit(uid, post.id, (old) {
      oldTag = old?.tag;
      oldPending = old?.pendingTag;
      return (old ?? OfflineEntry(post: post)).copy(
          state: OfflineDownloadState.downloading, bytes: 0, pendingTag: tag);
    });
    await _acquire();
    try {
      if (!active()) throw const MediaCacheCancelled();
      if (oldPending != null) await store.removeDownloadMedia(uid, oldPending!);
      if (refresh != null) {
        try {
          final fresh = await refresh(post.id);
          if (fresh.id == post.id) post = fresh;
        } catch (_) {/* Existing local resources remain usable. */}
      }
      final resources = _resources(post);
      for (final resource in resources.entries) {
        if (!active()) throw const MediaCacheCancelled();
        final file = await media.obtain(uid, resource.key,
            video: resource.value,
            protect: true,
            tag: tag,
            isActive: active, progress: (bytes) {
          _progress[key] = downloaded + bytes;
          _notify();
        });
        if (file == null || !active()) throw const MediaCacheCancelled();
        downloaded += await file.length();
      }
      Future<void> aliases(WeiboPost value) async {
        for (final image in value.images) {
          await store.linkImageVariants(uid, image);
        }
        if (value.retweet != null) await aliases(value.retweet!);
      }

      await aliases(post);
      if (!active()) throw const MediaCacheCancelled();
      await _edit(
          uid,
          post.id,
          (old) => active()
              ? (old ?? OfflineEntry(post: post)).copy(
                  post: post,
                  state: OfflineDownloadState.complete,
                  bytes: downloaded,
                  manifest: _manifest(post),
                  tag: tag,
                  clearPending: true)
              : old);
      if (oldTag != null && oldTag != tag)
        await store.removeDownloadMedia(uid, oldTag!);
    } catch (error) {
      await store.removeDownloadMedia(uid, tag);
      if (active())
        await _edit(
            uid,
            post.id,
            (old) => (old ?? OfflineEntry(post: post)).copy(
                state: OfflineDownloadState.failed,
                bytes: 0,
                clearPending: true,
                reason: error is OfflineStorageFull
                    ? 'space'
                    : error is FormatException
                        ? 'format'
                        : 'network'),
            enforceQuota: false);
    } finally {
      _release();
    }
  }

  Future<void> removeDownload(String uid, String id, {int? generation}) async {
    generation ??= store.generation;
    if (!store.isCurrent(uid, generation)) throw const MediaCacheCancelled();
    final key = (uid, id);
    final revision = (_revisions[key] ?? 0) + 1;
    _revisions[key] = revision;
    _running.remove(key);
    final tags = <String>{};
    await _edit(
        uid,
        id,
        (entry) {
          if (_revisions[key] != revision) return entry;
          tags.addAll({entry?.tag, entry?.pendingTag}.whereType<String>());
          return entry?.readLater == true
              ? OfflineEntry(post: entry!.post, readLater: true)
              : null;
        },
        generation: generation,
        enforceQuota: false);
    for (final tag in tags) await store.removeDownloadMedia(uid, tag);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
