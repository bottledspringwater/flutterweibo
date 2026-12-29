import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:path_provider/path_provider.dart';

import '../../l10n/copy.dart';
import '../../session/app_mutation_bus.dart';
import '../../ui/app_ui.dart';
import '../chat_api.dart';
import '../chat_links.dart';
import '../chat_remote_api.dart';
import '../message_cache.dart';
import 'chat_outbox_store.dart';
import 'chat_shared_helpers.dart';
import 'chat_thread_actions.dart';
import 'chat_thread_mutations.dart';

export 'chat_thread_mutations.dart'
    show
        applyChatReactionToggle,
        deletedChatMessageRecord,
        withChatMessageEnrichments;

BigInt? _idWindowBound(Iterable<String> ids, {required bool minimum}) {
  BigInt? result;
  for (final id in ids) {
    final value = BigInt.tryParse(id);
    if (value == null) return null;
    if (result == null || (minimum ? value < result : value > result)) {
      result = value;
    }
  }
  return result;
}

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
  Future<void> _cacheRestoration = Future<void>.value();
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

  final messageRowKeys = <String, GlobalKey>{};
  bool webImNeedsSession = false;
  bool reverifyingWebIm = false;
  bool webImBannerDismissed = false;
  final messageActions = <String>{};

  late final ChatThreadMutations _mutations = ChatThreadMutations(
    actions: this,
    change: change,
    readMessages: () => messages,
    writeMessages: (value) => messages = value,
    readSnapshot: () => _snapshot,
    readCacheContiguous: () => _cacheContiguous,
    readWebImNeedsSession: () => webImNeedsSession,
    writeWebImNeedsSession: (value) => webImNeedsSession = value,
    readReverifyingWebIm: () => reverifyingWebIm,
    writeReverifyingWebIm: (value) => reverifyingWebIm = value,
    messageRowKeys: messageRowKeys,
    messageActions: messageActions,
  );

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

  @override
  late ChatOutboxStore outbox;
  List<ChatFailedMessage> get failedOutbox => outbox.items;

  void _openOutbox() {
    final store = outbox = ChatOutboxStore(
      config.cache == null && config.drafts == null
          ? null
          : getApplicationSupportDirectory,
      config.api.uid,
      config.chat,
    );
    unawaited(store.load().then((_) {
      if (mounted && current && store == outbox) notifyListeners();
    }));
  }

  Future<void> deleteFailedMessage(String localId) async {
    if (!mounted || !current || sending) return;
    final item = failedOutbox.where((m) => m.localId == localId).firstOrNull;
    if (item == null || item.retrying) return;
    await outbox.remove(item);
    if (mounted && current) notifyListeners();
  }

  Future<void> retryFailedMessage(String localId) async {
    if (!mounted || !current || sending || picking || loading) return;
    final item = failedOutbox.where((m) => m.localId == localId).firstOrNull;
    if (item == null || item.retrying) return;
    final store = outbox;
    final thread = threadIdentity;
    bool active() => mounted && current && threadIdentity == thread;
    final structured = item.paths.isEmpty && (item.atAll || item.reply != null);
    if (structured && config.remote == null) {
      effects.onReplyUnavailable();
      return;
    }
    change(() => sending = retryingOutbox = item.retrying = true);
    try {
      final id = await store.resend(item, config.api, config.remote, active);
      if (!active()) return;
      if (id != null && item.reply != null) messageReplies[id] = item.reply!;
      AppMutationBus.instance
          .markDirty(AppMutationDomain.chats, ownerUid: store.uid);
      effects.onSent();
      if (explicitHistory) {
        connectedThread = thread;
        startThreadSync();
      }
      await refreshAfterSend();
    } catch (error) {
      final detail =
          messageActionError(error, Copy.deliveryCouldNotBeConfirmedRefreshThe);
      await store.updateError(item, detail);
    } finally {
      item.retrying = false;
      if (mounted && threadIdentity == thread) {
        change(() => sending = retryingOutbox = false);
      }
    }
  }

  void initialize() {
    _openOutbox();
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
      sending = retryingOutbox = false;
      discardEphemeralOutbox();
      _openOutbox();
      invalidateGroupInfo();
      pendingAtAll = false;
      effects.onThreadChanged();
      connectedThread = null;
      _mutations.reset();
      webImNeedsSession = false;
      reverifyingWebIm = false;
      webImBannerDismissed = false;
      messageReplies.clear();
      messageRowKeys.clear();
      replyTarget = null;
      awayFromLatest = false;
      unreadWhileAway = 0;
      messageActions.clear();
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
    messageRowKeys.clear();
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

  Future<void> load({
    bool older = false,
    bool silent = false,
    bool afterSend = false,
    bool userInitiated = false,
  }) async {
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
        if (_mutations.locallyDeletedIds.contains(item.id)) continue;
        final old = previous[item.id];
        if (item.deleted || old?.deleted == true) {
          messageReplies.remove(item.id);
        }
        if (old != null && old.deleted && !item.deleted && item.isNotice) {
          incoming[item.id] = item;
          continue;
        }
        incoming[item.id] = old != null && (item.deleted || old.deleted)
            ? deletedChatMessageRecord(
                old,
                text: item.text.trim().isNotEmpty && item.text != '此消息类型暂不支持显示'
                    ? item.text
                    : old.text,
                senderUid: old.senderUid ?? item.senderUid,
                links:
                    !old.deleted && old.links.isEmpty ? item.links : old.links,
                sentAt: old.sentAt ?? item.sentAt,
              )
            : old != null &&
                    ((item.reply == null && old.reply != null) ||
                        (item.senderUid == null && old.senderUid != null))
                ? withChatMessageEnrichments(item,
                    reply: item.reply ?? old.reply,
                    senderUid: item.senderUid ?? old.senderUid)
                : item;
      }
      final added = incoming.keys.any((id) => !previous.containsKey(id));
      final merged = older ? {...incoming, ...previous} : {...previous};
      var hasOlder = older ? added : this.older;
      BigInt? maxPreviousId;
      var maxPreviousComputed = false;
      if (!older && !explicitHistory) {
        if (incoming.isEmpty) {
          if (batch.isEmpty &&
              (previous.isEmpty ||
                  (userInitiated && _mutations.locallyDeletedIds.isEmpty))) {
            merged.clear();
            _cacheContiguous = true;
            hasOlder = false;
          }
        } else {
          maxPreviousId = _idWindowBound(previous.keys, minimum: false);
          maxPreviousComputed = true;
          final minIncomingId = _idWindowBound(incoming.keys, minimum: true);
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
      final numericIds = <String, BigInt>{};
      var allOrderedNumeric = true;
      for (final item in ordered) {
        final parsed = BigInt.tryParse(item.id);
        if (parsed == null) {
          allOrderedNumeric = false;
          break;
        }
        numericIds[item.id] = parsed;
      }
      if (allOrderedNumeric) {
        ordered.sort((a, b) => numericIds[a.id]!.compareTo(numericIds[b.id]!));
      }
      var newPeerMessagesWhileAway = 0;
      if (!older && previous.isNotEmpty && awayFromLatest) {
        final prevMax = maxPreviousComputed
            ? maxPreviousId
            : _idWindowBound(previous.keys, minimum: false);
        for (final item in incoming.values) {
          if (previous.containsKey(item.id) ||
              item.mine ||
              item.deleted ||
              item.isNotice) {
            continue;
          }
          if (prevMax != null) {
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
      unawaited(_mutations.enrichWebImDetails(older ? batch : ordered,
          maxBoundary: boundary, force: userInitiated || afterSend));
      await _mutations.persistMessages();
    } catch (error) {
      if (mounted && current && threadIdentity == requestedThread) {
        if (!silent) change(() => readError = errorText(error));
        if (messages.isNotEmpty) {
          unawaited(_mutations.enrichWebImDetails(messages, force: false));
        }
      }
    } finally {
      if (mounted && threadIdentity == requestedThread) {
        change(() => loading = false);
      }
    }
  }

  List<ChatLink> effectiveLinks(ChatMessage message) =>
      _mutations.effectiveLinks(message);

  List<ChatMessageReaction> effectiveReactions(ChatMessage message) =>
      _mutations.effectiveReactions(message);

  Future<void> reverifyWebIm() => _mutations.reverifyWebIm();

  bool hasActiveMessage(String id) => _mutations.hasActiveMessage(id);

  Future<void> removeMessage(ChatMessage message, {required bool recall}) =>
      _mutations.removeMessage(message, recall: recall);

  Future<void> toggleReaction(ChatMessage message, String name) =>
      _mutations.toggleReaction(message, name);
}
