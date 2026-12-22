import 'chat_composer.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';
import '../detail/original_post_draft.dart';
import '../feed/floating_video_overlay.dart';
import '../feed/image_viewer.dart';
import '../feed/media_viewer_surface.dart';
import '../feed/video_viewer.dart';
import '../reading/media_cache.dart';
import '../reading/reading_history.dart';
import '../reading/reading_store.dart';
import '../reading/cached_image.dart';
import '../detail/post_detail_api.dart';
import '../detail/post_detail_page.dart';
import '../widgets/auto_pagination.dart';
import '../l10n/ui_text.dart';
import '../l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../emoji/emoji_text.dart';
import '../emoji/safe_emoji_text.dart';
import '../feed/feed_data.dart';
import '../feed/post_embed_cards.dart';
import '../sharing/share_menu.dart';
import '../session/app_mutation_bus.dart';
import 'chat_api.dart';
import 'chat_recall_settings.dart';
import 'chat_links.dart';
import 'chat_draft_store.dart';
import 'chat_remote_api.dart';
import 'chat_group_page.dart';
import 'message_list_row.dart';
import 'chat_file_attachment.dart';
import 'chat_attachment_viewer.dart';
import 'chat_files.dart';
import 'chat_media_bubbles.dart';
import 'chat_voice_recorder.dart';
import 'message_cache.dart';
import 'message_sync.dart';
import '../ui/app_ui.dart';
import '../ui/app_theme_data.dart'
    show appCapsuleRadius, appCardRadius, appInputRadius;

ChatReplyRef _mergeReplyRef(ChatReplyRef? existing, ChatReplyRef incoming) {
  if (existing == null || existing.id != incoming.id) return incoming;
  return (
    id: incoming.id,
    sender: incoming.sender.isNotEmpty ? incoming.sender : existing.sender,
    text: incoming.text.isNotEmpty ? incoming.text : existing.text,
  );
}

const _chatFallbackSentinels = {
  '群聊',
  '微博用户',
  '此消息类型暂不支持显示',
};

String _localizeChatFallback(BuildContext context, String text) {
  final trimmed = text.trim();
  if (_chatFallbackSentinels.contains(trimmed)) {
    return ui(context, trimmed);
  }
  return text;
}

Object _errorText(Object error) => error is FeedException
    ? error.displayMessage
    : Copy.unableToLoadPleaseTryAgainLater;

class ChatInbox extends StatefulWidget {
  const ChatInbox({
    super.key,
    required this.api,
    this.scroll,
    this.leadingItems = const [],
    this.cache,
    this.draftStorage,
    this.remote,
    this.onOpenSession,
    this.onRenewWebIm,
    this.onReverifyWebIm,
    this.onSelected,
    this.onGroupUnreadObserved,
    this.onConversationRead,
    this.sessionListenable,
    this.isSessionVerified,
    this.markReadRevision = 0,
    this.syncRevision = 0,
  }) : _requests = false;
  const ChatInbox._requests({
    required this.api,
    this.cache,
    this.draftStorage,
    this.remote,
    this.onOpenSession,
    this.onRenewWebIm,
    this.onReverifyWebIm,
    this.sessionListenable,
    this.isSessionVerified,
  })  : _requests = true,
        scroll = null,
        onSelected = null,
        onGroupUnreadObserved = null,
        onConversationRead = null,
        leadingItems = const [],
        markReadRevision = 0,
        syncRevision = 0;
  final ChatApi api;
  final Future<void> Function(ChatConversation, ChatApi)? onSelected;
  final ValueChanged<int>? onGroupUnreadObserved;
  final void Function(ChatConversation chat, int clearedUnread)?
      onConversationRead;
  final MessageCache? cache;
  final FlutterSecureStorage? draftStorage;
  final ChatRemoteApi? remote;
  final Future<void> Function()? onOpenSession;
  final Future<bool> Function()? onRenewWebIm;
  final Future<void> Function()? onReverifyWebIm;
  final ScrollController? scroll;
  final List<Widget> leadingItems;
  final bool _requests;
  final Listenable? sessionListenable;
  final bool Function()? isSessionVerified;
  final int markReadRevision;
  final int syncRevision;

  @override
  State<ChatInbox> createState() => _ChatInboxState();
}

class _ChatInboxState extends State<ChatInbox> with MessageSync<ChatInbox> {
  late final _snapshot =
      widget.cache?.conversations(widget.api.uid, widget._requests);
  final _items = <(bool, String), ChatConversation>{};
  final _search = TextEditingController();
  String _query = '';
  int _page = 1;
  bool _loading = false, _more = true;
  bool _ready = false, _loadedOnline = false;
  // Error-only recovery requested while loading.
  bool _recoverAfterLoad = false;
  // A sync/refresh request that arrived mid-load (or while covered by a
  // thread) must run once the in-flight load ends and the inbox is visible,
  // even though the loaded data looks healthy.
  bool _syncAfterLoad = false;
  Object? _error;
  int _request = 0;
  bool _retryReset = false;
  Timer? _onlineTimer;
  int _onlineRequest = 0;
  List<ChatConversation> _online = [];
  bool _onlineLoading = false;
  bool _onlineFailed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
    startMessageSync(
      () {
        if (_loading) {
          _syncAfterLoad = true;
        } else {
          unawaited(_load(reset: true, silent: _items.isNotEmpty));
        }
      },
      hasFailed: () => _error != null,
    );
    _watchSession();
  }

  @override
  void didUpdateWidget(covariant ChatInbox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionListenable != widget.sessionListenable)
      _watchSession();
    if (oldWidget.markReadRevision != widget.markReadRevision) {
      _zeroAllUnread();
    }
    if (oldWidget.syncRevision != widget.syncRevision) {
      if (_loading) {
        _syncAfterLoad = true;
      } else {
        unawaited(_load(reset: true, silent: _items.isNotEmpty));
      }
    }
  }

  void _zeroAllUnread() {
    var changed = false;
    for (final entry in _items.entries.toList()) {
      final item = entry.value;
      if (item.unread > 0) {
        changed = true;
        _items[entry.key] = (
          id: item.id,
          group: item.group,
          request: item.request,
          title: item.title,
          preview: item.preview,
          unread: 0,
          avatar: item.avatar,
          ext: item.ext,
        );
      }
    }
    if (changed) {
      setState(() {});
      unawaited(_snapshot?.write(_items.values));
    }
  }

  void _watchSession() => watchMessageSession(widget.sessionListenable,
      () => widget.isSessionVerified?.call() == true, _recover);

  // The account builder may recreate the API while a request is in flight.
  // Both guarded APIs belong to the same keyed inbox and must still be current.
  bool _isCurrentApi(ChatApi api) =>
      mounted &&
      (identical(api, widget.api) ||
          (api.uid == widget.api.uid &&
              api.isCurrent != null &&
              widget.api.isCurrent?.call() == true)) &&
      api.isCurrent?.call() != false;

  void _recover() {
    if (_loadedOnline && _error == null) {
      _flushPendingSync();
      return;
    }
    if (_loading) {
      _recoverAfterLoad = true;
    } else {
      unawaited(_load(reset: true, silent: _items.isNotEmpty));
    }
  }

  /// Runs a deferred sync once no load is in flight and the inbox is visible.
  void _flushPendingSync() {
    if (!_syncAfterLoad || _loading || !messageViewVisible) return;
    _syncAfterLoad = false;
    unawaited(_load(reset: true, silent: _items.isNotEmpty));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reading the visibility subscribes this state to route/ticker changes,
    // which land here when a covering thread is popped.
    if (messageViewVisible && _syncAfterLoad) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _flushPendingSync());
    }
  }

  @override
  void dispose() {
    _onlineTimer?.cancel();
    _onlineRequest++;
    _search.dispose();
    super.dispose();
  }

  void _filter(String value) {
    final query = value.trim().toLowerCase();
    if (query == _query) return;
    _onlineTimer?.cancel();
    _onlineRequest++;
    setState(() {
      _query = query;
      _online = [];
      _onlineLoading = false;
      _onlineFailed = false;
    });
    if (query.isNotEmpty && widget.remote != null) {
      _onlineTimer = Timer(const Duration(milliseconds: 400), _searchOnline);
    }
  }

  Future<void> _searchOnline() async {
    final remote = widget.remote, query = _query, api = widget.api;
    if (remote == null || query.isEmpty || api.isCurrent?.call() == false)
      return;
    final request = ++_onlineRequest;
    bool current() => request == _onlineRequest && _isCurrentApi(api);
    setState(() {
      _onlineLoading = true;
      _onlineFailed = false;
    });
    try {
      final results = await remote.search(query);
      if (!current()) return;
      setState(() => _online =
          results.where((c) => !widget._requests || !c.group).toList());
    } catch (_) {
      if (current()) setState(() => _onlineFailed = true);
    } finally {
      if (mounted && request == _onlineRequest)
        setState(() => _onlineLoading = false);
    }
  }

  Widget _searchField(AppLocalizations strings) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: AppSearchField(
            controller: _search,
            onChanged: _filter,
            onSubmitted: (_) => FocusScope.of(context).unfocus(),
            hintText: widget._requests
                ? strings.chatSearchContacts
                : strings.chatSearchContactsAndGroups,
            clearTooltip: strings.chatClearSearch,
            clearIcon: Icons.close),
      );

  void _observeGroupUnread(Iterable<ChatConversation> items) {
    final groupUnread = items
        .where((item) => item.group && item.unread > 0)
        .fold<int>(0, (sum, item) => sum + item.unread);
    widget.onGroupUnreadObserved?.call(groupUnread);
  }

  Future<void> _openConversation(ChatConversation chat) async {
    final api = widget.api;
    if (api.isCurrent?.call() == false) return;
    if (widget.onSelected case final select?) {
      await select(chat, api);
      return;
    }
    final cache = widget.cache,
        storage = widget.draftStorage,
        remote = widget.remote;
    final left = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => ChatThread(
            onOpenSession: widget.onOpenSession,
            onRenewWebIm: widget.onRenewWebIm,
            onReverifyWebIm: widget.onReverifyWebIm,
            api: api,
            chat: chat,
            cache: cache,
            drafts:
                storage == null ? null : ChatDraftStore(storage, api.uid, chat),
            remote: remote)));
    if (left == true && _isCurrentApi(api)) {
      setState(() => _items.remove((chat.group, chat.id)));
      await _snapshot?.write(_items.values);
    } else if (_isCurrentApi(api)) {
      final key = (chat.group, chat.id);
      final currentItem = _items[key];
      if (currentItem != null && currentItem.unread > 0) {
        final cleared = currentItem.unread;
        setState(() {
          _items[key] = (
            id: currentItem.id,
            group: currentItem.group,
            request: currentItem.request,
            title: currentItem.title,
            preview: currentItem.preview,
            unread: 0,
            avatar: currentItem.avatar,
            ext: currentItem.ext,
          );
        });
        widget.onConversationRead?.call(currentItem, cleared);
        if (currentItem.group && !widget._requests) {
          _observeGroupUnread(_items.values);
        }
        await _snapshot?.write(_items.values);
      }
    }
    // A sync requested while the thread covered this inbox runs now.
    if (_isCurrentApi(api)) _flushPendingSync();
  }

  Future<void> _open() async {
    final snapshot = _snapshot;
    if (snapshot != null) {
      final items = await snapshot.read();
      if (!_isCurrentApi(widget.api)) return;
      setState(() {
        for (final item in items) {
          _items[(item.group, item.id)] = item;
        }
      });
    }
    _ready = true;
    await _load(reset: true, silent: _items.isNotEmpty);
  }

  Future<void> _load({bool reset = false, bool silent = false}) async {
    final api = widget.api;
    if (!_ready || !_isCurrentApi(api) || _loading || (!reset && !_more))
      return;
    final request = ++_request;
    bool current() => request == _request && _isCurrentApi(api);
    final page = reset ? 1 : _page;
    setState(() {
      _loading = true;
      if (!silent) {
        _retryReset = reset;
        _error = null;
      }
    });
    try {
      final result = await api.conversations(page, requests: widget._requests);
      if (!current()) return;
      setState(() {
        _loadedOnline = true;
        _error = null;
        _retryReset = reset;
        final incoming = <(bool, String), ChatConversation>{};
        for (final item in result.items) {
          if (widget._requests ? !item.group : item.group || !item.request) {
            incoming[(item.group, item.id)] = item;
          }
        }
        final added = incoming.keys.any((id) => !_items.containsKey(id));
        final merged = reset ? {...incoming, ..._items} : {..._items};
        merged.addAll(incoming);
        _items
          ..clear()
          ..addAll(merged);
        _page = page + 1;
        _more = result.more && (reset || added);
      });
      if (reset && !widget._requests) {
        _observeGroupUnread(result.items);
      }
      await _snapshot?.write(_items.values);
    } catch (error) {
      if (current()) {
        setState(() {
          _retryReset = reset;
          _error = _errorText(error);
        });
      }
    } finally {
      if (mounted && request == _request) {
        final recover = _recoverAfterLoad;
        _recoverAfterLoad = false;
        setState(() => _loading = false);
        if (_syncAfterLoad && messageViewVisible) {
          _flushPendingSync();
        } else if (recover && messageViewVisible) {
          _recover();
        }
      }
    }
  }

  Future<void> _openRequests() async {
    final api = widget.api;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const UiText(Copy.messageRequests)),
        body: SafeArea(
            child: ChatInbox._requests(
                onOpenSession: widget.onOpenSession,
                onRenewWebIm: widget.onRenewWebIm,
                onReverifyWebIm: widget.onReverifyWebIm,
                api: api,
                cache: widget.cache,
                draftStorage: widget.draftStorage,
                remote: widget.remote,
                sessionListenable: widget.sessionListenable,
                isSessionVerified: widget.isSessionVerified)),
      ),
    ));
    if (_isCurrentApi(api)) _recover();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final searching = _query.isNotEmpty;
    final conversations = _items.values
        .where((chat) =>
            !searching ||
            chat.title.toLowerCase().contains(_query) ||
            _localizeChatFallback(context, chat.title)
                .toLowerCase()
                .contains(_query) ||
            chat.id == _query)
        .toList();
    final visible = {for (final c in conversations) (c.group, c.id)};
    final online =
        _online.where((c) => !visible.contains((c.group, c.id))).toList();
    return AppRefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: AutoPagination(
          enabled: !searching && _ready && !_loading && _error == null && _more,
          progress: (_query, conversations.length),
          onLoadMore: _load,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            key: PageStorageKey(
                widget._requests ? 'chat-requests' : 'chat-inbox'),
            controller: widget.scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              if (!searching) ...widget.leadingItems,
              _searchField(strings),
              for (final chat in conversations.take(2)) _conversationTile(chat),
              if (!widget._requests && !searching && widget.onSelected == null)
                MessageListRow(
                  body: const SizedBox.shrink(),
                  avatar: const CircleAvatar(child: Icon(Icons.person_outline)),
                  title: const UiText(Copy.messageRequests),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _openRequests,
                ),
              for (final chat in conversations.skip(2)) _conversationTile(chat),
              if (searching && widget.remote != null) ...[
                if (_onlineLoading)
                  const Center(
                      child: Padding(
                          padding: EdgeInsets.all(12),
                          child: CircularProgressIndicator())),
                if (online.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      16,
                      12,
                      16,
                      4,
                    ),
                    child: Semantics(
                      header: true,
                      child: Text(
                        strings.chatOnlineResults,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                    ),
                  ),
                  for (final chat in online) _conversationTile(chat),
                ],
                if (_onlineFailed)
                  AppStateView(title: strings.chatSearchOnlineFailed, actions: [
                    IconButton(
                        tooltip: strings.retry,
                        onPressed: _searchOnline,
                        icon: const Icon(Icons.refresh))
                  ]),
              ],
              if (!_loading && _error == null && conversations.isEmpty)
                AppStateView(
                    title: searching
                        ? (_more
                            ? strings.chatSearchNoLoadedMatches
                            : strings.chatSearchNoMatches)
                        : (_more
                            ? Copy.noConversationsOnThisPage
                            : Copy.noConversationsYet)),
              if (!searching)
                PaginationFooter(
                  loading: _loading,
                  hasMore: _more,
                  error: _error,
                  onLoadMore: _load,
                  onRetry: () => _load(reset: _retryReset),
                ),
            ],
          )),
    );
  }

  Widget _conversationTile(ChatConversation chat) => MessageListRow(
        avatar: CachedAvatar(
          url: chat.avatar,
          child: Icon(chat.group ? Icons.group_outlined : Icons.person_outline),
        ),
        title: SafeEmojiText(_localizeChatFallback(context, chat.title)),
        body: SafeEmojiText(
          _localizeChatFallback(context, chat.preview),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: chat.unread > 0
            ? Badge(
                label: Text(
                  '${chat.unread}',
                  style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()]),
                ),
              )
            : null,
        onTap: () => _openConversation(chat),
      );
}

