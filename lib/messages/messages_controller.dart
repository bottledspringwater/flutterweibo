import 'package:clock/clock.dart';

import '../diagnostics/diagnostic_log.dart';
import '../l10n/copy.dart';
import 'package:flutter/foundation.dart';
import '../feed/feed_data.dart';
import 'messages_api.dart';
import 'message_cache.dart';

class MessagesController extends ChangeNotifier {
  MessagesController(
      {required this.load,
      this.cache,
      this.checkPostDeleted,
      this.isCurrent,
      this.retainOnRefresh = false,
      this.validationInterval = Duration.zero});
  final Future<MessagePage> Function(int page, String? cursor) load;
  final MessageSnapshot<MessageEntry>? cache;
  final bool retainOnRefresh;
  final bool Function()? isCurrent;
  final Future<bool?> Function(String id)? checkPostDeleted;
  final Duration validationInterval;
  final items = <MessageEntry>[];
  final _seen = <String>{};
  final _seenCursors = <String>{};
  bool loading = false, hasMore = true, _disposed = false, _retryRefresh = true;
  Object? error;
  String? errorDiagnosticTag;
  bool needsSession = false;
  int _page = 1, _epoch = 0;
  String? _cursor;
  bool _opened = false;
  bool _opening = false;
  bool get opening => _opening;
  bool attempted = false;
  bool _loadedOnline = false;
  bool get loadedOnline => _loadedOnline;
  DateTime? _lastSyncedAt;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  bool isSyncStale(Duration maxAge, {DateTime? now}) {
    final syncedAt = _lastSyncedAt;
    if (!_loadedOnline || syncedAt == null) return true;
    return (now ?? clock.now()).difference(syncedAt) >= maxAge;
  }

  String? get nextCursor => _cursor;
  bool _validating = false;
  int _validationOffset = 0;
  DateTime? _lastValidatedAt;

  bool _current(int epoch) =>
      !_disposed && epoch == _epoch && isCurrent?.call() != false;

  Future<void> open() async {
    if (_opened || !_current(_epoch)) return;
    _opened = true;
    final epoch = _epoch;
    final snapshot = cache;
    if (snapshot != null) {
      _opening = true;
      try {
        final saved = await snapshot.read();
        if (!_current(epoch)) return;
        if (items.isEmpty && saved.isNotEmpty) {
          items.addAll(saved);
          notifyListeners();
        }
      } finally {
        if (epoch == _epoch) _opening = false;
      }
    }
    await _fetch(true, silent: items.isNotEmpty);
  }

  Future<void> sync() {
    if (_opening) return Future.value();
    return _fetch(true, silent: items.isNotEmpty);
  }

  Future<void> refresh() => _fetch(true);
  bool get hasRefreshError => error != null && _retryRefresh;
  bool get loadingMore => loading && !_retryRefresh;
  Future<void> more() => _fetch(false);
  Future<void> retry() => _fetch(_retryRefresh);
  void reset() {
    _epoch++;
    _opened = false;
    _opening = false;
    attempted = false;
    _loadedOnline = false;
    _lastSyncedAt = null;
    _validationOffset = 0;
    _lastValidatedAt = null;
    _validating = false;
    items.clear();
    _seen.clear();
    _seenCursors.clear();
    _page = 1;
    _cursor = null;
    loading = false;
    hasMore = true;
    error = null;
    errorDiagnosticTag = null;
    needsSession = false;
    if (!_disposed) notifyListeners();
  }

