import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

/// Encrypted, file-backed credential store that survives Keychain loss: iOS
/// re-sign updates hide Keychain secrets, so credentials live in application
/// support under a random master key kept beside them and in the Keychain.
/// Without a directory (tests) every call passes straight to `legacy`.
class SessionCredentialVault {
  static final instance = SessionCredentialVault();
  static const _fileName = 'session_vault_v1.bin';
  static const _keyFileName = '.session_vault_key_v1';
  static const _keychainKey = 'weibo.vault.master_key.v1';
  static const _header = [0x53, 0x56, 0x31]; // 'SV1'
  static const _nonceLength = 16, _macLength = 32;
  static const _defaultKeyStorage = FlutterSecureStorage(
    aOptions:
        AndroidOptions(resetOnError: false, storageNamespace: 'weibo_vault'),
    iOptions: IOSOptions(
        accountName: 'weibo_vault',
        accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  Future<Directory?> Function()? _directoryOverride;
  FlutterSecureStorage? _keyStorageOverride;
  Directory? _pinnedDirectory;
  String? _loadedDirPath;
  List<int>? _masterKey;
  int _writeSeq = 0;
  Map<String, String> _values = {};
  Set<String> _deleted = {}, _checked = {};
  Future<void> _serial = Future.value();

  bool get _fileStoreEnabled =>
      _directoryOverride != null || _pinnedDirectory != null;
  static bool get _inTest => Platform.environment.containsKey('FLUTTER_TEST');
  FlutterSecureStorage? get _keyStorage =>
      _keyStorageOverride ?? (_inTest ? null : _defaultKeyStorage);

  @visibleForTesting
  void configureForTest(
      {Future<Directory?> Function()? directory,
      FlutterSecureStorage? keyStorage}) {
    resetForTest();
    _directoryOverride = directory;
    _keyStorageOverride = keyStorage;
  }

  @visibleForTesting
  void resetForTest() {
    _directoryOverride = null;
    _keyStorageOverride = null;
    _pinnedDirectory = null;
    simulateRelaunchForTest();
    _serial = Future.value();
  }

  /// Drops in-memory state so the next call reloads from disk.
  @visibleForTesting
  void simulateRelaunchForTest() {
    _loadedDirPath = null;
    _masterKey = null;
    _values = {};
    _deleted = {};
    _checked = {};
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final result = _serial.then((_) => action());
    _serial = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<Directory?> _resolveDirectory() async =>
      await _directoryOverride?.call() ?? _pinnedDirectory;

  /// Resolves the application support directory and loads the vault. Missing
  /// path_provider or unreadable storage falls back to legacy storage.
  Future<void> preload() => _enqueue(() async {
        try {
          if (_directoryOverride == null && _pinnedDirectory == null) {
            if (_inTest) return;
            _pinnedDirectory = await getApplicationSupportDirectory();
          }
          final dir = await _resolveDirectory();
          if (dir != null) await _ensureLoaded(dir);
        } catch (error) {
          if (error is! MissingPluginException &&
              error is! UnsupportedError &&
              error is! FileSystemException) rethrow;
        }
      });

  static List<int>? _decodeKey(String? raw) {
    try {
      final bytes = raw == null ? null : base64Decode(raw.trim());
      return bytes?.length == 32 ? bytes : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _atomicWrite(File target, List<int> bytes) async {
    final temp = File('${target.path}.tmp.${_writeSeq++}');
    try {
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(target.path);
    } catch (_) {
      await temp.delete().then((_) {}, onError: (Object _) {});
      rethrow;
    }
  }

  Future<void> _ensureLoaded(Directory dir) async {
    if (_masterKey != null && _loadedDirPath == dir.path) return;
    simulateRelaunchForTest();
    await dir.create(recursive: true);
    final keyFile = File('${dir.path}/$_keyFileName');
    final fileKey = await keyFile.exists()
        ? _decodeKey(await keyFile.readAsString())
        : null;
    final chainKey = _decodeKey(await _keyStorage
        ?.read(key: _keychainKey)
        .then<String?>((v) => v, onError: (Object _) => null));
    final vault = File('${dir.path}/$_fileName');
    final blob = await vault.exists() ? await vault.readAsBytes() : null;
    List<int>? key;
    Object? payload;
    for (final candidate in [fileKey, chainKey].nonNulls) {
      try {
        if (blob != null) payload = _decrypt(candidate, blob);
        key = candidate;
        break;
      } on FormatException {/* Try the next key; corrupt means empty. */}
    }
    key ??= fileKey ?? chainKey ?? _randomBytes(32);
    if (!listEquals(fileKey, key)) {
      await _atomicWrite(keyFile, utf8.encode(base64Encode(key)));
    }
    if (!listEquals(chainKey, key)) {
      // Best effort: the on-disk key stays authoritative without Keychain.
      await _keyStorage
          ?.write(key: _keychainKey, value: base64Encode(key))
          .then((_) {}, onError: (Object _) {});
    }
    if (payload is Map) {
      final values = payload['values'];
      _values = {
        if (values is Map)
          for (final MapEntry(key: name, :value) in values.entries)
            if (name is String && value is String) name: value,
      };
      _deleted = {...?(payload['deleted'] as List?)?.whereType<String>()};
      _checked = {...?(payload['checked'] as List?)?.whereType<String>()};
    }
    _masterKey = key;
    _loadedDirPath = dir.path;
  }

  static final _random = Random.secure();
  static Uint8List _randomBytes(int length) => Uint8List.fromList(
      List<int>.generate(length, (_) => _random.nextInt(256)));

  static List<int> _subKey(List<int> master, String purpose) =>
      Hmac(sha256, master)
          .convert(utf8.encode('flutterweibo.vault.$purpose.v1'))
          .bytes;

  static Uint8List _xorStream(
      List<int> master, List<int> nonce, List<int> input) {
    final out = Uint8List(input.length);
    final hmac = Hmac(sha256, _subKey(master, 'enc'));
    for (var offset = 0; offset < input.length; offset += 32) {
      final counter = offset ~/ 32;
      final block = hmac.convert([
        ...nonce,
        for (final s in const [24, 16, 8, 0]) (counter >> s) & 0xff
      ]).bytes;
      for (var i = 0; i < 32 && offset + i < input.length; i++) {
        out[offset + i] = input[offset + i] ^ block[i];
      }
    }
    return out;
  }

  static List<int> _mac(List<int> master, List<int> nonce, List<int> cipher) =>
      Hmac(sha256, _subKey(master, 'mac'))
          .convert([..._header, ...nonce, ...cipher]).bytes;

  static Uint8List _encrypt(List<int> master, List<int> plain) {
    final nonce = _randomBytes(_nonceLength);
    final cipher = _xorStream(master, nonce, plain);
    return Uint8List.fromList(
        [..._header, ...nonce, ...cipher, ..._mac(master, nonce, cipher)]);
  }

  static Object? _decrypt(List<int> master, Uint8List blob) {
    if (blob.length < _header.length + _nonceLength + _macLength ||
        !listEquals(blob.sublist(0, _header.length), _header)) {
      throw const FormatException('Invalid vault header');
    }
    final nonce = blob.sublist(_header.length, _header.length + _nonceLength);
    final cipher =
        blob.sublist(_header.length + _nonceLength, blob.length - _macLength);
    final tag = blob.sublist(blob.length - _macLength);
    final expected = _mac(master, nonce, cipher);
    var diff = 0;
    for (var i = 0; i < _macLength; i++) diff |= expected[i] ^ tag[i];
    if (diff != 0) throw const FormatException('Vault authentication failed');
    return jsonDecode(utf8.decode(_xorStream(master, nonce, cipher)));
  }

  @visibleForTesting
  Future<bool> verifyRawBlob(File file) async {
    final result = await _withVault(
        (_) async => _decrypt(_masterKey!, await file.readAsBytes()) is Map);
    return result?.value == true;
  }

  Future<void> _persist(Directory dir, Map<String, String> values,
      Set<String> deleted, Set<String> checked) async {
    final payload = utf8.encode(jsonEncode({
      'version': 1,
      'values': values,
      'deleted': deleted.toList()..sort(),
      'checked': checked.toList()..sort(),
    }));
    await _atomicWrite(
        File('${dir.path}/$_fileName'), _encrypt(_masterKey!, payload));
    _values = values;
    _deleted = deleted;
    _checked = checked;
  }

  /// Runs [action] on the loaded vault; null means legacy must serve instead.
  Future<({T value})?> _withVault<T>(Future<T> Function(Directory) action) =>
      _enqueue(() async {
        final dir = await _resolveDirectory();
        if (dir == null) return null;
        await _ensureLoaded(dir);
        return (value: await action(dir));
      }).then((v) => v, onError: (Object _) => null);

  Future<String?> read(String key,
      {FlutterSecureStorage? legacy, String? legacyKey}) async {
    Future<String?> legacyRead() async =>
        legacy == null ? null : legacy.read(key: legacyKey ?? key);
    if (!_fileStoreEnabled) return legacyRead();
    final result = await _withVault((dir) async {
      if (_values.containsKey(key)) return _values[key];
      if (_deleted.contains(key) || _checked.contains(key)) return null;
      String? migrated;
      try {
        migrated = await legacyRead();
      } catch (_) {
        return null; // A broken Keychain must never block the vault.
      }
      if (migrated == null) {
        if (legacy != null) _checked.add(key);
        return null;
      }
      try {
        await _persist(dir, {..._values, key: migrated}, {..._deleted},
            {..._checked}..remove(key));
      } catch (_) {/* Return the migrated value even if saving failed. */}
      return migrated;
    });
    return result == null ? legacyRead() : result.value;
  }

  Future<void> write(String key, String value,
          {FlutterSecureStorage? legacy, String? legacyKey}) =>
      _mutate(key, value,
          () async => legacy?.write(key: legacyKey ?? key, value: value));

  Future<void> delete(String key,
          {FlutterSecureStorage? legacy, String? legacyKey}) =>
      _mutate(key, null, () async => legacy?.delete(key: legacyKey ?? key));

  /// Writes the vault, then mirrors to legacy best effort; without a vault,
  /// legacy is the only copy and its errors surface to the caller.
  Future<void> _mutate(
      String key, String? value, Future<void> Function() legacyOp) async {
    if (!_fileStoreEnabled) return legacyOp();
    final stored = await _withVault((dir) => _persist(
        dir,
        value == null ? ({..._values}..remove(key)) : {..._values, key: value},
        value == null ? {..._deleted, key} : ({..._deleted}..remove(key)),
        {..._checked}..remove(key)));
    if (stored == null) return legacyOp();
    await legacyOp().then((_) {}, onError: (Object _) {});
  }
}