class ChatThread extends StatefulWidget {
  const ChatThread(
      {super.key,
      required this.api,
      required this.chat,
      this.cache,
      this.drafts,
      this.remote,
      this.onOpenSession,
      this.onRenewWebIm,
      this.onReverifyWebIm,
      this.picker});
  final ChatApi api;
  final ChatConversation chat;
  final MessageCache? cache;
  final ChatDraftStore? drafts;
  final ChatRemoteApi? remote;
  final Future<void> Function()? onOpenSession;
  final Future<bool> Function()? onRenewWebIm;
  final Future<void> Function()? onReverifyWebIm;
  final ImagePicker? picker;

  @override
  State<ChatThread> createState() => _ChatThreadState();
}

enum _ChatMessageAction { copy, recall, reply, react, delete, forward }

class _ChatThreadState extends State<ChatThread> with MessageSync<ChatThread> {
  int _threadRevision = 0;
  (ChatApi, String, bool, bool, int) get _threadIdentity => (
        widget.api,
        widget.chat.id,
        widget.chat.group,
        widget.chat.request,
        _threadRevision
      );
  (ChatApi, String, bool, bool, int)? _connectedThread;
  bool get _serviceConnected => _connectedThread == _threadIdentity && _current;
  bool get _explicitHistory =>
      widget.chat.requiresExplicitHistoryRead && !_serviceConnected;
  bool _syncStarted = false;
  bool _confirmingHistory = false;
  late Future<void> _cacheRestoration;
  bool _cacheRestored = false;
  bool _cacheContiguous = true;
  MessageSnapshot<ChatMessage>? _snapshot;
  final _input = EmojiSafeTextEditingController();
  final _inputFocus = FocusNode();
  Timer? _draftTimer;
  AppLifecycleListener? _draftLifecycle;
  int _draftRevision = 0;
  int _photoRevision = 0;
  late final Future<void> _draftRestoration;
  bool _restoringDraft = false;
  bool _draftReady = false;
  OriginalPostDraft? _loadedDraft;
  Future<void> _restoreDraft() async {
    final store = widget.drafts;
    if (store == null) return;
    final revision = _draftRevision;
    try {
      final saved = await store.load();
      _loadedDraft = saved;
      final savedFile = await store.loadFile();
      if (!mounted || !_current) return;
      _restoringDraft = true;
      if (revision == _draftRevision) _input.text = saved.text;
      if (_photoRevision == 0)
        setState(() => _photo = saved.photos.firstOrNull);
      if (_photoRevision == 0) setState(() => _pickedFile = savedFile);
    } catch (_) {
      if (mounted) setState(() => _sendError = Copy.chatDraftSaveFailed);
    } finally {
      _restoringDraft = false;
    }
  }

  void _draftChanged() {
    if (_restoringDraft || _sending || !_current) return;
    _draftRevision++;
    _draftTimer?.cancel();
    _draftTimer = Timer(
        const Duration(milliseconds: 300), () => unawaited(_persistDraft()));
  }

  Future<void> _persistDraft() async {
    final store = widget.drafts;
    if (store == null) return;
    final thread = _threadIdentity;
    await _draftRestoration;
    if (!mounted || _sending || !_current || _threadIdentity != thread) return;
    final draft = OriginalPostDraft(
        text: _input.text, photos: [if (_photo case final photo?) photo]);
    try {
      await store.save(draft);
    } catch (_) {
      if (mounted) setState(() => _sendError = Copy.chatDraftSaveFailed);
    }
  }

  File? _photo;
  ({File file, String name})? _pickedFile;
  Future<void> _pickFile() async {
    if (_sending || _picking || !_draftReady || !_current) return;
    setState(() {
      _picking = true;
      _sendError = null;
    });
    ({File file, String name})? picked;
    try {
      picked = await ChatFiles.pick();
      if (picked == null || !mounted || !_current) return;
      final next = widget.drafts == null
          ? picked
          : await widget.drafts!.stageFile(picked.file, picked.name);
      if (!mounted || !_current) return;
      final oldDirectory = _photoDirectory, oldFile = _pickedFile;
      _photoRevision++;
      setState(() {
        _pickedFile = next;
        _photo = null;
        _photoDirectory = null;
      });
      _draftChanged();
      await _deletePhotoDirectory(oldDirectory);
      if (widget.drafts == null && oldFile != null) await oldFile.file.delete();
      if (widget.drafts == null) picked = null;
    } catch (_) {
      if (mounted) setState(() => _sendError = Copy.composerPhotoPickFailed);
    } finally {
      if (picked != null) {
        try {
          await picked.file.delete();
        } catch (_) {}
      }
      if (mounted) setState(() => _picking = false);
    }
  }

  bool get _canRecord =>
      _draftReady &&
      !_loading &&
      !_sending &&
      !_picking &&
      _photo == null &&
      _pickedFile == null &&
      _current &&
      widget.api.sendFile != null;

