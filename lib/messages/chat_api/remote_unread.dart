import 'dart:async';
import 'dart:io' show SocketException;

import '../../feed/feed_data.dart';
import '../chat_api.dart';
import 'remote_transport.dart';
import 'remote_values.dart';

typedef ChatUnreadClearResult = ({
  int attempted,
  int cleared,
  bool rateLimited,
  bool needsSession
});

/// Unread-count clearing operations.
class ChatRemoteUnread {
  ChatRemoteUnread(this.t);
  final ChatRemoteTransport t;

  /// Protocol verified in official app.15b59f04.js (`clearunreadMsg`).
  Future<void> clearDirectUnread(String targetUid) async {
    requireChatRemoteId(targetUid);
    await t.postUnread('/webim/2/direct_messages/set_unread_count.json', {
      'is_include_group': '0',
      'type': '2',
      'uid': targetUid,
    });
  }

  /// Protocol verified in official app.15b59f04.js (`clearUnfollowUnreadMsg`).
  Future<void> clearUnfollowUnread(String targetUid) async {
    requireChatRemoteId(targetUid);
    await t
        .postUnread('/webim/2/direct_messages/public/set_unread_count.json', {
      'is_include_group': '0',
      'type': '2',
      'uid': targetUid,
    });
  }

  /// Protocol verified in official app.15b59f04.js (`resetUnfollowUnreadMsg`).
  Future<void> resetUnfollowUnread() async {
    await t.postUnread(
      '/webim/2/direct_messages/public/reset_unread_count.json',
      const {},
    );
  }

  /// Protocol verified in official app.15b59f04.js (`clearunread` for groups).
  Future<void> clearGroupUnread(String gid) async {
    requireChatRemoteId(gid);
    await t.postUnread('/webim/groupchat/clear_unread.json', {
      'id': gid,
      'is_clear_significant': '1',
    });
  }

  /// Protocol verified in official app.15b59f04.js (`clearNotificationunread`).
  Future<void> clearGroupSysUnread() async {
    await t.postUnread('/webim/groupchat/clear_sys_unread.json', const {});
  }

  Future<ChatUnreadClearResult> clearUnreadConversations({
    required Iterable<ChatConversation> conversations,
    bool clearRequests = false,
    bool clearGroupNotices = false,
    int maxConversations = 12,
  }) async {
    final tasks = <Future<void> Function()>[];
    if (clearRequests) {
      tasks.add(resetUnfollowUnread);
    }
    if (clearGroupNotices) {
      tasks.add(clearGroupSysUnread);
    }
    final seen = <(bool, String)>{};
    var count = 0;
    for (final chat in conversations) {
      if (count >= maxConversations) break;
      if (chat.unread <= 0 || !seen.add((chat.group, chat.id))) continue;
      // Requests are already covered by resetUnfollowUnread(); do not spend
      // the conversation budget on them.
      if (!chat.group && chat.request && clearRequests) continue;
      count++;
      if (chat.group) {
        tasks.add(() => clearGroupUnread(chat.id));
      } else if (!chat.request) {
        tasks.add(() => clearDirectUnread(chat.id));
      } else if (!clearRequests) {
        tasks.add(() => clearUnfollowUnread(chat.id));
      }
    }
    var cleared = 0;
    var rateLimited = false;
    var needsSession = false;
    var offline = false;
    for (var i = 0; i < tasks.length; i += 2) {
      final batch = tasks.skip(i).take(2).toList();
      await Future.wait([
        for (final task in batch)
          () async {
            try {
              await task();
              cleared++;
            } on FeedException catch (error) {
              if (error.rateLimited) rateLimited = true;
              if (error.needsSession) needsSession = true;
              if (error.rateLimited ||
                  const {
                    FeedErrorKind.network,
                    FeedErrorKind.timeout,
                    FeedErrorKind.rateLimited
                  }.contains(error.effectiveKind)) {
                offline = true;
              }
            } on SocketException {
              offline = true;
            } on TimeoutException {
              offline = true;
            } catch (_) {
              // Individual chat failures leave remaining unread conversations to proceed.
            }
          }(),
      ]);
      t.checkCurrent();
      if (rateLimited || needsSession || offline) break;
    }
    return (
      attempted: tasks.length,
      cleared: cleared,
      rateLimited: rateLimited,
      needsSession: needsSession,
    );
  }
}
