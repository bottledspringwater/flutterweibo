import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

/// Durable file-backed store for non-secret application preferences.
///
/// Stored inside [getApplicationSupportDirectory] (`preferences_v1.json`) so
/// user preferences stay in the app's data container across iOS sideload/re-sign
/// updates without depending on Keychain entitlements. Credentials and session
/// cookies must never be stored here; they remain in [FlutterSecureStorage].
///
/// When `path_provider` is unavailable (for example, in unit/widget tests that
/// only mock `FlutterSecureStorage`), calls fall straight through to [legacy]
/// without in-memory caching so test mocks remain authoritative.
class AppPreferencesStore {
  AppPreferencesStore();

  static final instance = AppPreferencesStore();
  static const _fileName = 'preferences_v1.json';

  Future<Directory?> Function()? _directoryOverride;
  Directory? _pinnedDirectory;
  String? _loadedDirPath;
  bool _loaded = false;
  bool _hasPersistedFile = false;
  bool _dirtyChecked = false;
  int _writeSeq = 0;

  final Map<String, String> _values = {};
  final Set<String> _deleted = {};
  final Set<String> _checked = {};
  Future<void> _serial = Future.value();

  bool get hasPersistedFile => _hasPersistedFile;
  bool get _fileStoreEnabled =>
      _directoryOverride != null || _pinnedDirectory != null;

  @visibleForTesting
  void configureForTest({Future<Directory?> Function()? directory}) {
    resetForTest();
    _directoryOverride = directory;
  }

  @visibleForTesting
  void resetForTest() {
    _directoryOverride = null;
    _pinnedDirectory = null;
    _loadedDirPath = null;
    _loaded = false;
    _hasPersistedFile = false;
    _dirtyChecked = false;
    _writeSeq = 0;
    _values.clear();
    _deleted.clear();
    _checked.clear();
    _serial = Future.value();
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final result = _serial.then((_) => action());
    _serial = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<Directory?> _resolveDirectory() async {
    final override = _directoryOverride;
    if (override != null) return override();
    return _pinnedDirectory;
  }

  Future<void> _ensureLoaded(Directory dir) async {
    if (_loaded && _loadedDirPath == dir.path) return;
    _values.clear();
    _deleted.clear();
    _checked.clear();
    _hasPersistedFile = false;
    _dirtyChecked = false;

    final file = File('${dir.path}/$_fileName');
    try {
      if (await file.exists()) {
        final raw = await file.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final values = decoded['values'];
          if (values is Map) {
            for (final entry in values.entries) {
              if (entry.key is String && entry.value is String) {
                _values[entry.key as String] = entry.value as String;
              }
            }
          }
          final deleted = decoded['deleted'];
          if (deleted is List) {
            _deleted.addAll(deleted.whereType<String>());
          }
          final checked = decoded['checked'];
          if (checked is List) {
            _checked.addAll(checked.whereType<String>());
          }
          _hasPersistedFile = true;
        }
      }
    } on FormatException {
      _values.clear();
      _deleted.clear();
      _checked.clear();
      _hasPersistedFile = false;
    } on FileSystemException {
      _values.clear();
      _deleted.clear();
      _checked.clear();
      _hasPersistedFile = false;
    }

    _loaded = true;
    _loadedDirPath = dir.path;
  }

  Future<void> _writeDisk(
    Directory dir,
    Map<String, String> values,
    Set<String> deleted,
    Set<String> checked,
  ) async {
    await dir.create(recursive: true);
    final payload = jsonEncode({
      'version': 1,
      'values': values,
      if (deleted.isNotEmpty) 'deleted': deleted.toList()..sort(),
      if (checked.isNotEmpty) 'checked': checked.toList()..sort(),
    });
    final target = File('${dir.path}/$_fileName');
    final temp = File('${dir.path}/$_fileName.tmp.${_writeSeq++}');
    try {
      await temp.writeAsString(payload, flush: true);
      await temp.rename(target.path);
    } catch (_) {
      try {
        if (await temp.exists()) await temp.delete();
      } catch (_) {
        // Best-effort cleanup of failed temp write.
      }
      rethrow;
    }
  }

