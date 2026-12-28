import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../settings/app_preferences_store.dart';
import '../chat_api.dart';

typedef BackupChatConversations = ({
  Map<String, int> pinnedAtMs,
  Set<String> mutedKeys,
});

class ChatConversationPrefs extends ChangeNotifier {
  ChatConversationPrefs(this.uid, {AppPreferencesStore? store})
      : _store = store ?? AppPreferencesStore.instance {
    _liveInstances.add(WeakReference(this));
  }

  static final _liveInstances = <WeakReference<ChatConversationPrefs>>[];

  static const _legacyStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );

  final String uid;
  final AppPreferencesStore _store;
  final _pinnedAtMs = <String, int>{};
  final _mutedKeys = <String>{};
  final _hiddenTokens = <String, String>{};
  static final _validUid = RegExp(r'^[1-9]\d*$');
  static final _validKey = RegExp(r'^(dm|group):[1-9]\d*$');
  bool _disposed = false;
  Future<void> _queue = Future.value();

  static String keyOf({required bool group, required String id}) =>
      '${group ? 'group' : 'dm'}:$id';
  static String storageKey(String uid) => 'weibo.chat.conv_prefs.v1.$uid';
  static String _key(ChatConversation chat) =>
      keyOf(group: chat.group, id: chat.id);

  // Serialize read-modify-write per controller instance so disposed routes or
  // test scopes never stall subsequent instances.
  Future<T> _enqueue<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  static Future<Map<String, dynamic>> _read(
      String uid, AppPreferencesStore store) async {
    if (!_validUid.hasMatch(uid)) return const {};
    if (!store.hasPersistedFile &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      await store.preload();
    }
    final raw = await store.read(storageKey(uid), legacy: _legacyStorage);
    if (raw == null) return const {};
    try {
      final data = jsonDecode(raw);
      if (data is Map<String, dynamic>) return data;
    } on FormatException {
      return const {};
    }
    return const {};
  }

  static Set<String> _muted(Map<String, dynamic> data) {
    final keys = data['mutedKeys'];
    if (keys is! List) return const {};
    return Set<String>.unmodifiable(
        keys.whereType<String>().where(_validKey.hasMatch));
  }

  static Future<Set<String>> readMutedKeysForUid(String uid,
          {AppPreferencesStore? store}) async =>
      _muted(await _read(uid, store ?? AppPreferencesStore.instance));

  static Future<BackupChatConversations?> exportForBackup(String uid,
      {AppPreferencesStore? store}) async {
    if (!_validUid.hasMatch(uid)) return null;
    final data = await _read(uid, store ?? AppPreferencesStore.instance);
    return (
      pinnedAtMs: Map<String, int>.unmodifiable(_entries<int>(data['pinnedAtMs'])),
      mutedKeys: _muted(data),
    );
  }

  static Future<void> restoreFromBackup(
    String uid,
    BackupChatConversations value, {
    AppPreferencesStore? store,
  }) async {
    if (!_validUid.hasMatch(uid)) return;
    final targetStore = store ?? AppPreferencesStore.instance;
    final existing = await _read(uid, targetStore);
    final hiddenTokens = _entries<String>(existing['hiddenTokens']);
    final pinnedAtMs = {
      for (final entry in value.pinnedAtMs.entries)
        if (_validKey.hasMatch(entry.key) && entry.value >= 0)
          entry.key: entry.value,
    };
    final mutedKeys = [
      for (final key in value.mutedKeys)
        if (_validKey.hasMatch(key)) key,
    ];
    await targetStore.write(
      storageKey(uid),
      jsonEncode({
        'pinnedAtMs': pinnedAtMs,
        'mutedKeys': mutedKeys,
        'hiddenTokens': hiddenTokens,
      }),
      legacy: _legacyStorage,
    );
    await _notifyLiveInstances(uid, targetStore);
  }

  static Future<void> _notifyLiveInstances(
    String uid,
    AppPreferencesStore targetStore,
  ) async {
    _liveInstances.removeWhere(
      (ref) => ref.target == null || ref.target!._disposed,
    );
    final active = [
      for (final ref in _liveInstances)
        if (ref.target case final instance?
            when !instance._disposed &&
                instance.uid == uid &&
                identical(instance._store, targetStore))
          instance,
    ];
    await Future.wait([for (final instance in active) instance.load()]);
  }

  static Map<String, T> _entries<T>(Object? value) => {
        if (value is Map<String, dynamic>)
          for (final entry in value.entries)
            if (_validKey.hasMatch(entry.key) && entry.value is T)
              entry.key: entry.value as T,
      };

  Future<void> _sync([bool Function()? update]) => _enqueue(() async {
        final data = await _read(uid, _store);
        // Without a backing directory the store returns null and ignores writes.
        // Keep prior in-memory changes across consecutive actions in that case.
        if (data.isNotEmpty || update == null) {
          _pinnedAtMs
            ..clear()
            ..addAll(_entries<int>(data['pinnedAtMs']));
          _mutedKeys
            ..clear()
            ..addAll(_muted(data));
          _hiddenTokens
            ..clear()
            ..addAll(_entries<String>(data['hiddenTokens']));
        }
        if (update != null && !update()) return;
        if (update != null && _validUid.hasMatch(uid)) {
          await _store.write(
              storageKey(uid),
              jsonEncode({
                'pinnedAtMs': _pinnedAtMs,
                'mutedKeys': _mutedKeys.toList(),
                'hiddenTokens': _hiddenTokens,
              }),
              legacy: _legacyStorage);
        }
        if (!_disposed) notifyListeners();
      });

  Future<void> load() => _sync();

  bool isPinned(ChatConversation chat) => pinnedAt(chat) != null;
  int? pinnedAt(ChatConversation chat) => _pinnedAtMs[_key(chat)];
  bool isMuted(ChatConversation chat) => _mutedKeys.contains(_key(chat));
  bool isMutedByKey({required bool group, required String id}) =>
      _mutedKeys.contains(keyOf(group: group, id: id));
  bool isHidden(ChatConversation chat) =>
      chat.unread == 0 && _hiddenTokens[_key(chat)] == chat.preview;
  bool get hasHidden => _hiddenTokens.isNotEmpty;

  Future<void> togglePin(ChatConversation chat) => _sync(() {
        final key = _key(chat);
        if (_pinnedAtMs.remove(key) == null) {
          _pinnedAtMs[key] = DateTime.now().millisecondsSinceEpoch;
        }
        return true;
      });

  Future<void> setMuted(
          {required bool group, required String id, required bool muted}) =>
      _sync(() {
        final key = keyOf(group: group, id: id);
        return muted ? _mutedKeys.add(key) : _mutedKeys.remove(key);
      });

  Future<void> toggleMute(ChatConversation chat) => _sync(() {
        final key = _key(chat);
        if (!_mutedKeys.remove(key)) _mutedKeys.add(key);
        return true;
      });

  Future<void> hideConversation(ChatConversation chat) => _sync(() {
        final key = _key(chat);
        _hiddenTokens[key] = chat.preview;
        _pinnedAtMs.remove(key);
        return true;
      });

  Future<void> unhideIfVisible(Iterable<ChatConversation> items) => _sync(() {
        var changed = false;
        for (final item in items) {
          if (!isHidden(item) && _hiddenTokens.remove(_key(item)) != null) {
            changed = true;
          }
        }
        return changed;
      });

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