  Future<void> _sendVoice(File file) async {
    var retained = false;
    if (!_canRecord) {
      await deleteChatRecording(file);
      return;
    }
    final thread = _threadIdentity;
    final drafts = widget.drafts;
    setState(() {
      _picking = true;
      _sendError = null;
    });
    try {
      final name = 'voice-${DateTime.now().millisecondsSinceEpoch}.m4a';
      final staged = drafts == null
          ? (file: file, name: name)
          : await drafts.stageFile(file, name);
      if (!mounted || !_current || _threadIdentity != thread) return;
      retained = drafts == null;
      _photoRevision++;
      setState(() => _pickedFile = staged);
    } catch (_) {
      if (mounted && _current && _threadIdentity == thread) {
        setState(() => _sendError = Copy.chatDraftSaveFailed);
      }
      return;
    } finally {
      if (!retained) await deleteChatRecording(file);
      if (mounted) setState(() => _picking = false);
    }
    if (mounted && _current && _threadIdentity == thread) await _send();
  }

  Future<void> _removeFile() async {
    if (_sending || _picking) return;
    final previous = _pickedFile;
    try {
      if (widget.drafts != null)
        await widget.drafts!.clearFile();
      else if (previous != null) await previous.file.delete();
      if (!mounted) return;
      _photoRevision++;
      setState(() => _pickedFile = null);
    } catch (_) {
      if (mounted) setState(() => _sendError = Copy.chatDraftSaveFailed);
    }
  }

  Directory? _photoDirectory;
  bool _picking = false;
  bool get _current => widget.api.isCurrent?.call() != false;
  Future<void> _deletePhotoDirectory(Directory? directory) async {
    try {
      if (directory != null && await directory.exists())
        await directory.delete(recursive: true);
    } catch (_) {}
  }

  Future<void> _removePhoto() async {
    if (_sending || _picking) return;
    final old = _photoDirectory;
    _photoRevision++;
    setState(() {
      _photo = null;
      _photoDirectory = null;
    });
    _draftChanged();
    await _deletePhotoDirectory(old);
  }

  Future<void> _pickPhoto() async {
    if (_sending ||
        _picking ||
        !_draftReady ||
        !_current ||
        widget.api.sendPhoto == null) return;
    final owner = widget.api.uid,
        target = widget.chat.id,
        group = widget.chat.group;
    setState(() {
      _picking = true;
      _sendError = null;
    });
    Directory? staging;
    File? stagedPhoto;
    var adopted = false;
    try {
      final picked = await (widget.picker ?? ImagePicker())
          .pickImage(source: ImageSource.gallery, requestFullMetadata: false);
      bool current() =>
          mounted &&
          _current &&
          widget.api.uid == owner &&
          widget.chat.id == target &&
          widget.chat.group == group;
      if (picked == null || !current()) return;
      final draftStore = widget.drafts;
      if (draftStore == null)
        staging = await Directory.systemTemp.createTemp('weibo-chat-photo-');
      final photo = draftStore == null
          ? await OriginalPostDraftStore.stagePhoto(picked, staging!,
              preserveOriginal: true)
          : await draftStore.savePhoto(picked);
      stagedPhoto = photo;
      if (!const {'jpg', 'jpeg', 'png', 'gif'}
          .contains(photo.path.split('.').last))
        throw const FeedException(Copy.chatPhotoUnsupported);
      if (await photo.length() >= 5 * 1024 * 1024)
        throw const FeedException(Copy.chatPhotoTooLarge);
      if (!current()) return;
      final old = _photoDirectory;
      final oldFile = _pickedFile;
      if (oldFile != null) {
        if (widget.drafts != null)
          await widget.drafts!.clearFile();
        else
          await oldFile.file.delete();
      }
      if (!current()) return;
      _photoRevision++;
      setState(() {
        _photo = photo;
        _pickedFile = null;
        _photoDirectory = staging;
      });
      staging = null;
      adopted = true;
      _draftChanged();
      await _deletePhotoDirectory(old);
    } catch (error) {
      if (mounted)
        setState(() => _sendError = error is FeedException
            ? error.displayMessage
            : Copy.composerPhotoPickFailed);
    } finally {
      if (!adopted && stagedPhoto != null && widget.drafts != null) {
        try {
          await widget.drafts!.discardPhoto(stagedPhoto);
        } catch (_) {}
      }
      await _deletePhotoDirectory(staging);
      if (mounted) setState(() => _picking = false);
    }
  }

  final _voice = ChatVoicePlayback();
  final _scroll = ScrollController();
  bool _awayFromLatest = false;
  int _unreadWhileAway = 0;
  int _jumpRevision = 0;
  bool _searching = false;
  String _query = '';
  List<ChatMessage> _messages = [];
  bool _loading = false, _sending = false, _older = true;
  bool _ready = false;
  Object? _readError, _sendError;
  bool _retryOlder = false;

  void _onScrollChanged() {
    if (!_scroll.hasClients || _scroll.positions.length != 1) return;
    final away = _scroll.offset > 480.0;
    if (away != _awayFromLatest || (!away && _unreadWhileAway != 0)) {
      setState(() {
        _awayFromLatest = away;
        if (!away) _unreadWhileAway = 0;
      });
    }
  }

  Future<void> _jumpToLatest() async {
    setState(() {
      _unreadWhileAway = 0;
      _awayFromLatest = false;
    });
    if (!_scroll.hasClients || _scroll.positions.length != 1) return;
    final target = _scroll.position.minScrollExtent;
    if (appReduceMotion(context)) {
      _scroll.jumpTo(target);
    } else {
      await _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScrollChanged);
    _input.addListener(_draftChanged);
    _snapshot = widget.cache?.thread(widget.api.uid, widget.chat);
    _cacheRestoration = _restoreMessages();
    _draftRestoration = _restoreDraft();
    _draftRestoration.whenComplete(() {
      if (mounted) setState(() => _draftReady = true);
    });
    _draftLifecycle = AppLifecycleListener(
        onInactive: () => unawaited(_persistDraft()),
        onPause: () => unawaited(_persistDraft()));
    _open();
    if (widget.cache != null && !_explicitHistory) {
      _startThreadSync();
    }
  }

  void _startThreadSync() {
    if (_syncStarted) return;
    _syncStarted = true;
    startMessageSync(() => _load(silent: _messages.isNotEmpty));
  }

  @override
  void didUpdateWidget(covariant ChatThread oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((
          oldWidget.api,
          oldWidget.chat.id,
          oldWidget.chat.group,
          oldWidget.chat.request
        ) !=
        (widget.api, widget.chat.id, widget.chat.group, widget.chat.request)) {
      _threadRevision++;
      unawaited(_voice.stop());
      _connectedThread = null;
      _clearPreviews();
      _shortLinkResolutions.clear();
      _groupMessageEnrichments.clear();
      _groupMessageReactions.clear();
      _groupEnrichAttempts.clear();
      _webImRenewal = null;
      _webImNeedsSession = false;
      _reverifyingWebIm = false;
      _webImBannerDismissed = false;
      _dmEnrichAttempts.clear();
      _messageReplies.clear();
      _messageRowKeys.clear();
      _replyTarget = null;
      _jumpRevision++;
      _awayFromLatest = false;
      _unreadWhileAway = 0;
      _highlightTimer?.cancel();
      _highlightedMessageId = null;
      _messageActions.clear();
      _locallyDeletedIds.clear();
      _messages = [];
      _cacheContiguous = true;
      _older = true;
      _ready = _loading = _retryOlder = _cacheRestored = false;
      _readError = null;
      _snapshot = widget.cache?.thread(widget.api.uid, widget.chat);
      _cacheRestoration = _restoreMessages();
      unawaited(_open());
      if (widget.cache != null && !_explicitHistory) _startThreadSync();
    }
  }

  @override
  void dispose() {
    _voice.dispose();
    _draftTimer?.cancel();
    _draftLifecycle?.dispose();
    _input.removeListener(_draftChanged);
    final store = widget.drafts;
    final textChanged = _draftRevision > 0, photoChanged = _photoRevision > 0;
    // Without any edit there is nothing to persist; saving could replace a
    // stored draft with an empty one when the restore failed transiently.
    if (store != null && !_sending && (textChanged || photoChanged)) {
      final text = _input.text, photo = _photo;
      unawaited(() async {
        await _draftRestoration;
        await store.save(OriginalPostDraft(
          text: textChanged ? text : (_loadedDraft?.text ?? text),
          photos: photoChanged
              ? [if (photo != null) photo]
              : (_loadedDraft?.photos ?? [if (photo != null) photo]),
        ));
      }()
          .catchError((Object _) {}));
    }
    _input.dispose();
    _scroll.removeListener(_onScrollChanged);
    _scroll.dispose();
    _highlightTimer?.cancel();
    _inputFocus.dispose();
    if (!_sending) {
      unawaited(_deletePhotoDirectory(_photoDirectory));
      if (_pickedFile case final draft? when store == null) {
        unawaited(deleteChatRecording(draft.file));
      }
    }
    super.dispose();
  }

  Future<void> _restoreMessages() async {
    final thread = _threadIdentity;
    try {
      final snapshot = _snapshot;
      if (snapshot != null) {
        final savedState = await snapshot.readState();
        if (!mounted || !_current || _threadIdentity != thread) return;
        if (_messages.isEmpty) {
          setState(() {
            _cacheContiguous = _explicitHistory || savedState.contiguous;
            _messages = savedState.items.reversed.toList();
            for (final message in _messages) {
              if (message.reply case final reply?)
                _messageReplies[message.id] = reply;
            }
          });
        }
      }
    } finally {
      if (mounted && _threadIdentity == thread) _cacheRestored = true;
    }
  }

  Future<void> _open() async {
    final thread = _threadIdentity;
    if (!_cacheRestored) await _cacheRestoration;
    if (!mounted || !_current || _threadIdentity != thread) return;
    if (!_explicitHistory) await _load(silent: _messages.isNotEmpty);
    if (mounted && _threadIdentity == thread) setState(() => _ready = true);
  }

  Future<void> _requestHistory({bool older = false}) async {
    final requestedThread = _threadIdentity;
    if (_loading || _sending || !_current || _confirmingHistory) return;
    if (_explicitHistory) {
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(Localizations.localeOf(context));
      _confirmingHistory = true;
      bool accepted;
      try {
        accepted = await showAppConfirmDialog(
          context,
          title: strings.refreshMessages,
          message: strings.chatHistoryRefreshWarning,
          cancelLabel: strings.cancel,
          confirmLabel: strings.refresh,
        );
      } finally {
        _confirmingHistory = false;
      }
      if (!accepted) return;
    }
    if (!mounted ||
        !_current ||
        _loading ||
        _sending ||
        _threadIdentity != requestedThread) return;
    if (!older) setState(_clearPreviews);
    await _load(older: older, userInitiated: true);
  }

