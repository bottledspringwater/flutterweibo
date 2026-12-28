import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';
import 'hot_search_api.dart';

/// Persisted selected category tab on the hot search discovery page.
abstract final class HotSearchPreferences {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.search.hot_board';
  static final _board = ValueNotifier<HotSearchBoard>(HotSearchBoard.realtime);

  static ValueListenable<HotSearchBoard> get board => _board;

  static Future<void> load() async {
    try {
      final raw =
          await AppPreferencesStore.instance.read(_key, legacy: _storage);
      _board.value = HotSearchBoard.values.asNameMap()[raw] ??
          HotSearchBoard.realtime;
    } catch (_) {
      _board.value = HotSearchBoard.realtime;
    }
  }

  static Future<void> setBoard(HotSearchBoard value) async {
    _board.value = value;
    await AppPreferencesStore.instance
        .write(_key, value.name, legacy: _storage);
  }

  @visibleForTesting
  static void resetForTest({HotSearchBoard board = HotSearchBoard.realtime}) {
    _board.value = board;
  }
}
