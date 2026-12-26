import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:flutterweibo/detail/history/edit_history_entry.dart';
import 'package:flutterweibo/detail/history/edit_history_storage.dart';
import 'package:flutterweibo/feed/feed_data.dart';

export 'history/edit_history_entry.dart'
    show EditHistoryEntry, parseEditHistoryResponse, fetchWeiboEditHistory;

/// Persistent local archive of Weibo post edit histories.
///
/// Automatically records revisions whenever a previously seen post becomes
/// edited (or an edited post is observed for the first time at a new
/// [WeiboPost.editCount]) so change logs remain available even if Weibo
/// removes the server-side `editHistory` endpoint later.
class EditHistoryStore extends ChangeNotifier {
  EditHistoryStore._();

  static final EditHistoryStore instance = EditHistoryStore._();

  static const _maxArchivedPosts = 500;
  static const _maxLastSeenSnapshots = 250;
  static const _ownerKey = '__owner__';

  final Map<String, List<EditHistoryEntry>> _archive = {};
  final Map<String, int> _recordedEditCount = {};
  final Map<String, EditHistoryEntry> _lastSeenSnapshot = {};
  final Set<String> _verified = {};
  final Set<String> _inFlight = {};

  bool _loaded = false;
  Future<void>? _loading;
  bool _savePending = false;
  Future<void> _writeChain = Future<void>.value();
  String? _owner;
  int _ownerEpoch = 0;
  int _resetGeneration = 0;
  bool _clearedBeforeLoad = false;

  String? get currentOwner => _owner;
  int get ownerEpoch => _ownerEpoch;

  bool _matchesSession(
    String? expectedOwner,
    int expectedEpoch,
    int expectedReset,
  ) =>
      _resetGeneration == expectedReset &&
      _ownerEpoch == expectedEpoch &&
      (expectedOwner == null || _owner == expectedOwner);

  bool _removeArchivedPost(String postId) {
    final removed = _archive.remove(postId) != null;
    _recordedEditCount.remove(postId);
    _verified.remove(postId);
    return removed;
  }

  /// Scopes the archive to [owner]. Switching accounts drops everything the
  /// previous account archived so edit histories never leak across sessions.
  /// A null [owner] leaves the archive untouched.
  void resetForOwner(String? owner) {
    if (owner == null || owner == _owner) return;
    final previous = _owner;
    _owner = owner;
    _ownerEpoch++;
    // Legacy archives written before owners were tracked are adopted by the
    // first account that identifies itself.
    if (previous == null) {
      if (_loaded) _scheduleSave();
      return;
    }
    if (!_loaded) _clearedBeforeLoad = true;
    _archive.clear();
    _recordedEditCount.clear();
    _lastSeenSnapshot.clear();
    _verified.clear();
    _inFlight.clear();
    notifyListeners();
    if (_loaded) _scheduleSave();
  }

  Future<void> ensureLoaded() {
    if (_loaded) return Future.value();
    return _loading ??= _loadFromDisk();
  }

  Future<void> _loadFromDisk() async {
    final capturedReset = _resetGeneration;
    var dirty = false;
    try {
      final file = await editHistoryStorageFile();
      if (_resetGeneration != capturedReset) return;
      if (file != null && await file.exists()) {
        final decoded = await readEditHistoryArchiveJson(file);
        if (_resetGeneration != capturedReset) return;
        if (decoded is Map) {
          final rawOwner = decoded[_ownerKey];
          final diskOwner =
              rawOwner is String && rawOwner.isNotEmpty ? rawOwner : null;
          final ignoreDisk = _clearedBeforeLoad ||
              (_owner != null &&
                  (_owner == 'signed-out' ||
                      (diskOwner != null && diskOwner != _owner)));
          if (ignoreDisk) {
            dirty = true;
          } else {
            if (diskOwner != null) _owner ??= diskOwner;
            if (_owner != null && diskOwner == null) dirty = true;
            if (parseEditHistoryArchiveMap(
              decoded,
              ownerKey: _ownerKey,
              archive: _archive,
              verified: _verified,
              recordedEditCount: _recordedEditCount,
            )) {
              dirty = true;
            }
          }
        }
      }
    } catch (_) {
      // Ignore corrupt/missing archive file; start fresh cleanly.
    } finally {
      if (_resetGeneration == capturedReset) {
        _loaded = true;
        if (dirty) _scheduleSave();
        notifyListeners();
      }
    }
  }

