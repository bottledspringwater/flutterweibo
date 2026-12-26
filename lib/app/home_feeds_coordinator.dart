import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_controller.dart';
import '../feed/feed_data.dart';
import '../feed/feed_refresh_settings.dart';
import '../feed/home_boards.dart';
import '../l10n/ui_text.dart';
import '../session/account_session.dart';
import '../session/app_mutation_bus.dart';
import 'board_catalog_cache.dart';
import 'desktop_session_coordinator.dart';
import 'feed_probe_state.dart';

mixin HomeFeedsCoordinator
    on FeedProbeState, BoardCatalogCoordinator, DesktopSessionCoordinator {
  FeedController _feed(
    DiagnosticTarget target,
    DiagnosticSource source,
    Future<FeedPage> Function(FeedCursor?) load,
  ) =>
      FeedController(
          load: load,
          diagnostics: DiagnosticLog.app,
          diagnosticTarget: target,
          readingStore:
              target == DiagnosticTarget.latest ? widget.reading : null,
          diagnosticSource: source);

  late final feeds = [
    _feed(DiagnosticTarget.recommended, DiagnosticSource.mobile,
        (cursor) => _loadPublicFeed(FeedKind.recommended, cursor)),
    _feed(DiagnosticTarget.hot, DiagnosticSource.mobile,
        (cursor) => _loadPublicFeed(FeedKind.hot, cursor)),
    _feed(DiagnosticTarget.following, DiagnosticSource.desktop, _loadFollowing),
    _feed(DiagnosticTarget.latest, DiagnosticSource.desktop, _loadLatest),
  ]..asMap().forEach(_trackHomeRefresh);

  void _trackHomeRefresh(int index, FeedController feed) {
    final scope = 'home:$index';
    final bus = AppMutationBus.instance;
    var refreshing = false;
    feed.addListener(() {
      final finished = refreshing && !feed.loading;
      refreshing = feed.refreshing;
      if (!feed.attempted) {
        // A reset ends the previous session's backoff for this board.
        bus.recordSuccess(scope);
      } else if (finished) {
        if (feed.error?.rateLimited == true) {
          bus.recordRateLimit(scope);
        } else if (feed.error == null) {
          bus.recordSuccess(scope);
        }
      }
    });
  }

  Future<FeedPage> _loadFollowing(FeedCursor? cursor) async {
    if (cursor != null && !cursor.parameters.containsKey('list_id')) {
      return weiboApi.fetchFeed(FeedKind.following, cursor);
    }
    final uid = accountSession.uid;
    final mobile = mobileSession.generation;
    try {
      try {
        return await desktopApi.fetchFeed(latest: false, cursor: cursor);
      } on FeedException catch (error) {
        if (!error.needsSession ||
            error.rateLimited ||
            error.effectiveKind == FeedErrorKind.accountChanged ||
            error.displayMessage == Copy.yourAccountHasChanged ||
            !mounted ||
            changingSession ||
            !accountSession.isLoggedIn ||
            uid == null ||
            mobileSession.generation != mobile ||
            !await renewDesktopSession(uid)) {
          rethrow;
        }
        return await desktopApi.fetchFeed(latest: false, cursor: cursor);
      }
    } catch (desktopError) {
      final isAccountChanged = desktopError is FeedException &&
          (desktopError.effectiveKind == FeedErrorKind.accountChanged ||
              desktopError.displayMessage == Copy.yourAccountHasChanged);
      if (cursor == null &&
          !changingSession &&
          accountSession.isLoggedIn &&
          mobileSession.hasCookies &&
          !transport.isRateLimited &&
          !isAccountChanged) {
        try {
          return await weiboApi.fetchFeed(FeedKind.following, null);
        } catch (_) {
          // Preserve the primary desktop failure details when mobile fallback also fails.
        }
      }
      throw desktopError;
    }
  }

  Future<FeedPage> _loadLatest(FeedCursor? cursor) async {
    final uid = accountSession.uid;
    final mobile = mobileSession.generation;
    if (widget.reading == null) {
      return desktopApi.fetchFeed(latest: true, cursor: cursor);
    }
    if (!accountSession.isLoggedIn || uid == null || changingSession) {
      throw const FeedException(Copy.logInToViewYourFollowingFeed,
          needsSession: true);
    }
    Future<FeedPage> fetchDesktop() async {
      final desktop = desktopSession.generation;
      bool current() =>
          mounted &&
          !changingSession &&
          accountSession.isLoggedIn &&
          accountSession.uid == uid &&
          mobileSession.generation == mobile &&
          desktopSession.generation == desktop;
      if (verifiedTimelineSession != (uid, mobile, desktop)) {
        final identity = await desktopTransport.getJson(
            Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
        requireSuccess(identity);
        if ('${identity['data']}' != uid || !current()) {
          throw const FeedException(Copy.yourDesktopLoginBelongsToADifferent,
              needsSession: true);
        }
        desktopSession.requestScope?.verified(uid);
        verifiedTimelineSession = (uid, mobile, desktop);
      }
      final page = await desktopApi.fetchFeed(latest: true, cursor: cursor);
      if (!current()) {
        throw const FeedException(Copy.yourAccountHasChanged,
            needsSession: true);
      }
      return page;
    }

    try {
      try {
        return await fetchDesktop();
      } on FeedException catch (error) {
        if (!error.needsSession ||
            error.rateLimited ||
            error.effectiveKind == FeedErrorKind.accountChanged ||
            error.displayMessage == Copy.yourAccountHasChanged ||
            mobileSession.generation != mobile ||
            !await renewDesktopSession(uid)) rethrow;
        return await fetchDesktop();
      }
    } catch (error) {
      final changed = error is FeedException &&
          (error.effectiveKind == FeedErrorKind.accountChanged ||
              error.displayMessage == Copy.yourAccountHasChanged);
      if (cursor == null &&
          !changed &&
          mounted &&
          !changingSession &&
          accountSession.isLoggedIn &&
          accountSession.uid == uid &&
          mobileSession.generation == mobile &&
          mobileSession.hasCookies &&
          !transport.isRateLimited) {
        try {
          return await weiboApi.fetchFeed(FeedKind.following, null);
        } catch (_) {
          // Preserve the desktop error if both sources fail.
        }
      }
      rethrow;
    }
  }

  Iterable<FeedController> get allFeeds => [...feeds, ...boardFeeds.values];

  bool usesTimelinePersistence(int id) {
    if (id == 3) return true;
    final board = boards[id];
    return board != null &&
        board.needsLogin &&
        id != subscriptionsHomeBoardId &&
        id != superTopicHomeBoardId;
  }

  FeedController boardFeed(int id) {
    if (id < 4) return feeds[id];
    return boardFeeds.putIfAbsent(id, () {
      final persistent = usesTimelinePersistence(id);
      final boardKey = boards[id]?.key ?? 'board_$id';
      final controller = FeedController(
          keepCursorOnOverlap: id == superTopicHomeBoardId,
          readingStore: persistent ? widget.reading : null,
          readingKey: boardKey,
          load: (cursor) async {
            final board = boards[id];
            if (board == null)
              throw const FeedException(Copy.thisHomeFeedIsNoLongerAvailable);
            final owner = (accountSession.uid, mobileSession.generation);
            final (uid, mobile) = owner;
            var desktop = desktopSession.generation;
            var enforceDesktopGeneration = board.usesDesktop &&
                (cursor == null ||
                    cursor.parameters.containsKey('list_id') ||
                    !cursor.parameters.containsKey('gid'));
            void checkOwner() {
              if (!mounted ||
                  changingSession ||
                  owner != (accountSession.uid, mobileSession.generation) ||
                  (enforceDesktopGeneration &&
                      desktop != desktopSession.generation)) {
                throw const FeedException(Copy.yourAccountHasChanged,
                    needsSession: true, kind: FeedErrorKind.accountChanged);
              }
            }

            checkOwner();
            final api = id == superTopicHomeBoardId
                ? HomeBoardsApi((uri) async {
                    checkOwner();
                    final result = await getSessionJson(uri);
                    checkOwner();
                    return result;
                  })
                : boardsApi;
            Future<FeedPage> fetch() async {
              checkOwner();
              final page = await api.fetch(board, cursor, uid: uid);
              checkOwner();
              return page;
            }

            try {
              try {
                return await fetch();
              } on FeedException catch (error) {
                if (!enforceDesktopGeneration ||
                    uid == null ||
                    !await renewDesktopRead(error, uid, mobile)) rethrow;
                desktop = desktopSession.generation;
                return await fetch();
              }
            } catch (error) {
              final changed = error is FeedException &&
                  (error.effectiveKind == FeedErrorKind.accountChanged ||
                      error.displayMessage == Copy.yourAccountHasChanged ||
                      error.displayMessage ==
                          Copy.yourDesktopLoginBelongsToADifferent);
              if (board.usesDesktop &&
                  board.key != 'super-topic' &&
                  cursor == null &&
                  !changed &&
                  mounted &&
                  !changingSession &&
                  accountSession.isLoggedIn &&
                  uid != null &&
                  accountSession.uid == uid &&
                  mobileSession.generation == mobile &&
                  mobileSession.hasCookies &&
                  !transport.isRateLimited) {
                enforceDesktopGeneration = false;
                try {
                  final page =
                      await api.fetchMobileFallback(board, null, uid: uid);
                  checkOwner();
                  return page;
                } catch (_) {
                  // Preserve the desktop error if mobile fallback also fails.
                }
              }
              rethrow;
            }
          });
      if (persistent) {
        controller.timelineRefreshPageLimit = timelinePageLimit.value;
      }
      _trackHomeRefresh(id, controller);
      return controller;
    });
  }

  static const _boardAutoRefreshInterval = Duration(minutes: 5);

  final feedScrolls = <int, ScrollController>{};

  bool _isBoardNearTop(int id) {
    final scroll = feedScrolls[id];
    if (scroll == null || !scroll.hasClients) return true;
    final position = scroll.position;
    if (!position.hasPixels) return true;
    final leadingEdge =
        position.hasContentDimensions ? position.minScrollExtent : 0.0;
    return position.pixels - leadingEdge <= 120;
  }

  bool boardHasSession(int index) {
    final board = boards[index]!;
    if (board.needsLogin && !accountSession.isLoggedIn) return false;
    if (accountSession.isLoggedIn && mobileSession.hasCookies) return true;
    return (index == 2 || index == 3 || board.usesDesktop
            ? desktopSession
            : mobileSession)
        .hasCookies;
  }

  bool boardAllowsGuest(int index) => index < 2 && _canBootstrapGuest;

  bool get _canBootstrapGuest =>
      !restoring &&
      !changingSession &&
      accountSession.status == AccountStatus.guest;

  Future<FeedPage> _loadPublicFeed(FeedKind kind, FeedCursor? cursor) async {
    if (restoring || changingSession) {
      throw const FeedException(Copy.restoringYourLoginPleaseWait);
    }
    final generation = mobileSession.generation;
    if (_canBootstrapGuest && !mobileSession.hasCookies)
      await guestCookies.prepare();
    if (changingSession || !mounted || generation != mobileSession.generation) {
      throw const FeedException(Copy.updatingYourLoginPleaseWait);
    }
    return weiboApi.fetchFeed(kind, cursor);
  }

  final _timelineRestores =
      <int, ({String uid, int revision, Future<void> future})>{};

  Future<void> restoreTimelineFor(int index, String uid) {
    if (widget.reading == null || !usesTimelinePersistence(index)) {
      return Future.value();
    }
    final feed = boardFeed(index);
    if (feed.readingOwner == uid) return Future.value();
    final pending = _timelineRestores[index];
    if (pending != null &&
        pending.uid == uid &&
        pending.revision == feed.readingRevision) {
      return pending.future;
    }
    final newestFirst =
        FeedRefreshSettings.refreshOrder.value == FeedRefreshOrder.newestFirst;
    final operation = feed
        .restoreTimeline(uid, snapToNewest: newestFirst)
        .catchError((Object _) {});
    late final Future<void> tracked;
    tracked = operation.whenComplete(() {
      if (identical(_timelineRestores[index]?.future, tracked)) {
        _timelineRestores.remove(index);
      }
    });
    _timelineRestores[index] =
        (uid: uid, revision: feed.readingRevision, future: tracked);
    return tracked;
  }

  Future<void> ensureLoaded({required bool allowStaleRefresh}) async {
    final index = activeFeed;
    if (changingSession ||
        index == null ||
        index == subscriptionsHomeBoardId ||
        !boards.containsKey(index)) return;
    final uid = messageUid;
    if (usesTimelinePersistence(index) &&
        uid != null &&
        widget.reading != null) {
      await restoreTimelineFor(index, uid);
      if (!mounted || activeFeed != index || uid != messageUid) return;
    }
    if (restoring || changingSession) return;
    final feed = boardFeed(index);
    if (!(boardHasSession(index) || boardAllowsGuest(index))) return;
    final newestFirst =
        FeedRefreshSettings.refreshOrder.value == FeedRefreshOrder.newestFirst;
    if (!feed.attempted) {
      if (coldStartFeedPending) {
        coldStartFeedPending = false;
        if (!FeedRefreshSettings.autoRefreshOnColdStart.value) {
          skippedColdStartFeed = index;
          return;
        }
        skippedColdStartFeed = null;
        await feed.refresh(snapToNewest: newestFirst);
      } else if (skippedColdStartFeed == index) {
        return;
      } else {
        skippedColdStartFeed = null;
        await feed.refresh(snapToNewest: newestFirst);
      }
    } else {
      if (skippedColdStartFeed == index) skippedColdStartFeed = null;
      if (allowStaleRefresh &&
          !AppMutationBus.instance.isBackedOff('home:$index') &&
          !feed.loading &&
          feed.isRefreshStale(_boardAutoRefreshInterval) &&
          _isBoardNearTop(index)) {
        await feed.refresh(snapToNewest: newestFirst);
      }
    }
  }
}
