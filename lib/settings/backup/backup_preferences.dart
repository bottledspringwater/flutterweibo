import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../../detail/detail_action_bar_settings.dart';
import '../../detail/post_detail_api.dart' show DetailOrder;
import '../../emoji/emoji_picker_preferences.dart';
import '../../feed/feed_refresh_settings.dart';
import '../../feed/models/post_video_tracks.dart';
import '../../feed/video_playback_settings.dart';
import '../../messages/chat/chat_conversation_prefs.dart';
import '../../messages/messages_api.dart' show MessageKind;
import '../../messages/notifications/notification_types.dart';
import '../../navigation/shell/client_shell_preferences.dart';
import '../../navigation/top_tab_double_tap_settings.dart';
import '../../reading/reading_store.dart';
import '../../reading/reading_text_settings.dart';
import '../../search/hot_search_api.dart';
import '../../sharing/poster/poster_options.dart';
import '../../ui/app_haptics.dart';

export '../../messages/chat/chat_conversation_prefs.dart'
    show BackupChatConversations;
export '../../messages/notifications/notification_types.dart'
    show BackupNotificationPreferences;

typedef BackupPreferences = ({
  ThemeMode theme,
  bool pureBlack,
  String language,
  ReadingTextSize readingText,
  bool homeGlass,
  bool? tabHorizontalSwipe,
  AppHapticMode haptics,
  bool groupReposts,
  bool readingHome,
  bool readingProfile,
  bool readingPrompt,
  bool imagesWifi,
  bool imagesMobile,
  bool squareImage,
  int timelinePages,
  bool? autoRefreshOnColdStart,
  FeedRefreshOrder? refreshOrder,
  bool? showFeedActions,
  bool? longPressActions,
  bool? showIpLocation,
  bool? showMembership,
  TopTabDoubleTapMode? topTabDoubleTap,
  DetailActionBarSide? detailActionBarSide,
  bool? autoPlayVideo,
  bool? muteVideo,
  bool? muteLiveStream,
  bool? loopVideo,
  bool? muteLivePhoto,
  bool? videoGestures,
  VideoExitBehavior? videoBackgroundExit,
  VideoExitBehavior? videoPageExit,
  VideoSubtitleMode? videoSubtitleMode,
  bool? stripPhotoExif,
  bool? backgroundBlur,
  bool? hideBarsOnScroll,
  bool? bannerTapTop,
  bool? bottomTapTop,
  bool? bottomDoubleRefresh,
  bool? bottomDoubleTapTopOnly,
  bool? searchHotFeed,
  bool? longPressToCompose,
  Map<String, int>? notificationCategories,
  int? storageLimitMb,
  PosterOptions? posterOptions,
  String? videoPreferredQuality,
  DetailOrder? detailCommentOrder,
  DetailOrder? detailReplyOrder,
  bool? webDarkMode,
  bool? composerOriginalPhotos,
  bool? superTopicSyncToProfile,
  HotSearchBoard? searchHotBoard,
  bool? superTopicsFollowedTab,
  EmojiPickerTab? emojiPickerTab,
  String? lastMessagesTab,
});

const backupMaxItems = 2048;
final _validQualityId = RegExp(r'^[a-z0-9_-]{1,32}$');
final _validConversationKey = RegExp(r'^(dm|group):[1-9]\d*$');

Map backupObject(Object? value, Set<String> keys,
    {Set<String> optional = const {}}) {
  if (value is! Map ||
      value.keys
          .any((key) => !keys.contains(key) && !optional.contains(key)) ||
      !keys.every(value.containsKey)) {
    throw const FormatException('Unexpected backup fields');
  }
  return value;
}

List backupList(Object? value, int limit) {
  if (value is! List || value.length > limit) {
    throw const FormatException('Invalid backup list');
  }
  return value;
}

List<T> backupUnique<T>(
    Object? value, int limit, T Function(Object?) parse) {
  final items = backupList(value, limit);
  final entries = items.map(parse).toSet();
  if (entries.length != items.length) {
    throw const FormatException('Duplicate backup entries');
  }
  return List.unmodifiable(entries);
}

bool backupBoolean(Object? value) {
  if (value is! bool) throw const FormatException('Invalid backup flag');
  return value;
}

