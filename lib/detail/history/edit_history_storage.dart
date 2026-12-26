import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'package:flutterweibo/detail/history/edit_history_entry.dart';
import 'package:flutterweibo/performance/background_work.dart';

const _largeArchiveEntryCount = 48;
const _fileName = 'weibo_edit_history.json';

Object? _decodeJson(String source) => jsonDecode(source);

String _encodeJson(Object? value) => jsonEncode(value);

Future<File?> editHistoryStorageFile() async {
  try {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/$_fileName');
  } catch (_) {
    return null;
  }
}

Future<Object?> readEditHistoryArchiveJson(File file) async {
  final source = await file.readAsString();
  return decodeInBackground<String, Object?>(
    source,
    _decodeJson,
    large: source.length > largeJsonThreshold,
  );
}

bool parseEditHistoryArchiveMap(
  Map decoded, {
  required String ownerKey,
  required Map<String, List<EditHistoryEntry>> archive,
  required Set<String> verified,
  required Map<String, int> recordedEditCount,
}) {
  var dirty = false;
  for (final entry in decoded.entries) {
    final id = '${entry.key}';
    final value = entry.value;
    if (id == ownerKey) continue;
    if (value is Map) {
      final rawEntries = value['entries'];
      final count = value['edit_count'];
      final isVerified = value['verified'] == true;
      if (rawEntries is List) {
        final parsed = rawEntries
            .whereType<Map>()
            .map((m) => EditHistoryEntry.fromJson(
                  m is Map<String, dynamic> ? m : Map<String, dynamic>.from(m),
                ))
            .toList();
        final deduped = mergeEditHistoryEntries(parsed);
        if (deduped.length < 2) {
          dirty = true;
          continue;
        }
        if (deduped.length != parsed.length) dirty = true;
        archive[id] = List<EditHistoryEntry>.unmodifiable(deduped);
        if (isVerified) verified.add(id);
        if (count is int) recordedEditCount[id] = count;
      }
    }
  }
  return dirty;
}

Future<void> writeEditHistoryArchiveJson(
  File file, {
  required String ownerKey,
  required String? owner,
  required Map<String, List<EditHistoryEntry>> archive,
  required Map<String, int> recordedEditCount,
  required Set<String> verified,
}) async {
  final payload = <String, dynamic>{};
  if (owner != null) payload[ownerKey] = owner;
  var entryCount = 0;
  for (final entry in archive.entries) {
    entryCount += entry.value.length;
    payload[entry.key] = {
      'edit_count': recordedEditCount[entry.key] ?? 0,
      'verified': verified.contains(entry.key),
      'entries': [for (final item in entry.value) item.toJson()],
    };
  }
  final temporary = File('${file.path}.tmp');
  final encoded = await decodeInBackground<Object?, String>(
    payload,
    _encodeJson,
    large: entryCount >= _largeArchiveEntryCount,
  );
  await temporary.writeAsString(encoded, flush: true);
  await temporary.rename(file.path);
}
