import '../../detail/composer_preferences.dart';
import '../../detail/detail_order_settings.dart';
import '../../detail/post_detail_api.dart' show DetailOrder;
import '../../emoji/emoji_picker_preferences.dart';
import '../../feed/video_playback_settings.dart';
import '../../messages/notifications/notification_settings.dart';
import '../../navigation/shell/client_shell_preferences.dart';
import '../../search/hot_search_api.dart';
import '../../search/hot_search_preferences.dart';
import '../../session/web_dark_mode.dart';
import '../../sharing/post_share_poster.dart';
import '../../supertopics/super_topic_preferences.dart';
import 'backup_payload.dart';

typedef BackupWrite = Future<void> Function();

class BackupShellBridge {
  const BackupShellBridge({
    required this.readNavigationOptions,
    required this.writeNavigationOptions,
    required this.readLongPressToCompose,
    required this.writeLongPressToCompose,
    required this.readNotificationCategories,
    required this.writeNotificationCategories,
    required this.readLastMessagesTab,
    required this.writeLastMessagesTab,
  });

  final Set<NavigationOption> Function() readNavigationOptions;
  final Future<void> Function(Set<NavigationOption>) writeNavigationOptions;
  final bool Function() readLongPressToCompose;
  final Future<void> Function(bool) writeLongPressToCompose;
  final Map<String, int> Function() readNotificationCategories;
  final Future<void> Function(Map<String, int>) writeNotificationCategories;
  final String? Function() readLastMessagesTab;
  final Future<void> Function(String?) writeLastMessagesTab;
}

Set<NavigationOption> _resolveNextNavigationOptions(
  BackupPreferences value,
  BackupPreferences old,
) {
  bool enabledFor(NavigationOption option) {
    final flag = switch (option) {
      NavigationOption.hideBarsOnScroll =>
        value.hideBarsOnScroll ?? old.hideBarsOnScroll,
      NavigationOption.bannerTop => value.bannerTapTop ?? old.bannerTapTop,
      NavigationOption.bottomTop => value.bottomTapTop ?? old.bottomTapTop,
      NavigationOption.bottomRefresh =>
        value.bottomDoubleRefresh ?? old.bottomDoubleRefresh,
      NavigationOption.bottomDoubleTapTopOnly =>
        value.bottomDoubleTapTopOnly ?? old.bottomDoubleTapTopOnly,
      NavigationOption.searchHotFeed =>
        value.searchHotFeed ?? old.searchHotFeed,
    };
    return flag ?? option.enabledByDefault;
  }

  return {
    for (final option in NavigationOption.values)
      if (enabledFor(option)) option,
  };
}

Future<void> restoreExtendedBackupSettings({
  required Future<void> Function(BackupWrite apply, BackupWrite rollback) write,
  required BackupPayload next,
  required BackupPayload previous,
  required BackupShellBridge? shell,
  required Future<void> Function(int)? writeStorageLimitMb,
  required NotificationSettings? notifications,
  required Future<void> Function(BackupChatConversations)?
      writeChatConversations,
}) async {
  final value = next.preferences, old = previous.preferences;

  await write(
    () => PosterOptionsSettings.save(
        value.posterOptions ?? defaultPosterOptions),
    () =>
        PosterOptionsSettings.save(old.posterOptions ?? defaultPosterOptions),
  );
  await write(
    () => VideoPlaybackSettings.setPreferredQuality(value.videoPreferredQuality),
    () => VideoPlaybackSettings.setPreferredQuality(old.videoPreferredQuality),
  );
  await write(
    () => DetailOrderSettings.setCommentOrder(
        value.detailCommentOrder ?? DetailOrder.hot),
    () => DetailOrderSettings.setCommentOrder(
        old.detailCommentOrder ?? DetailOrder.hot),
  );
  await write(
    () => DetailOrderSettings.setReplyOrder(
        value.detailReplyOrder ?? DetailOrder.hot),
    () => DetailOrderSettings.setReplyOrder(
        old.detailReplyOrder ?? DetailOrder.hot),
  );
  await write(
    () => WebDarkModeSettings.setEnabled(value.webDarkMode ?? true),
    () => WebDarkModeSettings.setEnabled(old.webDarkMode ?? true),
  );
  await write(
    () => ComposerPreferences.setOriginalPhotos(
        value.composerOriginalPhotos ?? false),
    () => ComposerPreferences.setOriginalPhotos(
        old.composerOriginalPhotos ?? false),
  );
  await write(
    () => ComposerPreferences.setSuperTopicSyncToProfile(
        value.superTopicSyncToProfile ?? true),
    () => ComposerPreferences.setSuperTopicSyncToProfile(
        old.superTopicSyncToProfile ?? true),
  );
  await write(
    () => HotSearchPreferences.setBoard(
        value.searchHotBoard ?? HotSearchBoard.realtime),
    () => HotSearchPreferences.setBoard(
        old.searchHotBoard ?? HotSearchBoard.realtime),
  );
  await write(
    () => SuperTopicPreferences.setFollowedTab(
        value.superTopicsFollowedTab ?? false),
    () =>
        SuperTopicPreferences.setFollowedTab(old.superTopicsFollowedTab ?? false),
  );
  await write(
    () => EmojiPickerPreferences.setTab(value.emojiPickerTab),
    () => EmojiPickerPreferences.setTab(old.emojiPickerTab),
  );

  if (shell != null) {
    final oldNav = _resolveNextNavigationOptions(old, old);
    final nextNav = _resolveNextNavigationOptions(value, old);
    await write(
      () => shell.writeNavigationOptions(nextNav),
      () => shell.writeNavigationOptions(oldNav),
    );
    await write(
      () => shell.writeLongPressToCompose(
          value.longPressToCompose ?? old.longPressToCompose ?? false),
      () => shell.writeLongPressToCompose(old.longPressToCompose ?? false),
    );
    if (value.notificationCategories case final cats?) {
      await write(
        () => shell.writeNotificationCategories(cats),
        () => shell.writeNotificationCategories(
            old.notificationCategories ?? const {}),
      );
    }
    if (value.lastMessagesTab case final tab?) {
      await write(
        () => shell.writeLastMessagesTab(tab),
        () => shell.writeLastMessagesTab(old.lastMessagesTab),
      );
    }
  }

  if (writeStorageLimitMb != null) {
    if (value.storageLimitMb case final limit?) {
      await write(
        () => writeStorageLimitMb(limit),
        () => writeStorageLimitMb(old.storageLimitMb!),
      );
    }
  }
  if (notifications != null) {
    if (next.notifications case final restored?) {
      await write(
        () => notifications.restoreBackupPreferences(restored),
        () => notifications.restoreBackupPreferences(previous.notifications!),
      );
    }
  }
  if (writeChatConversations != null) {
    if (next.chatConversations case final chats?) {
      await write(
        () => writeChatConversations(chats),
        () => writeChatConversations(
          previous.chatConversations ??
              (pinnedAtMs: const {}, mutedKeys: const {}),
        ),
      );
    }
  }
}
