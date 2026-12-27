import 'dart:convert';

import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../../detail/detail_action_bar_settings.dart';
import '../../feed/feed_refresh_settings.dart';
import '../../feed/home_boards.dart';
import '../../feed/keyword_filters.dart';
import '../../feed/models/post_video_tracks.dart';
import '../../feed/video_playback_settings.dart';
import '../../navigation/top_tab_double_tap_settings.dart';
import '../../reading/reading_text_settings.dart';
import '../../ui/app_haptics.dart';

enum BackupRestoreMode { merge, overwrite }

typedef BackupSubscriptions = ({
  Map<String, String> users,
  bool includeSpecial,
});

typedef BackupFilters = ({
  List<String> words,
  Map<String, String> accounts,
  Set<ContentFilterType> types,
  bool showPlaceholder,
});

typedef BackupBoards = ({
  List<String> pins,
  List<String> order,
  String? defaultBoard,
});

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
});

/// This schema names every portable field. Login storage, session objects, and
/// remote profile metadata never enter the serialization path.
class BackupPayload {
  const BackupPayload._(
    this.subscriptions,
    this.filters,
    this.boards,
    this.preferences,
  );

  static const schemaVersion = 1;
  static const maximumBytes = 2 * 1024 * 1024;
  static const _maxItems = 2048;
  static final _uid = RegExp(r'^[1-9][0-9]{0,19}$');
  static final _control = RegExp(r'[\x00-\x1f\x7f]');

  final BackupSubscriptions? subscriptions;
  final BackupFilters filters;
  final BackupBoards boards;
  final BackupPreferences preferences;

  factory BackupPayload.capture({
    required BackupSubscriptions? subscriptions,
    required BackupFilters filters,
    required BackupBoards boards,
    required BackupPreferences preferences,
  }) =>
      BackupPayload.fromJson(
        BackupPayload._(subscriptions, filters, boards, preferences).toJson(),
      );

  factory BackupPayload.decode(String text) {
    if (text.length > maximumBytes || utf8.encode(text).length > maximumBytes) {
      throw const FormatException('Backup exceeds size limit');
    }
    return BackupPayload.fromJson(jsonDecode(text));
  }

  factory BackupPayload.fromJson(Object? json) {
    final root = _object(json, const {
      'schemaVersion',
      'subscriptions',
      'filters',
      'boards',
      'preferences',
    });
    if (root['schemaVersion'] is! int ||
        root['schemaVersion'] != schemaVersion) {
      throw const FormatException('Unsupported backup schema');
    }
    final rawSubscriptions = root['subscriptions'];
    BackupSubscriptions? subscriptions;
    if (rawSubscriptions != null) {
      final data = _object(rawSubscriptions, const {'includeSpecial', 'users'});
      final users = <String, String>{};
      for (final item in _list(data['users'], _maxItems)) {
        final user = _object(item, const {'id', 'name'});
        final id = _identifier(user['id']);
        if (users.containsKey(id))
          throw const FormatException('Duplicate subscription');
        users[id] = _text(user['name']);
      }
      subscriptions = (
        users: Map.unmodifiable(users),
        includeSpecial: _boolean(data['includeSpecial']),
      );
    }
    final f = _object(root['filters'],
        const {'words', 'accounts', 'types', 'showPlaceholder'});
    final rawAccounts = f['accounts'];
    if (rawAccounts is! Map || rawAccounts.length > _maxItems) {
      throw const FormatException('Invalid account filters');
    }
    final filters = (
      words: _unique(f['words'], _maxItems, _text),
      accounts: Map<String, String>.unmodifiable({
        for (final entry in rawAccounts.entries)
          _identifier(entry.key): _text(entry.value),
      }),
      types: Set<ContentFilterType>.unmodifiable(_unique(
          f['types'],
          ContentFilterType.values.length,
          (item) => _enum(item, ContentFilterType.values))),
      showPlaceholder: _boolean(f['showPlaceholder']),
    );
    final b = _object(root['boards'], const {'pins', 'order', 'default'});
    final boards = (
      pins: _unique(b['pins'], 256, _board),
      order: _unique(b['order'], 256, _board),
      defaultBoard: b['default'] == null ? null : _board(b['default']),
    );
    if (boards.defaultBoard != null &&
        !boards.pins.contains(boards.defaultBoard)) {
      throw const FormatException('Default board is not pinned');
    }

    final p = _object(root['preferences'], const {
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
    }, optional: const {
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
    });
    final language = p['language'], pages = p['timelinePages'];
    if (language is! String ||
        !const {'system', 'en', 'zh'}.contains(language) ||
        pages is! int ||
        !const {1, 3, 5}.contains(pages)) {
      throw const FormatException('Invalid language or page limit');
    }
    return BackupPayload._(subscriptions, filters, boards, (
      theme: _enum(p['theme'], ThemeMode.values),
      pureBlack: _boolean(p['pureBlack']),
      language: language,
      readingText: _enum(p['readingText'], ReadingTextSize.values),
      homeGlass: _boolean(p['homeGlass']),
      tabHorizontalSwipe: _tabHorizontalSwipe(p),
      haptics: _enum(p['haptics'], AppHapticMode.values),
      groupReposts: _boolean(p['groupReposts']),
      readingHome: _boolean(p['readingHome']),
      readingProfile: _boolean(p['readingProfile']),
      readingPrompt: _boolean(p['readingPrompt']),
      imagesWifi: _boolean(p['imagesWifi']),
      imagesMobile: _boolean(p['imagesMobile']),
      squareImage: _boolean(p['squareImage']),
      timelinePages: pages,
      autoRefreshOnColdStart: _optionalBoolean(p, 'autoRefreshOnColdStart'),
      refreshOrder: _optionalEnum(p, 'refreshOrder', FeedRefreshOrder.values),
      showFeedActions: _optionalBoolean(p, 'showFeedActions'),
      longPressActions: _optionalBoolean(p, 'longPressActions'),
      showIpLocation: _optionalBoolean(p, 'showIpLocation'),
      showMembership: _optionalBoolean(p, 'showMembership'),
      topTabDoubleTap:
          _optionalEnum(p, 'topTabDoubleTap', TopTabDoubleTapMode.values),
      detailActionBarSide:
          _optionalEnum(p, 'detailActionBarSide', DetailActionBarSide.values),
      autoPlayVideo: _optionalBoolean(p, 'autoPlayVideo'),
      muteVideo: _optionalBoolean(p, 'muteVideo'),
      muteLiveStream: _optionalBoolean(p, 'muteLiveStream'),
      loopVideo: _optionalBoolean(p, 'loopVideo'),
      muteLivePhoto: _optionalBoolean(p, 'muteLivePhoto'),
      videoGestures: _optionalBoolean(p, 'videoGestures'),
      videoBackgroundExit:
          _optionalEnum(p, 'videoBackgroundExit', VideoExitBehavior.values),
      videoSubtitleMode:
          _optionalEnum(p, 'videoSubtitleMode', VideoSubtitleMode.values),
      videoPageExit:
          _optionalEnum(p, 'videoPageExit', VideoExitBehavior.values),
      stripPhotoExif: _optionalBoolean(p, 'stripPhotoExif'),
      backgroundBlur: _optionalBoolean(p, 'backgroundBlur'),
    ));
  }

