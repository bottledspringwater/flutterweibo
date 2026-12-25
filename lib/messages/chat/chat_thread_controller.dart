import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../feed/feed_data.dart';
import '../../l10n/ui_text.dart';
import '../../session/app_mutation_bus.dart';
import '../../ui/app_ui.dart';
import '../chat_api.dart';
import '../chat_links.dart';
import '../chat_remote_api.dart';
import '../message_cache.dart';
import 'chat_shared_helpers.dart';
import 'chat_thread_actions.dart';

class ChatThreadController extends ChatThreadActions {
  ChatThreadController(super.config, super.effects);
  ChatGroupInfo? _cachedGroupInfo;
  Future<ChatGroupInfo?> loadGroupMembersForMention() async {
    final remote = config.remote;
    if (!mounted || !current || !config.chat.group || remote == null)
      return null;
    if (_cachedGroupInfo != null) return _cachedGroupInfo;
    final thread = threadIdentity;
    final info = await remote.groupInfo(config.chat.id);
    if (!mounted ||
        !current ||
        threadIdentity != thread ||
        config.remote != remote) return null;
    return _cachedGroupInfo = info;
  }

  void invalidateGroupInfo() => _cachedGroupInfo = null;

  void cancelReply() => change(() => replyTarget = null);
  void replyTo(ChatReplyRef ref) => change(() => replyTarget = ref);
  void dismissWebImBanner() => change(() => webImBannerDismissed = true);
  @override
  Future<void> refreshAfterSend() => load(afterSend: true);
  bool _syncStarted = false;
  bool _confirmingHistory = false;
  late Future<void> _cacheRestoration;
  bool _cacheRestored = false;
  bool _cacheContiguous = true;
  MessageSnapshot<ChatMessage>? _snapshot;
  final scroll = ScrollController();
  bool awayFromLatest = false;
  int unreadWhileAway = 0;
  List<ChatMessage> messages = [];
  @override
  bool loading = false;
  bool older = true;
  bool ready = false;
  Object? readError;
  bool retryOlder = false;

  void _onScrollChanged() {
    if (!scroll.hasClients || scroll.positions.length != 1) return;
    final away = scroll.offset > 480.0;
    if (away != awayFromLatest || (!away && unreadWhileAway != 0)) {
      change(() {
        awayFromLatest = away;
        if (!away) unreadWhileAway = 0;
      });
    }
  }

