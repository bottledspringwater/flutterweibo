import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../performance/background_work.dart';
import 'emoji_catalog.dart';

class EmojiCatalogStore extends ChangeNotifier {
  EmojiCatalogStore({Future<Directory> Function()? supportDirectory})
      : _supportDirectory = supportDirectory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _supportDirectory;
  EmojiCatalog _catalog = EmojiCatalog.empty;
  EmojiCatalog get catalog => _catalog;
  Future<void>? _initializing;
  Future<void> _writes = Future.value();
  File? _cache;
  File? _recentFile;
  List<String> _recentTokens = const [];
  List<String> get recentTokens => _recentTokens;
  static const _recentLimit = 40;
  DateTime? _lastAttempt;
  bool _disposed = false;
  bool _initialized = false;
  bool get initialized => _initialized;

  Future<void> initialize() => _initializing ??= _initialize().whenComplete(() {
        _initialized = true;
        if (!_disposed) notifyListeners();
      });

  Future<void> _initialize() async {
    try {
      final source =
          await rootBundle.loadString('assets/weibo_emoji_baseline.json');
      final bundled = await _decode(source);
      if (bundled != null) _publish(bundled);
    } catch (_) {
      // The content remains readable as text if the bundle cannot be opened.
    }
    if (_disposed) return;
    try {
      final directory = await _supportDirectory();
      if (_disposed) return;
      _recentFile = File('${directory.path}/weibo-emoji-recent-v1.json');
      final file = File('${directory.path}/weibo-emoji-catalog-v1.json');
      _cache = file;
      if (await file.exists() && await file.length() <= 3 * 1024 * 1024) {
        final saved = await _decode(await file.readAsString());
        if (saved != null) _publish(_catalog.restore(saved));
      }
    } catch (_) {
      // An unavailable or damaged cache never replaces the bundled catalogue.
    }
    final recentFile = _recentFile;
    if (_disposed || recentFile == null) return;
    try {
      if (!await recentFile.exists() || await recentFile.length() > 8192)
        return;
      final saved = jsonDecode(await recentFile.readAsString());
      if (_disposed || saved is! List) return;
      _recentTokens = List.unmodifiable(
        saved
            .whereType<String>()
            .where(EmojiCatalog.isToken)
            .toSet()
            .take(_recentLimit),
      );
      notifyListeners();
    } catch (_) {
      // A damaged history starts empty.
    }
  }

  FutureOr<EmojiCatalog?> _decode(String source) => decodeInBackground(
        source,
        EmojiCatalog.decode,
        large: source.length >= largeJsonThreshold,
      );

  Future<void> recordUse(String token) async {
    if (!_initialized) await initialize();
    if (_disposed ||
        _catalog.entries[token]?.visible != true ||
        _recentTokens.firstOrNull == token) return;
    _recentTokens = List.unmodifiable(
      [token, ..._recentTokens.where((item) => item != token)]
          .take(_recentLimit),
    );
    notifyListeners();
    final file = _recentFile;
    if (file != null) await _write(file, () => jsonEncode(_recentTokens));
  }

  void _publish(EmojiCatalog next) {
    if (_disposed || identical(_catalog, next)) return;
    _catalog = next;
    notifyListeners();
  }

  Future<void> observe(Map<String, String> images) async {
    await initialize();
    if (_disposed) return;
    final next = _catalog.learn(images);
    if (identical(next, _catalog)) return;
    _publish(next);
    await _persist();
  }

  Future<void> refreshDesktop(
      Future<Map<String, dynamic>> Function() load) async {
    await initialize();
    if (_disposed) return;
    final now = DateTime.now();
    bool recent(DateTime? then, Duration interval) =>
        then != null && !then.isAfter(now) && now.difference(then) < interval;
    if (recent(_catalog.updatedAt, const Duration(days: 1)) ||
        recent(_lastAttempt, const Duration(minutes: 5))) return;
    _lastAttempt = now;
    try {
      final response = await load();
      if (_disposed) return;
      final updated = _catalog.updateDesktop(response, now);
      if (updated == null) return;
      _publish(updated);
      await _persist();
    } catch (_) {
      // The catalog is optional; a failed refresh does not affect browsing.
    }
  }

  Future<void> _persist() async {
    final file = _cache;
    if (file == null) return;
    await _write(file, () => _catalog.encode());
  }

  Future<void> _write(File file, String Function() contents) async {
    _writes = _writes.then((_) async {
      try {
        await file.parent.create(recursive: true);
        final temporary = File('${file.path}.tmp');
        await temporary.writeAsString(contents());
        await temporary.rename(file.path);
      } catch (_) {
        // Continue with the in-memory catalog when local storage is unavailable.
      }
    });
    await _writes;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
