import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../performance/fast_patterns.dart';
import '../settings/app_preferences_store.dart';

class NewFollowersSeenState {
  const NewFollowersSeenState({
    required this.seenUnreadCount,
    required this.latestSeenFollowerIds,
    required this.updatedAt,
  });

  final int seenUnreadCount;
  final List<String> latestSeenFollowerIds;
  final DateTime updatedAt;
}

/// One durable record per verified account. Writes and logout deletion run in
/// order so a delayed write cannot recreate the deleted record.
class NewFollowersSeenStore {
  NewFollowersSeenStore({FlutterSecureStorage? storage}) : _storage = storage;

  static const _defaultStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(
        resetOnError: false, storageNamespace: 'weibo_new_followers_seen'),
    iOptions: IOSOptions(accountName: 'weibo_new_followers_seen'),
  );
  final FlutterSecureStorage? _storage;
  Future<void> _pending = Future.value();

  static String _key(String uid) {
    if (!isPositiveNumericId(uid)) {
      throw ArgumentError.value(uid, 'uid');
    }
    return 'weibo.new_followers_seen.v1.$uid';
  }

  Future<NewFollowersSeenState?> read(String uid) {
    final key = _key(uid);
    return _serial(() async {
      final raw = await (_storage != null
          ? _storage.read(key: key)
          : AppPreferencesStore.instance.read(key, legacy: _defaultStorage));
      if (raw == null) return null;
      try {
        final json = jsonDecode(raw);
        if (json is! Map ||
            json['seenUnreadCount'] is! int ||
            (json['seenUnreadCount'] as int) < 0 ||
            json['latestSeenFollowerIds'] is! List ||
            json['updatedAt'] is! String) return null;
        final updatedAt = DateTime.tryParse(json['updatedAt'] as String);
        if (updatedAt == null) return null;
        return NewFollowersSeenState(
          seenUnreadCount: json['seenUnreadCount'] as int,
          latestSeenFollowerIds: List.unmodifiable(
              (json['latestSeenFollowerIds'] as List)
                  .whereType<String>()
                  .take(20)),
          updatedAt: updatedAt,
        );
      } on FormatException {
        return null;
      }
    });
  }

  Future<void> save(String uid, NewFollowersSeenState state,
      {required bool Function() isCurrent}) {
    final key = _key(uid);
    return _serial(() async {
      if (!isCurrent()) return;
      final encoded = jsonEncode({
        'seenUnreadCount': state.seenUnreadCount,
        'latestSeenFollowerIds': state.latestSeenFollowerIds,
        'updatedAt': state.updatedAt.toIso8601String(),
      });
      if (_storage != null) {
        await _storage.write(key: key, value: encoded);
      } else {
        await AppPreferencesStore.instance
            .write(key, encoded, legacy: _defaultStorage);
      }
    });
  }

  Future<void> clear(String uid) {
    final key = _key(uid);
    return _serial(() => _storage != null
        ? _storage.delete(key: key)
        : AppPreferencesStore.instance.delete(key, legacy: _defaultStorage));
  }

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }
}

/// In-memory observations for one verified account and mobile session generation.
class NewFollowersSeenSession {
  NewFollowersSeenSession(this._store, this.uid, {required this.isCurrent});

  final NewFollowersSeenStore _store;
  final String uid;
  final bool Function() isCurrent;
  late final Future<void> ready = _load();
  NewFollowersSeenState? _seen;
  int? _count;
  bool _newHead = false;
  // Set once this session records a newer observation; a slower initial
  // `_load()` must then never overwrite the in-memory state.
  bool _savedDuringSession = false;

  int? get visibleCount {
    final count = _count;
    if (!isCurrent() || count == null) return null;
    return count > (_seen?.seenUnreadCount ?? 0) || _newHead ? count : 0;
  }

  Future<void> _load() async {
    try {
      final seen = await _store.read(uid);
      if (isCurrent() && !_savedDuringSession) _seen = seen;
    } catch (_) {
      // An unavailable store must not hide unread followers.
    }
  }

  void observeCount(int? count) {
    if (!isCurrent()) return;
    _count = count;
    final seen = _seen;
    if (count == null || count == 0) _newHead = false;
    if (seen != null && count != null && count < seen.seenUnreadCount) {
      _save(count, seen.latestSeenFollowerIds);
    }
  }

  bool observeFirstPage(List<String> ids) {
    if (!isCurrent()) return false;
    final previous = _seen?.latestSeenFollowerIds ?? const <String>[];
    if (previous.isEmpty || ids.isEmpty || (_count ?? 0) == 0) {
      return _newHead = false;
    }
    final known = previous.toSet();
    // Prefer the previous head. If it disappeared, use the first surviving
    // known UID so an older row entering the bottom of the page stays seen.
    var anchor = ids.indexOf(previous.first);
    if (anchor < 0) anchor = ids.indexWhere(known.contains);
    final prefix = anchor < 0 ? ids : ids.take(anchor);
    _newHead = prefix.any((id) => !known.contains(id));
    return _newHead;
  }

  void markViewed(List<String> ids, {required int? requestedUnreadCount}) {
    if (!isCurrent()) return;
    final count = _count;
    final confirmed = requestedUnreadCount == null
        ? _seen?.seenUnreadCount ?? 0
        : count != null && count < requestedUnreadCount
            ? count
            : requestedUnreadCount;
    _newHead = false;
    _save(confirmed, List.unmodifiable(ids.take(20)));
  }

  void _save(int count, List<String> ids) {
    final state = NewFollowersSeenState(
      seenUnreadCount: count,
      latestSeenFollowerIds: ids,
      updatedAt: DateTime.now().toUtc(),
    );
    _seen = state;
    _savedDuringSession = true;
    _store.save(uid, state, isCurrent: isCurrent).catchError((Object _) {
      // Keep this generation's badge state if durable storage is unavailable.
    });
  }
}
