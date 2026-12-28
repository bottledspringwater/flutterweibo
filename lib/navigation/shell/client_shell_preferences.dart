import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../feed/home_boards.dart';
import '../../l10n/ui_text.dart';
import '../../messages/messages_api.dart';
import '../../settings/app_preferences_store.dart';

enum ShellNavigationDestination { messages, account }

class ShellNavigationRequest {
  const ShellNavigationRequest.messages(this.id, {this.messageKind})
      : destination = ShellNavigationDestination.messages;
  const ShellNavigationRequest.account(this.id)
      : destination = ShellNavigationDestination.account,
        messageKind = null;

  final int id;
  final ShellNavigationDestination destination;
  final MessageKind? messageKind;
}

enum ShellPage { home, messages, account, search }

enum NavigationOption {
  hideBarsOnScroll('hide_bars_on_scroll', Copy.hideNavigationWhileScrolling),
  bannerTop('banner_tap_top', Copy.tapTheHeaderToScrollToTop),
  bottomTop('bottom_tap_top', Copy.tapTheCurrentTabToScrollTo),
  bottomRefresh('bottom_double_refresh', Copy.doubleTapTheCurrentTabToRefresh),
  bottomDoubleTapTopOnly(
      'bottom_double_tap_top_only', Copy.tapTheCurrentTabToScrollTo),
  searchHotFeed('search_hot_feed', Copy.showHotSearchFeed);

  const NavigationOption(this.key, this.label);
  bool get enabledByDefault =>
      this != hideBarsOnScroll && this != bottomDoubleTapTopOnly;
  final String key;
  final Copy label;
  String get storageKey => 'weibo.appearance.$key';
}

Set<NavigationOption> get defaultNavigation =>
    NavigationOption.values.where((option) => option.enabledByDefault).toSet();

const defaultBoardKeys = {'latest', 'following', 'recommended'};

final builtInBoardKeys = homeBoards.values.map((board) => board.key).toSet();

