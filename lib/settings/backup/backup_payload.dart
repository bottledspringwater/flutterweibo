import 'dart:convert';

import '../../feed/home_boards.dart';
import '../../feed/keyword_filters.dart';
import 'backup_preferences.dart';

export 'backup_preferences.dart';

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

/// This schema names every portable field. Login storage, session objects, and
/// remote profile metadata never enter the serialization path.
class BackupPayload {
  const BackupPayload._(
    this.subscriptions,
    this.filters,
    this.boards,
    this.preferences, {
    this.notifications,
    this.chatConversations,
  });

  static const schemaVersion = 1;
  static const maximumBytes = 2 * 1024 * 1024;
  static final _uid = RegExp(r'^[1-9][0-9]{0,19}$');
  static final _control = RegExp(r'[\x00-\x1f\x7f]');

  final BackupSubscriptions? subscriptions;
  final BackupFilters filters;
  final BackupBoards boards;
  final BackupPreferences preferences;
  final BackupNotificationPreferences? notifications;
  final BackupChatConversations? chatConversations;

  factory BackupPayload.capture({
    required BackupSubscriptions? subscriptions,
    required BackupFilters filters,
    required BackupBoards boards,
    required BackupPreferences preferences,
    BackupNotificationPreferences? notifications,
    BackupChatConversations? chatConversations,
  }) =>
      BackupPayload.fromJson(
        BackupPayload._(
          subscriptions,
          filters,
          boards,
          preferences,
          notifications: notifications,
          chatConversations: chatConversations,
        ).toJson(),
      );

  factory BackupPayload.decode(String text) {
    if (text.length > maximumBytes || utf8.encode(text).length > maximumBytes) {
      throw const FormatException('Backup exceeds size limit');
    }
    return BackupPayload.fromJson(jsonDecode(text));
  }

  factory BackupPayload.fromJson(Object? json) {
    final root = backupObject(
      json,
      const {
        'schemaVersion',
        'subscriptions',
        'filters',
        'boards',
        'preferences',
      },
      optional: const {'notifications', 'chatConversations'},
    );
    if (root['schemaVersion'] is! int ||
        root['schemaVersion'] != schemaVersion) {
      throw const FormatException('Unsupported backup schema');
    }
    final rawSubscriptions = root['subscriptions'];
    BackupSubscriptions? subscriptions;
    if (rawSubscriptions != null) {
      final data =
          backupObject(rawSubscriptions, const {'includeSpecial', 'users'});
      final users = <String, String>{};
      for (final item in backupList(data['users'], backupMaxItems)) {
        final user = backupObject(item, const {'id', 'name'});
        final id = _identifier(user['id']);
        if (users.containsKey(id)) {
          throw const FormatException('Duplicate subscription');
        }
        users[id] = _text(user['name']);
      }
      subscriptions = (
        users: Map.unmodifiable(users),
        includeSpecial: backupBoolean(data['includeSpecial']),
      );
    }
    final f = backupObject(
        root['filters'], const {'words', 'accounts', 'types', 'showPlaceholder'});
    final rawAccounts = f['accounts'];
    if (rawAccounts is! Map || rawAccounts.length > backupMaxItems) {
      throw const FormatException('Invalid account filters');
    }
    final filters = (
      words: backupUnique(f['words'], backupMaxItems, _text),
      accounts: Map<String, String>.unmodifiable({
        for (final entry in rawAccounts.entries)
          _identifier(entry.key): _text(entry.value),
      }),
      types: Set<ContentFilterType>.unmodifiable(backupUnique(
          f['types'],
          ContentFilterType.values.length,
          (item) => backupEnum(item, ContentFilterType.values))),
      showPlaceholder: backupBoolean(f['showPlaceholder']),
    );
    final b = backupObject(root['boards'], const {'pins', 'order', 'default'});
    final boards = (
      pins: backupUnique(b['pins'], 256, _board),
      order: backupUnique(b['order'], 256, _board),
      defaultBoard: b['default'] == null ? null : _board(b['default']),
    );
    if (boards.defaultBoard != null &&
        !boards.pins.contains(boards.defaultBoard)) {
      throw const FormatException('Default board is not pinned');
    }
    final preferences = parseBackupPreferences(root['preferences']);
    final notifications = root.containsKey('notifications')
        ? parseBackupNotifications(root['notifications'])
        : null;
    final chatConversations = root.containsKey('chatConversations')
        ? parseBackupChatConversations(root['chatConversations'])
        : null;
    return BackupPayload._(
      subscriptions,
      filters,
      boards,
      preferences,
      notifications: notifications,
      chatConversations: chatConversations,
    );
  }

  BackupPayload merge(BackupPayload incoming) {
    final local = subscriptions, imported = incoming.subscriptions;
    final lc = chatConversations, ic = incoming.chatConversations;
    final mergedChats = lc == null && ic == null
        ? null
        : (
            pinnedAtMs: Map<String, int>.unmodifiable({
              ...?lc?.pinnedAtMs,
              ...?ic?.pinnedAtMs,
            }),
            mutedKeys: Set<String>.unmodifiable({
              ...?lc?.mutedKeys,
              ...?ic?.mutedKeys,
            }),
          );
    return BackupPayload.capture(
      subscriptions: imported == null
          ? local
          : (
              users: {...?local?.users, ...imported.users},
              includeSpecial: imported.includeSpecial,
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
      preferences: mergeBackupPreferences(preferences, incoming.preferences),
      notifications: incoming.notifications ?? notifications,
      chatConversations: mergedChats,
    );
  }

  Map<String, Object?> toJson() {
    final subscriptions = this.subscriptions;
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
        'default': boards.defaultBoard,
      },
      'preferences': encodeBackupPreferences(preferences),
      if (notifications case final value?)
        'notifications': encodeBackupNotifications(value),
      if (chatConversations case final value?)
        'chatConversations': encodeBackupChatConversations(value),
    };
  }

  String encode() {
    final text = jsonEncode(toJson());
    if (utf8.encode(text).length > maximumBytes) {
      throw const FormatException('Backup exceeds size limit');
    }
    return text;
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
    if (value is! String || !_uid.hasMatch(value)) {
      throw const FormatException('Invalid user ID');
    }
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
}