  void _commitState(
    Map<String, String> values,
    Set<String> deleted,
    Set<String> checked,
  ) {
    _values
      ..clear()
      ..addAll(values);
    _deleted
      ..clear()
      ..addAll(deleted);
    _checked
      ..clear()
      ..addAll(checked);
    _dirtyChecked = false;
    _hasPersistedFile = true;
  }

  /// Resolves the application support directory and loads persisted settings.
  Future<void> preload() => _enqueue(() async {
        try {
          if (_directoryOverride == null && _pinnedDirectory == null) {
            if (Platform.environment.containsKey('FLUTTER_TEST')) return;
            _pinnedDirectory = await getApplicationSupportDirectory();
          }
          final dir = await _resolveDirectory();
          if (dir == null) return;
          await _ensureLoaded(dir);
        } on MissingPluginException {
          // Test bindings without path_provider fall back to legacy storage.
        } on UnsupportedError {
          // Platforms without application support directory fall back cleanly.
        } on FileSystemException {
          // Unreadable storage at startup falls back to defaults / legacy read.
        }
      });

  Future<String?> read(
    String key, {
    FlutterSecureStorage? legacy,
    String? legacyKey,
  }) async {
    if (!_fileStoreEnabled) {
      return legacy == null ? null : legacy.read(key: legacyKey ?? key);
    }
    final lookup = await _enqueue<
        ({bool resolved, bool present, String? value})>(() async {
      final dir = await _resolveDirectory();
      if (dir == null) return (resolved: false, present: false, value: null);
      await _ensureLoaded(dir);
      if (_values.containsKey(key)) {
        return (resolved: true, present: true, value: _values[key]);
      }
      if (_deleted.contains(key) || _checked.contains(key)) {
        return (resolved: true, present: true, value: null);
      }
      return (resolved: true, present: false, value: null);
    });

    if (!lookup.resolved) {
      return legacy == null ? null : legacy.read(key: legacyKey ?? key);
    }
    if (lookup.present) return lookup.value;
    if (legacy == null) return null;

    String? migrated;
    try {
      migrated = await legacy.read(key: legacyKey ?? key);
    } catch (_) {
      return null;
    }

    if (migrated == null) {
      await _enqueue(() async {
        final dir = await _resolveDirectory();
        if (dir == null) return;
        await _ensureLoaded(dir);
        if (!_values.containsKey(key) &&
            !_deleted.contains(key) &&
            _checked.add(key)) {
          _dirtyChecked = true;
        }
      });
      return null;
    }

    try {
      return await _enqueue<String?>(() async {
        final dir = await _resolveDirectory();
        if (dir == null) return migrated;
        await _ensureLoaded(dir);
        if (_values.containsKey(key)) return _values[key];
        if (_deleted.contains(key)) return null;
        final nextValues = {..._values, key: migrated!};
        final nextDeleted = {..._deleted}..remove(key);
        final nextChecked = {..._checked}..remove(key);
        try {
          await _writeDisk(dir, nextValues, nextDeleted, nextChecked);
          _commitState(nextValues, nextDeleted, nextChecked);
        } catch (_) {
          // Return the migrated value even if persisting the migration failed.
        }
        return migrated;
      });
    } catch (_) {
      return migrated;
    }
  }

  Future<void> flushLegacyChecks() async {
    if (!_fileStoreEnabled) return;
    return _enqueue(() async {
      final dir = await _resolveDirectory();
      if (dir == null) return;
      await _ensureLoaded(dir);
      if (!_dirtyChecked && _hasPersistedFile) return;
      try {
        await _writeDisk(dir, _values, _deleted, _checked);
        _dirtyChecked = false;
        _hasPersistedFile = true;
      } catch (_) {
        // Best-effort optimization to skip future legacy Keychain probes.
      }
    });
  }