/// In-memory appearance preferences loaded before the first shell is mounted.
class ClientShellPreferences {
  ClientShellPreferences._(this._values);

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      storageNamespace: 'weibo_ui',
    ),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const boardPreference = 'weibo.appearance.home_boards';
  static const boardOrderPreference = 'weibo.appearance.home_board_order';
  static const defaultBoardPreference = 'weibo.appearance.home_default_boards';
  static const lastBoardPreference = 'weibo.appearance.home_last_boards';
  static const notificationCategoriesPreference =
      'weibo.appearance.notification_categories';
  static const lastMessagesTabPreference =
      'weibo.appearance.last_messages_tab';
  static const longPressToComposeKey = 'weibo.appearance.long_press_to_compose';
  static const validMessagesTabs = {'direct', 'mentions', 'comments', 'likes'};

  final Map<String, String?> _values;

  /// Reflect queued writes immediately when a shell is recreated.
  void remember(String key, String value) => _values[key] = value;

  void rememberAll(Map<String, String> values) => _values.addAll(values);

  static Future<void> persist(String key, String value) =>
      AppPreferencesStore.instance.write(key, value, legacy: _storage);

  static Future<ClientShellPreferences> load() async {
    final keys = [
      for (final option in NavigationOption.values) option.storageKey,
      longPressToComposeKey,
      boardPreference,
      boardOrderPreference,
      defaultBoardPreference,
      lastBoardPreference,
      notificationCategoriesPreference,
      lastMessagesTabPreference,
    ];
    final entries = await Future.wait(keys.map((key) async {
      try {
        return MapEntry(key,
            await AppPreferencesStore.instance.read(key, legacy: _storage));
      } catch (_) {
        return MapEntry<String, String?>(key, null);
      }
    }));
    return ClientShellPreferences._(Map.fromEntries(entries));
  }

  Set<NavigationOption> get savedNavigation => {
        for (final option in NavigationOption.values)
          if ((_values[option.storageKey] ?? '${option.enabledByDefault}') ==
              'true')
            option,
      };

  bool get longPressToCompose => _values[longPressToComposeKey] == 'true';

  List<String> _readBoardList(String key) {
    try {
      final decoded = jsonDecode(_values[key] ?? '[]');
      if (decoded is List) {
        return decoded
            .whereType<String>()
            .where(isPersistableHomeBoardKey)
            .toSet()
            .toList();
      }
    } on FormatException {
      // Use the built-in catalog when the stored value is malformed.
    }
    return const [];
  }

  Set<String>? get pinnedBoardKeys {
    final saved = _readBoardList(boardPreference).toSet();
    return saved.isEmpty ? null : saved;
  }

  List<String> get boardOrder => _readBoardList(boardOrderPreference);

  Map<String, String> _readOwnerBoards(String preferenceKey) {
    try {
      final decoded = jsonDecode(_values[preferenceKey] ?? '{}');
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries)
            if (entry.key is String &&
                entry.value is String &&
                isPersistableHomeBoardKey(entry.value as String))
              entry.key as String: entry.value as String,
        };
      }
    } on FormatException {
      // Older or malformed preferences preserve the normal landing.
    }
    return {};
  }

  Map<String, String> get defaultHomeBoards =>
      _readOwnerBoards(defaultBoardPreference);

  Map<String, String> get lastHomeBoards =>
      _readOwnerBoards(lastBoardPreference);

  String? get lastMessagesTab {
    final saved = _values[lastMessagesTabPreference];
    return validMessagesTabs.contains(saved) ? saved : null;
  }

  static String encodeMessagesTab(MessageKind? kind) => switch (kind) {
        null => 'direct',
        MessageKind.reposts => 'mentions',
        MessageKind.comments => 'comments',
        MessageKind.likes => 'likes',
      };

  static ({bool showChats, MessageKind kind}) decodeMessagesTab(
    String? raw, {
    required bool hasChats,
  }) =>
      switch (raw) {
        'direct' when hasChats => (
            showChats: true,
            kind: MessageKind.reposts,
          ),
        'comments' => (
            showChats: false,
            kind: MessageKind.comments,
          ),
        'likes' => (
            showChats: false,
            kind: MessageKind.likes,
          ),
        _ => (
            showChats: false,
            kind: MessageKind.reposts,
          ),
      };

  static int? validNotificationCategory(MessageKind kind, Object? raw) {
    if (raw is! int || raw < 0) return null;
    return switch (kind) {
      MessageKind.reposts => raw < MentionCategory.values.length ? raw : null,
      MessageKind.comments => raw < CommentCategory.values.length ? raw : null,
      MessageKind.likes => null,
    };
  }

  static Map<MessageKind, int> _parseNotificationCategories(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final parsed = <MessageKind, int>{};
        for (final kind in const [MessageKind.reposts, MessageKind.comments]) {
          final valid = validNotificationCategory(kind, decoded[kind.name]);
          if (valid != null) parsed[kind] = valid;
        }
        return parsed;
      }
    } on FormatException {
      // Ignore malformed stored filter state and fall back to defaults.
    }
    return {};
  }

  Map<MessageKind, int> get notificationCategories =>
      _parseNotificationCategories(_values[notificationCategoriesPreference]);

  static Future<int> readNotificationCategory(MessageKind kind) async {
    if (kind == MessageKind.likes) return 0;
    try {
      final raw = await AppPreferencesStore.instance
          .read(notificationCategoriesPreference, legacy: _storage);
      return _parseNotificationCategories(raw)[kind] ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<void> writeNotificationCategory(
      MessageKind kind, int category) async {
    if (validNotificationCategory(kind, category) == null) return;
    try {
      final raw = await AppPreferencesStore.instance
          .read(notificationCategoriesPreference, legacy: _storage);
      final map = _parseNotificationCategories(raw);
      map[kind] = category;
      final encoded = jsonEncode({
        for (final entry in map.entries) entry.key.name: entry.value,
      });
      await persist(notificationCategoriesPreference, encoded);
    } catch (_) {
      // Non-critical persistence failure should not disrupt reading.
    }
  }

  bool needsHomeBoardCatalog(String owner) {
    final key = lastHomeBoards[owner] ?? defaultHomeBoards[owner];
    if (key == null || builtInBoardKeys.contains(key)) return false;
    return lastHomeBoards[owner] != null ||
        (pinnedBoardKeys?.contains(key) ?? false);
  }
}