T backupEnum<T extends Enum>(Object? value, List<T> values) =>
    values.where((entry) => entry.name == value).firstOrNull ??
    (throw const FormatException('Invalid backup setting'));

bool? _optBool(Map prefs, String key) =>
    prefs.containsKey(key) ? backupBoolean(prefs[key]) : null;

T? _optEnum<T extends Enum>(Map prefs, String key, List<T> values) =>
    prefs.containsKey(key) ? backupEnum(prefs[key], values) : null;

bool? _tabHorizontalSwipe(Map preferences) {
  if (preferences.containsKey('tabHorizontalSwipe')) {
    return backupBoolean(preferences['tabHorizontalSwipe']);
  }
  bool? legacy(String key) =>
      preferences.containsKey(key) ? backupBoolean(preferences[key]) : null;
  final home = legacy('homeHorizontalSwipe');
  final messages = legacy('messagesHorizontalSwipe');
  final profile = legacy('profileHorizontalSwipe');
  if (home == null && messages == null && profile == null) return null;
  return home != false && messages != false;
}

PosterOptions? _optPosterOptions(Map prefs) {
  if (!prefs.containsKey('posterOptions')) return null;
  final raw = backupObject(
    prefs['posterOptions'],
    const {
      'stackImages',
      'showImages',
      'showCounts',
      'showQr',
      'includeHotComments',
    },
    optional: const {'background'},
  );
  final bgRaw = raw['background'];
  final bg = bgRaw == null
      ? null
      : backupEnum(bgRaw, PosterBackground.values);
  return (
    background: bg,
    stackImages: backupBoolean(raw['stackImages']),
    showImages: backupBoolean(raw['showImages']),
    showCounts: backupBoolean(raw['showCounts']),
    showQr: backupBoolean(raw['showQr']),
    includeHotComments: backupBoolean(raw['includeHotComments']),
  );
}

String? _optQuality(Map prefs) {
  if (!prefs.containsKey('videoPreferredQuality')) return null;
  final raw = prefs['videoPreferredQuality'];
  if (raw is! String) throw const FormatException('Invalid preferred quality');
  final normalized = raw.trim().toLowerCase();
  if (normalized == 'auto' || !_validQualityId.hasMatch(normalized)) {
    throw const FormatException('Invalid preferred quality');
  }
  return normalized;
}

Map<String, int>? _optNotificationCategories(Map prefs) {
  if (!prefs.containsKey('notificationCategories')) return null;
  final raw = prefs['notificationCategories'];
  if (raw is! Map) {
    throw const FormatException('Invalid notification categories');
  }
  final parsed = <String, int>{};
  for (final entry in raw.entries) {
    final kind = switch (entry.key) {
      'reposts' => MessageKind.reposts,
      'comments' => MessageKind.comments,
      _ => throw const FormatException('Invalid notification category key'),
    };
    if (ClientShellPreferences.validNotificationCategory(kind, entry.value)
        case final value?) {
      parsed[kind.name] = value;
    } else {
      throw const FormatException('Invalid notification category value');
    }
  }
  return Map<String, int>.unmodifiable(parsed);
}

int? _optStorageLimitMb(Map prefs) {
  if (!prefs.containsKey('storageLimitMb')) return null;
  final raw = prefs['storageLimitMb'];
  if (raw is! int || !ReadingStore.storageChoicesMb.contains(raw)) {
    throw const FormatException('Invalid storage limit');
  }
  return raw;
}

String? _optMessagesTab(Map prefs) {
  if (!prefs.containsKey('lastMessagesTab')) return null;
  final raw = prefs['lastMessagesTab'];
  if (raw is! String ||
      !ClientShellPreferences.validMessagesTabs.contains(raw)) {
    throw const FormatException('Invalid messages tab');
  }
  return raw;
}

