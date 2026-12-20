import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

enum TopTabDoubleTapMode { scrollAndRefresh, refreshAtTopOnly, scrollOnly, off }

/// Persists the action for double-tapping the selected top navigation tab.
abstract final class TopTabDoubleTapSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.appearance.top_tab_double_tap_top';
  static final _mode = ValueNotifier(TopTabDoubleTapMode.scrollAndRefresh);
  static final _enabled = ValueNotifier(true);
  static Future<void>? _pendingWrite;

  static ValueListenable<bool> get enabled => _enabled;

  static ValueListenable<TopTabDoubleTapMode> get mode => _mode;

  static void _apply(TopTabDoubleTapMode next) {
    _mode.value = next;
    _enabled.value = next != TopTabDoubleTapMode.off;
  }

  static Future<void> load() async {
    try {
      await _pendingWrite?.catchError((Object _) {});
      final raw =
          await AppPreferencesStore.instance.read(_key, legacy: _storage);
      _apply(switch (raw) {
        'refresh_at_top_only' => TopTabDoubleTapMode.refreshAtTopOnly,
        'scroll_only' => TopTabDoubleTapMode.scrollOnly,
        'false' || 'off' => TopTabDoubleTapMode.off,
        _ => TopTabDoubleTapMode.scrollAndRefresh,
      });
    } catch (_) {
      _apply(TopTabDoubleTapMode.scrollAndRefresh);
    }
  }

  static Future<void> setEnabled(bool enabled) => setMode(
      enabled ? TopTabDoubleTapMode.scrollAndRefresh : TopTabDoubleTapMode.off);

  static Future<void> setMode(TopTabDoubleTapMode next) {
    final token = switch (next) {
      TopTabDoubleTapMode.scrollAndRefresh => 'scroll_and_refresh',
      TopTabDoubleTapMode.refreshAtTopOnly => 'refresh_at_top_only',
      TopTabDoubleTapMode.scrollOnly => 'scroll_only',
      TopTabDoubleTapMode.off => 'off',
    };
    Future<void> write() async {
      await AppPreferencesStore.instance.write(_key, token, legacy: _storage);
      _apply(next);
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

  @visibleForTesting
  static void resetForTest({bool enabled = true, TopTabDoubleTapMode? mode}) {
    _apply(mode ??
        (enabled
            ? TopTabDoubleTapMode.scrollAndRefresh
            : TopTabDoubleTapMode.off));
    _pendingWrite = null;
  }
}

Future<void> performTopTabDoubleTap({
  required ScrollController? scroll,
  required FutureOr<void> Function() scrollToTop,
  required Future<void> Function() onRefresh,
  TopTabDoubleTapMode? modeOverride,
}) async {
  final mode = modeOverride ?? TopTabDoubleTapSettings.mode.value;
  if (mode == TopTabDoubleTapMode.off) return;
  if (mode == TopTabDoubleTapMode.scrollOnly) {
    await scrollToTop();
    return;
  }

  final moved = scroll != null &&
      scroll.hasClients &&
      scroll.position.hasContentDimensions &&
      (scroll.position.pixels - scroll.position.minScrollExtent).abs() >= 2.0;
  if (mode == TopTabDoubleTapMode.refreshAtTopOnly) {
    if (moved) {
      await scrollToTop();
    } else {
      await onRefresh();
    }
    return;
  }

  await scrollToTop();
  if (moved) await WidgetsBinding.instance.endOfFrame;
  await onRefresh();
}
