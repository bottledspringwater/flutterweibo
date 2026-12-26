import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import '../performance/background_work.dart';
import '../performance/fast_patterns.dart';
import '../settings/app_preferences_store.dart';
import 'weibo_official_settings.dart';

final _scopeSeparators = RegExp(r'[、，,；;／/\s]+');

String? _displayText(Object? raw) {
  if (raw is! String) return null;
  final text = plainText(raw).trim();
  return text.isEmpty ? null : text;
}

DateTime? _date(Object? raw) {
  if (raw is! String && raw is! int) return null;
  final text = '$raw';
  final epoch = int.tryParse(text);
  if (epoch == null) return DateTime.tryParse(text)?.toUtc();
  if (epoch <= 0 || (text.length != 10 && text.length != 13)) return null;
  return DateTime.fromMillisecondsSinceEpoch(
      text.length == 10 ? epoch * 1000 : epoch,
      isUtc: true);
}

String? _postId(Object? raw) {
  final id = '$raw';
  return isPositiveNumericId(id) ? id : null;
}

class OfficialBlockedWord {
  const OfficialBlockedWord({
    required this.text,
    required this.inFeed,
    required this.interaction,
    required this.expiresAt,
  });

  final String text;
  final bool inFeed, interaction;
  final DateTime? expiresAt;

  bool appliesToFeed(DateTime now) =>
      inFeed && (expiresAt?.isAfter(now) ?? false);

  static OfficialBlockedWord? fromCard(Object? raw) {
    final card = asMap(raw);
    final text = _displayText(card['title_sub']);
    if (text == null) return null;
    final scopes = (_displayText(card['desc']) ?? '').split(_scopeSeparators);
    // The saved web client uses the labels below and separate status/comment
    // switches. The audit did not capture a non-empty live word response.
    final inFeed = weiboFlag(card['status']) ??
        scopes.any(const {'微博', '微博中', '微博中屏蔽', '在微博中屏蔽'}.contains);
    final interaction = weiboFlag(card['comment']) ??
        scopes.any(const {'互动', '互动中', '互动中屏蔽', '在互动中屏蔽'}.contains);
    final addedAt = _date(card['created_at']);
    final end = _date(card['expires_at']) ?? _date(card['expire_at']);
    return OfficialBlockedWord(
      text: text,
      inFeed: inFeed,
      interaction: interaction,
      expiresAt:
          end ?? (inFeed ? addedAt?.add(const Duration(days: 30)) : null),
    );
  }

  Map<String, Object?> toJson() => {
        'text': text,
        'inFeed': inFeed,
        'interaction': interaction,
        'expiresAt': expiresAt?.toIso8601String(),
      };
}

typedef OfficialBlockedPost = ({String? author, String? summary});

class OfficialFilterSnapshot {
  OfficialFilterSnapshot({
    required Iterable<OfficialBlockedWord> words,
    required Map<String, OfficialBlockedPost> posts,
    required Iterable<String?> assistants,
    required this.moreAssistants,
    required this.partialPosts,
  })  : words = List.unmodifiable(words),
        posts = Map.unmodifiable(posts),
        assistants = List.unmodifiable(assistants);

  final List<OfficialBlockedWord> words;
  final Map<String, OfficialBlockedPost> posts;
  final List<String?> assistants;
  final bool moreAssistants, partialPosts;

  Map<String, Object?> toJson() => {
        'words': words.map((word) => word.toJson()).toList(),
        'posts': posts.map((id, post) =>
            MapEntry(id, {'author': post.author, 'summary': post.summary})),
        'assistants': assistants,
        'moreAssistants': moreAssistants,
        'partialPosts': partialPosts,
      };

  factory OfficialFilterSnapshot.fromJson(Map<String, dynamic> json) {
    final words = (json['words'] as List).map(asMap);
    final posts = asMap(json['posts']);
    final assistants = json['assistants'] as List;
    String? savedText(Object? value) =>
        value is String && value.isNotEmpty ? value : null;
    return OfficialFilterSnapshot(
      words: [
        for (final word in words)
          if (savedText(word['text']) case final String text)
            OfficialBlockedWord(
              text: text,
              inFeed: word['inFeed'] == true,
              interaction: word['interaction'] == true,
              expiresAt: _date(word['expiresAt']),
            ),
      ],
      posts: {
        for (final entry in posts.entries)
          if (_postId(entry.key) != null)
            entry.key: (
              author: savedText(asMap(entry.value)['author']),
              summary: savedText(asMap(entry.value)['summary']),
            ),
      },
      assistants: assistants.map(savedText),
      moreAssistants: json['moreAssistants'] == true,
      partialPosts: json['partialPosts'] == true,
    );
  }
}