BackupPreferences parseBackupPreferences(Object? raw) {
  final p = backupObject(
    raw,
    const {
      'theme',
      'pureBlack',
      'language',
      'readingText',
      'homeGlass',
      'haptics',
      'groupReposts',
      'readingHome',
      'readingProfile',
      'readingPrompt',
      'imagesWifi',
      'imagesMobile',
      'squareImage',
      'timelinePages',
    },
    optional: const {
      'tabHorizontalSwipe',
      'homeHorizontalSwipe',
      'messagesHorizontalSwipe',
      'profileHorizontalSwipe',
      'autoRefreshOnColdStart',
      'refreshOrder',
      'showFeedActions',
      'longPressActions',
      'showIpLocation',
      'showMembership',
      'topTabDoubleTap',
      'detailActionBarSide',
      'autoPlayVideo',
      'muteVideo',
      'muteLiveStream',
      'loopVideo',
      'muteLivePhoto',
      'videoGestures',
      'videoBackgroundExit',
      'videoPageExit',
      'videoSubtitleMode',
      'stripPhotoExif',
      'backgroundBlur',
      'hideBarsOnScroll',
      'bannerTapTop',
      'bottomTapTop',
      'bottomDoubleRefresh',
      'bottomDoubleTapTopOnly',
      'searchHotFeed',
      'longPressToCompose',
      'notificationCategories',
      'storageLimitMb',
      'posterOptions',
      'videoPreferredQuality',
      'detailCommentOrder',
      'detailReplyOrder',
      'webDarkMode',
      'composerOriginalPhotos',
      'superTopicSyncToProfile',
      'searchHotBoard',
      'superTopicsFollowedTab',
      'emojiPickerTab',
      'lastMessagesTab',
    },
  );
  final language = p['language'], pages = p['timelinePages'];
  if (language is! String ||
      !const {'system', 'en', 'zh'}.contains(language) ||
      pages is! int ||
      !const {1, 3, 5}.contains(pages)) {
    throw const FormatException('Invalid language or page limit');
  }
  return (
    theme: backupEnum(p['theme'], ThemeMode.values),
    pureBlack: backupBoolean(p['pureBlack']),
    language: language,
    readingText: backupEnum(p['readingText'], ReadingTextSize.values),
    homeGlass: backupBoolean(p['homeGlass']),
    tabHorizontalSwipe: _tabHorizontalSwipe(p),
    haptics: backupEnum(p['haptics'], AppHapticMode.values),
    groupReposts: backupBoolean(p['groupReposts']),
    readingHome: backupBoolean(p['readingHome']),
    readingProfile: backupBoolean(p['readingProfile']),
    readingPrompt: backupBoolean(p['readingPrompt']),
    imagesWifi: backupBoolean(p['imagesWifi']),
    imagesMobile: backupBoolean(p['imagesMobile']),
    squareImage: backupBoolean(p['squareImage']),
    timelinePages: pages,
    autoRefreshOnColdStart: _optBool(p, 'autoRefreshOnColdStart'),
    refreshOrder: _optEnum(p, 'refreshOrder', FeedRefreshOrder.values),
    showFeedActions: _optBool(p, 'showFeedActions'),
    longPressActions: _optBool(p, 'longPressActions'),
    showIpLocation: _optBool(p, 'showIpLocation'),
    showMembership: _optBool(p, 'showMembership'),
    topTabDoubleTap: _optEnum(p, 'topTabDoubleTap', TopTabDoubleTapMode.values),
    detailActionBarSide:
        _optEnum(p, 'detailActionBarSide', DetailActionBarSide.values),
    autoPlayVideo: _optBool(p, 'autoPlayVideo'),
    muteVideo: _optBool(p, 'muteVideo'),
    muteLiveStream: _optBool(p, 'muteLiveStream'),
    loopVideo: _optBool(p, 'loopVideo'),
    muteLivePhoto: _optBool(p, 'muteLivePhoto'),
    videoGestures: _optBool(p, 'videoGestures'),
    videoBackgroundExit:
        _optEnum(p, 'videoBackgroundExit', VideoExitBehavior.values),
    videoPageExit: _optEnum(p, 'videoPageExit', VideoExitBehavior.values),
    videoSubtitleMode:
        _optEnum(p, 'videoSubtitleMode', VideoSubtitleMode.values),
    stripPhotoExif: _optBool(p, 'stripPhotoExif'),
    backgroundBlur: _optBool(p, 'backgroundBlur'),
    hideBarsOnScroll: _optBool(p, 'hideBarsOnScroll'),
    bannerTapTop: _optBool(p, 'bannerTapTop'),
    bottomTapTop: _optBool(p, 'bottomTapTop'),
    bottomDoubleRefresh: _optBool(p, 'bottomDoubleRefresh'),
    bottomDoubleTapTopOnly: _optBool(p, 'bottomDoubleTapTopOnly'),
    searchHotFeed: _optBool(p, 'searchHotFeed'),
    longPressToCompose: _optBool(p, 'longPressToCompose'),
    notificationCategories: _optNotificationCategories(p),
    storageLimitMb: _optStorageLimitMb(p),
    posterOptions: _optPosterOptions(p),
    videoPreferredQuality: _optQuality(p),
    detailCommentOrder: _optEnum(p, 'detailCommentOrder', DetailOrder.values),
    detailReplyOrder: _optEnum(p, 'detailReplyOrder', DetailOrder.values),
    webDarkMode: _optBool(p, 'webDarkMode'),
    composerOriginalPhotos: _optBool(p, 'composerOriginalPhotos'),
    superTopicSyncToProfile: _optBool(p, 'superTopicSyncToProfile'),
    searchHotBoard: _optEnum(p, 'searchHotBoard', HotSearchBoard.values),
    superTopicsFollowedTab: _optBool(p, 'superTopicsFollowedTab'),
    emojiPickerTab: _optEnum(p, 'emojiPickerTab', EmojiPickerTab.values),
    lastMessagesTab: _optMessagesTab(p),
  );
}

