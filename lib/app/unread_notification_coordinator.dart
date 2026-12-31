import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart' show SchedulerPhase;
import 'package:material_ui/material_ui.dart';

import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import '../feed/feed_refresh_settings.dart';
import '../l10n/ui_text.dart';
import '../messages/chat_api.dart';
import '../messages/messages_api.dart';
import '../messages/notifications/notification_types.dart';
import '../messages/notifications/notification_unread_reader.dart';
import '../messages/unread_counts.dart';
import '../messages/unread_freshness.dart';
import '../performance/background_work.dart';
import '../profile/new_followers_seen_store.dart';
import '../session/account_session.dart';
import '../ui/app_ui.dart';
import 'board_catalog_cache.dart';
import 'feed_probe_state.dart';
import 'home_feeds_coordinator.dart';
import 'official_settings_coordinator.dart';

mixin UnreadNotificationCoordinator
    on
        FeedProbeState,
        BoardCatalogCoordinator,
        HomeFeedsCoordinator,
        OfficialSettingsCoordinator {
  Future<void> openNotificationTarget(NotificationTap tap);

  bool _openingNotification = false;
  void _tapFailed(Object error) => DiagnosticLog.app.record(
      DiagnosticEvent.notificationCheck, DiagnosticOutcome.failed,
      target: DiagnosticTarget.foreground);
  void notificationTapChanged() =>
      unawaited(_openQueuedNotification().catchError(_tapFailed));

  Future<void> _openQueuedNotification() async {
    final runtime = widget.notifications,
        uid = accountSession.uid,
        fingerprint = mobileSession.loginFingerprint;
    bool current() =>
        mounted &&
        landingReady &&
        !restoring &&
        !changingSession &&
        !welcomeOpen &&
        !pendingWelcomeOnStartup &&
        accountSession.isLoggedIn &&
        accountSession.uid == uid &&
        mobileSession.loginFingerprint == fingerprint;
    if (runtime == null ||
        _openingNotification ||
        uid == null ||
        fingerprint == null ||
        !current() ||
        runtime.pendingTap.value == null) return;
    _openingNotification = true;
    try {
      if (WidgetsBinding.instance.schedulerPhase != SchedulerPhase.idle) {
        await WidgetsBinding.instance.endOfFrame;
        if (!current()) return;
      }
      await runtime.dispatchNotificationTap(
          verifiedUid: uid,
          verifiedFingerprint: fingerprint,
          current: current,
          open: (tap) =>
              unawaited(openNotificationTarget(tap).catchError(_tapFailed)));
    } finally {
      _openingNotification = false;
      if (mounted && runtime.pendingTap.value != null) notificationTapChanged();
    }
  }

  void bindNotificationIdentity() {
    final runtime = widget.notifications;
    if (runtime == null || changingSession) return;
    final uid = accountSession.uid,
        fingerprint = mobileSession.loginFingerprint;
    if (accountSession.isLoggedIn && uid != null && fingerprint != null) {
      final identity = NotificationIdentity(
          uid: uid,
          fingerprint: fingerprint,
          userAgent: mobileSession.snapshot.userAgent);
      unawaited(runtime.bindVerifiedOwner(identity, onOwnerBound: () {
        if (mounted) notificationTapChanged();
      }).catchError((Object _) {
        DiagnosticLog.app.record(
            DiagnosticEvent.notificationCheck, DiagnosticOutcome.unavailable,
            target: DiagnosticTarget.identity);
      }));
    } else if (accountSession.status == AccountStatus.guest ||
        accountSession.status == AccountStatus.expired) {
      unawaited(runtime.suspend().catchError((Object _) {}));
    }
  }

  UnreadCounts unread = const UnreadCounts();

  final followerSeenStore = NewFollowersSeenStore();
  NewFollowersSeenSession? followerSeen;
  late final ValueNotifier<int?> newFollowersUnread = _FollowerBadge(() =>
      badgePreferences?.showsInAppBadge(NotificationKind.followers) ?? true);
  Timer? unreadTimer;
  var freshUnread = UnreadFreshness();
  int _unreadLifecycleRevision = 0;
  int currentUnreadRevision = 0;
  // Rapid category switches coalesce their reminder-clear POST and unread
  // re-read into a single batch after a short quiet period.
  Timer? _reminderClearTimer;
  UnreadCounts? _pendingReminderMask;
  static const _reminderClearDebounce = Duration(milliseconds: 2500);

  void cancelReminderClear() {
    _reminderClearTimer?.cancel();
    _reminderClearTimer = null;
    _pendingReminderMask = null;
  }

  int chatReadRevision = 0, chatSyncRevision = 0;
  int unreadFailures = 0;
  DateTime? unreadRetryAfter;
  bool markingNotificationsRead = false;
  (String, int)? _readingUnread;
  (String, int, int, String, bool)? _inboxOwner;
  NotificationInboxBaseline? _foregroundInboxBaseline;

  NotificationPreferences? _cachedNotificationPrefs;
  NotificationPreferences? get badgePreferences =>
      widget.notifications?.settings.preferences ?? _cachedNotificationPrefs;
  UnreadCounts get visibleUnread => unread
      .withFollowers(followerSeen?.visibleCount)
      .filterForInApp(badgePreferences);

  @override
  void initState() {
    super.initState();
    _cachedNotificationPrefs = widget.notifications?.settings.preferences;
    widget.notifications?.settings.addListener(_badgesChanged);
    if (widget.notifications != null && _cachedNotificationPrefs == null) {
      unawaited(_notificationPreferences());
    }
  }

  @override
  void dispose() {
    widget.notifications?.settings.removeListener(_badgesChanged);
    super.dispose();
  }

  void _badgesChanged() {
    final old = _cachedNotificationPrefs;
    final prefs = widget.notifications?.settings.preferences;
    if (!mounted || prefs == null) return;
    setState(() => _cachedNotificationPrefs = prefs);
    newFollowersUnread.value = followerSeen?.visibleCount;
    final newlyShown =
        prefs.kinds.where((k) => !(old?.showsInAppBadge(k) ?? true));
    final needsChatSupplement = !unread.inboxFetched &&
        (newlyShown.contains(NotificationKind.direct) ||
            newlyShown.contains(NotificationKind.groups));
    if (accountSession.isLoggedIn &&
        prefs.inAppBadges &&
        (needsChatSupplement ||
            newlyShown.any((k) => unread.notificationCounters[k] == null))) {
      unawaited(refreshUnread());
    }
  }

  NewFollowersSeenSession followerSeenFor(String uid, int generation) {
    final existing = followerSeen;
    if (existing != null && existing.isCurrent()) return existing;
    late final NewFollowersSeenSession seen;
    seen = NewFollowersSeenSession(followerSeenStore, uid,
        isCurrent: () =>
            mounted &&
            !changingSession &&
            identical(followerSeen, seen) &&
            accountSession.isLoggedIn &&
            accountSession.uid == uid &&
            mobileSession.generation == generation);
    return followerSeen = seen;
  }

  void resumeUnread() {
    unreadTimer?.cancel();
    unawaited(refreshUnread(automatic: true));
    unreadTimer = Timer.periodic(const Duration(seconds: 60),
        (_) => refreshUnread(automatic: true, polling: true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final runtime = widget.notifications;
    if (runtime != null) {
      final active = state == AppLifecycleState.resumed;
      final grace = state == AppLifecycleState.inactive && useBackgroundWork
          ? const Duration(seconds: 3)
          : Duration.zero;
      unawaited(runtime
          .setForeground(active, grace: grace)
          .catchError((Object _) {}));
    }
    if (state != AppLifecycleState.resumed) {
      _unreadLifecycleRevision++;
      resumeWork.cancel();
      unreadTimer?.cancel();
      return;
    }
    unawaited(SystemLongPressTimeout.load());
    if (changingSession) return;
    final attempt = restoreAttempt;
    bool current() =>
        mounted &&
        attempt == restoreAttempt &&
        !changingSession &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    resumeWork.start(
      recheck: () async {
        if (!current() || restoring) return;
        foregroundRecheck = true;
        try {
          await accountSession.recheck(DiagnosticTarget.foreground);
        } finally {
          foregroundRecheck = false;
        }
      },
      unread: () {
        if (current() &&
            !startupServicesPending &&
            !welcomeOpen &&
            accountSession.isLoggedIn) {
          resumeUnread();
        }
      },
      notificationSettings: () {
        if (current() && !startupServicesPending) {
          unawaited(officialNotificationSettings.refresh());
        }
      },
      discoverBoards: () {
        if (current() && !restoring && !welcomeOpen) {
          unawaited(discoverBoards());
          if (FeedRefreshSettings.autoRefreshOnResume.value) {
            unawaited(ensureLoaded(allowStaleRefresh: true));
          }
        }
      },
    );
  }

  void onChatConversationRead(
      String uid, int generation, ChatConversation chat, int cleared) {
    if (!mounted ||
        changingSession ||
        !accountSession.isLoggedIn ||
        accountSession.verifiedUid != uid ||
        mobileSession.generation != generation) return;
    setState(() {
      currentUnreadRevision++;
      unread = chat.group
          ? unread.withGroups(math.max(0, (unread.groups ?? 0) - cleared))
          : unread.withDirect(math.max(0, (unread.direct ?? 0) - cleared));
    });
    unawaited(refreshUnread());
  }

  void onNotificationCategorySynced(MessageKind kind, Enum category) {
    if (!mounted ||
        changingSession ||
        !accountSession.isLoggedIn ||
        markingNotificationsRead) return;
    final uid = accountSession.uid;
    final mobile = mobileSession.generation;
    final desktop = desktopSession.generation;
    final fingerprint = mobileSession.loginFingerprint;
    if (uid == null) return;

    final update = switch ((kind, category)) {
      (MessageKind.comments, CommentCategory.received)
          when (unread.comments ?? 0) > 0 =>
        (
          cleared: unread.withCommentsRead(),
          mask: const UnreadCounts(
              comments: 1,
              likes: 0,
              mentions: 0,
              mentionPosts: 0,
              mentionComments: 0)
        ),
      (MessageKind.likes, _) when (unread.likes ?? 0) > 0 => (
          cleared: unread.withLikesRead(),
          mask: const UnreadCounts(
              comments: 0,
              likes: 1,
              mentions: 0,
              mentionPosts: 0,
              mentionComments: 0)
        ),
      (MessageKind.reposts, MentionCategory.posts)
          when !unread.completeMentions ||
              (unread.mentionPosts ?? unread.mentions ?? 0) > 0 =>
        (
          cleared: unread.withMentionPostsRead(),
          mask: const UnreadCounts(
              comments: 0,
              likes: 0,
              mentions: 1,
              mentionPosts: 1,
              mentionComments: 0)
        ),
      (MessageKind.reposts, MentionCategory.comments)
          when !unread.completeMentions ||
              (unread.mentionComments ?? unread.mentions ?? 0) > 0 =>
        (
          cleared: unread.withMentionCommentsRead(),
          mask: const UnreadCounts(
              comments: 0,
              likes: 0,
              mentions: 1,
              mentionPosts: 0,
              mentionComments: 1)
        ),
      _ => null,
    };
    if (update == null) return;
    final revision = ++currentUnreadRevision;
    setState(() => unread = update.cleared);

    bool current() =>
        mounted &&
        !changingSession &&
        !markingNotificationsRead &&
        accountSession.isLoggedIn &&
        accountSession.verifiedUid == uid &&
        mobileSession.generation == mobile &&
        mobileSession.loginFingerprint == fingerprint;
    void observe(UnreadCounts counts) {
      if (widget.notifications case final runtime? when fingerprint != null) {
        unawaited(runtime
            .observeForeground(counts,
                uid: uid,
                fingerprint: fingerprint,
                isCurrent: () =>
                    revision == currentUnreadRevision &&
                    canReadNotificationBaseline(uid, fingerprint, mobile))
            .catchError((Object _) {}));
      }
    }

    Future<void> flush(UnreadCounts mask) async {
      if (desktopSession.isReadyForRequests &&
          desktopSession.hasCookies &&
          desktopSession.generation == desktop &&
          !desktopTransport.isRateLimited) {
        try {
          await messagesApi.clearNotificationReminders(
              (uri, fields) => desktopTransport.postForm(uri, {
                    for (final e in fields.entries) e.key: '${e.value}'
                  }, beforeSend: () {
                    if (!current() || desktopSession.generation != desktop) {
                      throw const FeedException(Copy.yourAccountHasChanged);
                    }
                  }),
              current: mask);
        } catch (error) {
          if (error is FeedException && error.rateLimited) return;
        }
        if (desktopTransport.isRateLimited) return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!current() ||
          revision != currentUnreadRevision ||
          transport.isRateLimited) return;
      try {
        final refreshed = await UnreadCounts.fetch(
            (uri) => transport.getJson(uri, background: true), uid);
        if (!current() || revision != currentUnreadRevision) return;
        final seen = followerSeenFor(uid, mobile);
        await seen.ready;
        if (!current() ||
            revision != currentUnreadRevision ||
            !seen.isCurrent()) return;
        observe(_applyUnreadCounts(refreshed, seen));
      } catch (_) {}
    }

    // The badge clears immediately; network work is debounced and merged.
    observe(update.cleared.withInboxMetadata(inboxFetched: false));
    _pendingReminderMask =
        UnreadCounts.mergeReminderMask(_pendingReminderMask, update.mask);
    _reminderClearTimer?.cancel();
    _reminderClearTimer = Timer(_reminderClearDebounce, () {
      _reminderClearTimer = null;
      final mask = _pendingReminderMask;
      _pendingReminderMask = null;
      if (mask == null || !current() || revision != currentUnreadRevision)
        return;
      unawaited(flush(mask));
    });
  }

  UnreadCounts _applyUnreadCounts(
      UnreadCounts result, NewFollowersSeenSession seen) {
    final uid = accountSession.uid;
    if (uid != null)
      freshUnread.observe(
          uid, mobileSession.generation, currentUnreadRevision, result);
    final merged = result.groups == null && unread.groups != null
        ? result.withGroups(unread.groups)
        : result;
    setState(() {
      seen.observeCount(merged.followers);
      unread = merged;
    });
    newFollowersUnread.value = seen.visibleCount;
    return merged;
  }

  Future<NotificationPreferences?> _notificationPreferences() async {
    try {
      final prefs = await widget.notifications?.store.read();
      if (mounted && prefs != null && badgePreferences == null) {
        setState(() => _cachedNotificationPrefs = prefs);
        newFollowersUnread.value = followerSeen?.visibleCount;
      }
      return prefs;
    } catch (_) {
      return mounted ? badgePreferences : null;
    }
  }

  Future<UnreadCounts> _supplementInbox(
      UnreadCounts counts, Set<NotificationKind> chatKinds, String uid,
      {bool background = false,
      NotificationInboxBaseline? baseline,
      bool forceInbox = false}) async {
    final muted = await NotificationUnreadReader.mutedKeys(uid);
    try {
      return await NotificationUnreadReader.supplementInbox(
          counts,
          chatKinds,
          background
              ? (uri) => transport.getJson(uri, background: true)
              : getSessionJson,
          mutedConversationKeys: muted,
          baseline: baseline,
          forceInbox: forceInbox,
          groupPollInterval:
              NotificationUnreadReader.foregroundGroupFallbackInterval);
    } catch (_) {
      return NotificationUnreadReader.withoutMutedKinds(counts, muted);
    }
  }

  Future<void> refreshUnread(
      {bool automatic = false, bool polling = false}) async {
    final uid = accountSession.uid;
    final generation = mobileSession.generation;
    final fingerprint = mobileSession.loginFingerprint;
    final lifecycleRevision = _unreadLifecycleRevision;
    final unreadRevision = currentUnreadRevision;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final now = DateTime.now();
    if (!mounted ||
        _readingUnread == (uid, generation) ||
        markingNotificationsRead ||
        changingSession ||
        transport.isRateLimited ||
        (unreadRetryAfter != null && now.isBefore(unreadRetryAfter!)) ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed) ||
        !accountSession.isLoggedIn ||
        uid == null) return;
    if (automatic &&
        freshUnread.recent(uid, generation, unreadRevision, polling: polling) !=
            null) return;
    final request = (uid, generation);
    final seen = followerSeenFor(uid, generation);
    _readingUnread = request;
    try {
      final runtime = widget.notifications;
      bool current() =>
          seen.isCurrent() &&
          unreadRevision == currentUnreadRevision &&
          lifecycleRevision == _unreadLifecycleRevision;
      final prefs = await _notificationPreferences();
      final epoch = prefs?.epoch;
      if (!current()) return;
      if (automatic &&
          prefs != null &&
          !prefs.enabled &&
          !prefs.hasAnyInAppBadge) return;
      var result = await UnreadCounts.fetch(
          (uri) => transport.getJson(uri, background: true), uid);
      if (!current()) return;
      unreadFailures = 0;
      unreadRetryAfter = null;
      final chatKinds = prefs?.chatKinds;
      if (prefs != null &&
          chatKinds != null &&
          chatKinds.isNotEmpty &&
          !transport.isRateLimited) {
        final owner =
            (uid, generation, unreadRevision, prefs.epoch, prefs.hideDetails);
        if (_inboxOwner != owner) {
          _inboxOwner = owner;
          _foregroundInboxBaseline = null;
        }
        final previous = _foregroundInboxBaseline;
        result = await _supplementInbox(result, chatKinds, uid,
            background: true, baseline: previous, forceInbox: !automatic);
        if (!current()) return;
        _foregroundInboxBaseline = result.nextInboxBaseline(previous);
      }
      await seen.ready;
      if (current()) {
        final merged = _applyUnreadCounts(result, seen);
        if (runtime != null && fingerprint != null && epoch != null)
          unawaited(runtime
              .observeForeground(merged,
                  uid: uid,
                  fingerprint: fingerprint,
                  expectedEpoch: epoch,
                  isCurrent: () =>
                      unreadRevision == currentUnreadRevision &&
                      lifecycleRevision == _unreadLifecycleRevision &&
                      canReadNotificationBaseline(uid, fingerprint, generation))
              .catchError((Object _) {}));
      }
    } catch (_) {
      if (seen.isCurrent()) {
        unreadFailures++;
        final backoffMinutes = 1 << (unreadFailures - 1).clamp(0, 3);
        unreadRetryAfter =
            DateTime.now().add(Duration(minutes: backoffMinutes));
      }
    } finally {
      if (_readingUnread == request) _readingUnread = null;
    }
  }

  bool canReadNotificationBaseline(
      String uid, String fingerprint, int generation) {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return mounted &&
        !changingSession &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
        accountSession.isLoggedIn &&
        accountSession.verifiedUid == uid &&
        mobileSession.generation == generation &&
        mobileSession.loginFingerprint == fingerprint;
  }

  Future<({UnreadCounts counts, bool Function() isCurrent})?>
      loadNotificationBaseline(NotificationIdentity identity) async {
    final generation = mobileSession.generation;
    final unreadRevision = currentUnreadRevision;
    bool current() =>
        !markingNotificationsRead &&
        unreadRevision == currentUnreadRevision &&
        canReadNotificationBaseline(
            identity.uid, identity.fingerprint, generation);
    if (!current()) return null;
    var counts = freshUnread.recent(identity.uid, generation, unreadRevision) ??
        await UnreadCounts.fetch(getSessionJson, identity.uid);
    if (!current()) return null;
    counts = counts.beforeInboxSupplement();
    final prefs = await _notificationPreferences();
    if (prefs != null &&
        prefs.chatKinds.isNotEmpty &&
        current() &&
        !transport.isRateLimited) {
      counts = await _supplementInbox(counts, prefs.chatKinds, identity.uid,
          forceInbox: true);
    }
    return (counts: counts, isCurrent: current);
  }
}

// Profile and mark-read callbacks also publish raw follower counts.
class _FollowerBadge extends ValueNotifier<int?> {
  _FollowerBadge(this.enabled) : super(null);
  final bool Function() enabled;
  @override
  set value(int? count) => super.value = enabled() ? count : 0;
}
