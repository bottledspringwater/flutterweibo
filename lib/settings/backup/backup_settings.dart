import '../../detail/composer_preferences.dart';
import '../../detail/detail_action_bar_settings.dart';
import '../../detail/detail_order_settings.dart';
import '../../emoji/emoji_picker_preferences.dart';
import '../../feed/feed_actions_settings.dart';
import '../../feed/feed_refresh_settings.dart';
import '../../feed/ip_location_settings.dart';
import '../../feed/keyword_filters.dart';
import '../../feed/models/post_video_tracks.dart';
import '../../feed/repost_grouping_settings.dart';
import '../../feed/timeline_image_settings.dart';
import '../../feed/video_playback_settings.dart';
import '../../identity/identity_display_settings.dart';
import '../../l10n/app_language.dart';
import '../../messages/notifications/notification_settings.dart';
import '../../navigation/app_theme.dart';
import '../../navigation/home_top_bar_glass_settings.dart';
import '../../navigation/shell/client_shell_preferences.dart';
import '../../navigation/tab_swipe_settings.dart';
import '../../navigation/top_tab_double_tap_settings.dart';
import '../../profile/subscription_store.dart';
import '../../reading/reading_position_settings.dart';
import '../../reading/reading_text_settings.dart';
import '../../search/hot_search_preferences.dart';
import '../../session/web_dark_mode.dart';
import '../../sharing/post_share_poster.dart';
import '../../supertopics/super_topic_preferences.dart';
import '../../ui/app_haptics.dart';
import '../background_blur_settings.dart';
import '../photo_exif_settings.dart';
import 'backup_extended_settings.dart';
import 'backup_payload.dart';

export 'backup_extended_settings.dart' show BackupShellBridge;

enum BackupRestoreFailure { accountChanged, loginRequired, rollbackFailed }

/// Connects the portable schema to the live app settings. The account closure
/// binds a settings visit to its original login and shell.
class BackupSettings {
  BackupSettings({
    required this.subscriptions,
    required this.filters,
    required this.readingText,
    required this.images,
    required this.readBoards,
    required this.writeBoards,
    required this.readPageLimit,
    required this.writePageLimit,
    required this.isCurrent,
    AppTheme? theme,
    AppLanguage? language,
    IdentityDisplaySettings? identity,
    this.shell,
    this.readStorageLimitMb,
    this.writeStorageLimitMb,
    this.notifications,
    this.readChatConversations,
    this.writeChatConversations,
  })  : theme = theme ?? AppTheme.instance,
        language = language ?? AppLanguage.instance,
        identity = identity ?? IdentityDisplaySettings.instance;

  final SubscriptionStore? subscriptions;
  final KeywordFilters filters;
  final ReadingTextSettings readingText;
  final TimelineImageSettings images;
  final BackupBoards Function() readBoards;
  final Future<void> Function(BackupBoards) writeBoards;
  final int Function() readPageLimit;
  final Future<void> Function(int) writePageLimit;
  final bool Function() isCurrent;
  final AppTheme theme;
  final AppLanguage language;
  final IdentityDisplaySettings identity;
  final BackupShellBridge? shell;
  final int Function()? readStorageLimitMb;
  final Future<void> Function(int)? writeStorageLimitMb;
  final NotificationSettings? notifications;
  final Future<BackupChatConversations?> Function()? readChatConversations;
  final Future<void> Function(BackupChatConversations)? writeChatConversations;

  void _checkCurrent() {
    if (!isCurrent()) throw BackupRestoreFailure.accountChanged;
  }

