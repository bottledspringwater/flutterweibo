import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../detail/post_detail_api.dart';
import '../detail/post_detail_page.dart';
import '../feed/feed_data.dart';
import '../feed/post_card.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import 'reading_store.dart';
import 'reading_query.dart';
import 'reading_collection_controls.dart';
import '../ui/app_ui.dart';

class ReadingScope extends InheritedWidget {
  const ReadingScope({super.key, required this.store, required super.child});
  final ReadingStore store;

  static ReadingStore? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReadingScope>()?.store;

  @override
  bool updateShouldNotify(ReadingScope oldWidget) => store != oldWidget.store;
}

class ReadingHistoryPage extends StatefulWidget {
  const ReadingHistoryPage(
      {super.key,
      required this.store,
      required this.uid,
      required this.api,
      this.appBarBuilder,
      this.omitAppBar = false,
      this.actionsTarget,
      this.active = true,
      this.embedded = false});

  final ReadingStore store;
  final String uid;
  final PostDetailApi api;
  final PreferredSizeWidget Function(List<Widget>)? appBarBuilder;
  final bool omitAppBar;
  final ValueNotifier<List<Widget>>? actionsTarget;
  final bool active;
  final bool embedded;

  @override
  State<ReadingHistoryPage> createState() => _ReadingHistoryPageState();
}

class _ReadingHistoryPageState extends State<ReadingHistoryPage> {
  final _search = TextEditingController();
  late Future<List<WeiboPost>> _history = _readHistory();
  ReadingQuery _query = ReadingQuery();
  Set<String>? _selected;
  bool _busy = false;
  int _scope = 0;
  (bool, bool, bool, bool, bool, Locale)? _publishedActionSignature;

  Future<List<WeiboPost>> _readHistory() =>
      widget.store.searchHistory(widget.uid);

  @override
  void initState() {
    super.initState();
    widget.store.owner.addListener(_accountChanged);
    widget.store.historyRevision.addListener(_historyChanged);
  }

