import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../detail/post_detail_api.dart';
import '../detail/post_detail_page.dart';
import '../feed/post_card.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../navigation/tab_swipe_pages.dart';
import '../widgets/auto_pagination.dart';
import 'offline_library.dart';
import 'reading_store.dart';
import 'reading_history.dart';
import 'reading_query.dart';
import 'reading_collection_controls.dart';
import '../ui/app_ui.dart';

class OfflineLibraryPage extends StatefulWidget {
  const OfflineLibraryPage(
      {super.key,
      required this.store,
      required this.uid,
      required this.api,
      this.includeHistory = false});
  final ReadingStore store;
  final String uid;
  final PostDetailApi api;
  final bool includeHistory;
  @override
  State<OfflineLibraryPage> createState() => _OfflineLibraryPageState();
}

enum _ReadingTab { offline, history }

class _OfflineLibraryPageState extends State<OfflineLibraryPage> {
  final _search = TextEditingController();
  var _tab = _ReadingTab.offline;
  final _tabPageProgress = ValueNotifier<double?>(null);
  final _historyActions = ValueNotifier<List<Widget>>(const []);
  final _items = <OfflineEntry>[];
  ReadingQuery _query = ReadingQuery();
  Set<String>? _selected;
  int _offset = 0, _total = 0, _request = 0, _revision = -1, _scope = 0;
  bool _loading = false, _busy = false;
  Copy? _error;

  @override
  void initState() {
    super.initState();
    _listen(widget.store);
    _revision = widget.store.library.revision;
    unawaited(_load(reset: true));
  }

  void _listen(ReadingStore store) {
    store.library.addListener(_changed);
    store.owner.addListener(_accountChanged);
  }

  void _unlisten(ReadingStore store) {
    store.library.removeListener(_changed);
    store.owner.removeListener(_accountChanged);
  }

