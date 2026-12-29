import 'package:material_ui/material_ui.dart' show VoidCallback;

import '../../feed/feed_data.dart';
import '../../l10n/ui_text.dart';
import '../../session/app_mutation_bus.dart';
import '../chat_api.dart';
import '../chat_links.dart';
import '../message_cache.dart';
import 'chat_notice_classifier.dart';
import 'chat_shared_helpers.dart';
import 'chat_thread_actions.dart';

ChatMessage deletedChatMessageRecord(
  ChatMessage item, {
  String? text,
  bool? isNotice,
  String? senderUid,
  List<ChatLink>? links,
  DateTime? sentAt,
}) =>
    (
      id: item.id,
      sender: item.sender,
      senderUid: senderUid ?? item.senderUid,
      text: text ?? '',
      mine: item.mine,
      senderAvatar: item.senderAvatar,
      showMemberAvatar: false,
      isNotice: isNotice ??
          (item.isNotice || (text != null && isOfficialChatNoticeText(text))),
      deleted: true,
      links: links ?? const <ChatLink>[],
      reply: null,
      reactions: const <ChatMessageReaction>[],
      image: null,
      attachment: null,
      sentAt: sentAt ?? item.sentAt,
    );

ChatMessage withChatMessageEnrichments(
  ChatMessage message, {
  String? senderUid,
  List<ChatMessageReaction>? reactions,
  ChatReplyRef? reply,
}) =>
    (
      id: message.id,
      sender: message.sender,
      senderUid: senderUid ?? message.senderUid,
      text: message.text,
      mine: message.mine,
      senderAvatar: message.senderAvatar,
      showMemberAvatar: message.showMemberAvatar,
      isNotice: message.isNotice,
      deleted: message.deleted,
      links: message.links,
      image: message.image,
      attachment: message.attachment,
      sentAt: message.sentAt,
      reply: message.deleted ? null : reply ?? message.reply,
      reactions: reactions ?? message.reactions,
    );

List<ChatMessageReaction> applyChatReactionToggle(
  List<ChatMessageReaction> current,
  String name, {
  required bool remove,
}) {
  final after = List<ChatMessageReaction>.of(current);
  final index = after.indexWhere((item) => item.name == name);
  final previous = index < 0 ? null : after[index];
  // An enrichment may already include the server's update.
  final count = (previous?.count ?? 0) +
      ((previous?.selected ?? false) == !remove ? 0 : (remove ? -1 : 1));
  if (index >= 0 && count <= 0) {
    after.removeAt(index);
  } else if (count > 0) {
    final reaction = (name: name, count: count, selected: !remove);
    if (index < 0) {
      after.add(reaction);
    } else {
      after[index] = reaction;
    }
  }
  return List<ChatMessageReaction>.unmodifiable(after);
}

class ChatThreadMutations {
  ChatThreadMutations({
    required this.actions,
    required this.change,
    required this.readMessages,
    required this.writeMessages,
    required this.readSnapshot,
    required this.readCacheContiguous,
    required this.readWebImNeedsSession,
    required this.writeWebImNeedsSession,
    required this.readReverifyingWebIm,
    required this.writeReverifyingWebIm,
    required this.messageRowKeys,
    required this.messageActions,
  });

  final ChatThreadActions actions;
  final void Function(VoidCallback) change;
  final List<ChatMessage> Function() readMessages;
  final void Function(List<ChatMessage>) writeMessages;
  final MessageSnapshot<ChatMessage>? Function() readSnapshot;
  final bool Function() readCacheContiguous;
  final bool Function() readWebImNeedsSession;
  final void Function(bool) writeWebImNeedsSession;
  final bool Function() readReverifyingWebIm;
  final void Function(bool) writeReverifyingWebIm;
  final Map<String, dynamic> messageRowKeys;
  final Set<String> messageActions;

  final groupMessageEnrichments = <String, List<ChatLink>>{};
  final groupMessageReactions = <String, List<ChatMessageReaction>>{};
  final _dmEnrichAttempts = <(String?, String)>{};
  final _groupEnrichAttempts = <(String?, String)>{};
  final locallyDeletedIds = <String>{};
  Future<bool>? _webImRenewal;

