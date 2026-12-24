import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../reading/cached_image.dart';
import '../../ui/app_ui.dart';
import '../../widgets/auto_pagination.dart';
import '../chat_api.dart';
import '../chat_draft_store.dart';
import '../chat_remote_api.dart';
import '../message_cache.dart';
import '../message_list_row.dart';
import '../message_sync.dart';
import 'chat_shared_helpers.dart';
import 'chat_thread_page.dart';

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
  final _search = EmojiSafeTextEditingController();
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
          _error = errorText(error);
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
            localizeChatFallback(context, chat.title)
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
                  trailing: Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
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
        title: SafeEmojiText(localizeChatFallback(context, chat.title)),
        body: SafeEmojiText(
          localizeChatFallback(context, chat.preview),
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
