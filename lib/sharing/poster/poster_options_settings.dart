import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../settings/app_preferences_store.dart';
import 'poster_options.dart';

abstract final class PosterOptionsSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.sharing.poster_options';
  static final _options = ValueNotifier<PosterOptions>(defaultPosterOptions);

  static ValueListenable<PosterOptions> get listenable => _options;
  static PosterOptions get current => _options.value;

  static Map<String, Object?> encodeOptions(PosterOptions value) => {
        'background': value.background?.name,
        'stackImages': value.stackImages,
        'showImages': value.showImages,
        'showCounts': value.showCounts,
        'showQr': value.showQr,
        'includeHotComments': value.includeHotComments,
      };

  static PosterOptions? parseOptions(Object? raw) {
    if (raw
        case {
          'background': final name,
          'stackImages': bool stackImages,
          'showImages': bool showImages,
          'showCounts': bool showCounts,
          'showQr': bool showQr,
          'includeHotComments': bool includeHotComments,
        }) {
      PosterBackground? background;
      if (name != null) {
        if (name is! String) return null;
        background = PosterBackground.values.asNameMap()[name];
        if (background == null) return null;
      }
      return (
        background: background,
        stackImages: stackImages,
        showImages: showImages,
        showCounts: showCounts,
        showQr: showQr,
        includeHotComments: includeHotComments,
      );
    }
    return null;
  }

  static Future<void> load() async {
    try {
      final raw =
          await AppPreferencesStore.instance.read(_key, legacy: _storage);
      _options.value = raw == null
          ? defaultPosterOptions
          : parseOptions(jsonDecode(raw)) ?? defaultPosterOptions;
    } catch (_) {
      _options.value = defaultPosterOptions;
    }
  }

  static Future<void> save(PosterOptions value) async {
    _options.value = value;
    await AppPreferencesStore.instance.write(
      _key,
      jsonEncode(encodeOptions(value)),
      legacy: _storage,
    );
  }

  @visibleForTesting
  static void resetForTest([PosterOptions value = defaultPosterOptions]) {
    _options.value = value;
  }
}