  /// Coalesces every change made in the same event-loop turn into one write.
  /// A microtask (rather than a delayed Timer) leaves no timer behind when a
  /// widget tree that observed posts is disposed.
  void _scheduleSave() {
    if (_savePending) return;
    _savePending = true;
    final capturedReset = _resetGeneration;
    scheduleMicrotask(() {
      _savePending = false;
      if (_resetGeneration != capturedReset) return;
      unawaited(_persistToDisk());
    });
  }

  void _scheduleDeferredNotify(String? expectedOwner, int expectedEpoch) {
    final capturedReset = _resetGeneration;
    scheduleMicrotask(() {
      if (!_matchesSession(expectedOwner, expectedEpoch, capturedReset)) {
        return;
      }
      notifyListeners();
    });
  }

  /// Writes run one at a time; each snapshots the latest state and replaces
  /// the archive atomically (`.tmp` + rename) so a crash never truncates it.
  Future<void> _persistToDisk() {
    final write = _writeChain.then((_) => _writeSnapshot());
    _writeChain = write;
    return write;
  }

  Future<void> _writeSnapshot() async {
    try {
      final file = await editHistoryStorageFile();
      if (file == null) return;
      await writeEditHistoryArchiveJson(
        file,
        ownerKey: _ownerKey,
        owner: _owner,
        archive: _archive,
        recordedEditCount: _recordedEditCount,
        verified: _verified,
      );
    } catch (_) {
      // Best-effort local persistence.
    }
  }

  List<EditHistoryEntry> entriesFor(String postId) =>
      _archive[postId] ?? const [];

  bool hasLocalHistory(String postId) =>
      _verified.contains(postId) && (_archive[postId]?.length ?? 0) >= 2;

  @visibleForTesting
  void clearForTest() {
    _archive.clear();
    _recordedEditCount.clear();
    _lastSeenSnapshot.clear();
    _verified.clear();
    _inFlight.clear();
    _loaded = true;
    _loading = null;
    _savePending = false;
    _owner = null;
    _ownerEpoch++;
    _resetGeneration++;
    _clearedBeforeLoad = false;
  }

  void _commitMergedSnapshots(
    String postId,
    List<EditHistoryEntry> merged, {
    int? editCount,
    bool verified = false,
  }) {
    _archive.remove(postId);
    _archive[postId] = List<EditHistoryEntry>.unmodifiable(merged);
    if (verified || (editCount != null && editCount > 0)) {
      _verified.add(postId);
    }
    if (editCount != null && editCount > (_recordedEditCount[postId] ?? 0)) {
      _recordedEditCount[postId] = editCount;
    }
    while (_archive.length > _maxArchivedPosts) {
      _removeArchivedPost(_archive.keys.first);
    }
    notifyListeners();
    _scheduleSave();
  }

  void recordSnapshots(
    String postId,
    List<EditHistoryEntry> incoming, {
    int? editCount,
    bool verified = false,
    String? owner,
  }) {
    if (postId.isEmpty || incoming.isEmpty) return;
    if (!_loaded) {
      // Never mutate (or persist) before the on-disk archive has been read.
      final capturedOwner = _owner;
      final capturedEpoch = _ownerEpoch;
      final capturedReset = _resetGeneration;
      unawaited(ensureLoaded().then((_) {
        if (!_matchesSession(capturedOwner, capturedEpoch, capturedReset)) {
          return;
        }
        recordSnapshots(postId, incoming,
            editCount: editCount, verified: verified, owner: owner);
      }));
      return;
    }
    resetForOwner(owner);
    final existing = _archive[postId];
    final merged = mergeEditHistoryEntries(
      existing == null ? incoming : incoming.followedBy(existing),
    );
    _commitMergedSnapshots(
      postId,
      merged,
      editCount: editCount,
      verified: verified,
    );
  }