  Future<BackupPayload> capture() async {
    _checkCurrent();
    final store = subscriptions;
    final notificationFuture = notifications?.readBackupPreferences();
    final chatFuture = readChatConversations?.call();
    await Future.wait([
      if (store != null) store.initialize(),
      filters.initialize(),
      readingText.initialize(),
      images.initializePreferences(),
      identity.restore(),
    ]);
    final capturedNotifications = await notificationFuture;
    final capturedChats = await chatFuture;
    _checkCurrent();
    final navOptions = shell?.readNavigationOptions();
    return BackupPayload.capture(
      subscriptions: store == null
          ? null
          : (
              users: {for (final user in store.users) user.id: user.name},
              includeSpecial: store.includeSpecial,
            ),
      filters: (
        words: filters.value,
        accounts: filters.accounts,
        types: filters.types,
        showPlaceholder: filters.showPlaceholder,
      ),
      boards: readBoards(),
      notifications: capturedNotifications,
      chatConversations: capturedChats,
      preferences: (
        theme: theme.mode,
        pureBlack: theme.pureBlack,
        language: language.selection,
        readingText: readingText.value,
        homeGlass: HomeTopBarGlassSettings.enabled.value,
        tabHorizontalSwipe: TabSwipeSettings.enabled.value,
        haptics: AppHaptics.mode.value,
        groupReposts: RepostGroupingSettings.enabled.value,
        readingHome:
            ReadingPositionSettings.enabled(ReadingPositionOption.home).value,
        readingProfile: ReadingPositionSettings.enabled(
                ReadingPositionOption.profileRecording)
            .value,
        readingPrompt:
            ReadingPositionSettings.enabled(ReadingPositionOption.profilePrompt)
                .value,
        imagesWifi: images.enabled(TimelineImageNetwork.wifi),
        imagesMobile: images.enabled(TimelineImageNetwork.mobile),
        squareImage: images.squareSingleImage,
        timelinePages: readPageLimit(),
        autoRefreshOnColdStart:
            FeedRefreshSettings.autoRefreshOnColdStart.value,
        refreshOrder: FeedRefreshSettings.refreshOrder.value,
        showFeedActions: FeedActionsSettings.enabled.value,
        longPressActions: FeedActionsSettings.longPressActions.value,
        showIpLocation: IpLocationSettings.enabled.value,
        showMembership: identity.showMembership,
        topTabDoubleTap: TopTabDoubleTapSettings.mode.value,
        detailActionBarSide: DetailActionBarSettings.side.value,
        autoPlayVideo: VideoPlaybackSettings.autoPlayVideo.value,
        muteVideo: VideoPlaybackSettings.muteVideo.value,
        muteLiveStream: VideoPlaybackSettings.muteLiveStream.value,
        loopVideo: VideoPlaybackSettings.loopVideo.value,
        muteLivePhoto: VideoPlaybackSettings.muteLivePhoto.value,
        videoGestures: VideoPlaybackSettings.gesturesEnabled.value,
        videoBackgroundExit: VideoPlaybackSettings.backgroundExitBehavior.value,
        videoSubtitleMode: VideoPlaybackSettings.subtitleMode.value,
        videoPageExit: VideoPlaybackSettings.pageExitBehavior.value,
        stripPhotoExif: PhotoExifSettings.enabled.value,
        backgroundBlur: BackgroundBlurSettings.enabled.value,
        hideBarsOnScroll:
            navOptions?.contains(NavigationOption.hideBarsOnScroll),
        bannerTapTop: navOptions?.contains(NavigationOption.bannerTop),
        bottomTapTop: navOptions?.contains(NavigationOption.bottomTop),
        bottomDoubleRefresh:
            navOptions?.contains(NavigationOption.bottomRefresh),
        bottomDoubleTapTopOnly:
            navOptions?.contains(NavigationOption.bottomDoubleTapTopOnly),
        searchHotFeed: navOptions?.contains(NavigationOption.searchHotFeed),
        longPressToCompose: shell?.readLongPressToCompose(),
        notificationCategories: shell?.readNotificationCategories(),
        storageLimitMb: readStorageLimitMb?.call(),
        posterOptions: PosterOptionsSettings.current,
        videoPreferredQuality: VideoPlaybackSettings.preferredQuality.value,
        detailCommentOrder: DetailOrderSettings.commentOrder.value,
        detailReplyOrder: DetailOrderSettings.replyOrder.value,
        webDarkMode: WebDarkModeSettings.enabled.value,
        composerOriginalPhotos: ComposerPreferences.originalPhotos.value,
        superTopicSyncToProfile:
            ComposerPreferences.superTopicSyncToProfile.value,
        searchHotBoard: HotSearchPreferences.board.value,
        superTopicsFollowedTab: SuperTopicPreferences.followedTab.value,
        emojiPickerTab: EmojiPickerPreferences.tab.value,
        lastMessagesTab: shell?.readLastMessagesTab(),
      ),
    );
  }