BackupPreferences mergeBackupPreferences(
  BackupPreferences lp,
  BackupPreferences ip,
) {
  final categories =
      lp.notificationCategories == null && ip.notificationCategories == null
          ? null
          : Map<String, int>.unmodifiable({
              ...?lp.notificationCategories,
              ...?ip.notificationCategories,
            });
  return (
    theme: ip.theme,
    pureBlack: ip.pureBlack,
    language: ip.language,
    readingText: ip.readingText,
    homeGlass: ip.homeGlass,
    tabHorizontalSwipe: ip.tabHorizontalSwipe ?? lp.tabHorizontalSwipe,
    haptics: ip.haptics,
    groupReposts: ip.groupReposts,
    readingHome: ip.readingHome,
    readingProfile: ip.readingProfile,
    readingPrompt: ip.readingPrompt,
    imagesWifi: ip.imagesWifi,
    imagesMobile: ip.imagesMobile,
    squareImage: ip.squareImage,
    timelinePages: ip.timelinePages,
    autoRefreshOnColdStart:
        ip.autoRefreshOnColdStart ?? lp.autoRefreshOnColdStart,
    refreshOrder: ip.refreshOrder ?? lp.refreshOrder,
    showFeedActions: ip.showFeedActions ?? lp.showFeedActions,
    longPressActions: ip.longPressActions ?? lp.longPressActions,
    showIpLocation: ip.showIpLocation ?? lp.showIpLocation,
    showMembership: ip.showMembership ?? lp.showMembership,
    topTabDoubleTap: ip.topTabDoubleTap ?? lp.topTabDoubleTap,
    detailActionBarSide: ip.detailActionBarSide ?? lp.detailActionBarSide,
    autoPlayVideo: ip.autoPlayVideo ?? lp.autoPlayVideo,
    muteVideo: ip.muteVideo ?? lp.muteVideo,
    muteLiveStream: ip.muteLiveStream ?? lp.muteLiveStream,
    loopVideo: ip.loopVideo ?? lp.loopVideo,
    muteLivePhoto: ip.muteLivePhoto ?? lp.muteLivePhoto,
    videoGestures: ip.videoGestures ?? lp.videoGestures,
    videoBackgroundExit: ip.videoBackgroundExit ?? lp.videoBackgroundExit,
    videoPageExit: ip.videoPageExit ?? lp.videoPageExit,
    videoSubtitleMode: ip.videoSubtitleMode ?? lp.videoSubtitleMode,
    stripPhotoExif: ip.stripPhotoExif ?? lp.stripPhotoExif,
    backgroundBlur: ip.backgroundBlur ?? lp.backgroundBlur,
    hideBarsOnScroll: ip.hideBarsOnScroll ?? lp.hideBarsOnScroll,
    bannerTapTop: ip.bannerTapTop ?? lp.bannerTapTop,
    bottomTapTop: ip.bottomTapTop ?? lp.bottomTapTop,
    bottomDoubleRefresh: ip.bottomDoubleRefresh ?? lp.bottomDoubleRefresh,
    bottomDoubleTapTopOnly:
        ip.bottomDoubleTapTopOnly ?? lp.bottomDoubleTapTopOnly,
    searchHotFeed: ip.searchHotFeed ?? lp.searchHotFeed,
    longPressToCompose: ip.longPressToCompose ?? lp.longPressToCompose,
    notificationCategories: categories,
    storageLimitMb: ip.storageLimitMb ?? lp.storageLimitMb,
    posterOptions: ip.posterOptions ?? lp.posterOptions,
    videoPreferredQuality:
        ip.videoPreferredQuality ?? lp.videoPreferredQuality,
    detailCommentOrder: ip.detailCommentOrder ?? lp.detailCommentOrder,
    detailReplyOrder: ip.detailReplyOrder ?? lp.detailReplyOrder,
    webDarkMode: ip.webDarkMode ?? lp.webDarkMode,
    composerOriginalPhotos:
        ip.composerOriginalPhotos ?? lp.composerOriginalPhotos,
    superTopicSyncToProfile:
        ip.superTopicSyncToProfile ?? lp.superTopicSyncToProfile,
    searchHotBoard: ip.searchHotBoard ?? lp.searchHotBoard,
    superTopicsFollowedTab:
        ip.superTopicsFollowedTab ?? lp.superTopicsFollowedTab,
    emojiPickerTab: ip.emojiPickerTab ?? lp.emojiPickerTab,
    lastMessagesTab: ip.lastMessagesTab ?? lp.lastMessagesTab,
  );
}