  Future<void> _fetch(bool refresh, {bool silent = false}) async {
    if (!_current(_epoch) || loading || (!refresh && !hasMore)) return;
    final epoch = _epoch;
    attempted = true;
    loading = true;
    if (!silent) {
      error = null;
      errorDiagnosticTag = null;
      needsSession = false;
      _retryRefresh = refresh;
      notifyListeners();
    }
    try {
      if (!_current(epoch)) return;
      final requestedCursor = refresh ? null : _cursor;
      final result = await load(refresh ? 1 : _page, requestedCursor);
      if (!_current(epoch)) return;
      _loadedOnline = true;
      if (refresh) _lastSyncedAt = clock.now();
      error = null;
      errorDiagnosticTag = null;
      needsSession = false;
      _retryRefresh = refresh;
      final retained = {for (final entry in items) entry.id: entry};
      if (refresh) {
        if (cache == null && !retainOnRefresh) {
          items.clear();
          retained.clear();
        }
        _seen.clear();
        _seenCursors.clear();
      }
      final freshSource = result.sourceIds.any((id) => !_seen.contains(id));
      final incoming = <String, MessageEntry>{};
      for (final entry in result.items) {
        final previous =
            entry.previousIn(incoming) ?? entry.previousIn(retained);
        final updated = entry.retainingDeletedContent(previous);
        if (previous != null && previous.id != updated.id) {
          retained.remove(previous.id);
          incoming.remove(previous.id);
        }
        incoming[updated.id] = updated;
      }
      final merged = refresh
          ? <String, MessageEntry>{...incoming, ...retained}
          : <String, MessageEntry>{...retained};
      merged.addAll(incoming);
      items
        ..clear()
        ..addAll(merged.values);
      _seen.addAll(result.sourceIds);
      // An empty server-filtered page may still have a valid cursor.
      // Cursor progress, rather than visible row count, controls desktop paging.
      hasMore = result.hasMore &&
          (!(result.nextCursor?.startsWith('mobile:') ?? false) ||
              freshSource) &&
          (result.nextCursor != null
              ? result.nextCursor != requestedCursor &&
                  _seenCursors.add(result.nextCursor!)
              : freshSource);
      _cursor = result.nextCursor;
      _page = refresh ? 2 : _page + 1;
      if (_current(epoch)) await cache?.write(List.of(items));
    } catch (e) {
      if (!_current(epoch)) return;
      final classified = classifyUnexpectedError(
        e,
        fallbackMessage: Copy.unableToLoadNotificationsTryAgain,
        event: DiagnosticEvent.messages,
        diagnostics: DiagnosticLog.app,
      );
      if (!silent) {
        needsSession = classified.needsSession;
        error = classified.displayMessage;
        errorDiagnosticTag = classified.diagnosticTag;
      }
      return;
    } finally {
      if (!_disposed && epoch == _epoch) {
        loading = false;
        notifyListeners();
      }
    }
    if (refresh && cache != null) await _validatePosts(epoch);
  }

  Future<void> _validatePosts(int epoch) async {
    final check = checkPostDeleted;
    if (check == null || !_current(epoch) || _validating) return;
    final lastValidated = _lastValidatedAt;
    if (validationInterval > Duration.zero &&
        lastValidated != null &&
        clock.now().difference(lastValidated) < validationInterval) {
      return;
    }
    final ids = {
      for (final entry in items.take(MessageSnapshot.limit))
        if (!entry.deleted && !entry.postDeleted)
          ...[entry.post?.id, entry.post?.retweet?.id].whereType<String>(),
    }.toList();
    if (ids.isEmpty) return;
    final start = _validationOffset % ids.length;
    final batch = [...ids.skip(start), ...ids.take(start)].take(2).toList();
    _validationOffset = (start + batch.length) % ids.length;
    _validating = true;
    try {
      final removed = <String>{};
      await Future.wait(batch.map((id) async {
        try {
          if (_current(epoch) && await check(id) == true) removed.add(id);
        } catch (_) {
          // A failed check leaves the prior status in place.
        }
      }));
      if (!_current(epoch) || removed.isEmpty) return;
      for (var i = 0; i < items.length; i++) {
        final entry = items[i];
        if (removed.contains(entry.post?.id) ||
            removed.contains(entry.post?.retweet?.id)) {
          items[i] =
              entry.retainingDeletedContent(null, confirmedPostDeletion: true);
        }
      }
      notifyListeners();
      if (_current(epoch)) await cache?.write(List.of(items));
    } finally {
      if (epoch == _epoch) {
        _lastValidatedAt = clock.now();
        _validating = false;
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    super.dispose();
  }
}
