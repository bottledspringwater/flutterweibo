import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

/// Recent global queries on this device, scoped to a verified UID or guest.
class SearchHistoryStore extends ChangeNotifier {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const maxItems = 20;
  Future<void> _pending = Future.value();
  bool _disposed = false;

  static const _prefix = 'weibo.search.recent.v1.';

  String _key(String? uid) => '$_prefix${uid == null ? 'guest' : 'uid.$uid'}';

  Future<List<String>> _read(String? uid, {String? first}) async {
    final saved =
        await AppPreferencesStore.instance.read(_key(uid), legacy: _storage);
    if (saved == null) return first == null ? const [] : [first];
    try {
      final decoded = jsonDecode(saved);
      if (decoded is List) {
        final terms = <String>{if (first != null) first};
        for (final raw in decoded) {
          if (raw is! String) continue;
          final term = raw.trim();
          if (term.isNotEmpty) terms.add(term);
          if (terms.length == maxItems) break;
        }
        return terms.toList(growable: false);
      }
    } on FormatException {
      // Treat malformed history as empty, retaining any new query.
    }
    return first == null ? const [] : [first];
  }

  Future<List<String>> read(String? uid) async {
    await _pending;
    return _read(uid);
  }

  Future<void> record(String? uid, String query) {
    final term = query.trim();
    if (term.isEmpty) return Future.value();
    return _edit(uid, () => _read(uid, first: term));
  }

  Future<void> remove(String? uid, String query) => _edit(uid,
      () async => (await _read(uid)).where((term) => term != query).toList());

  Future<void> clear(String? uid) => _edit(uid, () async => const []);

  Future<void> clearAll() => _enqueue(
        () => AppPreferencesStore.instance
            .deleteByPrefix(_prefix, legacy: _storage),
      );

  Future<void> _enqueue(Future<void> Function() write) {
    final operation = _pending.then((_) async {
      await write();
      if (!_disposed) notifyListeners();
    });
    _pending =
        operation.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return operation;
  }

  Future<void> _edit(String? uid, Future<List<String>> Function() update) =>
      _enqueue(() async {
        final terms = await update();
        final key = _key(uid);
        if (terms.isEmpty) {
          await AppPreferencesStore.instance.delete(key, legacy: _storage);
        } else {
          await AppPreferencesStore.instance
              .write(key, jsonEncode(terms), legacy: _storage);
        }
      });

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