  Future<void> _load(
      {bool older = false,
      bool silent = false,
      bool afterSend = false,
      bool userInitiated = false}) async {
    final requestedThread = _threadIdentity;
    if (_explicitHistory && !userInitiated && !afterSend) return;
    if (!mounted || !_current) return;
    if (_loading || (_sending && !afterSend)) return;
    setState(() {
      _loading = true;
      if (!silent) {
        _readError = null;
        _retryOlder = older;
      }
    });
    try {
      if (!_cacheRestored) await _cacheRestoration;
      if (!mounted || !_current || _threadIdentity != requestedThread) return;
      final boundary = older ? _messages.firstOrNull?.id : null;
      final batch = await widget.api.history(widget.chat,
          olderThan: boundary,
          userInitiated: userInitiated || afterSend || _serviceConnected);
      if (!mounted || !_current || _threadIdentity != requestedThread) return;
      final previous = {for (final item in _messages) item.id: item};
      final incoming = <String, ChatMessage>{};
      for (final item in batch) {
        if (_locallyDeletedIds.contains(item.id)) continue;
        final old = previous[item.id];
        if (item.deleted || old?.deleted == true) {
          _messageReplies.remove(item.id);
        }
        incoming[item.id] = old != null && (item.deleted || old.deleted)
            ? (
                id: old.id,
                sender: old.sender,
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
            : item.reply == null && old?.reply != null
                ? _withEnrichments(item, reply: old!.reply)
                : item;
      }
      final added = incoming.keys.any((id) => !previous.containsKey(id));
      final merged = older ? {...incoming, ...previous} : {...previous};
      var hasOlder = older ? added : _older;
      if (!older && !_explicitHistory) {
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
      if (!older && previous.isNotEmpty && _awayFromLatest) {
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
      setState(() {
        if (older || !_retryOlder) {
          _readError = null;
          _retryOlder = older;
        }
        _older = hasOlder;
        _messages = ordered;
        if (newPeerMessagesWhileAway > 0 && _awayFromLatest) {
          _unreadWhileAway += newPeerMessagesWhileAway;
        }
      });
      unawaited(_enrichWebImDetails(older ? batch : ordered,
          maxBoundary: boundary, force: userInitiated || afterSend));
      await _persistMessages();
    } catch (error) {
      if (mounted && _current && _threadIdentity == requestedThread) {
        if (!silent) setState(() => _readError = _errorText(error));
        if (_messages.isNotEmpty)
          unawaited(_enrichWebImDetails(_messages, force: false));
      }
    } finally {
      if (mounted && _threadIdentity == requestedThread)
        setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    final replyTarget = _replyTarget;
    final remote = widget.remote;
    final sendingThread = _threadIdentity;
    final owner = widget.api.uid;
    final drafts = widget.drafts;
    final text = _input.text.trim();
    final file = _pickedFile;
    final photo = _photo, sendingDirectory = _photoDirectory;
    if (_sending ||
        _picking ||
        !_draftReady ||
        _loading ||
        (text.isEmpty && photo == null && file == null) ||
        !_current) return;
    if (file == null &&
        photo == null &&
        replyTarget != null &&
        remote == null) {
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(Localizations.localeOf(context));
      _messageFeedback(strings.chatReplyRequiresWebSession);
      return;
    }
    setState(() {
      _sending = true;
      _sendError = null;
    });
    final sentDraft = OriginalPostDraft(
        text: _input.text, photos: [if (photo != null) photo]);
    try {
      _draftTimer?.cancel();
      if (drafts case final store?) {
        try {
          await store.save(sentDraft);
        } catch (_) {
          throw const FeedException(Copy.chatDraftSaveFailed);
        }
      }
      if (!mounted || !_current || _threadIdentity != sendingThread) return;
      if (file != null) {
        final send = widget.api.sendFile;
        if (send == null)
          throw const FeedException(Copy.thisMessageTypeIsNotSupportedYet);
        await send(widget.chat, file.file, file.name, text);
      } else if (photo == null && replyTarget != null) {
        final sentId = await remote!.sendStructuredReply(
            group: widget.chat.group,
            chatId: widget.chat.id,
            text: text,
            replyMessageId: replyTarget.id);
        if (sentId != null &&
            mounted &&
            _current &&
            _threadIdentity == sendingThread) {
          setState(() => _messageReplies[sentId] = replyTarget);
        }
      } else if (photo == null) {
        await widget.api.sendText(widget.chat, text);
      } else {
        final send = widget.api.sendPhoto;
        if (send == null)
          throw const FeedException(Copy.composerPhotoUploadFailed);
        await send(widget.chat, photo, text);
      }
      AppMutationBus.instance
          .markDirty(AppMutationDomain.chats, ownerUid: owner);
      // The store is bound to the sending account and conversation and only
      // clears when it still holds exactly the sent draft, so run the cleanup
      // even if the route was popped or the account changed mid-send. Otherwise
      // the already-delivered text/file would be restored as a draft.
      var draftCleanupFailed = false;
      try {
        await drafts?.clearAfterSend(sentDraft, expectedFile: file);
      } catch (_) {
        draftCleanupFailed = true;
      }
      if (!mounted || !_current || _threadIdentity != sendingThread) return;
      unawaited(AppHaptics.medium(context));
      if (widget.chat.requiresExplicitHistoryRead && !_serviceConnected) {
        setState(() => _connectedThread = sendingThread);
        _startThreadSync();
      }
      if ((file != null || photo != null) && replyTarget != null) {
        final strings = AppLocalizations.of(context) ??
            lookupAppLocalizations(Localizations.localeOf(context));
        showAppToast(context, strings.chatAttachmentClearsReply);
      }
      final directory = _photoDirectory;
      _photoRevision++;
      // Neither the revision-based restore nor dispose() may resurrect the
      // text that was just sent.
      _draftRevision++;
      _loadedDraft = const OriginalPostDraft();
      setState(() {
        if (file == null &&
            photo == null &&
            _replyTarget?.id == replyTarget?.id) {
          _replyTarget = null;
        }
        _photo = null;
        _pickedFile = null;
        _photoDirectory = null;
      });
      _input.clear();
      _draftTimer?.cancel();
      if (draftCleanupFailed)
        setState(() => _sendError = Copy.chatDraftCleanupFailed);
      await _deletePhotoDirectory(directory);
      if (drafts == null && file != null) await file.file.delete();
      if (!mounted || !_current || _threadIdentity != sendingThread) return;
      await _load(afterSend: true);
    } catch (error) {
      if (mounted && _current && _threadIdentity == sendingThread) {
        setState(() => _sendError = _messageActionError(
            error, Copy.deliveryCouldNotBeConfirmedRefreshThe));
      }
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      } else {
        await _deletePhotoDirectory(sendingDirectory);
        if (drafts == null && file != null)
          await deleteChatRecording(file.file);
      }
    }
  }

  late final _detail = PostDetailApi(getJson: widget.api.getJson);
  final _previews = <String, Future<WeiboPost?>>{};
  final _resolvedPosts = <String, WeiboPost>{};
  final _shortLinkResolutions = <String, Future<Uri?>>{};
  final _groupMessageEnrichments = <String, List<ChatLink>>{};
  final _groupMessageReactions = <String, List<ChatMessageReaction>>{};
  final _messageReplies = <String, ChatReplyRef>{};
  final _dmEnrichAttempts = <(String?, String)>{};
  final _messageRowKeys = <String, GlobalKey>{};
  Future<bool>? _webImRenewal;
  bool _webImNeedsSession = false;
  bool _reverifyingWebIm = false;
  bool _webImBannerDismissed = false;
  ChatReplyRef? _replyTarget;
  String? _highlightedMessageId;
  Timer? _highlightTimer;
  final _groupEnrichAttempts = <(String?, String)>{};
  final _messageActions = <String>{};
  final _locallyDeletedIds = <String>{};

  static const _strippedCardPlaceholders = {
    '此消息类型暂不支持显示',
    '分享内容',
    '分享微博',
    '[分享]',
    '[链接]',
    '网页链接',
  };

  List<ChatLink> _effectiveLinks(ChatMessage message) =>
      message.links.isNotEmpty
          ? message.links
          : (_groupMessageEnrichments[message.id] ?? const <ChatLink>[]);

  List<ChatMessageReaction> _effectiveReactions(ChatMessage message) =>
      _groupMessageReactions[message.id] ?? message.reactions;

  ChatMessage _withEnrichments(ChatMessage message,
          {List<ChatMessageReaction>? reactions, ChatReplyRef? reply}) =>
      (
        id: message.id,
        sender: message.sender,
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
    await _snapshot?.write(_messages.reversed.map((message) {
      if (message.deleted) return message;
      final reactions = _groupMessageReactions[message.id];
      final reply = _messageReplies[message.id];
      return reactions == null && reply == null
          ? message
          : _withEnrichments(message, reactions: reactions, reply: reply);
    }), contiguous: !_explicitHistory && _cacheContiguous);
  }

  Future<void> _reverifyWebIm() async {
    if (_reverifyingWebIm) return;
    final thread = _threadIdentity;
    final action = widget.onReverifyWebIm ?? widget.onOpenSession;
    if (action == null) return;
    setState(() => _reverifyingWebIm = true);
    try {
      await action();
      if (!mounted || !_current || _threadIdentity != thread) return;
      await _enrichWebImDetails(_messages, force: true, allowSilentRenew: false);
    } finally {
      if (mounted && _threadIdentity == thread) {
        setState(() => _reverifyingWebIm = false);
      }
    }
  }

  Future<void> _enrichWebImDetails(List<ChatMessage> items,
      {String? maxBoundary,
      bool force = false,
      bool allowSilentRenew = true}) async {
    final remote = widget.remote;
    if (remote == null || items.isEmpty || _explicitHistory) return;
    final thread = _threadIdentity;
    final group = widget.chat.group;
    final attempts = group ? _groupEnrichAttempts : _dmEnrichAttempts;
    final key = (maxBoundary, items.last.id);
    if (force) attempts.remove(key);
    if (!attempts.add(key)) return;
    if (attempts.length > 64) attempts.remove(attempts.first);
    final previousReactions = Map.of(_groupMessageReactions);
    try {
      final fetched = group
          ? await remote.queryGroupMessageDetails(widget.chat.id,
              maxMid: maxBoundary, count: 40)
          : null;
      final replies = fetched?.replies ??
          await remote.queryDirectMessageReplies(widget.chat.id,
              maxId: maxBoundary, count: 40);
      if (!mounted || !_current || _threadIdentity != thread) return;
      final hasGroupDetails = fetched != null &&
          (fetched.links.isNotEmpty || fetched.reactions.isNotEmpty);
      if (replies.isEmpty && !hasGroupDetails && !_webImNeedsSession) return;
      setState(() {
        _webImNeedsSession = false;
        for (final message in _messages) {
          if (message.deleted) continue;
          final id = message.id;
          if (replies[id] case final ref?) {
            _messageReplies[id] = _mergeReplyRef(_messageReplies[id], ref);
          }
          if (fetched == null) continue;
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
      if (!mounted || !_current || _threadIdentity != thread) return;
      attempts.remove(key);
      if (error is FeedException && error.needsSession) {
        final renew = widget.onRenewWebIm;
        if (allowSilentRenew && renew != null) {
          final pending = _webImRenewal ??=
              Future<bool>.sync(renew).catchError((Object _) => false);
          final renewed = await pending;
          if (identical(_webImRenewal, pending)) _webImRenewal = null;
          if (!mounted || !_current || _threadIdentity != thread) return;
          if (renewed) {
            await _enrichWebImDetails(items,
                maxBoundary: maxBoundary, force: true, allowSilentRenew: false);
            return;
          }
        }
        setState(() => _webImNeedsSession = true);
      }
    }
  }

  // Automatic shared-post preview fetches are capped per opened chat view.
  static const _maxAutoPreviewFetches = 3;
  final _autoFetchedPreviewIds = <String>{};

  void _clearPreviews() {
    _autoFetchedPreviewIds.clear();
    _previews.clear();
    _resolvedPosts.clear();
  }

  void _removePreview(String? id) {
    _previews.remove(id);
    _resolvedPosts.remove(id);
  }

  Future<WeiboPost?> _preview(String id) {
    final scope = ReadingScope.of(context)?.owner.value;
    final cached = scope == null || scope.isEmpty
        ? null
        : PostDetailCache.shared.detail(scope, id)?.post;
    if (cached != null) {
      _resolvedPosts[id] = cached;
      return Future.value(cached);
    }
    late final Future<WeiboPost?> request;
    request =
        _detail.fetchPost(id, skipDesktop: true).then<WeiboPost?>((detail) {
      if (mounted && identical(_previews[id], request)) {
        _resolvedPosts[id] = detail.post;
      }
      return detail.post;
    }, onError: (Object _) => null);
    return request;
  }

  bool _isExpandableShortLink(Uri? uri) {
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    return host == 't.cn' ||
        (const {'weibo.cn', 'm.weibo.cn'}.contains(host) &&
            uri.path.toLowerCase().startsWith('/sinaurl'));
  }

  Widget _sharedPostCard(String id, ChatLink link) {
    final resolved = _resolvedPosts[id];
    if (resolved == null &&
        !_previews.containsKey(id) &&
        _autoFetchedPreviewIds.length >= _maxAutoPreviewFetches) {
      return _linkButton(link);
    }
    if (!_previews.containsKey(id)) _autoFetchedPreviewIds.add(id);
    if (!_previews.containsKey(id) && _previews.length >= 128) {
      _removePreview(_previews.keys.first);
    }
    return FutureBuilder<WeiboPost?>(
      future: _previews.putIfAbsent(id, () => _preview(id)),
      builder: (context, snapshot) {
        final post = snapshot.data;
        if (post == null) return _linkButton(link);
        final image =
            post.images.firstOrNull ?? post.retweet?.images.firstOrNull;
        final avatarUrl =
            image == null ? (post.avatarUrl ?? post.retweet?.avatarUrl) : null;
        final previewUrl = image?.thumbnailUrl ?? avatarUrl;
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: TextButton(
            onPressed: () => _openSharedPost(post),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (previewUrl != null && previewUrl.isNotEmpty) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                        image != null ? appMediaThumbRadius : appCapsuleRadius),
                    child: CachedImage(previewUrl,
                        width: image != null ? 56 : 48,
                        height: image != null ? 56 : 48,
                        fit: BoxFit.cover,
                        cacheWidth: 168,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  ),
                  const SizedBox(width: 10),
                ],
                Flexible(
                    child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SafeEmojiText(post.author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (post.text.isNotEmpty)
                      SafeEmojiText(post.text,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall),
                  ],
                )),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _sharedLink(ChatLink link, PostEmbedScope? embed,
      {String? inlineText}) {
    final normalized = unwrapWeiboRedirectUrl(link.url) ?? link.url;
    final id = sharedWeiboPostId(normalized);
    if (id != null) {
      return _sharedPostCard(id, (url: normalized, title: link.title));
    }
    final uri = Uri.tryParse(normalized);
    final resolver = embed?.resolveShortLink;
    if (resolver != null && uri != null && _isExpandableShortLink(uri)) {
      if (!_shortLinkResolutions.containsKey(normalized) &&
          _shortLinkResolutions.length >= 128) {
        _shortLinkResolutions.remove(_shortLinkResolutions.keys.first);
      }
      return FutureBuilder<Uri?>(
        future:
            _shortLinkResolutions.putIfAbsent(normalized, () => resolver(uri)),
        builder: (context, snapshot) {
          final resolved = snapshot.data;
          if (resolved == null) return _linkButton(link);
          final resolvedUrl = unwrapWeiboRedirectUrl(resolved.toString()) ??
              resolved.toString();
          if (isInlineChatReferenceLink(resolvedUrl, link.title)) {
            return inlineText == null
                ? const SizedBox.shrink()
                : EmojiText(inlineText);
          }
          final resolvedLink = (url: resolvedUrl, title: link.title);
          final resolvedPostId = sharedWeiboPostId(resolvedUrl);
          if (resolvedPostId != null) {
            return _sharedPostCard(resolvedPostId, resolvedLink);
          }
          return _linkButton(resolvedLink);
        },
      );
    }
    return _linkButton((url: normalized, title: link.title));
  }

  Future<void> _openSharedPost(WeiboPost post) async {
    if (!_current) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => PostDetailPage(initial: post, api: _detail)));
  }

  Future<void> _openLink(ChatLink link) async {
    if (!_current) return;
    final resolvedUrl = unwrapWeiboRedirectUrl(link.url) ?? link.url;
    final id = sharedWeiboPostId(resolvedUrl);
    if (id != null) {
      await _openSharedPost(
          WeiboPost(id: id, author: ui(context, Copy.weiboUser), text: ''));
      return;
    }
    final uri = Uri.tryParse(resolvedUrl);
    final embed = PostEmbedScope.of(context);
    if (embed != null && uri != null) {
      embed.onOpenWeb(context, uri);
      return;
    }
    try {
      if (uri != null &&
          await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // The message stays readable when no browser is available.
    }
    if (mounted) {
      showAppToast(context, ui(context, Copy.unableToOpenLink),
          tone: AppToastTone.error);
    }
  }

  Widget _linkButton(ChatLink link) => TextButton.icon(
        onPressed: () => _openLink(link),
        icon: const Icon(Icons.link, size: 18),
        label: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SafeEmojiText(
                link.title.isEmpty ? ui(context, Copy.webLink) : link.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
            Text(link.url,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );

  Future<MediaFileLease?> _attachmentLease(
    ReadingStore? store,
    String uid,
    ChatFileAttachment attachment,
    bool Function() isActive, {
    bool forPlayback = true,
  }) async {
    if (store == null || store.owner.value != uid || !isActive()) return null;
    final lease = await store.media.obtainLease(
      uid,
      attachment.url,
      video: attachment.kind == ChatAttachmentKind.video,
      attachment: true,
      isActive: isActive,
    );
    if (lease == null || !forPlayback) return lease;
    return prepareChatPlaybackFile(lease, attachment.extension, isActive);
  }

  Future<void> _openAttachment(ChatFileAttachment attachment,
      {bool preview = true}) async {
    if (!_current) return;
    await _voice.stop();
    if (!mounted || !_current) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => ChatAttachmentViewer(
        attachment: attachment,
        uid: widget.api.uid,
        preview: preview,
      ),
    ));
  }

  Future<void> _openChatVideo(ChatFileAttachment attachment) async {
    if (!_current) return;
    await _voice.stop();
    if (!mounted || !_current) return;
    FloatingVideoManager.instance.close();
    final store = ReadingScope.of(context), uid = widget.api.uid;
    final thread = _threadIdentity, generation = store?.generation;
    bool active() =>
        mounted &&
        _current &&
        _threadIdentity == thread &&
        store?.generation == generation;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final filename = attachment.name.isEmpty
        ? 'video.${attachment.extension}'
        : attachment.name;
    await Navigator.of(context).push<void>(MediaViewerRoute(
      builder: (_) => VideoViewerPage(
        video: PostVideo(
          title: attachment.name.isEmpty
              ? strings.chatVideoMessage
              : attachment.name,
          duration: attachment.seconds == null
              ? null
              : Duration(seconds: attachment.seconds!),
        ),
        localSource: (available) => _attachmentLease(
          store,
          uid,
          attachment,
          () => active() && available(),
        ),
        onSave: (context) async {
          if (!active()) return;
          MediaFileLease? lease;
          try {
            lease = await _attachmentLease(store, uid, attachment, active,
                forPlayback: false);
            if (lease != null && active() && context.mounted) {
              await ChatFiles.export(lease.file, filename);
            }
          } catch (_) {
            if (context.mounted && active()) {
              showAppToast(
                  context, ui(context, Copy.unableToLoadPleaseTryAgainLater),
                  tone: AppToastTone.error);
            }
          } finally {
            lease?.release();
          }
        },
      ),
    ));
  }

  Widget _attachmentBubble(ChatMessage message, ChatFileAttachment attachment) {
    final enabled = _current;
    final key = (message.id, attachment.url);
    return switch (attachment.kind) {
      ChatAttachmentKind.voice => ChatVoiceBubble(
          attachment: attachment,
          messageKey: key,
          playback: _voice,
          onPlay: !enabled
              ? null
              : () {
                  final store = ReadingScope.of(context), uid = widget.api.uid;
                  final thread = _threadIdentity,
                      generation = store?.generation;
                  unawaited(_voice.toggle(
                    key,
                    store: store,
                    current: () =>
                        mounted &&
                        _current &&
                        _threadIdentity == thread &&
                        store?.generation == generation,
                    load: (active) =>
                        _attachmentLease(store, uid, attachment, active),
                  ));
                },
          onSave: !enabled
              ? null
              : () => _openAttachment(attachment, preview: false),
        ),
      ChatAttachmentKind.video => ChatVideoBubble(
          attachment: attachment,
          onOpen: !enabled ? null : () => _openChatVideo(attachment),
        ),
      ChatAttachmentKind.file => TextButton.icon(
          icon: const Icon(Icons.description_outlined),
          label: SafeEmojiText(
            attachment.name.isEmpty
                ? attachment.extension.toUpperCase()
                : attachment.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          onPressed: !enabled ? null : () => _openAttachment(attachment),
        ),
    };
  }

  bool _isRedundantCardText(String trimmed, List<ChatLink> links) {
    if (links.isEmpty) return false;
    if (_strippedCardPlaceholders.contains(trimmed)) return true;
    final barePostId =
        trimmed.contains(RegExp(r'\s')) ? null : sharedWeiboPostId(trimmed);
    return links.any((link) {
      final target = unwrapWeiboRedirectUrl(link.url) ?? link.url;
      return trimmed == link.title.trim() ||
          trimmed == link.url ||
          trimmed == target ||
          (barePostId != null && barePostId == sharedWeiboPostId(target));
    });
  }

  bool _showMessageText(ChatMessage message, List<ChatLink> links) {
    final trimmed = message.text.trim();
    if (trimmed.isEmpty) return false;
    if (message.attachment case final attachment?) {
      return trimmed != attachment.name &&
          !const {
            '附件信息',
            '[文件]',
            '[语音]',
            '[视频]',
            '文件',
            '语音',
            '视频',
            '此消息类型暂不支持显示',
          }.contains(trimmed);
    }
    if (message.image != null) {
      return !const {'[图片]', '图片', '附件信息'}.contains(trimmed);
    }
    return !_isRedundantCardText(trimmed, links);
  }

  void _messageFeedback(Object message,
      {AppToastTone tone = AppToastTone.error}) {
    showAppToast(context, ui(context, message), tone: tone);
  }

  Object _messageActionError(Object error, Copy fallback) => switch (error) {
        ChatRemoteException(:final messageKey) => messageKey,
        FeedException(:final displayMessage) => displayMessage,
        _ => fallback,
      };

  String _messageSnippet(
      ChatMessage message, List<ChatLink> links, AppLocalizations strings) {
    final link = links.firstOrNull;
    final snippet = (_showMessageText(message, links)
            ? _localizeChatFallback(context, message.text)
            : (link == null
                ? strings.chatQuoteAttachment
                : (link.title.isEmpty ? link.url : link.title)))
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (snippet.isEmpty) return strings.chatQuoteAttachment;
    final chars = snippet.characters;
    return chars.length > 120 ? '${chars.take(119)}…' : snippet;
  }

  ChatReplyRef? _resolvedReplyRef(
      ChatMessage message, AppLocalizations strings) {
    final ref = _messageReplies[message.id] ?? message.reply;
    if (ref == null || (ref.sender.isNotEmpty && ref.text.isNotEmpty))
      return ref;
    final source =
        _messages.where((m) => m.id == ref.id && !m.deleted).firstOrNull;
    return (
      id: ref.id,
      sender: ref.sender.isEmpty ? source?.sender ?? '' : ref.sender,
      text: ref.text.isNotEmpty
          ? ref.text
          : source == null
              ? strings.chatQuoteAttachment
              : _messageSnippet(source, _effectiveLinks(source), strings),
    );
  }

  GlobalKey _rowKeyFor(String id) =>
      _messageRowKeys.putIfAbsent(id, () => GlobalKey());

  void _highlightMessage(String id) {
    _highlightTimer?.cancel();
    setState(() => _highlightedMessageId = id);
    _highlightTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _highlightedMessageId = null);
    });
  }

  Future<void> _waitNextFrame() {
    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!completer.isCompleted) completer.complete();
    });
    return completer.future;
  }

  void _scrollToMessage(String id) {
    unawaited(_jumpToMessage(id));
  }

  Future<void> _locateInChat(String id) async {
    _closeSearch();
    await _waitNextFrame();
    if (!mounted || !_current) return;
    await _jumpToMessage(id);
  }

  Future<void> _jumpToMessage(String id) async {
    final thread = _threadIdentity;
    final jumpId = ++_jumpRevision;
    bool active() =>
        mounted &&
        _current &&
        _threadIdentity == thread &&
        _jumpRevision == jumpId;

    final immediate = _messageRowKeys[id]?.currentContext;
    if (immediate != null && immediate.mounted) {
      unawaited(Scrollable.ensureVisible(
        immediate,
        duration: appReduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        alignment: 0.5,
      ));
      _highlightMessage(id);
      return;
    }

    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));

