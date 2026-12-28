import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

/// Persisted selected tab on the SuperTopics directory page.
abstract final class SuperTopicPreferences {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.supertopics.directory_followed';
  static final _followedTab = ValueNotifier<bool>(false);

  static ValueListenable<bool> get followedTab => _followedTab;

  static Future<void> load() async {
    try {
      _followedTab.value = await AppPreferencesStore.instance
              .read(_key, legacy: _storage) ==
          'true';
    } catch (_) {
      _followedTab.value = false;
    }
  }

  static Future<void> setFollowedTab(bool value) async {
    _followedTab.value = value;
    await AppPreferencesStore.instance.write(_key, '$value', legacy: _storage);
  }

  @visibleForTesting
  static void resetForTest({bool followedTab = false}) {
    _followedTab.value = followedTab;
  }
}