  void reset() {
    groupMessageEnrichments.clear();
    groupMessageReactions.clear();
    _groupEnrichAttempts.clear();
    _dmEnrichAttempts.clear();
    locallyDeletedIds.clear();
    _webImRenewal = null;
  }

  List<ChatLink> effectiveLinks(ChatMessage message) => message.links.isNotEmpty
      ? message.links
      : (groupMessageEnrichments[message.id] ?? const <ChatLink>[]);

  List<ChatMessageReaction> effectiveReactions(ChatMessage message) =>
      groupMessageReactions[message.id] ?? message.reactions;

  bool hasActiveMessage(String id) =>
      readMessages().any((message) => message.id == id && !message.deleted);

  Future<void> persistMessages() async {
    final snapshot = readSnapshot();
    if (snapshot == null) return;
    await snapshot.write(readMessages().reversed.map((message) {
      if (message.deleted) return message;
      final reactions = groupMessageReactions[message.id];
      final reply = actions.messageReplies[message.id];
      return reactions == null && reply == null
          ? message
          : withChatMessageEnrichments(message,
              reactions: reactions, reply: reply);
    }), contiguous: !actions.explicitHistory && readCacheContiguous());
  }

  Future<void> reverifyWebIm() async {
    if (readReverifyingWebIm()) return;
    final thread = actions.threadIdentity;
    final action = actions.config.onReverifyWebIm ?? actions.config.onOpenSession;
    if (action == null) return;
    change(() => writeReverifyingWebIm(true));
    try {
      await action();
      if (!actions.mounted ||
          !actions.current ||
          actions.threadIdentity != thread) return;
      await enrichWebImDetails(readMessages(),
          force: true, allowSilentRenew: false);
    } finally {
      if (actions.mounted && actions.threadIdentity == thread) {
        change(() => writeReverifyingWebIm(false));
      }
    }
  }

  Future<void> enrichWebImDetails(
    List<ChatMessage> items, {
    String? maxBoundary,
    bool force = false,
    bool allowSilentRenew = true,
  }) async {
    final remote = actions.config.remote;
    if (remote == null || items.isEmpty || actions.explicitHistory) return;
    final thread = actions.threadIdentity;
    final group = actions.config.chat.group;
    final attempts = group ? _groupEnrichAttempts : _dmEnrichAttempts;
    final key = (maxBoundary, items.last.id);
    if (force) attempts.remove(key);
    if (!attempts.add(key)) return;
    if (attempts.length > 64) attempts.remove(attempts.first);
    final previousReactions = group && groupMessageReactions.isNotEmpty
        ? Map.of(groupMessageReactions)
        : const <String, List<ChatMessageReaction>>{};
    try {
      final fetched = group
          ? await remote.queryGroupMessageDetails(actions.config.chat.id,
              maxMid: maxBoundary, count: 40)
          : null;
      final replies = fetched?.replies ??
          await remote.queryDirectMessageReplies(actions.config.chat.id,
              maxId: maxBoundary, count: 40);
      if (!actions.mounted ||
          !actions.current ||
          actions.threadIdentity != thread) return;
      final hasGroupDetails = fetched != null &&
          (fetched.senderUids.isNotEmpty ||
              fetched.links.isNotEmpty ||
              fetched.reactions.isNotEmpty);
      if (replies.isEmpty && !hasGroupDetails && !readWebImNeedsSession()) {
        return;
      }
      change(() {
        writeWebImNeedsSession(false);
        final currentMessages = readMessages();
        for (final (index, message) in currentMessages.indexed) {
          if (message.deleted) continue;
          final id = message.id;
          if (replies[id] case final ref?) {
            actions.messageReplies[id] =
                mergeReplyRef(actions.messageReplies[id], ref);
          }
          if (fetched == null) continue;
          if (fetched.senderUids[id] case final senderUid?
              when message.senderUid == null) {
            currentMessages[index] =
                withChatMessageEnrichments(message, senderUid: senderUid);
          }
          if (fetched.links[id] case final links? when message.links.isEmpty) {
            groupMessageEnrichments[id] = links;
          }
          if (fetched.reactions[id] case final reactions?
              when identical(
                  previousReactions[id], groupMessageReactions[id])) {
            groupMessageReactions[id] = reactions;
          }
        }
      });
      if (hasGroupDetails || replies.isNotEmpty) await persistMessages();
    } catch (error) {
      if (!actions.mounted ||
          !actions.current ||
          actions.threadIdentity != thread) return;
      attempts.remove(key);
      if (error is FeedException && error.needsSession) {
        final renew = actions.config.onRenewWebIm;
        if (allowSilentRenew && renew != null) {
          final pending = _webImRenewal ??=
              Future<bool>.sync(renew).catchError((Object _) => false);
          final renewed = await pending;
          if (identical(_webImRenewal, pending)) _webImRenewal = null;
          if (!actions.mounted ||
              !actions.current ||
              actions.threadIdentity != thread) return;
          if (renewed) {
            await enrichWebImDetails(items,
                maxBoundary: maxBoundary, force: true, allowSilentRenew: false);
            return;
          }
        }
        change(() => writeWebImNeedsSession(true));
      }
    }
  }