    var index = _messages.indexWhere((m) => m.id == id);
    var loadedPages = 0;
    while (index < 0 &&
        loadedPages < 2 &&
        active() &&
        _older &&
        !_loading &&
        !_explicitHistory &&
        _readError == null) {
      final beforeFirst = _messages.firstOrNull?.id;
      final beforeLen = _messages.length;
      await _load(older: true);
      loadedPages++;
      if (!active()) return;
      index = _messages.indexWhere((m) => m.id == id);
      if (_messages.length == beforeLen &&
          _messages.firstOrNull?.id == beforeFirst) {
        break;
      }
    }
    if (!active()) return;

    if (index < 0 || _messages[index].deleted) {
      showAppToast(
        context,
        strings.chatQuotedMessageNotFound,
        tone: AppToastTone.neutral,
      );
      return;
    }

    if (!_scroll.hasClients || _scroll.positions.length != 1) {
      await _waitNextFrame();
      if (!active()) return;
    }

    var targetContext = _messageRowKeys[id]?.currentContext;
    if ((targetContext == null || !targetContext.mounted) &&
        _scroll.hasClients &&
        _scroll.positions.length == 1) {
      final pos = _scroll.position;
      if (pos.hasContentDimensions && _messages.isNotEmpty) {
        final reversedIndex = (_messages.length - 1) - index;
        final fraction = _messages.length <= 1
            ? 0.0
            : (reversedIndex / (_messages.length - 1)).clamp(0.0, 1.0);
        final estimated = (pos.maxScrollExtent * fraction)
            .clamp(pos.minScrollExtent, pos.maxScrollExtent);
        _scroll.jumpTo(estimated);
        await _waitNextFrame();
        if (!active()) return;

        for (var step = 0; step < 5; step++) {
          targetContext = _messageRowKeys[id]?.currentContext;
          if (targetContext != null && targetContext.mounted) break;
          if (!_scroll.hasClients || _scroll.positions.length != 1) break;
          final currentPos = _scroll.position;
          if (!currentPos.hasContentDimensions) break;

          int? minMounted;
          int? maxMounted;
          for (var i = 0; i < _messages.length; i++) {
            final ctx = _messageRowKeys[_messages[i].id]?.currentContext;
            if (ctx != null && ctx.mounted) {
              minMounted ??= i;
              maxMounted = i;
            }
          }
          if (minMounted == null || maxMounted == null) break;
          final stride = math.max(120.0, currentPos.viewportDimension * 0.75);
          final double nextOffset;
          if (index < minMounted) {
            nextOffset = (currentPos.pixels + stride)
                .clamp(currentPos.minScrollExtent, currentPos.maxScrollExtent);
          } else if (index > maxMounted) {
            nextOffset = (currentPos.pixels - stride)
                .clamp(currentPos.minScrollExtent, currentPos.maxScrollExtent);
          } else {
            break;
          }
          if ((nextOffset - currentPos.pixels).abs() < 1.0) break;
          _scroll.jumpTo(nextOffset);
          await _waitNextFrame();
          if (!active()) return;
        }
      }
    }

