import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../messages/chat_files.dart';
import 'backup_payload.dart';

final _timestampSeparator = RegExp(r'[-:.]');

enum BackupAvailability { available, filesFallback, unavailable }

class BackupSnapshot {
  const BackupSnapshot(this.id, this.createdAt);

  final String id;
  final DateTime createdAt;
}

abstract interface class BackupProvider {
  String get id;
  String get label;
  Future<BackupAvailability> checkAvailability();
  Future<List<BackupSnapshot>> listSnapshots();
  Future<BackupSnapshot> saveSnapshot(BackupPayload payload);
  Future<BackupPayload> loadSnapshot(String id);
  Future<void> deleteSnapshot(String id);
}

final _snapshotId = RegExp(r'^[0-9]{8}T[0-9]{9}Z-[a-f0-9]{8}$');

String _checkedId(Object? value) {
  if (value is! String || !_snapshotId.hasMatch(value)) {
    throw const FormatException('Invalid snapshot ID');
  }
  return value;
}

BackupSnapshot _newSnapshot() {
  final now = DateTime.now().toUtc();
  final timestamp =
      now.toIso8601String().substring(0, 23).replaceAll(_timestampSeparator, '');
  final suffix =
      Random.secure().nextInt(1 << 32).toRadixString(16).padLeft(8, '0');
  return BackupSnapshot('${timestamp}Z-$suffix', now);
}

class ICloudBackupProvider implements BackupProvider {
  const ICloudBackupProvider();

  static const _channel = MethodChannel('weibo/cloud_backup');

  @override
  String get id => 'icloud';
  @override
  String get label => 'iCloud';

  @override
  Future<BackupAvailability> checkAvailability() async {
    try {
      return await _channel.invokeMethod<bool>('checkAvailability') == true
          ? BackupAvailability.available
          : BackupAvailability.filesFallback;
    } on MissingPluginException {
      return BackupAvailability.unavailable;
    }
  }

  static BackupSnapshot _snapshot(Object? raw) {
    if (raw is! Map || raw['createdAt'] is! int)
      throw const FormatException('Invalid snapshot metadata');
    final time = raw['createdAt'] as int;
    if (time < 0 || time > 4102444800000)
      throw const FormatException('Invalid snapshot date');
    return BackupSnapshot(_checkedId(raw['id']),
        DateTime.fromMillisecondsSinceEpoch(time, isUtc: true));
  }

  @override
  Future<List<BackupSnapshot>> listSnapshots() async =>
      (await _channel.invokeListMethod<Object?>('list') ?? [])
          .map(_snapshot)
          .toList();

  @override
  Future<BackupSnapshot> saveSnapshot(BackupPayload payload) async {
    final snapshot = _newSnapshot();
    return _snapshot(await _channel.invokeMethod('save', {
      'id': snapshot.id,
      'json': payload.encode(),
    }));
  }

  @override
  Future<BackupPayload> loadSnapshot(String id) async {
    final text =
        await _channel.invokeMethod<String>('load', {'id': _checkedId(id)});
    if (text == null) throw const FormatException('Missing snapshot');
    return BackupPayload.decode(text);
  }

  @override
  Future<void> deleteSnapshot(String id) =>
      _channel.invokeMethod<void>('delete', {'id': _checkedId(id)});
}

class LocalFileBackupProvider implements BackupProvider {
  const LocalFileBackupProvider({this.directory});

  final Future<Directory> Function()? directory;

  @override
  String get id => 'local-file';
  @override
  String get label => 'JSON';

  Future<Directory> _directory() async =>
      directory?.call() ??
      Directory('${(await getApplicationSupportDirectory()).path}/backups');

  @override
  Future<BackupAvailability> checkAvailability() async {
    try {
      await (await _directory()).create(recursive: true);
      return BackupAvailability.available;
    } catch (_) {
      return BackupAvailability.unavailable;
    }
  }

  @override
  Future<List<BackupSnapshot>> listSnapshots() async {
    final directory = await _directory();
    if (!await directory.exists()) return [];
    final snapshots = <BackupSnapshot>[];
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is! File) continue;
      final filename = entry.uri.pathSegments.last;
      if (!filename.endsWith('.json')) continue;
      final id = filename.substring(0, filename.length - 5);
      if (_snapshotId.hasMatch(id)) {
        snapshots.add(BackupSnapshot(id, await entry.lastModified()));
      }
    }
    return snapshots..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<BackupSnapshot> saveSnapshot(BackupPayload payload) async {
    final encoded = payload.encode();
    final snapshot = _newSnapshot();
    final dir = await (await _directory()).create(recursive: true);
    final staging = await dir.createTemp('.staging-');
    try {
      final file = await File('${staging.path}/snapshot.json')
          .writeAsString(encoded, flush: true);
      await file.rename('${dir.path}/${snapshot.id}.json');
      return snapshot;
    } finally {
      await staging.delete(recursive: true);
    }
  }

  Future<File> _snapshotFile(String id) async {
    final safeId = _checkedId(id);
    final file = File('${(await _directory()).path}/$safeId.json');
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw const FormatException('Missing snapshot');
    }
    return file;
  }

  @override
  Future<BackupPayload> loadSnapshot(String id) async =>
      _read(await _snapshotFile(id));

  @override
  Future<void> deleteSnapshot(String id) async =>
      (await _snapshotFile(id)).delete();

  /// Files can target device storage or a provider such as iCloud Drive.
  Future<bool> exportDocument(BackupPayload payload) async {
    final folder =
        await (await getTemporaryDirectory()).createTemp('weibo-backup-');
    final name = 'Weibo-${_newSnapshot().id}.json';
    try {
      final file = await File('${folder.path}/$name')
          .writeAsString(payload.encode(), flush: true);
      return await ChatFiles.export(file, name);
    } finally {
      await folder.delete(recursive: true);
    }
  }

  Future<BackupPayload?> importDocument() async {
    final picked = await ChatFiles.pick(jsonOnly: true);
    if (picked == null) return null;
    try {
      return await _read(picked.file);
    } finally {
      await picked.file.delete();
    }
  }

  static Future<BackupPayload> _read(File file) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in file.openRead()) {
      if (bytes.length + chunk.length > BackupPayload.maximumBytes) {
        throw const FormatException('Backup exceeds size limit');
      }
      bytes.add(chunk);
    }
    return BackupPayload.decode(utf8.decode(bytes.takeBytes()));
  }
}
