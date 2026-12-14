import 'package:flutter/foundation.dart' show ValueListenable;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

enum AppHapticMode { tiered, all, minimal, off }

abstract final class AppHaptics {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.appearance.haptics';
  static final _enabled = ValueNotifier(true);
  static final _mode = ValueNotifier(AppHapticMode.tiered);
  static Future<void>? _pendingWrite;

  static ValueListenable<bool> get enabled => _enabled;
  static ValueListenable<AppHapticMode> get mode => _mode;

  static void _apply(AppHapticMode value) {
    _mode.value = value;
    _enabled.value = value != AppHapticMode.off;
  }

  static Future<void> load() async {
    try {
      await _pendingWrite?.catchError((Object _) {});
      final saved =
          await AppPreferencesStore.instance.read(_key, legacy: _storage);
      _apply(saved == 'false'
          ? AppHapticMode.off
          : AppHapticMode.values.asNameMap()[saved] ?? AppHapticMode.tiered);
    } catch (_) {
      _apply(AppHapticMode.tiered);
    }
  }

  static Future<void> setEnabled(bool value) =>
      setMode(value ? AppHapticMode.tiered : AppHapticMode.off);

  static Future<void> setMode(AppHapticMode value) {
    Future<void> write() async {
      await AppPreferencesStore.instance
          .write(_key, value.name, legacy: _storage);
      _apply(value);
    }

    final previous = _pendingWrite;
    final operation = previous == null
        ? write()
        : previous.then((_) => write(), onError: (Object _) => write());
    late final Future<void> tracked;
    tracked = operation.whenComplete(() {
      if (identical(_pendingWrite, tracked)) _pendingWrite = null;
    });
    return _pendingWrite = tracked;
  }

  static bool get _full =>
      _mode.value == AppHapticMode.tiered || _mode.value == AppHapticMode.all;

  static Future<void> selection([BuildContext? context]) =>
      _full ? _play(HapticFeedback.selectionClick) : Future.value();

  static Future<void> light([BuildContext? context]) =>
      _full ? _play(HapticFeedback.lightImpact) : Future.value();

  static Future<void> tap([BuildContext? context]) =>
      _mode.value == AppHapticMode.all ? selection(context) : Future.value();

  static Future<void> medium([BuildContext? context]) =>
      _play(HapticFeedback.mediumImpact);

  static Future<void> heavy([BuildContext? context]) =>
      _play(HapticFeedback.heavyImpact);

  static Future<void> _play(Future<void> Function() feedback) async {
    if (_mode.value == AppHapticMode.off) return;
    try {
      await feedback();
    } on PlatformException {
      // Feedback is optional when the platform cannot play it.
    } on MissingPluginException {
      // The platform channel is unavailable.
    }
  }
}
