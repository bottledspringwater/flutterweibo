import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';
import 'post_detail_api.dart';

abstract final class DetailOrderSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _commentKey = 'weibo.detail.comment_order';
  static const _replyKey = 'weibo.detail.reply_order';
  static final _commentOrder = ValueNotifier<DetailOrder>(DetailOrder.hot);
  static final _replyOrder = ValueNotifier<DetailOrder>(DetailOrder.hot);

  static ValueListenable<DetailOrder> get commentOrder => _commentOrder;
  static ValueListenable<DetailOrder> get replyOrder => _replyOrder;

  static Future<DetailOrder> _read(String key) async {
    try {
      final raw =
          await AppPreferencesStore.instance.read(key, legacy: _storage);
      return raw == DetailOrder.time.name ? DetailOrder.time : DetailOrder.hot;
    } catch (_) {
      return DetailOrder.hot;
    }
  }

  static Future<void> load() async {
    _commentOrder.value = await _read(_commentKey);
    _replyOrder.value = await _read(_replyKey);
  }

  static Future<void> setCommentOrder(DetailOrder value) async {
    _commentOrder.value = value;
    await AppPreferencesStore.instance
        .write(_commentKey, value.name, legacy: _storage);
  }

  static Future<void> setReplyOrder(DetailOrder value) async {
    _replyOrder.value = value;
    await AppPreferencesStore.instance
        .write(_replyKey, value.name, legacy: _storage);
  }

  @visibleForTesting
  static void resetForTest({
    DetailOrder commentOrder = DetailOrder.hot,
    DetailOrder replyOrder = DetailOrder.hot,
  }) {
    _commentOrder.value = commentOrder;
    _replyOrder.value = replyOrder;
  }
}
