import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

enum DetailActionBarSide { right, left }

abstract final class DetailActionBarSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.appearance.detail_action_bar_side';
  static final _side = ValueNotifier(DetailActionBarSide.right);
  static Future<void>? _pendingWrite;

  static ValueListenable<DetailActionBarSide> get side => _side;

  static Future<void> load() async {
    try {
      await _pendingWrite?.catchError((Object _) {});
      final saved =
          await AppPreferencesStore.instance.read(_key, legacy: _storage);
      _side.value = DetailActionBarSide.values.asNameMap()[saved] ??
          DetailActionBarSide.right;
    } catch (_) {
      _side.value = DetailActionBarSide.right;
    }
  }

  static Future<void> setSide(DetailActionBarSide side) {
    Future<void> write() async {
      await AppPreferencesStore.instance
          .write(_key, side.name, legacy: _storage);
      _side.value = side;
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
}
