import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../feed/feed_data.dart';
import '../identity/user_identity.dart';
import '../performance/fast_patterns.dart';
import '../settings/app_preferences_store.dart';
import 'subscriptions_api.dart';

/// Device-local selections, isolated by the login owner. No server relations
/// are imported or changed, including relations created by older app versions.
class SubscriptionStore extends ChangeNotifier {
  SubscriptionStore({
    required this.uid,
    Future<String?> Function(String key)? read,
    Future<void> Function(String key, String value)? write,
  })  : _read = read ??
            ((key) => AppPreferencesStore.instance.read(key, legacy: _storage)),
        _write = write ??
            ((key, value) => AppPreferencesStore.instance
                .write(key, value, legacy: _storage)) {
    if (!_validId(uid)) throw ArgumentError.value(uid, 'uid');
  }

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  final String uid;
  final Future<String?> Function(String) _read;
  final Future<void> Function(String, String) _write;
  String get _key => 'weibo.subscriptions.local.v1.$uid';
  List<SubscriptionUser> _users = [];
  bool _includeSpecial = true, _disposed = false;
  Future<void>? _initialization;
  Future<void> _pending = Future.value();

  List<SubscriptionUser> get users => List.unmodifiable(_users);
  bool get includeSpecial => _includeSpecial;
  bool contains(String target) => _users.any((user) => user.id == target);

  static bool _validId(String id) => isPositiveNumericId(id);

  Future<void> initialize() =>
      _initialization ??= _restore().onError<Object>((error, stack) {
        // Share an active/successful restore, but let an explicit retry recover
        // from a temporarily unavailable platform store.
        _initialization = null;
        Error.throwWithStackTrace(error, stack);
      });

  Future<void> _restore() async {
    final saved = await _read(_key);
    if (_disposed || saved == null) return;
    final decoded = jsonDecode(saved);
    if (decoded is! Map ||
        decoded['owner'] != uid ||
        decoded['users'] is! List ||
        decoded['includeSpecial'] is! bool) {
      throw const FormatException('Invalid local subscriptions');
    }
    final users = <String, SubscriptionUser>{};
    for (final raw in decoded['users'] as List) {
      final row = asMap(raw);
      final id = row['id'];
      final name = row['name'];
      if (id is! String ||
          !_validId(id) ||
          name is! String ||
          name.trim().isEmpty) {
        throw const FormatException('Invalid local subscription account');
      }
      users[id] = (
        id: id,
        name: name.trim(),
        avatar: imageUrl(row['avatar']),
        special: null,
        identity: UserIdentity.fromSnapshot(row['identity']),
      );
    }
    if (_disposed) return;
    _users = users.values.toList();
    _includeSpecial = decoded['includeSpecial'] as bool;
    notifyListeners();
  }

  Future<void> setSubscribed(SubscriptionUser user, bool subscribed) {
    if (!_validId(user.id) || user.name.trim().isEmpty) {
      return Future.error(
          const FormatException('Invalid subscription account'));
    }
    return _edit(() {
      final users = {for (final current in _users) current.id: current};
      if (subscribed) {
        users[user.id] = (
          id: user.id,
          name: user.name.trim(),
          avatar: imageUrl(user.avatar),
          special: null,
          identity: user.identity.supplementFrom(users[user.id]?.identity),
        );
      } else {
        users.remove(user.id);
      }
      return (users.values.toList(), _includeSpecial);
    });
  }

  /// Refreshes snapshots for existing selections without changing feed sources.
  Future<void> updateIdentities(Map<String, UserIdentity> identities,
      {bool Function()? isCurrent}) {
    if (identities.isEmpty) return Future.value();
    return _edit(() {
      if (isCurrent?.call() == false) return null;
      var changed = false;
      final users = _users.map((user) {
        final identity = identities[user.id]?.supplementFrom(user.identity);
        if (identity == null ||
            mapEquals(identity.toSnapshot(), user.identity.toSnapshot())) {
          return user;
        }
        changed = true;
        return (
          id: user.id,
          name: user.name,
          avatar: user.avatar,
          special: user.special,
          identity: identity,
        );
      }).toList();
      return changed ? (users, _includeSpecial) : null;
    });
  }

  Future<void> setIncludeSpecial(bool enabled) =>
      _edit(() => (_users, enabled));

  Future<void> restoreSelections(Map<String, String> selections,
          {required bool includeSpecial}) =>
      _edit(() {
        final existing = {for (final user in _users) user.id: user};
        return (
          [
            for (final item in selections.entries)
              (
                id: item.key,
                name: item.value,
                avatar: existing[item.key]?.avatar,
                special: null,
                identity: existing[item.key]?.identity ?? const UserIdentity(),
              ),
          ],
          includeSpecial
        );
      });

  Future<void> restorePreviousSelections(
          List<SubscriptionUser> users, bool includeSpecial) =>
      _edit(() => (users, includeSpecial));

  Future<void> _edit((List<SubscriptionUser>, bool)? Function() update) {
    final operation = _pending.then((_) async {
      await initialize();
      if (_disposed) return;
      final updated = update();
      if (updated == null) return;
      final (users, includeSpecial) = updated;
      final value = jsonEncode({
        'owner': uid,
        'includeSpecial': includeSpecial,
        'users': [
          for (final user in users)
            {
              'id': user.id,
              'name': user.name,
              if (user.avatar != null) 'avatar': user.avatar,
              if (user.identity.known || !user.identity.isEmpty)
                'identity': user.identity.toSnapshot(),
            }
        ],
      });
      await _write(_key, value);
      if (_disposed) return;
      _users = List.of(users);
      _includeSpecial = includeSpecial;
      notifyListeners();
    });
    _pending = operation.catchError((Object _) {});
    return operation;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