  static bool? _optionalBoolean(Map preferences, String key) =>
      preferences.containsKey(key) ? _boolean(preferences[key]) : null;

  static T? _optionalEnum<T extends Enum>(
          Map preferences, String key, List<T> values) =>
      preferences.containsKey(key) ? _enum(preferences[key], values) : null;

  static bool? _tabHorizontalSwipe(Map preferences) {
    if (preferences.containsKey('tabHorizontalSwipe')) {
      return _boolean(preferences['tabHorizontalSwipe']);
    }
    bool? legacy(String key) =>
        preferences.containsKey(key) ? _boolean(preferences[key]) : null;
    final home = legacy('homeHorizontalSwipe');
    final messages = legacy('messagesHorizontalSwipe');
    final profile = legacy('profileHorizontalSwipe');
    if (home == null && messages == null && profile == null) return null;
    return home != false && messages != false;
  }

  BackupPayload merge(BackupPayload incoming) {
    final local = subscriptions, imported = incoming.subscriptions;
    final lp = preferences, ip = incoming.preferences;
    return BackupPayload.capture(
      subscriptions: imported == null
          ? local
          : (
              users: {...?local?.users, ...imported.users},
              includeSpecial: imported.includeSpecial
            ),
      filters: (
        words: {
          for (final word in [...filters.words, ...incoming.filters.words])
            KeywordFilters.clean(word).toLowerCase(): word,
        }.values.toList(),
        accounts: {...filters.accounts, ...incoming.filters.accounts},
        types: {...filters.types, ...incoming.filters.types},
        showPlaceholder: incoming.filters.showPlaceholder,
      ),
      boards: (
        pins: {...boards.pins, ...incoming.boards.pins}.toList(),
        order: {...boards.order, ...incoming.boards.order}.toList(),
        defaultBoard: incoming.boards.defaultBoard ?? boards.defaultBoard,
      ),
      preferences: (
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
        videoSubtitleMode: ip.videoSubtitleMode ?? lp.videoSubtitleMode,
        videoPageExit: ip.videoPageExit ?? lp.videoPageExit,
        stripPhotoExif: ip.stripPhotoExif ?? lp.stripPhotoExif,
        backgroundBlur: ip.backgroundBlur ?? lp.backgroundBlur,
      ),
    );
  }

