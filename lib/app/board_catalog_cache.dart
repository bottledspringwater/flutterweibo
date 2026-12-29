import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart' as secure;
import 'package:material_ui/material_ui.dart';

import '../feed/feed_controller.dart';
import '../feed/feed_data.dart';
import '../feed/home_boards.dart';
import '../profile/subscription_feed.dart';
import '../settings/app_preferences_store.dart';
import 'feed_probe_state.dart';

mixin BoardCatalogCoordinator on FeedProbeState {
  List<FeedController> get feeds;

  final timelinePageLimit = ValueNotifier(1);
  Future<void> _limitWrite = Future.value();
  static const _pageLimitKey = 'reading.timeline.pages';

  void _applyTimelinePageLimit(int value) {
    feeds[3].timelineRefreshPageLimit = value;
    for (final feed in boardFeeds.values) {
      feed.timelineRefreshPageLimit = value;
    }
  }

  Future<void> restoreTimelineLimit() async {
    try {
      final value = int.tryParse(await AppPreferencesStore.instance
              .read(_pageLimitKey, legacy: draftStorage) ??
          '');
      if (mounted &&
          value != null &&
          const [1, 3, 5].contains(value) &&
          !_selectedTimelineLimit) {
        _applyTimelinePageLimit(value);
        timelinePageLimit.removeListener(saveTimelineLimit);
        timelinePageLimit.value = value;
        timelinePageLimit.addListener(saveTimelineLimit);
      }
    } catch (_) {
      // The default still allows manual continuation of a gap.
    }
  }

  bool _selectedTimelineLimit = false;
  void saveTimelineLimit() {
    _selectedTimelineLimit = true;
    final value = timelinePageLimit.value;
    _applyTimelinePageLimit(value);
    _limitWrite = _limitWrite
        .then((_) => AppPreferencesStore.instance
            .write(_pageLimitKey, '$value', legacy: draftStorage))
        .catchError((Object _) {});
  }

  Future<void> restoreBackupPageLimit(int value) async {
    final write = _limitWrite.then(
      (_) => AppPreferencesStore.instance
          .write(_pageLimitKey, '$value', legacy: draftStorage),
    );
    _limitWrite = write.catchError((Object _) {});
    await write;
    if (!mounted) return;
    _selectedTimelineLimit = true;
    _applyTimelinePageLimit(value);
    timelinePageLimit.removeListener(saveTimelineLimit);
    timelinePageLimit.value = value;
    timelinePageLimit.addListener(saveTimelineLimit);
  }

  late final boardsApi = HomeBoardsApi(getSessionJson);
  Map<int, HomeBoard> boards = homeBoards;
  bool boardCatalogResolved = false;
  final _boardIds = <String, int>{};
  final boardFeeds = <int, FeedController>{};
  int boardDiscovery = 0;
  DateTime? lastBoardDiscovery;
  bool discovering = false;

  void invalidateDirectory() {
    transport.invalidateDirectory();
    desktopTransport.invalidateDirectory();
    weiboApi.clearChannels();
  }

  Future<void> discoverBoards(
      {bool force = false, bool directoryInvalidated = false}) async {
    if (changingSession) return;
    final uid = accountSession.isLoggedIn ? accountSession.uid : null;
    if (uid == null) return;
    final canReadDesktop = desktopSession.hasCookies;
    if (!force &&
        (discovering ||
            (boards.length > homeBoards.length &&
                BoardCatalogCache.fresh(lastBoardDiscovery)))) return;
    if (force && !directoryInvalidated) invalidateDirectory();
    final request = ++boardDiscovery;
    final mobile = mobileSession.generation,
        desktop = desktopSession.generation;
    bool current() =>
        mounted &&
        request == boardDiscovery &&
        mobile == mobileSession.generation &&
        desktop == desktopSession.generation &&
        uid == accountSession.uid &&
        !changingSession;
    discovering = true;
    try {
      if (!force && lastBoardDiscovery == null) {
        final cached = await BoardCatalogCache.read(uid);
        if (!current()) return;
        if (cached != null) {
          final restored = {...homeBoards};
          for (final board in cached.boards) {
            restored[_boardIds.putIfAbsent(
                board.key, () => 100 + _boardIds.length)] = board;
          }
          setState(() {
            boards = restored;
            lastBoardDiscovery = cached.at;
            boardCatalogResolved = true;
          });
          return;
        }
      }
      if (force) {
        lastBoardDiscovery = null;
        await BoardCatalogCache.clear(uid);
        if (!current()) return;
      }
      await _fetchBoards(uid, canReadDesktop, force, current);
    } finally {
      if (request == boardDiscovery) discovering = false;
    }
  }

  Future<void> _fetchBoards(String uid, bool canReadDesktop, bool force,
      bool Function() current) async {
    Future<List<HomeBoard>?> read(
        Future<List<HomeBoard>> Function() fetch) async {
      try {
        return await fetch();
      } catch (_) {
        return null;
      }
    }

    final api = force
        ? boardsApi
        : HomeBoardsApi((uri) => uri.host == 'weibo.com'
            ? desktopTransport.getJson(uri, background: true)
            : transport.getJson(uri, background: true));
    final desktopApi = force
        ? HomeBoardsApi((uri) => SpecialFollowCache.read(uid, uri, getSessionJson))
        : HomeBoardsApi((uri) => SpecialFollowCache.read(
            uid,
            uri,
            (request) => request.host == 'weibo.com'
                ? desktopTransport.getJson(request, background: true)
                : transport.getJson(request, background: true)));
    final results = await Future.wait([
      read(() => api.discoverMobile(signedIn: true)),
      if (canReadDesktop) read(() => desktopApi.discoverDesktop(uid)),
    ]);
    if (!current()) return;
    final mobileBoards = results.first;
    final desktopBoards = results.length == 2 ? results.last : null;
    final merged = <int, HomeBoard>{...homeBoards};
    final seenTargets = <String>{};
    final seenLabels = <String>{};
    void addUnique(HomeBoard board) {
      final target = board.target.trim();
      final label = board.label.trim();
      if ((target.isNotEmpty && !seenTargets.add(target)) ||
          (label.isNotEmpty && !seenLabels.add(label))) {
        return;
      }
      final id = _boardIds.putIfAbsent(board.key, () => 100 + _boardIds.length);
      merged[id] = board;
    }

    // Prefer desktop custom groups first so mobile/desktop never duplicate
    // the same Weibo follow group under different key prefixes.
    if (desktopBoards != null) {
      for (final board in desktopBoards) {
        addUnique(board);
      }
    } else if (canReadDesktop) {
      for (final board
          in boards.values.where((b) => b.key.startsWith('desktop-group:'))) {
        addUnique(board);
      }
    }
    if (mobileBoards != null) {
      for (final board in mobileBoards) {
        addUnique(board);
      }
    } else {
      for (final board
          in boards.values.where((b) => b.key.startsWith('mobile-group:'))) {
        addUnique(board);
      }
    }
    setState(() {
      boards = merged;
      boardCatalogResolved = true;
    });
    if (mobileBoards != null || desktopBoards != null) {
      final at = clock.now();
      lastBoardDiscovery = at;
      await BoardCatalogCache.write(
          uid,
          at,
          merged.values.where((board) =>
              board.key.startsWith('mobile-group:') ||
              board.key.startsWith('desktop-group:')));
    }
  }
}