  Future<void> removeMessage(ChatMessage message,
      {required bool recall}) async {
    final remote = actions.config.remote;
    final id = message.id;
    if (remote == null || !hasActiveMessage(id) || !messageActions.add(id)) {
      return;
    }
    final thread = actions.threadIdentity;
    final chat = actions.config.chat;
    final owner = actions.config.api.uid;
    try {
      if (recall) {
        await remote.recallMessage(
            group: chat.group, chatId: chat.id, messageId: id);
      } else {
        await remote.deleteMessage(
            group: chat.group, chatId: chat.id, messageId: id);
      }
      AppMutationBus.instance
          .markDirty(AppMutationDomain.chats, ownerUid: owner);
      if (!actions.mounted ||
          !actions.current ||
          actions.threadIdentity != thread) return;
      change(() {
        final currentMessages = readMessages();
        for (final item in currentMessages) {
          if (item.id != id) continue;
          for (final link in effectiveLinks(item)) {
            actions.effects.forgetLink(link);
          }
        }
        actions.messageReplies.remove(id);
        messageRowKeys.remove(id);
        if (actions.replyTarget?.id == id) actions.replyTarget = null;
        groupMessageEnrichments.remove(id);
        groupMessageReactions.remove(id);
        if (recall) {
          writeMessages([
            for (final item in currentMessages)
              if (item.id != id)
                item
              else
                deletedChatMessageRecord(item,
                    text: '你撤回了一条消息', isNotice: true),
          ]);
        } else {
          locallyDeletedIds.add(id);
          writeMessages(
              currentMessages.where((item) => item.id != id).toList());
        }
      });
      if (recall) actions.effects.onRecalled();
      await persistMessages();
    } finally {
      if (actions.threadIdentity == thread) messageActions.remove(id);
    }
  }

  Future<void> toggleReaction(ChatMessage message, String name) async {
    final remote = actions.config.remote;
    final id = message.id;
    if (remote == null ||
        !actions.config.chat.group ||
        !actions.current ||
        !hasActiveMessage(id) ||
        !messageActions.add(id)) return;
    final thread = actions.threadIdentity;
    try {
      final currentMessage =
          readMessages().firstWhere((item) => item.id == id);
      final reactions = effectiveReactions(currentMessage);
      final existingIndex = reactions.indexWhere((item) => item.name == name);
      final remove = existingIndex >= 0 && reactions[existingIndex].selected;
      await remote.setGroupMessageAttitude(
          gid: actions.config.chat.id, mid: id, attitude: name, remove: remove);
      if (!actions.mounted ||
          !actions.current ||
          actions.threadIdentity != thread ||
          !hasActiveMessage(id)) return;
      final currentMessages = readMessages();
      final latest = currentMessages.firstWhere((item) => item.id == id);
      final saved = applyChatReactionToggle(
        effectiveReactions(latest),
        name,
        remove: remove,
      );
      actions.effects.onReacted();
      change(() {
        groupMessageReactions[id] = saved;
        writeMessages([
          for (final item in currentMessages)
            if (item.id == id)
              withChatMessageEnrichments(item, reactions: saved)
            else
              item,
        ]);
      });
      await persistMessages();
    } catch (error) {
      if (actions.mounted &&
          actions.current &&
          actions.threadIdentity == thread) {
        actions.effects
            .onActionError(messageActionError(error, Copy.chatReactFailed));
      }
    } finally {
      if (actions.threadIdentity == thread) messageActions.remove(id);
    }
  }
}