  Future<void> write(
    String key,
    String value, {
    FlutterSecureStorage? legacy,
    String? legacyKey,
  }) async {
    if (!_fileStoreEnabled) {
      if (legacy != null) {
        await legacy.write(key: legacyKey ?? key, value: value);
      }
      return;
    }
    return _enqueue(() async {
      final dir = await _resolveDirectory();
      if (dir == null) {
        if (legacy != null) {
          await legacy.write(key: legacyKey ?? key, value: value);
        }
        return;
      }
      await _ensureLoaded(dir);
      final nextValues = {..._values, key: value};
      final nextDeleted = {..._deleted}..remove(key);
      final nextChecked = {..._checked}..remove(key);
      await _writeDisk(dir, nextValues, nextDeleted, nextChecked);
      _commitState(nextValues, nextDeleted, nextChecked);
    });
  }

  Future<void> delete(
    String key, {
    FlutterSecureStorage? legacy,
    String? legacyKey,
  }) async {
    if (!_fileStoreEnabled) {
      if (legacy != null) {
        await legacy.delete(key: legacyKey ?? key);
      }
      return;
    }
    return _enqueue(() async {
      final dir = await _resolveDirectory();
      if (dir == null) {
        if (legacy != null) {
          await legacy.delete(key: legacyKey ?? key);
        }
        return;
      }
      await _ensureLoaded(dir);
      final nextValues = {..._values}..remove(key);
      final nextDeleted = {..._deleted, key};
      final nextChecked = {..._checked}..remove(key);
      await _writeDisk(dir, nextValues, nextDeleted, nextChecked);
      _commitState(nextValues, nextDeleted, nextChecked);
      if (legacy != null) {
        try {
          await legacy.delete(key: legacyKey ?? key);
        } catch (_) {
          // Keychain deletion is best-effort once tombstoned on disk.
        }
      }
    });
  }

  /// Deletes all keys matching [prefix]. Any [legacy] storage passed here must
  /// belong to a dedicated non-credential namespace (never default cookie store).
  Future<void> deleteByPrefix(
    String prefix, {
    FlutterSecureStorage? legacy,
  }) async {
    if (!_fileStoreEnabled) {
      if (legacy == null) return;
      final values = await legacy.readAll();
      for (final key in values.keys.where((k) => k.startsWith(prefix)).toList()) {
        await legacy.delete(key: key);
      }
      return;
    }
    return _enqueue(() async {
        final dir = await _resolveDirectory();
        if (dir == null) {
          if (legacy == null) return;
          final values = await legacy.readAll();
          for (final key
              in values.keys.where((k) => k.startsWith(prefix)).toList()) {
            await legacy.delete(key: key);
          }
          return;
        }
        await _ensureLoaded(dir);
        final legacyMatches = <String>[];
        if (legacy != null) {
          try {
            final values = await legacy.readAll();
            legacyMatches
                .addAll(values.keys.where((key) => key.startsWith(prefix)));
          } catch (_) {
            // Broken Keychain must not block clearing file-backed history.
          }
        }
        final matched = {
          ..._values.keys.where((key) => key.startsWith(prefix)),
          ...legacyMatches,
        };
        final nextValues = {..._values}
          ..removeWhere((key, _) => key.startsWith(prefix));
        final nextDeleted = {..._deleted, ...matched};
        final nextChecked = {..._checked}
          ..removeWhere((key) => key.startsWith(prefix));
        await _writeDisk(dir, nextValues, nextDeleted, nextChecked);
        _commitState(nextValues, nextDeleted, nextChecked);
        if (legacy != null) {
          for (final key in legacyMatches) {
            try {
              await legacy.delete(key: key);
            } catch (_) {
              // Tombstone prevents resurrection even if Keychain delete fails.
            }
          }
        }
      });
  }
}