  bool _restoring = false;

  Future<void> restore(BackupPayload input, BackupRestoreMode mode) async {
    if (_restoring) throw StateError('Backup restore in progress');
    _restoring = true;
    try {
      await _restore(input, mode);
    } finally {
      _restoring = false;
    }
  }

  Future<void> _restore(BackupPayload input, BackupRestoreMode mode) async {
    final previous = await capture();
    final store = subscriptions;
    if (input.subscriptions != null && store == null) {
      throw BackupRestoreFailure.loginRequired;
    }
    final next =
        mode == BackupRestoreMode.merge ? previous.merge(input) : input;
    final previousSubscriptions = store?.users;
    final old = previous.preferences, value = next.preferences;
    final completed = <BackupWrite>[];
    Future<void> write(BackupWrite apply, BackupWrite rollback) async {
      _checkCurrent();
      completed.add(rollback);
      await apply();
    }

    try {
      if (next.subscriptions case final selections? when store != null) {
        await write(
          () => store.restoreSelections(selections.users,
              includeSpecial: selections.includeSpecial),
          () => store.restorePreviousSelections(
              previousSubscriptions!, previous.subscriptions!.includeSpecial),
        );
      }
      await write(() => _writeFilters(next.filters),
          () => _writeFilters(previous.filters));
      await write(
          () => writeBoards(next.boards), () => writeBoards(previous.boards));
      await write(() => theme.restoreAppearance(value.theme, value.pureBlack),
          () => theme.restoreAppearance(old.theme, old.pureBlack));
      await write(() => readingText.select(value.readingText),
          () => readingText.select(old.readingText));
      await write(() => HomeTopBarGlassSettings.setEnabled(value.homeGlass),
          () => HomeTopBarGlassSettings.setEnabled(old.homeGlass));
      final nextTabSwipe = value.tabHorizontalSwipe ?? true;
      await write(() => TabSwipeSettings.setEnabled(nextTabSwipe),
          () => TabSwipeSettings.setEnabled(old.tabHorizontalSwipe!));
      await write(() => AppHaptics.setMode(value.haptics),
          () => AppHaptics.setMode(old.haptics));
      await write(() => RepostGroupingSettings.setEnabled(value.groupReposts),
          () => RepostGroupingSettings.setEnabled(old.groupReposts));
      await write(
        () => FeedRefreshSettings.setAutoRefreshOnColdStart(
            value.autoRefreshOnColdStart ?? old.autoRefreshOnColdStart!),
        () => FeedRefreshSettings.setAutoRefreshOnColdStart(
            old.autoRefreshOnColdStart!),
      );
      await write(
        () => FeedRefreshSettings.setRefreshOrder(
            value.refreshOrder ?? FeedRefreshOrder.newestFirst),
        () => FeedRefreshSettings.setRefreshOrder(old.refreshOrder!),
      );
      await write(
        () => FeedActionsSettings.setEnabled(value.showFeedActions ?? true),
        () => FeedActionsSettings.setEnabled(old.showFeedActions!),
      );
      await write(
        () => FeedActionsSettings.setLongPressActions(
            value.longPressActions ?? false),
        () => FeedActionsSettings.setLongPressActions(old.longPressActions!),
      );
      await write(
        () => IpLocationSettings.setEnabled(value.showIpLocation ?? true),
        () => IpLocationSettings.setEnabled(old.showIpLocation!),
      );
      await write(
        () => identity.setShowMembership(value.showMembership ?? true),
        () => identity.setShowMembership(old.showMembership!),
      );
      await write(
        () => TopTabDoubleTapSettings.setMode(
            value.topTabDoubleTap ?? TopTabDoubleTapMode.scrollAndRefresh),
        () => TopTabDoubleTapSettings.setMode(old.topTabDoubleTap!),
      );
      await write(
        () => DetailActionBarSettings.setSide(
            value.detailActionBarSide ?? DetailActionBarSide.right),
        () => DetailActionBarSettings.setSide(old.detailActionBarSide!),
      );
      await write(
        () =>
            VideoPlaybackSettings.setAutoPlayVideo(value.autoPlayVideo ?? true),
        () => VideoPlaybackSettings.setAutoPlayVideo(old.autoPlayVideo!),
      );
      await write(
        () => VideoPlaybackSettings.setMuteVideo(value.muteVideo ?? false),
        () => VideoPlaybackSettings.setMuteVideo(old.muteVideo!),
      );
      await write(
        () => VideoPlaybackSettings.setMuteLiveStream(
            value.muteLiveStream ?? false),
        () => VideoPlaybackSettings.setMuteLiveStream(
            old.muteLiveStream ?? false),
      );
      await write(
        () => VideoPlaybackSettings.setLoopVideo(value.loopVideo ?? false),
        () => VideoPlaybackSettings.setLoopVideo(old.loopVideo!),
      );
      await write(
        () => VideoPlaybackSettings.setMuteLivePhoto(
            value.muteLivePhoto ?? false),
        () => VideoPlaybackSettings.setMuteLivePhoto(old.muteLivePhoto!),
      );
      await write(
        () => VideoPlaybackSettings.setGesturesEnabled(
            value.videoGestures ?? true),
        () => VideoPlaybackSettings.setGesturesEnabled(old.videoGestures!),
      );
      await write(
        () => VideoPlaybackSettings.setBackgroundExitBehavior(
            value.videoBackgroundExit ?? VideoExitBehavior.off),
        () => VideoPlaybackSettings.setBackgroundExitBehavior(
            old.videoBackgroundExit!),
      );
      await write(
        () => VideoPlaybackSettings.setPageExitBehavior(
            value.videoPageExit ?? VideoExitBehavior.off),
        () => VideoPlaybackSettings.setPageExitBehavior(old.videoPageExit!),
      );
      if (old.videoSubtitleMode != null || value.videoSubtitleMode != null) {
        await write(
          () => VideoPlaybackSettings.setSubtitleMode(
              value.videoSubtitleMode ?? VideoSubtitleMode.off),
          () => VideoPlaybackSettings.setSubtitleMode(
              old.videoSubtitleMode ?? VideoSubtitleMode.off),
        );
      }
      await write(
        () => PhotoExifSettings.setEnabled(value.stripPhotoExif ?? false),
        () => PhotoExifSettings.setEnabled(old.stripPhotoExif!),
      );
      await write(
        () => BackgroundBlurSettings.setEnabled(value.backgroundBlur ?? false),
        () => BackgroundBlurSettings.setEnabled(old.backgroundBlur!),
      );
      for (final (option, updated, prior) in [
        (ReadingPositionOption.home, value.readingHome, old.readingHome),
        (
          ReadingPositionOption.profileRecording,
          value.readingProfile,
          old.readingProfile
        ),
        (
          ReadingPositionOption.profilePrompt,
          value.readingPrompt,
          old.readingPrompt
        ),
      ]) {
        await write(() => ReadingPositionSettings.setEnabled(option, updated),
            () => ReadingPositionSettings.setEnabled(option, prior));
      }
      await write(() => _writeImages(value), () => _writeImages(old));
      await write(() => writePageLimit(value.timelinePages),
          () => writePageLimit(old.timelinePages));
      await write(() => language.select(value.language),
          () => language.select(old.language));
      await restoreExtendedBackupSettings(
        write: write,
        next: next,
        previous: previous,
        shell: shell,
        writeStorageLimitMb: writeStorageLimitMb,
        notifications: notifications,
        writeChatConversations: writeChatConversations,
      );
      _checkCurrent();
    } catch (_) {
      var rollbackFailed = false;
      for (final rollback in completed.reversed) {
        try {
          await rollback();
        } catch (_) {
          rollbackFailed = true;
        }
      }
      if (rollbackFailed) throw BackupRestoreFailure.rollbackFailed;
      rethrow;
    }
  }

  Future<void> _writeFilters(BackupFilters data) => filters.restoreLocalRules(
      words: data.words,
      accounts: data.accounts,
      types: data.types,
      showPlaceholder: data.showPlaceholder);

  Future<void> _writeImages(BackupPreferences data) =>
      images.restorePreferences(
          wifi: data.imagesWifi,
          mobile: data.imagesMobile,
          square: data.squareImage);
}