/// Only discovered groups are persisted. Built-in boards come from the app.
abstract final class BoardCatalogCache {
  static const ttl = Duration(days: 7);
  static const _storage = secure.FlutterSecureStorage(
    aOptions: secure.AndroidOptions(resetOnError: false),
  );
  static String _key(String uid) => 'weibo.boards.catalog.$uid';
  static bool fresh(DateTime? at) {
    final now = clock.now();
    return at != null && !at.isAfter(now) && now.difference(at) < ttl;
  }

  static Future<({DateTime at, List<HomeBoard> boards})?> read(
      String uid) async {
    try {
      final raw =
          await AppPreferencesStore.instance.read(_key(uid), legacy: _storage);
      if (raw == null) return null;
      final data = asMap(jsonDecode(raw));
      final at = DateTime.tryParse('${data['at']}');
      if (at == null || !fresh(at) || data['uid'] != uid) return null;
      final boards = <HomeBoard>[];
      for (final item in data['groups'] as List) {
        final row = asMap(item);
        final id = row['id'] as String, label = row['label'] as String;
        if (!HomeBoardsApi.isGroupId(id) || label.trim().isEmpty) return null;
        final desktop = row['desktop'] as bool;
        boards.add(HomeBoard(
            '${desktop ? 'desktop' : 'mobile'}-group:$id',
            label,
            desktop ? HomeSource.desktopGroup : HomeSource.mobileGroup,
            id));
      }
      return boards.isEmpty ? null : (at: at, boards: boards);
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(
      String uid, DateTime at, Iterable<HomeBoard> boards) async {
    try {
      await AppPreferencesStore.instance.write(
          _key(uid),
          jsonEncode({
            'uid': uid,
            'at': at.toUtc().toIso8601String(),
            'groups': [
              for (final b in boards)
                {'id': b.target, 'label': b.label, 'desktop': b.usesDesktop}
            ]
          }),
          legacy: _storage);
    } catch (_) {
      // Storage failures must not block live discovery.
    }
  }

  static Future<void> clear(String uid) async {
    try {
      await AppPreferencesStore.instance.delete(_key(uid), legacy: _storage);
    } catch (_) {
      // Keep discovery available if storage is unavailable.
    }
  }
}
