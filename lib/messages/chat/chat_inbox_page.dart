import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import '../../ui/responsive_reading_layout.dart';
import '../chat_api.dart';
import '../chat_draft_store.dart';
import '../chat_remote_api.dart';
import '../message_cache.dart';
import '../message_sync.dart';
import 'chat_conversation_prefs.dart';
import 'chat_inbox_sheets.dart';
import 'chat_inbox_views.dart';
import 'chat_shared_helpers.dart';
import 'chat_thread_page.dart';

export 'chat_inbox_views.dart';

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
  late final ChatConversationPrefs _prefs;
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
  final List<ChatConversation> _online = [];
  bool _onlineLoading = false;
  bool _onlineFailed = false;
  ChatConversation? _selectedWideChat;

  @override
  void initState() {
    super.initState();
    _prefs = ChatConversationPrefs(widget.api.uid)..addListener(_prefsChanged);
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
    if (oldWidget.api.uid != widget.api.uid) {
      _selectedWideChat = null;
    }
    if (oldWidget.sessionListenable != widget.sessionListenable) {
      _watchSession();
    }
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

  void _prefsChanged() {
    if (mounted) setState(() {});
  }

  void _zeroAllUnread() {
    if (!_items.values.any((item) => item.unread > 0)) return;
    setState(() => _items.updateAll((_, item) => markChatConversationRead(item)));
    unawaited(_snapshot?.write(_items.values));
  }

  Future<void> _updateConversation(ChatConversation chat,
      {bool delete = false, bool observeUnread = true}) async {
    final key = (chat.group, chat.id);
    final current = _items[key] ?? chat;
    setState(() {
      if (delete) {
        _items.remove(key);
        if (_selectedWideChat != null &&
            (_selectedWideChat!.group, _selectedWideChat!.id) == key) {
          _selectedWideChat = null;
        }
        if (_online.isNotEmpty) {
          _online.removeWhere((item) => (item.group, item.id) == key);
        }
      } else {
        if (_items.containsKey(key)) {
          _items[key] = markChatConversationRead(current);
        }
        for (var i = 0; i < _online.length; i++) {
          if ((_online[i].group, _online[i].id) == key) {
            _online[i] = markChatConversationRead(_online[i]);
          }
        }
      }
    });
    if (current.unread > 0 && (!delete || !current.group)) {
      widget.onConversationRead?.call(current, current.unread);
    }
    if (chat.group && observeUnread) _observeGroupUnread(_items.values);
    await _snapshot?.write(_items.values);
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
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _flushPendingSync();
      });
    }
  }

  @override
  void dispose() {
    _onlineTimer?.cancel();
    _onlineTimer = null;
    _onlineRequest++;
    _request++;
    _prefs.removeListener(_prefsChanged);
    _prefs.dispose();
    _search.dispose();
    super.dispose();
  }

  void _filter(String value) {
    final query = value.trim().toLowerCase();
    if (query == _query) return;
    _onlineTimer?.cancel();
    _onlineTimer = null;
    _onlineRequest++;
    setState(() {
      _query = query;
      _online.clear();
      _onlineLoading = false;
      _onlineFailed = false;
    });
    if (query.isNotEmpty && widget.remote != null) {
      _onlineTimer = Timer(const Duration(milliseconds: 400), _searchOnline);
    }
  }

  Future<void> _searchOnline() async {
    _onlineTimer = null;
    final remote = widget.remote, query = _query, api = widget.api;
    if (remote == null || query.isEmpty || api.isCurrent?.call() == false) {
      return;
    }
    final request = ++_onlineRequest;
    bool current() => request == _onlineRequest && _isCurrentApi(api);
    setState(() {
      _onlineLoading = true;
      _onlineFailed = false;
    });
    try {
      final results = await remote.search(query);
      if (!current()) return;
      setState(() {
        _online
          ..clear()
          ..addAll(results.where((c) => !widget._requests || !c.group));
      });
    } catch (_) {
      if (current()) setState(() => _onlineFailed = true);
    } finally {
      if (mounted && request == _onlineRequest) {
        setState(() => _onlineLoading = false);
      }
    }
  }

  void _observeGroupUnread(Iterable<ChatConversation> items) {
    final observer = widget.onGroupUnreadObserved;
    if (observer == null) return;
    observer(computeGroupUnreadCount(items, _prefs));
  }

  Future<void> _openConversation(
    ChatConversation chat, {
    bool inlineWide = false,
  }) async {
    final api = widget.api;
    if (api.isCurrent?.call() == false) return;
    if (widget.onSelected case final select?) {
      await select(chat, api);
      return;
    }
    if (inlineWide) {
      final hadUnread = (_items[(chat.group, chat.id)]?.unread ?? 0) > 0;
      setState(() => _selectedWideChat = chat);
      if (hadUnread) {
        unawaited(_updateConversation(chat, observeUnread: true));
      }
      return;
    }
    final cache = widget.cache,
        storage = widget.draftStorage,
        remote = widget.remote;
    final hadMute = _prefs.isMuted(chat);
    final hadUnread = (_items[(chat.group, chat.id)]?.unread ?? 0) > 0;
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
    if (!_isCurrentApi(api)) return;
    if (left == true || hadUnread) {
      await _updateConversation(chat,
          delete: left == true, observeUnread: true);
    }
    unawaited(_reloadPrefs(api, chat, wasMuted: hadMute));
    // A sync requested while the thread covered this inbox runs now.
    if (_isCurrentApi(api)) _flushPendingSync();
  }

  Future<void> _reloadPrefs(ChatApi api, ChatConversation chat,
      {required bool wasMuted}) async {
    await _prefs.load();
    if (_isCurrentApi(api) &&
        chat.group &&
        _prefs.isMuted(chat) != wasMuted) {
      _observeGroupUnread(_items.values);
    }
  }

  Future<void> _open() async {
    final api = widget.api;
    unawaited(_prefs.load());
    final snapshot = _snapshot;
    if (snapshot != null) {
      final items = await snapshot.read();
      if (!_isCurrentApi(api)) return;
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
    if (!_ready || !_isCurrentApi(api) || _loading || (!reset && !_more)) {
      return;
    }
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
      if (_prefs.hasHidden) unawaited(_prefs.unhideIfVisible(result.items));
      setState(() {
        _loadedOnline = true;
        _error = null;
        _retryReset = reset;
        final added = mergeInboxConversations(
          _items,
          result.items,
          requestsOnly: widget._requests,
          reset: reset,
        );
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
        appBar: const AppPageBar(title: UiText(Copy.messageRequests)),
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

  void _openConversationMenu(ChatConversation chat) {
    final api = widget.api;
    showChatInboxConversationMenu(
      context,
      chat: chat,
      prefs: _prefs,
      remote: widget.remote,
      onMarkedRead: () {
        if (_isCurrentApi(api)) unawaited(_updateConversation(chat));
      },
      onDeleted: () {
        if (_isCurrentApi(api)) {
          unawaited(_updateConversation(chat, delete: true));
        }
      },
      onMuteChanged: () {
        if (_isCurrentApi(api)) _observeGroupUnread(_items.values);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final searching = _query.isNotEmpty;
    final prepared = prepareInboxVisibleConversations(
      context,
      items: _items.values,
      prefs: _prefs,
      query: _query,
      searching: searching,
      hasRemote: widget.remote != null,
      onlineResults: _online,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = widget.onSelected == null &&
            (constraints.maxWidth >= kAdaptiveRailBreakpoint ||
                (!AdaptiveShellLayoutScope.hasBottomBarOf(context) &&
                    constraints.maxWidth >= kReadingColumnTriggerWidth));
        final listBody = ChatInboxBody(
          strings: strings,
          scroll: widget.scroll,
          requests: widget._requests,
          searching: searching,
          ready: _ready,
          loading: _loading,
          hasMore: _more,
          error: _error,
          query: _query,
          totalItems: _items.length,
          conversations: prepared.conversations,
          online: prepared.online,
          onlineLoading: _onlineLoading,
          onlineFailed: _onlineFailed,
          hasRemote: widget.remote != null,
          showRequestsRow:
              !widget._requests && !searching && widget.onSelected == null,
          showProfileTap: widget.onSelected == null,
          leadingItems: widget.leadingItems,
          searchController: _search,
          prefs: _prefs,
          getJson: widget.api.getJson,
          onRefresh: () => _load(reset: true),
          onLoadMore: _load,
          onRetryLoad: () => _load(reset: _retryReset),
          onQueryChanged: _filter,
          onNewChat: widget.remote == null
              ? null
              : () => startNewChatFromInbox(
                    context,
                    remote: widget.remote!,
                    openConversation: (chat) =>
                        _openConversation(chat, inlineWide: isWide),
                  ),
          onRetryOnlineSearch: _searchOnline,
          onOpenRequests: _openRequests,
          onOpenConversation: (chat) =>
              _openConversation(chat, inlineWide: isWide),
          onLongPressConversation:
              widget.onSelected == null ? _openConversationMenu : null,
        );
        if (!isWide) return listBody;
        final selected = _selectedWideChat;
        return Row(
          children: [
            SizedBox(width: 360, child: listBody),
            const VerticalDivider(width: 1, thickness: 1),
            Expanded(
              child: selected == null
                  ? Center(
                      child: AppStateView(
                        icon: Icons.chat_bubble_outline_rounded,
                        title: strings.tabletSelectChatPrompt,
                      ),
                    )
                  : MediaQuery.removePadding(
                      context: context,
                      removeLeft: true,
                      child: ChatThread(
                        key: ValueKey(
                          (
                            'wide-thread',
                            selected.group,
                            selected.id,
                            widget.api.uid,
                          ),
                        ),
                        onOpenSession: widget.onOpenSession,
                        onRenewWebIm: widget.onRenewWebIm,
                        onReverifyWebIm: widget.onReverifyWebIm,
                        api: widget.api,
                        chat: selected,
                        cache: widget.cache,
                        drafts: widget.draftStorage == null
                            ? null
                            : ChatDraftStore(
                                widget.draftStorage!,
                                widget.api.uid,
                                selected,
                              ),
                        remote: widget.remote,
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}
