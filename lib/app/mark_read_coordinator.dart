import 'dart:async';

import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import '../l10n/ui_text.dart';
import '../messages/chat_api.dart';
import '../messages/chat_remote_api.dart';
import '../messages/message_cache.dart';
import '../messages/unread_counts.dart';
import 'desktop_session_coordinator.dart';
import 'feed_probe_state.dart';
import 'unread_notification_coordinator.dart';

mixin MarkReadCoordinator
    on
        FeedProbeState,
        DesktopSessionCoordinator,
        UnreadNotificationCoordinator {
  Future<bool> _zeroCachedChatSnapshot(
      MessageSnapshot<ChatConversation> snapshot) async {
    try {
      final items = await snapshot.read();
      var changed = false;
      final updated = [
        for (final item in items)
          if (item.unread > 0)
            () {
              changed = true;
              return (
                id: item.id,
                group: item.group,
                request: item.request,
                title: item.title,
                preview: item.preview,
                unread: 0,
                avatar: item.avatar,
                ext: item.ext,
              );
            }()
          else
            item,
      ];
      if (changed) {
        await snapshot.write(updated);
      }
      return changed;
    } catch (_) {
      return false;
    }
  }

  Future<void> _clearCachedChatUnread(String uid) async {
    await Future.wait([
      _zeroCachedChatSnapshot(messageCache.conversations(uid, false)),
      _zeroCachedChatSnapshot(messageCache.conversations(uid, true)),
    ]);
  }

  Future<({bool attempted, bool clearedDirect, bool clearedGroups})>
      _clearChatUnread({
    required String uid,
    required UnreadCounts previous,
    required bool desktopReady,
    required bool Function() current,
    required int desktopGeneration,
    required List<ChatConversation> cachedInbox,
    required List<ChatConversation> cachedRequests,
  }) async {
    final cachedHasUnread = cachedInbox.any((c) => c.unread > 0) ||
        cachedRequests.any((c) => c.unread > 0);
    if (!previous.hasChatsUnread &&
        previous.direct != null &&
        previous.groups != null &&
        !cachedHasUnread) {
      return (attempted: false, clearedDirect: true, clearedGroups: true);
    }

    final chatApi = ChatApi(
      uid: uid,
      getJson: getSessionJson,
      sendText: (_, __) async {},
      isCurrent: current,
    );
    final merged = <(bool, String), ChatConversation>{};
    try {
      final page1 = await chatApi.conversations(1);
      if (!current()) {
        return (attempted: true, clearedDirect: false, clearedGroups: false);
      }
      for (final chat in page1.items) {
        if (chat.unread > 0) merged[(chat.group, chat.id)] = chat;
      }
      if (page1.items.isNotEmpty &&
          page1.items.every((chat) => chat.unread > 0) &&
          page1.more) {
        try {
          final page2 = await chatApi.conversations(2);
          if (!current()) {
            return (
              attempted: true,
              clearedDirect: false,
              clearedGroups: false
            );
          }
          for (final chat in page2.items) {
            if (chat.unread > 0) merged[(chat.group, chat.id)] = chat;
          }
        } catch (_) {}
      }
    } catch (_) {}

    for (final chat in [...cachedInbox, ...cachedRequests]) {
      if (chat.unread > 0)
        merged.putIfAbsent((chat.group, chat.id), () => chat);
    }
    if (!current()) {
      return (attempted: true, clearedDirect: false, clearedGroups: false);
    }

    final unreadList = merged.values.toList();
    final hasUnreadRequests = cachedRequests.any((c) => c.unread > 0) ||
        unreadList.any((c) => !c.group && c.request);
    final hasUnreadGroups = unreadList.any((c) => c.group);
    final clearRequests = (previous.direct ?? 1) > 0 || hasUnreadRequests;
    final clearGroupNotices = (previous.groups ?? 1) > 0 || hasUnreadGroups;

    ({
      int attempted,
      int cleared,
      bool rateLimited,
      bool needsSession
    })? remoteResult;
    if (desktopReady && desktopSession.generation == desktopGeneration) {
      final remote = ChatRemoteApi(
        uid: uid,
        isCurrent: () =>
            current() && desktopSession.generation == desktopGeneration,
        get: (_, __) async => throw StateError('unused'),
        post: (path, fields) => webIm.post(
          path,
          fields,
          uid,
          allowCachedIdentity: true,
        ),
      );
      try {
        remoteResult = await remote.clearUnreadConversations(
          conversations: unreadList,
          clearRequests: clearRequests,
          clearGroupNotices: clearGroupNotices,
          maxConversations: 12,
        );
      } catch (_) {}
      if (!current()) {
        return (attempted: true, clearedDirect: false, clearedGroups: false);
      }
    }

    final needMobileFallback = remoteResult == null ||
        remoteResult.needsSession ||
        (remoteResult.cleared == 0 &&
            unreadList.any((c) => !c.requiresExplicitHistoryRead));
    var mobileCleared = false;
    var mobileRateLimited = false;
    if (needMobileFallback && remoteResult?.rateLimited != true) {
      final fallbackChats = unreadList
          .where((c) => !c.requiresExplicitHistoryRead)
          .take(6)
          .toList();
      for (var i = 0; i < fallbackChats.length; i += 2) {
        final batch = fallbackChats.skip(i).take(2).toList();
        await Future.wait([
          for (final chat in batch)
            () async {
              try {
                final uri = Uri.https(
                  'm.weibo.cn',
                  chat.group ? '/api/groupchat/list' : '/api/chat/list',
                  {
                    if (chat.group) 'gid': chat.id else 'uid': chat.id,
                    if (!chat.group) 'unfollowing': chat.request ? '1' : '0',
                    'count': '1',
                  },
                );
                await getSessionJson(uri);
                mobileCleared = true;
              } on FeedException catch (error) {
                if (error.rateLimited) mobileRateLimited = true;
              } catch (_) {}
            }(),
        ]);
        if (!current() || mobileRateLimited) break;
      }
      if (current() && clearRequests && !mobileRateLimited) {
        try {
          await chatApi.conversations(1, requests: true);
        } catch (_) {}
      }
    }

    await _clearCachedChatUnread(uid);
    final remoteSucceeded = remoteResult != null &&
        !remoteResult.needsSession &&
        !remoteResult.rateLimited &&
        (remoteResult.cleared > 0 || remoteResult.attempted == 0);
    final fallbackSucceeded = mobileCleared && !mobileRateLimited;
    final hadDirect = (previous.direct ?? 0) > 0 ||
        unreadList.any((c) => !c.group) ||
        cachedRequests.any((c) => c.unread > 0);
    final hadGroups = (previous.groups ?? 0) > 0 || hasUnreadGroups;
    final clearedGroups = !hadGroups || remoteSucceeded || fallbackSucceeded;
    final clearedDirect = !hadDirect || remoteSucceeded || fallbackSucceeded;
    return (
      attempted: true,
      clearedDirect: clearedDirect,
      clearedGroups: clearedGroups,
    );
  }

  Future<bool?> markNotificationsRead() async {
    final uid = accountSession.verifiedUid;
    final mobile = mobileSession.generation;
    final desktop = desktopSession.generation;
    final fingerprint = mobileSession.loginFingerprint;
    if (uid == null || fingerprint == null || markingNotificationsRead) {
      return null;
    }
    bool current() =>
        mounted &&
        !changingSession &&
        accountSession.isLoggedIn &&
        accountSession.verifiedUid == uid &&
        mobileSession.generation == mobile &&
        mobileSession.loginFingerprint == fingerprint;
    if (!current()) return null;

    final previous = unread;
    currentUnreadRevision++;
    cancelReminderClear();
    markingNotificationsRead = true;
    try {
      final cachedBatches = await Future.wait([
        messageCache
            .conversations(uid, false)
            .read()
            .catchError((Object _) => const <ChatConversation>[]),
        messageCache
            .conversations(uid, true)
            .read()
            .catchError((Object _) => const <ChatConversation>[]),
      ]);
      if (!current()) return null;
      final cachedInbox = cachedBatches[0];
      final cachedRequests = cachedBatches[1];

      setState(() {
        unread = previous.withAllMessagesRead();
        chatReadRevision++;
      });
      unawaited(_clearCachedChatUnread(uid));

      final desktopReady =
          await verifyDesktopOwner(uid).catchError((Object _) => false);
      if (!current()) return null;
      void checkWriteOwner() {
        if (!current() || desktopSession.generation != desktop) {
          throw const FeedException(Copy.yourAccountHasChanged);
        }
      }

      late ({
        bool attempted,
        bool clearedDirect,
        bool clearedGroups
      }) chatOutcome;
      await Future.wait([
        () async {
          if (!desktopReady) return;
          try {
            checkWriteOwner();
            await messagesApi.clearNotificationReminders(
              (uri, fields) => desktopTransport.postForm(
                uri,
                {
                  for (final entry in fields.entries)
                    entry.key: '${entry.value}'
                },
                beforeSend: checkWriteOwner,
              ),
              current: previous,
            );
          } catch (_) {
            if (!current()) rethrow;
          }
        }(),
        () async {
          chatOutcome = await _clearChatUnread(
            uid: uid,
            previous: previous,
            desktopReady: desktopReady,
            current: current,
            desktopGeneration: desktop,
            cachedInbox: cachedInbox,
            cachedRequests: cachedRequests,
          );
        }(),
      ]);
      if (!current()) return null;
      var confirmed = await UnreadCounts.fetch(getSessionJson, uid);
      if (!current()) return null;
      if (!confirmed.notificationsRead) {
        // Verify the mobile clears before visiting any remaining desktop
        // inbox. A successful page read alone does not prove the badge cleared.
        await messagesApi.clearUnreadCategories(confirmed,
            getMobile: getSessionJson);
        if (!current()) return null;
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (!current()) return null;
        confirmed = await UnreadCounts.fetch(getSessionJson, uid);
        if (!current()) return null;
        if (!confirmed.notificationsRead && desktopReady) {
          await messagesApi.clearUnreadCategories(confirmed,
              getDesktop: desktopTransport.getJson);
          await Future<void>.delayed(const Duration(milliseconds: 300));
          if (!current()) return null;
          confirmed = await UnreadCounts.fetch(getSessionJson, uid);
          if (!current()) return null;
        }
      }
      if (confirmed.groups == null &&
          (chatOutcome.clearedGroups || previous.groups == 0)) {
        confirmed = confirmed.withGroups(0);
      }
      final chatsConfirmed = confirmed.chatsRead &&
          (confirmed.groups != null ||
              chatOutcome.clearedGroups ||
              (previous.groups ?? 0) == 0) &&
          (confirmed.direct != null ||
              chatOutcome.clearedDirect ||
              (previous.direct ?? 0) == 0);
      final seen = followerSeenFor(uid, mobile);
      await seen.ready;
      if (!current()) return null;
      setState(() {
        seen.observeCount(confirmed.followers);
        unread = confirmed;
        if (!chatsConfirmed) chatSyncRevision++;
      });
      newFollowersUnread.value = seen.visibleCount;
      final notifications = widget.notifications;
      if (notifications != null) {
        unawaited(
          notifications
              .observeForeground(confirmed,
                  uid: uid,
                  fingerprint: fingerprint,
                  afterMarkRead: true,
                  isCurrent: current)
              .timeout(const Duration(seconds: 3))
              .catchError((Object _) {
            DiagnosticLog.app.record(
                DiagnosticEvent.notificationCheck, DiagnosticOutcome.failed,
                target: DiagnosticTarget.foreground);
          }),
        );
      }
      return current() ? (confirmed.notificationsRead && chatsConfirmed) : null;
    } catch (_) {
      // Never restore the previous account's badges after a session change.
      if (!current()) return null;
      setState(() {
        unread = previous;
        chatSyncRevision++;
      });
      return false;
    } finally {
      markingNotificationsRead = false;
    }
  }
}