    targetContext = _messageRowKeys[id]?.currentContext;
    if (targetContext != null && targetContext.mounted) {
      await Scrollable.ensureVisible(
        targetContext,
        duration: appReduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        alignment: 0.5,
      );
      if (!active()) return;
      _highlightMessage(id);
    } else {
      showAppToast(
        context,
        strings.chatQuotedMessageNotFound,
        tone: AppToastTone.neutral,
      );
    }
  }

  void _replyToMessage(
      ChatMessage message, List<ChatLink> links, AppLocalizations strings) {
    if (_sending) return;
    setState(() => _replyTarget = (
          id: message.id,
          sender: message.sender,
          text: _messageSnippet(message, links, strings)
        ));
    if (_searching) _closeSearch();
    _inputFocus.requestFocus();
  }

  Future<void> _openMessageMenu(
      BuildContext context, ChatMessage message) async {
    if (!_current || _messageActions.contains(message.id)) return;
    final thread = _threadIdentity;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final links = _effectiveLinks(message);
    final trimmed = message.text.trim();
    final copyable =
        trimmed.isNotEmpty && !_strippedCardPlaceholders.contains(trimmed)
            ? trimmed
            : (links.firstOrNull?.url ?? '');
    var forwardable = copyable;
    if (links.isNotEmpty &&
        (trimmed.isEmpty || _isRedundantCardText(trimmed, links))) {
      for (final link in links) {
        final target = unwrapWeiboRedirectUrl(link.url) ?? link.url;
        final postId = sharedWeiboPostId(target);
        if (postId != null) {
          final cached = _resolvedPosts[postId];
          forwardable = weiboNativeChatPostUrl(
                  postId: postId, authorUid: cached?.authorUid) ??
              target;
          break;
        }
      }
    }
    final forward = ShareScope.of(context)?.onSendToChat;
    final remote = widget.remote;
    final sentAt = message.sentAt;
    final canRecall = message.mine &&
        remote != null &&
        (sentAt == null ||
            DateTime.now().difference(sentAt) <= const Duration(minutes: 3));
    unawaited(AppHaptics.medium(context));
    final action = await showAppActionSheet<_ChatMessageAction>(
      context,
      actions: [
        if (copyable.isNotEmpty)
          AppSheetAction(
              value: _ChatMessageAction.copy,
              label: strings.chatCopy,
              icon: Icons.copy_outlined),
        if (canRecall)
          AppSheetAction(
              value: _ChatMessageAction.recall,
              destructive: true,
              label: strings.chatRecall,
              icon: Icons.undo_rounded),
        if (remote != null)
          AppSheetAction(
              value: _ChatMessageAction.reply,
              label: strings.reply,
              icon: Icons.reply_rounded),
        if (widget.chat.group && remote != null)
          AppSheetAction(
              value: _ChatMessageAction.react,
              label: strings.chatReact,
              icon: Icons.add_reaction_outlined),
        if (forward != null && forwardable.isNotEmpty)
          AppSheetAction(
              value: _ChatMessageAction.forward,
              label: strings.chatForward,
              icon: Icons.forward_outlined),
        if (remote != null)
          AppSheetAction(
              value: _ChatMessageAction.delete,
              label: strings.chatDeleteMessage,
              icon: Icons.delete_outline,
              destructive: true),
      ],
    );
    if (!context.mounted ||
        !mounted ||
        !_current ||
        _threadIdentity != thread ||
        !_hasActiveMessage(message.id)) return;
    try {
      switch (action) {
        case _ChatMessageAction.copy:
          await Clipboard.setData(ClipboardData(text: copyable));
          if (mounted && _current && _threadIdentity == thread) {
            _messageFeedback(strings.chatCopied, tone: AppToastTone.success);
          }
        case _ChatMessageAction.reply:
          _replyToMessage(message, links, strings);
        case _ChatMessageAction.react:
          final name = await _pickReaction(message, strings);
          if (name != null &&
              mounted &&
              _current &&
              _threadIdentity == thread) {
            await _toggleReaction(message, name);
          }
        case _ChatMessageAction.forward:
          await forward!(context, forwardable);
        case _ChatMessageAction.recall:
        case _ChatMessageAction.delete:
          final recall = action == _ChatMessageAction.recall;
          if (recall && !ChatRecallSettings.hasConfirmedOnce) {
            final confirmed = await showAppConfirmDialog(context,
                title: strings.chatRecallConfirmTitle,
                message: strings.chatRecallConfirmMessage,
                cancelLabel: strings.cancel,
                confirmLabel: strings.chatRecall,
                destructive: true);
            if (!confirmed ||
                !mounted ||
                !_current ||
                _threadIdentity != thread) return;
            unawaited(ChatRecallSettings.markConfirmed());
          } else if (recall) {
            unawaited(AppHaptics.medium(context));
          }
          if (!recall &&
              !await showAppConfirmDialog(
                context,
                title: strings.chatDeleteMessage,
                message: strings.chatDeleteMessageConfirm,
                cancelLabel: strings.cancel,
                confirmLabel: strings.chatDeleteMessage,
                destructive: true,
              )) return;
          if (!mounted || !_current || _threadIdentity != thread) return;
          await _removeMessage(message, recall: recall);
        case null:
          break;
      }
    } catch (error) {
      if (mounted && _current && _threadIdentity == thread) {
        _messageFeedback(_messageActionError(error, Copy.chatActionFailed));
      }
    }
  }

  bool _hasActiveMessage(String id) =>
      _messages.any((message) => message.id == id && !message.deleted);

  Future<void> _removeMessage(ChatMessage message,
      {required bool recall}) async {
    final remote = widget.remote;
    final id = message.id;
    if (remote == null || !_hasActiveMessage(id) || !_messageActions.add(id))
      return;
    final thread = _threadIdentity;
    final chat = widget.chat;
    final owner = widget.api.uid;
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
      if (!mounted || !_current || _threadIdentity != thread) return;
      setState(() {
        for (final item in _messages.where((item) => item.id == id)) {
          for (final link in _effectiveLinks(item)) {
            _shortLinkResolutions
                .remove(unwrapWeiboRedirectUrl(link.url) ?? link.url);
            _removePreview(sharedWeiboPostId(link.url));
          }
        }
        _messageReplies.remove(id);
        _messageRowKeys.remove(id);
        if (_replyTarget?.id == id) _replyTarget = null;
        _groupMessageEnrichments.remove(id);
        _groupMessageReactions.remove(id);
        if (recall) {
          _messages = [
            for (final item in _messages)
              if (item.id != id)
                item
              else
                (
                  id: item.id,
                  sender: item.sender,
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
          _messages = _messages.where((item) => item.id != id).toList();
        }
      });
      if (recall) {
        final strings = AppLocalizations.of(context) ??
            lookupAppLocalizations(Localizations.localeOf(context));
        _messageFeedback(strings.chatRecalled, tone: AppToastTone.success);
      }
      await _persistMessages();
    } finally {
      if (_threadIdentity == thread) _messageActions.remove(id);
    }
  }

  static const _reactionOptions = [
    '赞',
    '心',
    '哈哈',
    '笑cry',
    '允悲',
    'doge',
    '鼓掌',
    '思考',
    '威武',
    '鲜花',
  ];

  Future<String?> _pickReaction(ChatMessage message, AppLocalizations strings) {
    final selected = {
      for (final reaction in _effectiveReactions(message))
        if (reaction.selected) reaction.name,
    };
    return showAppBottomSheet<String>(
      context,
      title: strings.chatReact,
      builder: (context) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final name in _reactionOptions)
              _reactionPill(
                context,
                key: ValueKey('chat-react-option-$name'),
                name: name,
                selected: selected.contains(name),
                onTap: () => Navigator.of(context).pop(name),
              ),
          ],
        ),
      ),
    );
  }

  Widget _reactionPill(
    BuildContext context, {
    required Key key,
    required String name,
    required bool selected,
    int? count,
    VoidCallback? onTap,
  }) {
    final colors = Theme.of(context).colorScheme;
    const shape = StadiumBorder();
    return Semantics(
      selected: selected,
      button: onTap != null,
      child: Material(
        color: selected ? colors.primaryContainer : colors.surfaceContainerHigh,
        shape: shape,
        child: InkWell(
          key: key,
          customBorder: shape,
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
                horizontal: 8, vertical: count == null ? 10 : 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                EmojiText('[$name]', reading: false),
                if (count != null) Text(' $count'),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _toggleReaction(ChatMessage message, String name) async {
    final remote = widget.remote;
    final id = message.id;
    if (remote == null ||
        !widget.chat.group ||
        !_current ||
        !_hasActiveMessage(id) ||
        !_messageActions.add(id)) return;
    final thread = _threadIdentity;
    try {
      final current = _messages.firstWhere((item) => item.id == id);
      final reactions = _effectiveReactions(current);
      final existing = reactions.where((item) => item.name == name).firstOrNull;
      final remove = existing?.selected == true;
      await remote.setGroupMessageAttitude(
          gid: widget.chat.id, mid: id, attitude: name, remove: remove);
      if (!mounted ||
          !_current ||
          _threadIdentity != thread ||
          !_hasActiveMessage(id)) return;
      final latest = _messages.firstWhere((item) => item.id == id);
      final after = List<ChatMessageReaction>.of(_effectiveReactions(latest));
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
      unawaited(AppHaptics.light(context));
      final saved = List<ChatMessageReaction>.unmodifiable(after);
      setState(() {
        _groupMessageReactions[id] = saved;
        _messages = [
          for (final item in _messages)
            if (item.id == id)
              _withEnrichments(item, reactions: saved)
            else
              item,
        ];
      });
      await _persistMessages();
    } catch (error) {
      if (mounted && _current && _threadIdentity == thread) {
        _messageFeedback(_messageActionError(error, Copy.chatReactFailed));
      }
    } finally {
      if (_threadIdentity == thread) _messageActions.remove(id);
    }
  }

  Widget _replyPreview(ChatReplyRef target, AppLocalizations strings) {
    final theme = Theme.of(context);
    return Material(
      key: const Key('chat-reply-preview'),
      color: theme.colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          const Icon(Icons.reply_rounded, size: 16),
          const SizedBox(width: 8),
          Expanded(
              child: SafeEmojiText(
                  target.sender.isEmpty
                      ? target.text
                      : '${strings.chatReplyingTo(target.sender)}: ${target.text}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall)),
          IconButton(
              key: const Key('chat-reply-cancel'),
              tooltip: strings.chatCancelReply,
              onPressed:
                  _sending ? null : () => setState(() => _replyTarget = null),
              icon: const Icon(Icons.close_rounded, size: 18)),
        ]),
      ),
    );
  }

  Widget _replyPill(String id, ChatReplyRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const shape = StadiumBorder();
    return Material(
      color: colors.surfaceContainerHigh,
      shape: shape,
      child: InkWell(
        key: ValueKey('chat-reply-pill-$id'),
        customBorder: shape,
        onTap: () => _scrollToMessage(ref.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            CircleAvatar(
                radius: 9,
                backgroundColor: colors.surfaceContainerHighest,
                child: Icon(Icons.north_rounded,
                    size: 12, color: colors.onSurfaceVariant)),
            const SizedBox(width: 6),
            Flexible(
                child: SafeEmojiText(
                    ref.sender.isEmpty
                        ? _localizeChatFallback(context, ref.text)
                        : '${_localizeChatFallback(context, ref.sender)}: ${_localizeChatFallback(context, ref.text)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall)),
          ]),
        ),
      ),
    );
  }

  Widget _messageRow(
      BuildContext context, ChatMessage message, AppLocalizations strings) {
    final colors = Theme.of(context).colorScheme;
    final links =
        message.deleted ? const <ChatLink>[] : _effectiveLinks(message);
    final notice = message.isNotice && links.isEmpty;
    if (notice && !message.deleted) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: SizedBox(
          width: double.infinity,
          child: SafeEmojiText(
            _localizeChatFallback(
              context,
              message.text.replaceAll(RegExp(r'\s+'), ' ').trim(),
            ),
            textAlign: TextAlign.center,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
        ),
      );
    }
    final embed = links.isEmpty ? null : PostEmbedScope.of(context);
    final showText = _showMessageText(message, links);
    final trimmed = message.text.trim();
    final replyRef =
        message.deleted ? null : _resolvedReplyRef(message, strings);
    const radius = BorderRadius.all(Radius.circular(appCardRadius));
    final card = AnimatedContainer(
        key: ValueKey('chat-highlight-${message.id}'),
        duration: appReduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 280),
        foregroundDecoration: BoxDecoration(
            borderRadius: radius,
            border: Border.fromBorderSide(_highlightedMessageId == message.id
                ? BorderSide(
                    color: colors.primary.withValues(alpha: .65), width: 2)
                : appSurfaceBorder(colors))),
        child: Card(
          margin: EdgeInsets.zero,
          shape: const RoundedRectangleBorder(borderRadius: radius),
          color:
              message.mine ? colors.primaryContainer : colors.surfaceContainer,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.chat.group &&
                    !message.mine &&
                    message.sender.isNotEmpty)
                  SafeEmojiText(_localizeChatFallback(context, message.sender),
                      style: Theme.of(context).textTheme.labelSmall),
                if (showText)
                  EmojiText(_localizeChatFallback(context, message.text)),
                if (message.attachment case final attachment?
                    when !message.deleted)
                  _attachmentBubble(message, attachment),
                if (!message.deleted && message.image != null)
                  _messageImage(message.image!),
                if (!message.deleted)
                  for (final link in links)
                    _sharedLink(link, embed,
                        inlineText: !showText && trimmed == link.title.trim()
                            ? message.text
                            : null),
                if (message.deleted) const DeletedMessageLabel(),
              ],
            ),
          ),
        ));
    final bubble = message.deleted
        ? card
        : AppLongPressDetector(
            key: ValueKey('chat-bubble-${message.id}'),
            behavior: HitTestBehavior.opaque,
            onLongPress: () => _openMessageMenu(context, message),
            child: card,
          );
    final reactions = message.deleted
        ? const <ChatMessageReaction>[]
        : _effectiveReactions(message);
    final timestamp = message.sentAt == null
        ? null
        : ui(context, formatChatMessageTime(message.sentAt!));
    final bubbleWithTimestamp = timestamp == null &&
            reactions.isEmpty &&
            replyRef == null
        ? bubble
        : Column(
            crossAxisAlignment: message.mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              bubble,
              if (replyRef != null)
                Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                    child: _replyPill(message.id, replyRef)),
              if (reactions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final r in reactions)
                        _reactionPill(
                          context,
                          key:
                              ValueKey('chat-reaction-${message.id}-${r.name}'),
                          name: r.name,
                          count: r.count,
                          selected: r.selected,
                          onTap: widget.chat.group && widget.remote != null
                              ? () => _toggleReaction(message, r.name)
                              : null,
                        ),
                    ],
                  ),
                ),
              if (timestamp != null)
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: Text(
                    timestamp,
                    key: ValueKey('chat-time-${message.id}'),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontSize: 11,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          );
    if (!message.showMemberAvatar) {
      return Align(
        alignment: message.mine
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: bubbleWithTimestamp,
      );
    }
    final url = message.senderAvatar;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: CachedAvatar(
            url: url,
            radius: 16,
            child: const Icon(Icons.person_outline, size: 18),
          ),
        ),
        Flexible(child: bubbleWithTimestamp),
      ],
    );
  }

  Widget _messageImage(PostImage image) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: GestureDetector(
          key: ValueKey('chat-image-${image.fullUrl}'),
          onTap: () => Navigator.of(context).push<void>(MediaViewerRoute<void>(
              builder: (_) => ImageViewer(images: [image], initialIndex: 0))),
          child: ClipRRect(
              borderRadius: BorderRadius.circular(appInputRadius),
              child: SizedBox(
                  width: 200,
                  height: 160,
                  child: CachedImage(image.thumbnailUrl,
                      fit: BoxFit.cover,
                      cacheWidth: 600,
                      errorBuilder: (_, __, ___) => const Center(
                          child: Icon(Icons.broken_image_outlined)))))));

  void _closeSearch() {
    setState(() {
      _searching = false;
      _query = '';
    });
  }

  Widget _webImSessionBanner(AppLocalizations strings) {
    final action = widget.onReverifyWebIm ?? widget.onOpenSession;
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: AppInlineBanner(
          key: const Key('chat-webim-session-banner'),
          message: strings.chatWebImSessionBanner,
          trailing: action == null
              ? null
              : TextButton(
                  key: const Key('chat-webim-reverify'),
                  style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact),
                  onPressed: _reverifyingWebIm ? null : _reverifyWebIm,
                  child: Text(strings.chatReverifySession),
                ),
          dismiss: IconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            key: const Key('chat-webim-banner-dismiss'),
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _webImBannerDismissed = true),
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ));
  }

  Widget _searchResults(BuildContext context, AppLocalizations strings) {
    final matches = _query.isEmpty
        ? const <ChatMessage>[]
        : _messages.reversed
            .where((message) =>
                !message.deleted &&
                (message.text.toLowerCase().contains(_query) ||
                    _effectiveLinks(message).any((link) =>
                        link.title.toLowerCase().contains(_query) ||
                        link.url.toLowerCase().contains(_query))))
            .toList(growable: false);
    return AutoPagination(
        key: const ValueKey('chat-search-pagination'),
        enabled: !_explicitHistory &&
            _ready &&
            !_loading &&
            _readError == null &&
            _older &&
            _query.isNotEmpty,
        progress: (
          _query,
          matches.length,
          _messages.firstOrNull?.id,
          _messages.length,
        ),
        onLoadMore: () => _load(older: true),
        child: ListView(
          key: const PageStorageKey('chat-thread-search'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            for (final message in matches)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: message.mine
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _messageRow(context, message, strings),
                    Padding(
                      padding: EdgeInsetsDirectional.only(
                        top: 2,
                        start: message.mine
                            ? 0
                            : (message.showMemberAvatar ? 40 : 4),
                        end: message.mine ? 4 : 0,
                      ),
                      child: AppPillButton(
                        key: ValueKey('chat-search-locate-${message.id}'),
                        compact: true,
                        showBorder: false,
                        icon: Icons.my_location_rounded,
                        label: Text(strings.chatLocateInContext),
                        onPressed: () => _locateInChat(message.id),
                      ),
                    ),
                  ],
                ),
              ),
            if (!_loading && _query.isNotEmpty && matches.isEmpty)
              AppStateView(
                  title: _explicitHistory && _messages.isEmpty
                      ? strings.chatNoCachedHistory
                      : _older
                          ? strings.chatThreadSearchNoLoadedMatches
                          : strings.chatThreadSearchNoMatches),
            if (_query.isNotEmpty)
              PaginationFooter(
                loading: _loading,
                hasMore: _older && (!_explicitHistory || _messages.isNotEmpty),
                error: _readError,
                onLoadMore: () => _explicitHistory
                    ? _requestHistory(older: true)
                    : _load(older: true),
                onRetry: () => _explicitHistory
                    ? _requestHistory(older: _retryOlder)
                    : _load(older: _retryOlder),
                showEnd: !_explicitHistory || _messages.isNotEmpty,
              ),
          ],
        ));
  }

  Future<void> _showGroupMenu(AppLocalizations strings) async {
    final remote = widget.remote;
    if (remote == null) return;
    final thread = _threadIdentity;
    final selected = await showAppActionSheet<bool>(
      context,
      actions: [
        AppSheetAction(
          value: true,
          label: strings.chatGroupInfo,
          icon: Icons.group_outlined,
        ),
      ],
    );
    if (selected != true ||
        !mounted ||
        _threadIdentity != thread ||
        widget.remote != remote) return;
    final left = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ChatGroupPage(api: remote, id: thread.$2),
      ),
    );
    if (left == true && mounted && _threadIdentity == thread) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searching) _closeSearch();
      },
      child: Scaffold(
        appBar: AppBar(
          title: _searching
              ? TextField(
                  autofocus: true,
                  style: Theme.of(context).textTheme.bodyLarge,
                  textAlignVertical: TextAlignVertical.center,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: strings.chatThreadSearch,
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                  onSubmitted: (_) => FocusScope.of(context).unfocus(),
                )
              : SafeEmojiText(
                  _localizeChatFallback(context, widget.chat.title)),
          actions: [
            if (_searching)
              IconButton(
                tooltip: strings.closeSearch,
                onPressed: _closeSearch,
                icon: const Icon(Icons.close),
              )
            else ...[
              if (widget.chat.group && widget.remote != null)
                IconButton(
                  tooltip: strings.moreOptions,
                  icon: const Icon(Icons.more_horiz),
                  onPressed: () => _showGroupMenu(strings),
                ),
              IconButton(
                tooltip: strings.chatThreadSearch,
                onPressed:
                    _sending ? null : () => setState(() => _searching = true),
                icon: const Icon(Icons.search),
              ),
              IconButton(
                tooltip: ui(context, Copy.refreshMessages),
                onPressed:
                    _loading || _sending ? null : () => _requestHistory(),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ],
        ),
        body: SafeArea(
          child: _searching
              ? _searchResults(context, strings)
              : Column(children: [
                  if (_webImNeedsSession && !_webImBannerDismissed)
                    _webImSessionBanner(strings),
                  Expanded(
                    child: Stack(
                      children: [
                        AutoPagination(
                            key: const ValueKey('chat-history-pagination'),
                            enabled: !_explicitHistory &&
                                _ready &&
                                !_loading &&
                                _readError == null &&
                                _older &&
                                _messages.isNotEmpty,
                            progress: _messages.length,
                            onLoadMore: () => _load(older: true),
                            child: ListView(
                              controller: _scroll,
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              key: const PageStorageKey('chat-thread-messages'),
                              physics: const AlwaysScrollableScrollPhysics(),
                              reverse: true,
                              padding: const EdgeInsets.all(12),
                              children: [
                                for (final message in _messages.reversed)
                                  KeyedSubtree(
                                      key: _rowKeyFor(message.id),
                                      child: _messageRow(
                                          context, message, strings)),
                                if (_explicitHistory && _messages.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 12),
                                    child: Text(strings.chatCachedHistory,
                                        textAlign: TextAlign.center,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall),
                                  ),
                                PaginationFooter(
                                  loading: _loading,
                                  hasMore: _older && _messages.isNotEmpty,
                                  error: _readError,
                                  onLoadMore: () => _explicitHistory
                                      ? _requestHistory(older: true)
                                      : _load(older: true),
                                  onRetry: () => _explicitHistory
                                      ? _requestHistory(older: _retryOlder)
                                      : _load(older: _retryOlder),
                                  endLabel: _messages.isEmpty
                                      ? (_explicitHistory
                                          ? strings.chatNoCachedHistory
                                          : Copy.noMessagesYet)
                                      : Copy.youReAllCaughtUp,
                                ),
                              ],
                            )),
                        if (_awayFromLatest)
                          PositionedDirectional(
                            end: 12,
                            bottom: 12,
                            child: AppPillButton(
                              key: const ValueKey('chat-jump-to-latest'),
                              compact: true,
                              showBorder: false,
                              selected: _unreadWhileAway > 0 ? true : null,
                              icon: Icons.arrow_downward_rounded,
                              label: Text(
                                _unreadWhileAway > 0
                                    ? strings
                                        .chatNewMessagesCount(_unreadWhileAway)
                                    : strings.chatJumpToLatest,
                              ),
                              onPressed: _jumpToLatest,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_pickedFile case final file?)
                    AppRow(
                      key: const Key('chat-file-preview'),
                      showChevron: false,
                      icon: Icons.attach_file,
                      titleWidget: SafeEmojiText(
                        file.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: IconButton(
                        tooltip: strings.chatRemoveFile,
                        onPressed: _sending || _picking ? null : _removeFile,
                        icon: const Icon(Icons.close),
                      ),
                    ),
                  if (_photo case final photo?)
                    Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Padding(
                            padding: const EdgeInsetsDirectional.only(
                                start: 12, top: 8),
                            child: SizedBox(
                                key: const Key('chat-photo-preview'),
                                width: 88,
                                height: 88,
                                child: Stack(children: [
                                  Positioned.fill(
                                      child: ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                              appMediaThumbRadius),
                                          child: Image.file(photo,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, __, ___) =>
                                                  const Icon(
                                                      Icons.image_outlined)))),
                                  Positioned(
                                      top: 0,
                                      right: 0,
                                      child: IconButton.filledTonal(
                                          tooltip: strings.composerRemovePhoto,
                                          onPressed: _sending || _picking
                                              ? null
                                              : _removePhoto,
                                          icon: const Icon(Icons.close,
                                              size: 18))),
                                ])))),
                  if (_replyTarget case final target?)
                    _replyPreview(target, strings),
                  if (_sendError case final message?)
                    Padding(
                        padding: const EdgeInsets.all(8),
                        child: UiText(message)),
                  ChatComposer(
                    controller: _input,
                    focusNode: _inputFocus,
                    enabled: !_sending && !_picking,
                    sending: _sending,
                    canSend: _draftReady &&
                        !_loading &&
                        (_input.text.trim().isNotEmpty ||
                            _photo != null ||
                            _pickedFile != null),
                    onPickPhoto:
                        widget.api.sendPhoto == null ? null : _pickPhoto,
                    onPickFile: widget.api.sendFile == null ? null : _pickFile,
                    onRecordVoice: _canRecord ? _sendVoice : null,
                    voiceOwner: _threadIdentity,
                    onChanged: (_) => setState(() {}),
                    onSend: _send,
                  ),
                ]),
        ),
      ),
    );
  }
}