  Map<String, Object?> toJson() {
    final subscriptions = this.subscriptions;
    final p = preferences;
    return {
      'schemaVersion': schemaVersion,
      'subscriptions': subscriptions == null
          ? null
          : {
              'includeSpecial': subscriptions.includeSpecial,
              'users': [
                for (final user in subscriptions.users.entries)
                  {'id': user.key, 'name': user.value},
              ],
            },
      'filters': {
        'words': filters.words,
        'accounts': filters.accounts,
        'types': [for (final type in filters.types) type.name],
        'showPlaceholder': filters.showPlaceholder,
      },
      'boards': {
        'pins': boards.pins,
        'order': boards.order,
        'default': boards.defaultBoard
      },
      'preferences': {
        'theme': p.theme.name,
        'pureBlack': p.pureBlack,
        'language': p.language,
        'readingText': p.readingText.name,
        'homeGlass': p.homeGlass,
        if (p.tabHorizontalSwipe case final value?) 'tabHorizontalSwipe': value,
        'haptics': p.haptics.name,
        'groupReposts': p.groupReposts,
        'readingHome': p.readingHome,
        'readingProfile': p.readingProfile,
        'readingPrompt': p.readingPrompt,
        'imagesWifi': p.imagesWifi,
        'imagesMobile': p.imagesMobile,
        'squareImage': p.squareImage,
        'timelinePages': p.timelinePages,
        if (p.autoRefreshOnColdStart case final value?)
          'autoRefreshOnColdStart': value,
        if (p.refreshOrder case final value?) 'refreshOrder': value.name,
        if (p.showFeedActions case final value?) 'showFeedActions': value,
        if (p.longPressActions case final value?) 'longPressActions': value,
        if (p.showIpLocation case final value?) 'showIpLocation': value,
        if (p.showMembership case final value?) 'showMembership': value,
        if (p.topTabDoubleTap case final value?) 'topTabDoubleTap': value.name,
        if (p.detailActionBarSide case final value?)
          'detailActionBarSide': value.name,
        if (p.autoPlayVideo case final value?) 'autoPlayVideo': value,
        if (p.muteVideo case final value?) 'muteVideo': value,
        if (p.muteLiveStream case final value?) 'muteLiveStream': value,
        if (p.loopVideo case final value?) 'loopVideo': value,
        if (p.muteLivePhoto case final value?) 'muteLivePhoto': value,
        if (p.videoGestures case final value?) 'videoGestures': value,
        if (p.videoBackgroundExit case final value?)
          'videoBackgroundExit': value.name,
        if (p.videoSubtitleMode != null)
          'videoSubtitleMode': p.videoSubtitleMode!.name,
        if (p.videoPageExit case final value?) 'videoPageExit': value.name,
        if (p.stripPhotoExif case final value?) 'stripPhotoExif': value,
        if (p.backgroundBlur case final value?) 'backgroundBlur': value,
      },
    };
  }

  String encode() {
    final text = jsonEncode(toJson());
    if (utf8.encode(text).length > maximumBytes) {
      throw const FormatException('Backup exceeds size limit');
    }
    return text;
  }

  static Map _object(Object? value, Set<String> keys,
      {Set<String> optional = const {}}) {
    if (value is! Map ||
        value.keys
            .any((key) => !keys.contains(key) && !optional.contains(key)) ||
        !keys.every(value.containsKey)) {
      throw const FormatException('Unexpected backup fields');
    }
    return value;
  }

  static List _list(Object? value, int limit) {
    if (value is! List || value.length > limit) {
      throw const FormatException('Invalid backup list');
    }
    return value;
  }

  static List<T> _unique<T>(
      Object? value, int limit, T Function(Object?) parse) {
    final items = _list(value, limit);
    final entries = items.map(parse).toSet();
    if (entries.length != items.length)
      throw const FormatException('Duplicate backup entries');
    return List.unmodifiable(entries);
  }

  static String _text(Object? value) {
    if (value is! String ||
        value.trim().isEmpty ||
        value.length > 512 ||
        _control.hasMatch(value)) {
      throw const FormatException('Invalid backup text');
    }
    return value;
  }

  static String _identifier(Object? value) {
    if (value is! String || !_uid.hasMatch(value))
      throw const FormatException('Invalid user ID');
    return value;
  }

  static String _board(Object? value) {
    if (value is! String ||
        value.length > 140 ||
        !isPersistableHomeBoardKey(value)) {
      throw const FormatException('Invalid home board');
    }
    return value;
  }

  static bool _boolean(Object? value) {
    if (value is! bool) throw const FormatException('Invalid backup flag');
    return value;
  }

  static T _enum<T extends Enum>(Object? value, List<T> values) =>
      values.where((entry) => entry.name == value).firstOrNull ??
      (throw const FormatException('Invalid backup setting'));
}