  @override
  void didUpdateWidget(ReadingHistoryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.owner.removeListener(_accountChanged);
      oldWidget.store.historyRevision.removeListener(_historyChanged);
      widget.store.owner.addListener(_accountChanged);
      widget.store.historyRevision.addListener(_historyChanged);
    }
    if (oldWidget.actionsTarget != widget.actionsTarget) {
      _publishedActionSignature = null;
    }
    if (oldWidget.uid != widget.uid || oldWidget.store != widget.store) {
      _accountChanged();
    } else if (widget.active && !oldWidget.active) {
      _history = _readHistory();
    }
  }

  @override
  void dispose() {
    widget.store.owner.removeListener(_accountChanged);
    widget.store.historyRevision.removeListener(_historyChanged);
    _search.dispose();
    super.dispose();
  }

  void _historyChanged() {
    if (!mounted) return;
    setState(() {
      _history = _readHistory();
    });
  }

  void _accountChanged() {
    _search.clear();
    setState(() {
      _scope++;
      _busy = false;
      _query = ReadingQuery();
      _selected = null;
      _history = _readHistory();
    });
  }

  void _filter(String text, bool mediaOnly) => setState(() {
        _query = ReadingQuery(text, mediaOnly);
        _selected = null;
      });

  Future<void> _remove({Set<String>? ids, bool confirm = true}) async {
    final s = AppLocalizations.of(context)!;
    final store = widget.store;
    final uid = widget.uid;
    final generation = store.generation;
    final scope = _scope;
    bool valid() =>
        mounted && scope == _scope && store.isCurrent(uid, generation);
    if (confirm) {
      final confirmed = await showAppConfirmDialog(context,
          title: ids == null
              ? s.clearReadingHistoryQuestion
              : s.readingRemoveSelectedQuestion,
          message: ids == null
              ? s.readingClearHistoryImpact
              : s.readingRemoveHistoryImpact,
          cancelLabel: s.cancel,
          confirmLabel: ids == null ? s.clear : s.readingRemove,
          destructive: true);
      if (!confirmed || !valid()) return;
    }
    if (!valid() || _busy) return;
    setState(() => _busy = true);
    try {
      if (ids == null) {
        await store.clearHistory(uid, generation: generation);
      } else {
        await store.removeHistory(uid, ids, generation: generation);
      }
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
          _history = _readHistory();
        });
      }
    }
  }

  Future<void> _open(WeiboPost post) async {
    if (widget.store.owner.value != widget.uid) return;
    await Navigator.push<void>(
        context,
        MaterialPageRoute(
            builder: (_) => PostDetailPage(initial: post, api: widget.api)));
    if (mounted) {
      setState(() {
        _history = _readHistory();
      });
    }
  }

  Widget _compactToolbar(
    BuildContext context, {
    required AppLocalizations s,
    required bool active,
    required bool hasHistory,
    required bool hasPosts,
    required bool selecting,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mediaOnly = _query.mediaOnly;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 36),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(18),
              ),
              padding: const EdgeInsetsDirectional.only(start: 10, end: 4),
              child: Row(
                children: [
                  Icon(Icons.search, size: 18, color: colors.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _search,
                      style: theme.textTheme.bodyMedium,
                      textAlignVertical: TextAlignVertical.center,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: s.readingLocalSearch,
                        hintStyle: theme.textTheme.bodyMedium
                            ?.copyWith(color: colors.onSurfaceVariant),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 7),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                      ),
                      onChanged: (text) => _filter(text, mediaOnly),
                    ),
                  ),
                  if (_search.text.isNotEmpty)
                    IconButton(
                      tooltip: s.clear,
                      style: IconButton.styleFrom(
                        minimumSize: const Size(28, 28),
                        maximumSize: const Size(28, 28),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      iconSize: 16,
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _search.clear();
                        _filter('', mediaOnly);
                      },
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          Tooltip(
            message: mediaOnly ? s.readingFilterAll : s.readingFilterMedia,
            child: AppPressable(
              onPressed: () => _filter(_search.text, !mediaOnly),
              borderRadius: BorderRadius.circular(18),
              child: Container(
                height: 36,
                width: 36,
                decoration: BoxDecoration(
                  color: mediaOnly
                      ? colors.primary.withValues(alpha: 0.16)
                      : colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(18),
                ),
                alignment: Alignment.center,
                child: Icon(
                  mediaOnly
                      ? Icons.photo_library_rounded
                      : Icons.photo_library_outlined,
                  size: 18,
                  color:
                      mediaOnly ? colors.primary : colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
          if (active && hasPosts)
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _selected = selecting ? null : <String>{};
                      }),
              child: Text(selecting ? s.cancel : s.readingSelect),
            ),
          if (active && hasHistory && !selecting)
            IconButton(
              tooltip: s.clearReadingHistoryQuestion,
              padding: EdgeInsets.zero,
              constraints:
                  const BoxConstraints.tightFor(width: 36, height: 36),
              iconSize: 20,
              onPressed: _busy ? null : () => _remove(),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    final active = widget.store.owner.value == widget.uid;
    return FutureBuilder(
      key: ValueKey(_scope),
      future: _history,
      builder: (context, snapshot) {
        final history = snapshot.data ?? [];
        final posts = history.where(_query.matches).toList();
        final selected = _selected;
        final selecting = selected != null && posts.isNotEmpty;
        final actions = <Widget>[
          if (active && posts.isNotEmpty)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _selected = selecting ? null : <String>{};
                      }),
              child: Text(selecting ? s.cancel : s.readingSelect),
            ),
          if (active && history.isNotEmpty && !selecting)
            IconButton(
                tooltip: s.clearReadingHistoryQuestion,
                onPressed: _busy ? null : () => _remove(),
                icon: const Icon(Icons.delete_outline)),
        ];
        final target = widget.actionsTarget;
        if (target != null) {
          final signature = (
            active,
            history.isNotEmpty,
            posts.isNotEmpty,
            selecting,
            _busy,
            Localizations.localeOf(context),
          );
          if (signature != _publishedActionSignature) {
            _publishedActionSignature = signature;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !identical(widget.actionsTarget, target)) return;
              target.value = List<Widget>.unmodifiable(actions);
            });
          }
        }
        final selectionBar = !active || !selecting
            ? null
            : ReadingSelectionBar(
                count: selected.length,
                total: posts.length,
                onSelectAll: _busy
                    ? null
                    : () => setState(() {
                          if (selected.length == posts.length) {
                            selected.clear();
                          } else {
                            selected.addAll(posts.map((post) => post.id));
                          }
                        }),
                onRemove: _busy ? null : () => _remove(ids: Set.of(selected)),
              );
        final body = !active
            ? const SizedBox.shrink()
            : Column(children: [
                  if (widget.embedded)
                    _compactToolbar(
                      context,
                      s: s,
                      active: active,
                      hasHistory: history.isNotEmpty,
                      hasPosts: posts.isNotEmpty,
                      selecting: selecting,
                    )
                  else
                    ReadingCollectionFilters(
                        controller: _search,
                        mediaOnly: _query.mediaOnly,
                        onChanged: _filter),
                  Expanded(
                      child: snapshot.connectionState != ConnectionState.done &&
                              !snapshot.hasData
                          ? const Center(child: CircularProgressIndicator())
                          : snapshot.hasError
                              ? Center(
                                  child: TextButton(
                                      onPressed: () => setState(() {
                                            _history = _readHistory();
                                          }),
                                      child: UiText(Copy
                                          .unableToLoadPleaseTryAgainLater)))
                              : posts.isEmpty
                                  ? Center(
                                      child: ReadingCollectionEmpty(
                                      label: _query.active
                                          ? s.readingNoMatches
                                          : s.noReadingHistory,
                                      onReset: !_query.active
                                          ? null
                                          : () {
                                              _search.clear();
                                              _filter('', false);
                                            },
                                    ))
                                  : AppRefreshIndicator(
                                      onRefresh: () async {
                                        final reload = _readHistory();
                                        if (mounted) {
                                          setState(() {
                                            _history = reload;
                                          });
                                        }
                                        await reload;
                                      },
                                      child: ListView.builder(
                                      primary: false,
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      itemCount: posts.length,
                                      itemBuilder: (context, i) {
                                        final post = posts[i];
                                        final card = PostCard(
                                          post: post,
                                          onOpen: () => unawaited(_open(post)),
                                          onOpenRetweet: (post) =>
                                              unawaited(_open(post)),
                                          getJson: widget.api.getJson,
                                        );
                                        if (selecting) {
                                          return Row(
                                            key: ValueKey(post.id),
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Checkbox(
                                                semanticLabel:
                                                    s.readingSelectPost,
                                                value:
                                                    selected.contains(post.id),
                                                onChanged: _busy
                                                    ? null
                                                    : (_) => setState(() {
                                                          if (!selected
                                                              .remove(post.id))
                                                            selected
                                                                .add(post.id);
                                                        }),
                                              ),
                                              Expanded(
                                                  child: IgnorePointer(
                                                      child: card)),
                                            ],
                                          );
                                        }
                                        return Column(
                                          key: ValueKey(post.id),
                                          crossAxisAlignment:
                                              CrossAxisAlignment.end,
                                          children: [
                                            card,
                                            IconButton(
                                              tooltip:
                                                  s.readingRemoveHistoryPost,
                                              icon: const Icon(
                                                  Icons.delete_outline),
                                              onPressed: _busy
                                                  ? null
                                                  : () => _remove(
                                                      ids: {post.id},
                                                      confirm: false),
                                            ),
                                          ],
                                        );
                                      },
                                    ))),
                ]);
        if (widget.omitAppBar) {
          return Column(children: [
            Expanded(child: body),
            if (selectionBar != null) selectionBar,
          ]);
        }
        return Scaffold(
          appBar: widget.embedded
              ? null
              : widget.appBarBuilder?.call(actions) ??
                  AppBar(title: Text(s.readingHistory), actions: actions),
          bottomNavigationBar: selectionBar,
          body: body,
        );
      },
    );
  }
}
