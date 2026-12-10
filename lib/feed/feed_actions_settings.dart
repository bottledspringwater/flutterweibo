import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

/// Global preferences for feed & detail card action buttons.
abstract final class FeedActionsSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.appearance.show_feed_actions';
  static const _longPressRepostCommentKey =
      'weibo.appearance.long_press_repost_comment';
  static const _legacyLongPressFeedLikeKey =
      'weibo.appearance.long_press_feed_like';
  static const _commentReplyButtonOnlyKey =
      'weibo.appearance.comment_reply_button_only';
  static final _enabled = ValueNotifier(true);
  static final _longPressRepostComment = ValueNotifier(false);
  static final _commentReplyButtonOnly = ValueNotifier(false);
  static bool _showedRepostCommentGuardHint = false;
  static bool _showedLikeGuardHint = false;
  static bool _showedCommentReplyGuardHint = false;

  static ValueListenable<bool> get enabled => _enabled;
  static ValueListenable<bool> get longPressActions => _longPressRepostComment;
  static ValueListenable<bool> get longPressRepostComment => longPressActions;
  static ValueListenable<bool> get commentReplyButtonOnly =>
      _commentReplyButtonOnly;
  static bool get showedRepostCommentGuardHint => _showedRepostCommentGuardHint;
  static bool get showedLikeGuardHint => _showedLikeGuardHint;
  static bool get showedCommentReplyGuardHint => _showedCommentReplyGuardHint;

  static void markRepostCommentGuardHintShown() =>
      _showedRepostCommentGuardHint = true;

  static void markLikeGuardHintShown() => _showedLikeGuardHint = true;

  static void markCommentReplyGuardHintShown() =>
      _showedCommentReplyGuardHint = true;

  static Future<void> load() async {
    _showedRepostCommentGuardHint = false;
    _showedLikeGuardHint = false;
    _showedCommentReplyGuardHint = false;
    try {
      _enabled.value =
          await AppPreferencesStore.instance.read(_key, legacy: _storage) !=
              'false';
    } catch (_) {
      _enabled.value = true;
    }
    try {
      final unified = await AppPreferencesStore.instance
          .read(_longPressRepostCommentKey, legacy: _storage);
      final legacyLike = await AppPreferencesStore.instance
          .read(_legacyLongPressFeedLikeKey, legacy: _storage);
      _longPressRepostComment.value =
          unified == 'true' || legacyLike == 'true';
    } catch (_) {
      _longPressRepostComment.value = false;
    }
    try {
      _commentReplyButtonOnly.value = await AppPreferencesStore.instance
              .read(_commentReplyButtonOnlyKey, legacy: _storage) ==
          'true';
    } catch (_) {
      _commentReplyButtonOnly.value = false;
    }
  }

  static Future<void> setEnabled(bool value) async {
    await AppPreferencesStore.instance.write(_key, '$value', legacy: _storage);
    _enabled.value = value;
  }

  static Future<void> setLongPressActions(bool value) async {
    await AppPreferencesStore.instance
        .write(_longPressRepostCommentKey, '$value', legacy: _storage);
    try {
      await AppPreferencesStore.instance
          .delete(_legacyLongPressFeedLikeKey, legacy: _storage);
    } catch (_) {
      // Best-effort cleanup so disabling the unified guard stays off on relaunch.
    }
    _longPressRepostComment.value = value;
  }

  static Future<void> setLongPressRepostComment(bool value) =>
      setLongPressActions(value);

  static Future<void> setCommentReplyButtonOnly(bool value) async {
    await AppPreferencesStore.instance
        .write(_commentReplyButtonOnlyKey, '$value', legacy: _storage);
    _commentReplyButtonOnly.value = value;
  }
}