  Future<void> jumpToLatest(BuildContext context) async {
    change(() {
      unreadWhileAway = 0;
      awayFromLatest = false;
    });
    if (!scroll.hasClients || scroll.positions.length != 1) return;
    final target = scroll.position.minScrollExtent;
    if (appReduceMotion(context)) {
      scroll.jumpTo(target);
    } else {
      await scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void initialize() {
    scroll.addListener(_onScrollChanged);
    _snapshot = config.cache?.thread(config.api.uid, config.chat);
    _cacheRestoration = _restoreMessages();
    initializeDraft();
    _open();
    if (config.cache != null && !explicitHistory) {
      startThreadSync();
    }
  }

  @override
  void startThreadSync() {
    if (_syncStarted) return;
    _syncStarted = true;
    effects.startMessageSync(() => load(silent: messages.isNotEmpty));
  }

  void updateConfig(ChatThreadConfig next) {
    final oldWidget = config;
    if (oldWidget.remote != next.remote) invalidateGroupInfo();
    config = next;
    if ((
          oldWidget.api,
          oldWidget.chat.id,
          oldWidget.chat.group,
          oldWidget.chat.request
        ) !=
        (config.api, config.chat.id, config.chat.group, config.chat.request)) {
      threadRevision++;
      invalidateGroupInfo();
      pendingAtAll = false;
      effects.onThreadChanged();
      connectedThread = null;
      _groupMessageEnrichments.clear();
      _groupMessageReactions.clear();
      _groupEnrichAttempts.clear();
      _webImRenewal = null;
      webImNeedsSession = false;
      reverifyingWebIm = false;
      webImBannerDismissed = false;
      _dmEnrichAttempts.clear();
      messageReplies.clear();
      messageRowKeys.clear();
      replyTarget = null;
      awayFromLatest = false;
      unreadWhileAway = 0;
      messageActions.clear();
      _locallyDeletedIds.clear();
      messages = [];
      _cacheContiguous = true;
      older = true;
      ready = loading = retryOlder = _cacheRestored = false;
      readError = null;
      _snapshot = config.cache?.thread(config.api.uid, config.chat);
      _cacheRestoration = _restoreMessages();
      unawaited(_open());
      if (config.cache != null && !explicitHistory) startThreadSync();
    }
  }

  @override
  void dispose() {
    scroll.removeListener(_onScrollChanged);
    scroll.dispose();
    super.dispose();
  }

  Future<void> _restoreMessages() async {
    final thread = threadIdentity;
    try {
      final snapshot = _snapshot;
      if (snapshot != null) {
        final savedState = await snapshot.readState();
        if (!mounted || !current || threadIdentity != thread) return;
        if (messages.isEmpty) {
          change(() {
            _cacheContiguous = explicitHistory || savedState.contiguous;
            messages = savedState.items.reversed.toList();
            for (final message in messages) {
              if (message.reply case final reply?)
                messageReplies[message.id] = reply;
            }
          });
        }
      }
    } finally {
      if (mounted && threadIdentity == thread) _cacheRestored = true;
    }
  }

  Future<void> _open() async {
    final thread = threadIdentity;
    if (!_cacheRestored) await _cacheRestoration;
    if (!mounted || !current || threadIdentity != thread) return;
    if (!explicitHistory) await load(silent: messages.isNotEmpty);
    if (mounted && threadIdentity == thread) change(() => ready = true);
  }

  Future<void> requestHistory({bool older = false}) async {
    final requestedThread = threadIdentity;
    if (loading || sending || !current || _confirmingHistory) return;
    if (explicitHistory) {
      _confirmingHistory = true;
      bool accepted;
      try {
        accepted = await effects.confirmHistory();
      } finally {
        _confirmingHistory = false;
      }
      if (!accepted) return;
    }
    if (!mounted ||
        !current ||
        loading ||
        sending ||
        threadIdentity != requestedThread) return;
    if (!older) change(effects.clearPreviews);
    await load(older: older, userInitiated: true);
  }

  Future<void> load(
      {bool older = false,
      bool silent = false,
      bool afterSend = false,
      bool userInitiated = false}) async {
    final requestedThread = threadIdentity;
    if (explicitHistory && !userInitiated && !afterSend) return;
    if (!mounted || !current) return;
    if (loading || (sending && !afterSend)) return;
    change(() {
      loading = true;
      if (!silent) {
        readError = null;
        retryOlder = older;
      }
    });
    try {
      if (!_cacheRestored) await _cacheRestoration;
      if (!mounted || !current || threadIdentity != requestedThread) return;
      final boundary = older ? messages.firstOrNull?.id : null;
      final batch = await config.api.history(config.chat,
          olderThan: boundary,
          userInitiated: userInitiated || afterSend || serviceConnected);
      if (!mounted || !current || threadIdentity != requestedThread) return;
      final previous = {for (final item in messages) item.id: item};
      final incoming = <String, ChatMessage>{};
      for (final item in batch) {
        if (_locallyDeletedIds.contains(item.id)) continue;
        final old = previous[item.id];
        if (item.deleted || old?.deleted == true) {
          messageReplies.remove(item.id);
        }
        incoming[item.id] = old != null && (item.deleted || old.deleted)
            ? (
                id: old.id,
                sender: old.sender,
                senderUid: old.senderUid ?? item.senderUid,
                text: old.text,
                mine: old.mine,
                senderAvatar: old.senderAvatar,
                showMemberAvatar: old.showMemberAvatar,
                isNotice: old.isNotice,
                deleted: true,
                links:
                    !old.deleted && old.links.isEmpty ? item.links : old.links,
                reply: null,
                reactions: const <ChatMessageReaction>[],
                image: null,
                attachment: null,
                sentAt: old.sentAt ?? item.sentAt,
              )
            : old != null &&
                    ((item.reply == null && old.reply != null) ||
                        (item.senderUid == null && old.senderUid != null))
                ? _withEnrichments(item,
                    reply: item.reply ?? old.reply,
                    senderUid: item.senderUid ?? old.senderUid)
                : item;
      }
      final added = incoming.keys.any((id) => !previous.containsKey(id));
      final merged = older ? {...incoming, ...previous} : {...previous};
      var hasOlder = older ? added : this.older;
      if (!older && !explicitHistory) {
        if (incoming.isEmpty) {
          if (batch.isEmpty &&
              (previous.isEmpty ||
                  (userInitiated && _locallyDeletedIds.isEmpty))) {
            merged.clear();
            _cacheContiguous = true;
            hasOlder = false;
          }
        } else {
          BigInt? bound(Iterable<String> ids, {required bool minimum}) {
            BigInt? result;
            for (final id in ids) {
              final value = BigInt.tryParse(id);
              if (value == null) return null;
              if (result == null ||
                  (minimum ? value < result : value > result)) {
                result = value;
              }
            }
            return result;
          }

          final maxPreviousId = bound(previous.keys, minimum: false);
          final minIncomingId = bound(incoming.keys, minimum: true);
          final overlapsPrevious = previous.isEmpty ||
              incoming.keys.any(previous.containsKey) ||
              (minIncomingId != null &&
                  maxPreviousId != null &&
                  minIncomingId <= maxPreviousId);
          if (userInitiated || !overlapsPrevious || !_cacheContiguous) {
            // Unmarked snapshots may already contain disconnected history.
            // Only trust cached rows within the latest numeric window.
            if (userInitiated || !overlapsPrevious || minIncomingId == null) {
              merged.clear();
            } else {
              merged.removeWhere((id, _) {
                final value = BigInt.tryParse(id);
                return value == null || value < minIncomingId;
              });
            }
            _cacheContiguous = true;
            hasOlder = true;
          }
        }
      }
      merged.addAll(incoming);
      // A refreshed window can overlap the cached window or contain gaps.
      // Order the merged numeric Weibo message IDs chronologically.
      final ordered = merged.values.toList();
      final numericIds = {
        for (final item in ordered) item.id: BigInt.tryParse(item.id),
      };
      if (numericIds.values.every((id) => id != null)) {
        ordered.sort((a, b) => numericIds[a.id]!.compareTo(numericIds[b.id]!));
      }
      var newPeerMessagesWhileAway = 0;
      if (!older && previous.isNotEmpty && awayFromLatest) {
        BigInt? prevMax;
        var allNumeric = true;
        for (final id in previous.keys) {
          final parsed = BigInt.tryParse(id);
          if (parsed == null) {
            allNumeric = false;
            break;
          }
          if (prevMax == null || parsed > prevMax) prevMax = parsed;
        }
        for (final item in incoming.values) {
          if (previous.containsKey(item.id) ||
              item.mine ||
              item.deleted ||
              item.isNotice) {
            continue;
          }
          if (allNumeric && prevMax != null) {
            final parsed = BigInt.tryParse(item.id);
            if (parsed != null && parsed <= prevMax) continue;
          }
          newPeerMessagesWhileAway++;
        }
      }
      change(() {
        if (older || !retryOlder) {
          readError = null;
          retryOlder = older;
        }
        this.older = hasOlder;
        messages = ordered;
        if (newPeerMessagesWhileAway > 0 && awayFromLatest) {
          unreadWhileAway += newPeerMessagesWhileAway;
        }
      });
      unawaited(_enrichWebImDetails(older ? batch : ordered,
          maxBoundary: boundary, force: userInitiated || afterSend));
      await _persistMessages();
    } catch (error) {
      if (mounted && current && threadIdentity == requestedThread) {
        if (!silent) change(() => readError = errorText(error));
        if (messages.isNotEmpty)
          unawaited(_enrichWebImDetails(messages, force: false));
      }
    } finally {
      if (mounted && threadIdentity == requestedThread)
        change(() => loading = false);
    }
  }

  final _groupMessageEnrichments = <String, List<ChatLink>>{};
  final _groupMessageReactions = <String, List<ChatMessageReaction>>{};
  final _dmEnrichAttempts = <(String?, String)>{};
  final messageRowKeys = <String, GlobalKey>{};
  Future<bool>? _webImRenewal;
  bool webImNeedsSession = false;
  bool reverifyingWebIm = false;
  bool webImBannerDismissed = false;
  final _groupEnrichAttempts = <(String?, String)>{};
  final messageActions = <String>{};
  final _locallyDeletedIds = <String>{};

  List<ChatLink> effectiveLinks(ChatMessage message) => message.links.isNotEmpty
      ? message.links
      : (_groupMessageEnrichments[message.id] ?? const <ChatLink>[]);

  List<ChatMessageReaction> effectiveReactions(ChatMessage message) =>
      _groupMessageReactions[message.id] ?? message.reactions;

  ChatMessage _withEnrichments(ChatMessage message,
          {String? senderUid,
          List<ChatMessageReaction>? reactions,
          ChatReplyRef? reply}) =>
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

  Future<void> _persistMessages() async {
    await _snapshot?.write(messages.reversed.map((message) {
      if (message.deleted) return message;
      final reactions = _groupMessageReactions[message.id];
      final reply = messageReplies[message.id];
      return reactions == null && reply == null
          ? message
          : _withEnrichments(message, reactions: reactions, reply: reply);
    }), contiguous: !explicitHistory && _cacheContiguous);
  }

  Future<void> reverifyWebIm() async {
    if (reverifyingWebIm) return;
    final thread = threadIdentity;
    final action = config.onReverifyWebIm ?? config.onOpenSession;
    if (action == null) return;
    change(() => reverifyingWebIm = true);
    try {
      await action();
      if (!mounted || !current || threadIdentity != thread) return;
      await _enrichWebImDetails(messages, force: true, allowSilentRenew: false);
    } finally {
      if (mounted && threadIdentity == thread) {
        change(() => reverifyingWebIm = false);
      }
    }
  }

  Future<void> _enrichWebImDetails(List<ChatMessage> items,
      {String? maxBoundary,
      bool force = false,
      bool allowSilentRenew = true}) async {
    final remote = config.remote;
    if (remote == null || items.isEmpty || explicitHistory) return;
    final thread = threadIdentity;
    final group = config.chat.group;
    final attempts = group ? _groupEnrichAttempts : _dmEnrichAttempts;
    final key = (maxBoundary, items.last.id);
    if (force) attempts.remove(key);
    if (!attempts.add(key)) return;
    if (attempts.length > 64) attempts.remove(attempts.first);
    final previousReactions = Map.of(_groupMessageReactions);
    try {
      final fetched = group
          ? await remote.queryGroupMessageDetails(config.chat.id,
              maxMid: maxBoundary, count: 40)
          : null;
      final replies = fetched?.replies ??
          await remote.queryDirectMessageReplies(config.chat.id,
              maxId: maxBoundary, count: 40);
      if (!mounted || !current || threadIdentity != thread) return;
      final hasGroupDetails = fetched != null &&
          (fetched.senderUids.isNotEmpty ||
              fetched.links.isNotEmpty ||
              fetched.reactions.isNotEmpty);
      if (replies.isEmpty && !hasGroupDetails && !webImNeedsSession) return;
      change(() {
        webImNeedsSession = false;
        for (final (index, message) in messages.indexed) {
          if (message.deleted) continue;
          final id = message.id;
          if (replies[id] case final ref?) {
            messageReplies[id] = mergeReplyRef(messageReplies[id], ref);
          }
          if (fetched == null) continue;
          if (fetched.senderUids[id] case final senderUid?
              when message.senderUid == null) {
            messages[index] = _withEnrichments(message, senderUid: senderUid);
          }
          if (fetched.links[id] case final links? when message.links.isEmpty) {
            _groupMessageEnrichments[id] = links;
          }
          if (fetched.reactions[id] case final reactions?
              when identical(
                  previousReactions[id], _groupMessageReactions[id])) {
            _groupMessageReactions[id] = reactions;
          }
        }
      });
      if (hasGroupDetails || replies.isNotEmpty) await _persistMessages();
    } catch (error) {
      if (!mounted || !current || threadIdentity != thread) return;
      attempts.remove(key);
      if (error is FeedException && error.needsSession) {
        final renew = config.onRenewWebIm;
        if (allowSilentRenew && renew != null) {
          final pending = _webImRenewal ??=
              Future<bool>.sync(renew).catchError((Object _) => false);
          final renewed = await pending;
          if (identical(_webImRenewal, pending)) _webImRenewal = null;
          if (!mounted || !current || threadIdentity != thread) return;
          if (renewed) {
            await _enrichWebImDetails(items,
                maxBoundary: maxBoundary, force: true, allowSilentRenew: false);
            return;
          }
        }
        change(() => webImNeedsSession = true);
      }
    }
  }

  bool hasActiveMessage(String id) =>
      messages.any((message) => message.id == id && !message.deleted);

  Future<void> removeMessage(ChatMessage message,
      {required bool recall}) async {
    final remote = config.remote;
    final id = message.id;
    if (remote == null || !hasActiveMessage(id) || !messageActions.add(id))
      return;
    final thread = threadIdentity;
    final chat = config.chat;
    final owner = config.api.uid;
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
      if (!mounted || !current || threadIdentity != thread) return;
      change(() {
        for (final item in messages.where((item) => item.id == id)) {
          for (final link in effectiveLinks(item)) {
            effects.forgetLink(link);
          }
        }
        messageReplies.remove(id);
        messageRowKeys.remove(id);
        if (replyTarget?.id == id) replyTarget = null;
        _groupMessageEnrichments.remove(id);
        _groupMessageReactions.remove(id);
        if (recall) {
          messages = [
            for (final item in messages)
              if (item.id != id)
                item
              else
                (
                  id: item.id,
                  sender: item.sender,
                  senderUid: item.senderUid,
                  text: '',
                  mine: item.mine,
                  senderAvatar: item.senderAvatar,
                  showMemberAvatar: item.showMemberAvatar,
                  isNotice: item.isNotice,
                  deleted: true,
                  links: const <ChatLink>[],
                  reply: null,
                  reactions: const <ChatMessageReaction>[],
                  image: null,
                  attachment: null,
                  sentAt: item.sentAt,
                ),
          ];
        } else {
          _locallyDeletedIds.add(id);
          messages = messages.where((item) => item.id != id).toList();
        }
      });
      if (recall) {
        effects.onRecalled();
      }
      await _persistMessages();
    } finally {
      if (threadIdentity == thread) messageActions.remove(id);
    }
  }

  Future<void> toggleReaction(ChatMessage message, String name) async {
    final remote = config.remote;
    final id = message.id;
    if (remote == null ||
        !config.chat.group ||
        !current ||
        !hasActiveMessage(id) ||
        !messageActions.add(id)) return;
    final thread = threadIdentity;
    try {
      final currentMessage = messages.firstWhere((item) => item.id == id);
      final reactions = effectiveReactions(currentMessage);
      final existing = reactions.where((item) => item.name == name).firstOrNull;
      final remove = existing?.selected == true;
      await remote.setGroupMessageAttitude(
          gid: config.chat.id, mid: id, attitude: name, remove: remove);
      if (!mounted ||
          !current ||
          threadIdentity != thread ||
          !hasActiveMessage(id)) return;
      final latest = messages.firstWhere((item) => item.id == id);
      final after = List<ChatMessageReaction>.of(effectiveReactions(latest));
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
      effects.onReacted();
      final saved = List<ChatMessageReaction>.unmodifiable(after);
      change(() {
        _groupMessageReactions[id] = saved;
        messages = [
          for (final item in messages)
            if (item.id == id)
              _withEnrichments(item, reactions: saved)
            else
              item,
        ];
      });
      await _persistMessages();
    } catch (error) {
      if (mounted && current && threadIdentity == thread) {
        effects.onActionError(messageActionError(error, Copy.chatReactFailed));
      }
    } finally {
      if (threadIdentity == thread) messageActions.remove(id);
    }
  }
}