  /// Observe a loaded post; if it has been edited and we have not yet archived
  /// this [WeiboPost.editCount] (or its content changed since we last saw it),
  /// re-fetch its edit history in the background and archive it locally.
  void observePost(
    WeiboPost post, {
    required Future<List<EditHistoryEntry>> Function(String postId) fetcher,
    String? owner,
  }) {
    if (post.id.isEmpty) return;
    if (!_loaded) {
      final capturedOwner = _owner;
      final capturedEpoch = _ownerEpoch;
      final capturedReset = _resetGeneration;
      unawaited(ensureLoaded().then((_) {
        if (!_matchesSession(capturedOwner, capturedEpoch, capturedReset)) {
          return;
        }
        observePost(post, fetcher: fetcher, owner: owner);
      }));
      return;
    }
    resetForOwner(owner);
    final capturedOwner = _owner;
    final capturedEpoch = _ownerEpoch;
    final capturedReset = _resetGeneration;
    // Only publicly visible posts are archived; restricted ones must not be
    // kept in a long-lived local archive.
    final visibility = post.visibilityType;
    if (visibility != null && visibility != 0) {
      _lastSeenSnapshot.remove(post.id);
      if (_removeArchivedPost(post.id)) {
        _scheduleSave();
        _scheduleDeferredNotify(capturedOwner, capturedEpoch);
      }
      return;
    }
    final previous = _lastSeenSnapshot[post.id];
    if (post.editCount <= 0) {
      if (_archive.containsKey(post.id) &&
          (!_verified.contains(post.id) ||
              (_archive[post.id]?.length ?? 0) < 2)) {
        _removeArchivedPost(post.id);
        _scheduleSave();
        _scheduleDeferredNotify(capturedOwner, capturedEpoch);
      }
      if (previous != null &&
          previous.text == post.text &&
          previous.images.length == post.images.length) {
        _lastSeenSnapshot.remove(post.id);
        _lastSeenSnapshot[post.id] = previous;
        return;
      }
    }
    final current = EditHistoryEntry.fromPost(post);
    _lastSeenSnapshot.remove(post.id);
    _lastSeenSnapshot[post.id] = current;
    while (_lastSeenSnapshot.length > _maxLastSeenSnapshots) {
      _lastSeenSnapshot.remove(_lastSeenSnapshot.keys.first);
    }

    if (post.editCount <= 0) {
      return;
    }

    final contentChanged =
        previous != null && !sameEditHistoryFingerprint(previous, current);
    if (contentChanged) {
      scheduleMicrotask(() {
        if (!_matchesSession(capturedOwner, capturedEpoch, capturedReset)) {
          return;
        }
        recordSnapshots(
          post.id,
          [current, previous],
          editCount: post.editCount,
          verified: true,
          owner: capturedOwner,
        );
      });
    }

    if ((_recordedEditCount[post.id] ?? 0) < post.editCount) {
      unawaited(
        _syncEditedPost(
            post, fetcher, capturedOwner, capturedEpoch, capturedReset),
      );
    }
  }

  Future<void> _syncEditedPost(
    WeiboPost post,
    Future<List<EditHistoryEntry>> Function(String postId) fetcher,
    String? capturedOwner,
    int capturedEpoch,
    int capturedReset,
  ) async {
    if (!_loaded) await ensureLoaded();
    if (!_matchesSession(capturedOwner, capturedEpoch, capturedReset)) return;
    final recorded = _recordedEditCount[post.id] ?? 0;
    final key = '${post.id}:${post.editCount}';
    if (recorded >= post.editCount || !_inFlight.add(key)) return;
    try {
      final remote = await fetcher(post.id);
      if (remote.isEmpty ||
          !_matchesSession(capturedOwner, capturedEpoch, capturedReset)) {
        return;
      }
      final existing = _archive[post.id];
      if (remote.length < 2 && (existing == null || existing.isEmpty)) {
        return;
      }
      final merged = mergeEditHistoryEntries(
        existing == null ? remote : remote.followedBy(existing),
      );
      if (remote.length >= 2 || merged.length >= 2) {
        _commitMergedSnapshots(
          post.id,
          merged,
          editCount: post.editCount,
          verified: true,
        );
      }
    } catch (_) {
      // Do not poison local archives with a lone snapshot when remote history fails.
    } finally {
      if (_matchesSession(capturedOwner, capturedEpoch, capturedReset)) {
        _inFlight.remove(key);
      }
    }
  }
}
