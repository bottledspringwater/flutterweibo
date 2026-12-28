import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

/// Persisted user preferences for post and supertopic composers.
abstract final class ComposerPreferences {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _originalPhotosKey = 'weibo.composer.original_photos';
  static const _superTopicSyncKey =
      'weibo.composer.super_topic_sync_to_profile';

  static final _originalPhotos = ValueNotifier<bool>(false);
  static final _superTopicSyncToProfile = ValueNotifier<bool>(true);

  static ValueListenable<bool> get originalPhotos => _originalPhotos;
  static ValueListenable<bool> get superTopicSyncToProfile =>
      _superTopicSyncToProfile;

  static Future<void> load() async {
    try {
      _originalPhotos.value = await AppPreferencesStore.instance
              .read(_originalPhotosKey, legacy: _storage) ==
          'true';
    } catch (_) {
      _originalPhotos.value = false;
    }
    try {
      _superTopicSyncToProfile.value = await AppPreferencesStore.instance
              .read(_superTopicSyncKey, legacy: _storage) !=
          'false';
    } catch (_) {
      _superTopicSyncToProfile.value = true;
    }
  }

  static Future<void> setOriginalPhotos(bool value) async {
    _originalPhotos.value = value;
    await AppPreferencesStore.instance
        .write(_originalPhotosKey, '$value', legacy: _storage);
  }

  static Future<void> setSuperTopicSyncToProfile(bool value) async {
    _superTopicSyncToProfile.value = value;
    await AppPreferencesStore.instance
        .write(_superTopicSyncKey, '$value', legacy: _storage);
  }

  @visibleForTesting
  static void resetForTest({
    bool originalPhotos = false,
    bool superTopicSyncToProfile = true,
  }) {
    _originalPhotos.value = originalPhotos;
    _superTopicSyncToProfile.value = superTopicSyncToProfile;
  }
}