  @override
  void didUpdateWidget(OfflineLibraryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      _unlisten(oldWidget.store);
      _listen(widget.store);
    }
    if (oldWidget.store != widget.store || oldWidget.uid != widget.uid) {
      _accountChanged();
    }
  }

  @override
  void dispose() {
    _unlisten(widget.store);
    _search.dispose();
    _tabPageProgress.dispose();
    _historyActions.dispose();
    super.dispose();
  }

  void _accountChanged() {
    _revision = widget.store.library.revision;
    _search.clear();
    _replaceQuery('', false);
  }

  void _replaceQuery(String text, bool mediaOnly) {
    setState(() {
      _scope++;
      _request++;
      _busy = _loading = false;
      _query = ReadingQuery(text, mediaOnly);
      _selected = null;
      _items.clear();
      _offset = _total = 0;
      _error = null;
    });
    unawaited(_load(reset: true));
  }

  void _changed() {
    if (_revision == widget.store.library.revision) return;
    _revision = widget.store.library.revision;
    if (_selected != null) setState(() => _selected = null);
    if (!_busy) unawaited(_load(reset: true));
  }

  Future<void> _load({bool reset = false}) async {
    final store = widget.store;
    final uid = widget.uid;
    final generation = store.generation;
    if (!store.isCurrent(uid, generation) ||
        (!reset && (_loading || _offset >= _total))) return;
    final request = ++_request;
    final offset = reset ? 0 : _offset;
    bool valid() =>
        mounted && request == _request && store.isCurrent(uid, generation);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await store.library.queryPage(uid,
          offset: offset,
          limit: 20,
          downloads: true,
          query: _query,
          isActive: valid);
      if (!valid()) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(result.items);
        _offset = result.nextOffset;
        _total = result.total;
        if (_items.isEmpty && _offset >= _total) _selected = null;
      });
    } catch (_) {
      if (valid())
        setState(() => _error = Copy.unableToLoadPleaseTryAgainLater);
    } finally {
      if (valid()) setState(() => _loading = false);
    }
  }

  Future<void> _selectAll() async {
    final selected = _selected!;
    if (selected.length == _total) {
      setState(selected.clear);
      return;
    }
    final scope = _scope;
    final store = widget.store;
    final uid = widget.uid;
    final generation = store.generation;
    final revision = store.library.revision;
    bool valid() =>
        mounted &&
        scope == _scope &&
        store.isCurrent(uid, generation) &&
        revision == store.library.revision;
    setState(() => _busy = true);
    try {
      final result = await store.library
          .queryPage(uid, downloads: true, query: _query, isActive: valid);
      if (!valid()) return;
      setState(
          () => selected.addAll(result.items.map((entry) => entry.post.id)));
    } catch (_) {
      if (mounted && scope == _scope) {
        showAppToast(context, ui(context, Copy.unableToLoadPleaseTryAgainLater),
            tone: AppToastTone.error);
      }
    } finally {
      if (mounted && scope == _scope) {
        setState(() => _busy = false);
        if (revision != store.library.revision) await _load(reset: true);
      }
    }
  }

  Future<void> _removeSelected() async {
    final s = AppLocalizations.of(context)!;
    final scope = _scope;
    final store = widget.store;
    final uid = widget.uid;
    final generation = store.generation;
    final revision = store.library.revision;
    final ids = Set<String>.of(_selected!);
    bool valid() =>
        mounted && scope == _scope && store.isCurrent(uid, generation);
    final confirmed = await showAppConfirmDialog(context,
        title: s.readingRemoveSelectedQuestion,
        message: s.readingRemoveDownloadImpact,
        cancelLabel: s.cancel,
        confirmLabel: s.readingRemove,
        destructive: true);
    if (!confirmed || !valid() || revision != store.library.revision) return;
    setState(() => _busy = true);
    try {
      await store.library
          .removeSelected(uid, ids, downloads: true, generation: generation);
      if (valid())
        showAppToast(context, s.readingRemoved, tone: AppToastTone.success);
    } catch (_) {
      if (valid())
        showAppToast(context, s.readingRemoveFailed, tone: AppToastTone.error);
    } finally {
      if (valid()) {
        setState(() {
          _busy = false;
          _selected = null;
        });
        await _load(reset: true);
      }
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    final scope = _scope;
    try {
      await action();
    } catch (_) {
      if (mounted && scope == _scope)
        showAppToast(context, AppLocalizations.of(context)!.offlineSaveFailed,
            tone: AppToastTone.error);
    }
  }

  Future<void> _open(OfflineEntry entry) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PostDetailPage(initial: entry.post, api: widget.api)));
    if (mounted) await _load(reset: true);
  }

  void _selectTab(_ReadingTab tab) {
    if (tab == _tab) return;
    FocusScope.of(context).unfocus();
    setState(() => _tab = tab);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    if (!widget.includeHistory) {
      return _offline(context, activeTab: true);
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(s.offlineAndHistory),
        actions: _tab == _ReadingTab.offline
            ? _offlineActions(s)
            : [
                ValueListenableBuilder<List<Widget>>(
                  valueListenable: _historyActions,
                  builder: (_, actions, __) => actions.isEmpty
                      ? const SizedBox.shrink()
                      : Row(mainAxisSize: MainAxisSize.min, children: actions),
                ),
              ],
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(56 +
              (MediaQuery.textScalerOf(context).scale(14) - 14)
                      .clamp(0, double.infinity) *
                  2),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: AppSegmentedControl<_ReadingTab>(
              value: _tab,
              segments: {
                _ReadingTab.offline: s.offlineLibrary,
                _ReadingTab.history: s.readingHistory,
              },
              page: _tabPageProgress,
              onChanged: _selectTab,
            ),
          ),
        ),
      ),
      body: SwipeableTabPages<_ReadingTab>(
        tabs: _ReadingTab.values,
        selected: _tab,
        onSelected: _selectTab,
        pageProgress: _tabPageProgress,
        pageBuilder: (context, tab) => switch (tab) {
          _ReadingTab.offline =>
            _offline(context, activeTab: _tab == tab, omitAppBar: true),
          _ReadingTab.history => ReadingHistoryPage(
              store: widget.store,
              uid: widget.uid,
              api: widget.api,
              omitAppBar: true,
              actionsTarget: _historyActions,
              active: _tab == tab,
            ),
        },
      ),
    );
  }

  List<Widget> _offlineActions(AppLocalizations s) {
    final active = widget.store.owner.value == widget.uid;
    final selecting = _selected != null;
    return [
      if (active && (selecting || _items.isNotEmpty))
        TextButton(
          onPressed: _busy || _loading
              ? null
              : () => setState(() {
                    _selected = selecting ? null : <String>{};
                  }),
          child: Text(selecting ? s.cancel : s.readingSelect),
        ),
    ];
  }

  Widget _offline(BuildContext context,
      {required bool activeTab, bool omitAppBar = false}) {
    final s = AppLocalizations.of(context)!;
    final active = widget.store.owner.value == widget.uid;
    final selecting = _selected != null;
    final actions = _offlineActions(s);
    final selectionBar = !active || !selecting
        ? null
        : ReadingSelectionBar(
            count: _selected!.length,
            total: _total,
            onSelectAll: _busy || _loading ? null : _selectAll,
            onRemove: _busy ? null : _removeSelected,
          );
    final body = !active
        ? const SizedBox.shrink()
        : Column(children: [
              ReadingCollectionFilters(
                  controller: _search,
                  searchHint: s.offlineSearch,
                  mediaOnly: _query.mediaOnly,
                  onChanged: _replaceQuery),
              Expanded(
                  child: AppRefreshIndicator(
                onRefresh: () => _load(reset: true),
                child: AutoPagination(
                  key: ValueKey(_scope),
                  enabled: activeTab &&
                      !_loading &&
                      _error == null &&
                      _offset < _total,
                  progress: (_revision, _offset, _total),
                  onLoadMore: _load,
                  child: ListView.builder(
                    primary: false,
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: _items.length + 1,
                    itemBuilder: (context, index) {
                      if (index == _items.length) {
                        if (_items.isEmpty && !_loading && _error == null) {
                          return ReadingCollectionEmpty(
                            label: _query.active
                                ? s.readingNoMatches
                                : s.offlineEmpty,
                            onReset: !_query.active
                                ? null
                                : () {
                                    _search.clear();
                                    _replaceQuery('', false);
                                  },
                          );
                        }
                        return PaginationFooter(
                          loading: _loading,
                          hasMore: _offset < _total,
                          error: _error,
                          onLoadMore: _load,
                          onRetry: () => _load(reset: true),
                          endLabel: Copy.youReAllCaughtUp,
                        );
                      }
                      final entry = _items[index],
                          library = widget.store.library;
                      final label = switch (entry.state) {
                        OfflineDownloadState.none => '',
                        OfflineDownloadState.downloading =>
                          s.offlineDownloading,
                        OfflineDownloadState.complete => s.offlineDownloaded,
                        OfflineDownloadState.paused => entry.reason == 'changed'
                            ? s.offlineDownloadChanged
                            : s.offlineDownloadPaused,
                        OfflineDownloadState.failed => entry.reason == 'space'
                            ? s.offlineStorageFull
                            : entry.reason == 'format'
                                ? s.offlineUnsupported
                                : s.offlineDownloadFailed
                      };
                      final card = PostCard(
                        key: ValueKey(entry.post.id),
                        post: entry.post,
                        getJson: widget.api.getJson,
                        onOpen: () => _open(entry),
                        onOpenRetweet: (post) => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                                builder: (_) => PostDetailPage(
                                    initial: post, api: widget.api))),
                      );
                      if (_selected != null) {
                        return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Checkbox(
                                semanticLabel: s.readingSelectPost,
                                value: _selected!.contains(entry.post.id),
                                onChanged: _busy
                                    ? null
                                    : (_) => setState(() {
                                          if (!_selected!.remove(entry.post.id))
                                            _selected!.add(entry.post.id);
                                        }),
                              ),
                              Expanded(child: IgnorePointer(child: card)),
                            ]);
                      }
                      return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            card,
                            Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 16),
                                child: Row(children: [
                                  if (label.isNotEmpty)
                                    Expanded(
                                        child: Text(label,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall))
                                  else
                                    const Spacer(),
                                  if (entry.state ==
                                      OfflineDownloadState.downloading)
                                    const SizedBox.square(
                                        dimension: 16,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2))
                                  else if (entry.state !=
                                      OfflineDownloadState.complete)
                                    IconButton(
                                        tooltip: s.offlineDownload,
                                        icon:
                                            const Icon(Icons.download_outlined),
                                        onPressed: () => _act(() => library
                                            .download(widget.uid, entry.post,
                                                refresh: (id) async =>
                                                    (await widget.api
                                                            .fetchPost(id))
                                                        .post))),
                                  IconButton(
                                      tooltip: s.offlineRemoveDownload,
                                      icon: const Icon(Icons.delete_outline),
                                      onPressed: () => _act(() =>
                                          library.removeDownload(
                                              widget.uid, entry.post.id))),
                                ])),
                          ]);
                    },
                  ),
                ),
              )),
            ]);
    if (omitAppBar) {
      return Column(children: [
        Expanded(child: body),
        if (selectionBar != null) selectionBar,
      ]);
    }
    return Scaffold(
      appBar: AppBar(title: Text(s.offlineLibrary), actions: actions),
      bottomNavigationBar: selectionBar,
      body: body,
    );
  }
}