Map<String, Object?> encodeBackupPreferences(BackupPreferences p) => {
      'theme': p.theme.name,
      'pureBlack': p.pureBlack,
      'language': p.language,
      'readingText': p.readingText.name,
      'homeGlass': p.homeGlass,
      if (p.tabHorizontalSwipe case final v?) 'tabHorizontalSwipe': v,
      'haptics': p.haptics.name,
      'groupReposts': p.groupReposts,
      'readingHome': p.readingHome,
      'readingProfile': p.readingProfile,
      'readingPrompt': p.readingPrompt,
      'imagesWifi': p.imagesWifi,
      'imagesMobile': p.imagesMobile,
      'squareImage': p.squareImage,
      'timelinePages': p.timelinePages,
      if (p.autoRefreshOnColdStart case final v?) 'autoRefreshOnColdStart': v,
      if (p.refreshOrder case final v?) 'refreshOrder': v.name,
      if (p.showFeedActions case final v?) 'showFeedActions': v,
      if (p.longPressActions case final v?) 'longPressActions': v,
      if (p.showIpLocation case final v?) 'showIpLocation': v,
      if (p.showMembership case final v?) 'showMembership': v,
      if (p.topTabDoubleTap case final v?) 'topTabDoubleTap': v.name,
      if (p.detailActionBarSide case final v?) 'detailActionBarSide': v.name,
      if (p.autoPlayVideo case final v?) 'autoPlayVideo': v,
      if (p.muteVideo case final v?) 'muteVideo': v,
      if (p.muteLiveStream case final v?) 'muteLiveStream': v,
      if (p.loopVideo case final v?) 'loopVideo': v,
      if (p.muteLivePhoto case final v?) 'muteLivePhoto': v,
      if (p.videoGestures case final v?) 'videoGestures': v,
      if (p.videoBackgroundExit case final v?) 'videoBackgroundExit': v.name,
      if (p.videoSubtitleMode case final v?) 'videoSubtitleMode': v.name,
      if (p.videoPageExit case final v?) 'videoPageExit': v.name,
      if (p.stripPhotoExif case final v?) 'stripPhotoExif': v,
      if (p.backgroundBlur case final v?) 'backgroundBlur': v,
      if (p.hideBarsOnScroll case final v?) 'hideBarsOnScroll': v,
      if (p.bannerTapTop case final v?) 'bannerTapTop': v,
      if (p.bottomTapTop case final v?) 'bottomTapTop': v,
      if (p.bottomDoubleRefresh case final v?) 'bottomDoubleRefresh': v,
      if (p.bottomDoubleTapTopOnly case final v?) 'bottomDoubleTapTopOnly': v,
      if (p.searchHotFeed case final v?) 'searchHotFeed': v,
      if (p.longPressToCompose case final v?) 'longPressToCompose': v,
      if (p.notificationCategories case final v?) 'notificationCategories': v,
      if (p.storageLimitMb case final v?) 'storageLimitMb': v,
      if (p.posterOptions case final v?)
        'posterOptions': {
          if (v.background case final bg?) 'background': bg.name,
          'stackImages': v.stackImages,
          'showImages': v.showImages,
          'showCounts': v.showCounts,
          'showQr': v.showQr,
          'includeHotComments': v.includeHotComments,
        },
      if (p.videoPreferredQuality case final v?) 'videoPreferredQuality': v,
      if (p.detailCommentOrder case final v?) 'detailCommentOrder': v.name,
      if (p.detailReplyOrder case final v?) 'detailReplyOrder': v.name,
      if (p.webDarkMode case final v?) 'webDarkMode': v,
      if (p.composerOriginalPhotos case final v?) 'composerOriginalPhotos': v,
      if (p.superTopicSyncToProfile case final v?)
        'superTopicSyncToProfile': v,
      if (p.searchHotBoard case final v?) 'searchHotBoard': v.name,
      if (p.superTopicsFollowedTab case final v?) 'superTopicsFollowedTab': v,
      if (p.emojiPickerTab case final v?) 'emojiPickerTab': v.name,
      if (p.lastMessagesTab case final v?) 'lastMessagesTab': v,
    };