class WeiboOfficialFilters extends ChangeNotifier {
  WeiboOfficialFilters({
    required this.owner,
    required this.hasDesktopCredential,
    required this.getJson,
    DateTime Function()? now,
    Future<String?> Function(String uid)? readCache,
    Future<void> Function(String uid, String value)? writeCache,
    Future<void> Function(String uid)? deleteCache,
  })  : now = now ?? DateTime.now,
        _readCache = readCache ??
            ((uid) =>
                AppPreferencesStore.instance.read(_key(uid), legacy: _storage)),
        _writeCache = writeCache ??
            ((uid, value) => AppPreferencesStore.instance
                .write(_key(uid), value, legacy: _storage)),
        _deleteCache = deleteCache ??
            ((uid) => AppPreferencesStore.instance
                .delete(_key(uid), legacy: _storage));

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );
  static String _key(String uid) => 'settings.official_filters.v1.$uid';
  static const _maxPostPages = 5;
  static const syncTtl = Duration(hours: 72);
  static const _failureCooldown = Duration(minutes: 10);

  final OfficialSettingsOwner? Function() owner;
  final bool Function() hasDesktopCredential;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final DateTime Function() now;
  final Future<String?> Function(String) _readCache;
  final Future<void> Function(String, String) _writeCache;
  final Future<void> Function(String) _deleteCache;

  OfficialSettingsOwner? _owner;
  OfficialFilterSnapshot? _snapshot;
  DateTime? _syncedAt;
  DateTime? _lastFailure;
  Future<void> _cacheWrites = Future.value();
  Timer? _expiry;
  int _revision = 0;
  bool _loading = false, _failed = false, _disposed = false;
  bool _awaitingDesktopCredential = false;

  int _ruleRevision = 0;
  int get ruleRevision => _ruleRevision;
  bool get available => !_disposed && owner() != null;
  OfficialFilterSnapshot? get snapshot =>
      !_disposed && owner() == _owner ? _snapshot : null;
  bool get loading => owner() == _owner && _loading;
  bool get failed => owner() == _owner && _failed;

  void accountChanged() {
    final next = owner();
    if (_disposed || next == _owner) return;
    _owner = next;
    _revision++;
    _expiry?.cancel();
    _snapshot = null;
    _syncedAt = null;
    _lastFailure = null;
    _ruleRevision++;
    _loading = _failed = _awaitingDesktopCredential = false;
    notifyListeners();
  }

  Future<void> _queueCache(Future<void> Function() operation) {
    final result = _cacheWrites.then((_) => operation());
    _cacheWrites = result.catchError((Object _) {});
    return result;
  }

  Future<void> clearCache(String uid) {
    if (_owner?.$1 == uid && !_disposed) {
      _revision++;
      _expiry?.cancel();
      _snapshot = null;
      _syncedAt = null;
      _lastFailure = null;
      _ruleRevision++;
      _loading = _failed = _awaitingDesktopCredential = false;
      notifyListeners();
    }
    return _queueCache(() => _deleteCache(uid));
  }

  void _publish(OfficialFilterSnapshot result) {
    _snapshot = result;
    _ruleRevision++;
    _scheduleExpiry();
    notifyListeners();
  }

  void _scheduleExpiry() {
    _expiry?.cancel();
    final time = now();
    DateTime? next;
    for (final word in snapshot?.words ?? const <OfficialBlockedWord>[]) {
      if (!word.appliesToFeed(time)) continue;
      final end = word.expiresAt!;
      if (next == null || end.isBefore(next)) next = end;
    }
    if (next == null) return;
    _expiry = Timer(next.difference(time), () {
      _scheduleExpiry();
      _ruleRevision++;
      notifyListeners();
    });
  }

  Future<bool> _loadCached(
    OfficialSettingsOwner account,
    bool Function() current,
  ) async {
    if (_snapshot != null) return true;
    try {
      await _cacheWrites;
      if (!current()) return false;
      final saved = await _readCache(account.$1);
      if (!current() || saved == null) return false;
      final data = asMap(jsonDecode(saved));
      if (data['uid'] == account.$1) {
        final rawSyncedAt = data['syncedAt'];
        if (rawSyncedAt is String) {
          _syncedAt = DateTime.tryParse(rawSyncedAt);
        }
        _publish(OfficialFilterSnapshot.fromJson(asMap(data['filters'])));
        return true;
      }
    } catch (_) {
      // An invalid cache does not prevent a live read.
    }
    return false;
  }

  Future<void> syncAccount() async {
    accountChanged();
    final account = _owner;
    if (_disposed || account == null) return;
    final revision = _revision;
    bool current() => !_disposed && revision == _revision && owner() == account;
    await _loadCached(account, current);
    if (!current()) return;
    final currentTime = now();
    final fresh = _snapshot != null &&
        _syncedAt != null &&
        !_syncedAt!.isAfter(currentTime) &&
        currentTime.difference(_syncedAt!) < syncTtl;
    if (fresh && !_awaitingDesktopCredential) return;
    if (_lastFailure != null &&
        !_lastFailure!.isAfter(currentTime) &&
        currentTime.difference(_lastFailure!) < _failureCooldown &&
        !_awaitingDesktopCredential) {
      return;
    }
    if (!hasDesktopCredential()) {
      _awaitingDesktopCredential = true;
      return;
    }
    await refresh();
  }

  Future<void> refresh({bool supersede = false}) async {
    accountChanged();
    final account = _owner;
    if (_disposed || account == null || (_loading && !supersede)) return;
    if (supersede) {
      // A confirmed edit makes the old snapshot ineligible even if the
      // follow-up read fails or the app restarts before it finishes.
      _revision++;
      _syncedAt = null;
      _snapshot = null;
      _expiry?.cancel();
      _ruleRevision++;
      unawaited(_queueCache(() => _deleteCache(account.$1))
          .catchError((Object _) {}));
    }
    final revision = _revision;
    bool current() => !_disposed && revision == _revision && owner() == account;
    _loading = true;
    _failed = _awaitingDesktopCredential = false;
    notifyListeners();
    final span = DiagnosticLog.app.begin(
      DiagnosticEvent.officialSettings,
      source: DiagnosticSource.desktop,
    );
    try {
      await _loadCached(account, current);
      if (!current()) return;

      void verifySession() {
        if (!current()) throw StateError('Official filters session changed');
        if (!hasDesktopCredential()) {
          _awaitingDesktopCredential = true;
          throw StateError('Desktop identity unavailable');
        }
      }

      Future<Map<String, dynamic>> read(String path,
          [Map<String, String>? query]) async {
        verifySession();
        final json = await getJson(Uri.https('weibo.com', path, query));
        verifySession();
        requireSuccess(json);
        return json;
      }

      Future<void> verifyUid() async {
        final identity = await read('/ajax/statuses/config', {'type': 'uid'});
        if ('${identity['data']}' != account.$1) {
          throw StateError('Desktop account does not match');
        }
      }

      await verifyUid();
      final wordCards = _cards(await read('/ajax/setting/getFilteredWords'));
      final posts = <String, OfficialBlockedPost>{};
      final cursors = <String>{};
      var partialPosts = false;
      for (var page = 1; page <= _maxPostPages; page++) {
        if (page > 1 && useBackgroundWork) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          if (!current()) return;
        }
        final response =
            await read('/ajax/setting/getFilteredStatus', {'page': '$page'});
        final cards = _cards(response);
        final before = posts.length;
        var validIds = 0;
        for (final raw in cards) {
          final card = asMap(raw);
          final id = _postId(card['mid']);
          if (id == null) {
            partialPosts = true;
            continue;
          }
          validIds++;
          posts[id] = (
            author: _displayText(card['title_sub']),
            summary: _displayText(card['desc1']),
          );
        }
        final cursor = _cursor(response['next_cursor']);
        if (cursor == null) break;
        if (cards.isEmpty ||
            (validIds > 0 && posts.length == before) ||
            !cursors.add(cursor) ||
            page == _maxPostPages) {
          partialPosts = true;
          break;
        }
      }
      final assistant =
          await read('/ajax/setting/getFilteredAssistant', {'page': '1'});
      final assistantCards = switch (assistant['card_group']) {
        final List<dynamic> cards => cards,
        _ => const [null],
      };
      await verifyUid();
      if (!current()) return;
      final previous = _snapshot;
      if (partialPosts &&
          (posts.isEmpty ||
              (previous != null &&
                  !previous.partialPosts &&
                  previous.posts.isNotEmpty))) {
        throw const FormatException('Incomplete official post directory');
      }
      final result = OfficialFilterSnapshot(
        words: wordCards.map(OfficialBlockedWord.fromCard).nonNulls,
        posts: posts,
        assistants: assistantCards
            .map((card) => _displayText(asMap(card)['title_sub'])),
        moreAssistants:
            _cursor(assistant['next_cursor'], allowUnknown: true) != null,
        partialPosts: partialPosts,
      );
      final syncedAt = now().toUtc();
      try {
        await _queueCache(() async {
          if (!current()) return;
          await _writeCache(
              account.$1,
              jsonEncode({
                'uid': account.$1,
                'syncedAt': syncedAt.toIso8601String(),
                'filters': result.toJson(),
              }));
        });
      } catch (_) {
        // A confirmed live snapshot can still be used when storage is unavailable.
      }
      if (!current()) return;
      _syncedAt = syncedAt;
      _lastFailure = null;
      _publish(result);
      span.finish(DiagnosticOutcome.succeeded);
    } catch (_) {
      if (!current()) return;
      _lastFailure = now();
      _failed = true;
      span.finish(DiagnosticOutcome.unavailable);
    } finally {
      if (current()) {
        _loading = false;
        notifyListeners();
      } else {
        span.finish(DiagnosticOutcome.cancelled);
      }
    }
  }

  static List<dynamic> _cards(Map<String, dynamic> response) {
    final cards = response['card_group'];
    if (cards is List) return cards;
    throw const FormatException('Unrecognized official filtering response');
  }

  static String? _cursor(Object? value, {bool allowUnknown = false}) {
    if (value == null || value == 0 || value == '0' || value == '') return null;
    if (value is String || value is int) return '$value';
    if (allowUnknown) return null;
    throw const FormatException('Unrecognized official post cursor');
  }

  @override
  void dispose() {
    _disposed = true;
    _expiry?.cancel();
    super.dispose();
  }
}