BackupNotificationPreferences? parseBackupNotifications(Object? value) {
  if (value == null) return null;
  final m = backupObject(value, const {
    'enabled',
    'inAppBadges',
    'mutedChatBadge',
    'kinds',
    'wifiOnly',
    'keepAlive',
    'hideDetails',
    'quietHours',
  });
  return (
    enabled: backupBoolean(m['enabled']),
    inAppBadges: backupBoolean(m['inAppBadges']),
    mutedChatBadge:
        backupEnum(m['mutedChatBadge'], MutedChatBadgeStyle.values),
    kinds: Set<NotificationKind>.unmodifiable(backupUnique(
      m['kinds'],
      NotificationKind.values.length,
      (item) => backupEnum(item, NotificationKind.values),
    )),
    wifiOnly: backupBoolean(m['wifiOnly']),
    keepAlive: backupBoolean(m['keepAlive']),
    hideDetails: backupBoolean(m['hideDetails']),
    quietHours: backupBoolean(m['quietHours']),
  );
}

Map<String, Object?> encodeBackupNotifications(
  BackupNotificationPreferences value,
) =>
    {
      'enabled': value.enabled,
      'inAppBadges': value.inAppBadges,
      'mutedChatBadge': value.mutedChatBadge.name,
      'kinds': [
        for (final kind in NotificationKind.values)
          if (value.kinds.contains(kind)) kind.name,
      ],
      'wifiOnly': value.wifiOnly,
      'keepAlive': value.keepAlive,
      'hideDetails': value.hideDetails,
      'quietHours': value.quietHours,
    };

BackupChatConversations? parseBackupChatConversations(Object? value) {
  if (value == null) return null;
  final m = backupObject(value, const {'pinnedAtMs', 'mutedKeys'});
  final rawPinned = m['pinnedAtMs'];
  if (rawPinned is! Map || rawPinned.length > backupMaxItems) {
    throw const FormatException('Invalid chat pins');
  }
  final pinned = <String, int>{};
  for (final entry in rawPinned.entries) {
    if (entry.key is! String ||
        !_validConversationKey.hasMatch(entry.key as String) ||
        entry.value is! int ||
        (entry.value as int) < 0) {
      throw const FormatException('Invalid chat pin entry');
    }
    pinned[entry.key as String] = entry.value as int;
  }
  final muted = backupUnique<String>(m['mutedKeys'], backupMaxItems, (item) {
    if (item is! String || !_validConversationKey.hasMatch(item)) {
      throw const FormatException('Invalid muted chat key');
    }
    return item;
  }).toSet();
  return (
    pinnedAtMs: Map<String, int>.unmodifiable(pinned),
    mutedKeys: Set<String>.unmodifiable(muted),
  );
}

Map<String, Object?> encodeBackupChatConversations(
  BackupChatConversations value,
) =>
    {
      'pinnedAtMs': value.pinnedAtMs,
      'mutedKeys': value.mutedKeys.toList()..sort(),
    };
