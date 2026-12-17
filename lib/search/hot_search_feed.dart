import '../navigation/tab_page_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import '../feed/feed_data.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../ui/app_ui.dart';
import '../widgets/auto_pagination.dart';
import 'hot_search_api.dart';

class HotSearchFeed extends StatefulWidget {
  const HotSearchFeed(
      {super.key,
      required this.api,
      required this.onSearch,
      this.leading,
      this.scrollController,
      this.tabController,
      this.initialCategory = HotSearchBoard.realtime,
      this.onCategoryChanged});
  final Widget? leading;
  final ScrollController? scrollController;
  final TabPageController? tabController;
  final HotSearchBoard initialCategory;
  final ValueChanged<HotSearchBoard>? onCategoryChanged;

  final HotSearchApi api;
  final ValueChanged<String> onSearch;

  @override
  State<HotSearchFeed> createState() => _HotSearchFeedState();
}

class _HotSearchFeedState extends State<HotSearchFeed> {
  static final _boardCache = Expando<
      Map<HotSearchBoard,
          ({List<HotSearchEntry> rows, DateTime fetchedAt})>>();
  static const _cacheTtl = Duration(minutes: 5);

  final _rows = <HotSearchBoard, List<HotSearchEntry>>{};
  final _loading = <HotSearchBoard>{};
  final _errors = <HotSearchBoard, Object>{};
  late HotSearchBoard _selected = widget.initialCategory;
  // Per-board request revision: a forced reload or an API swap supersedes
  // any request still in flight for that board.
  final _revisions = <HotSearchBoard, int>{};

  @override
  void initState() {
    super.initState();
    _bindTab();
    _restoreFromCache();
    if (!_rows.containsKey(_selected)) {
      _load(_selected);
    }
  }

  void _restoreFromCache() {
    final cached = _boardCache[widget.api];
    if (cached != null) {
      final now = DateTime.now();
      for (final entry in cached.entries) {
        if (now.difference(entry.value.fetchedAt) < _cacheTtl) {
          _rows[entry.key] = entry.value.rows;
        }
      }
    }
  }

  final _ownedScroll = ScrollController();
  void _bindTab() => widget.tabController?.attach(this,
      refresh: () => _load(_selected, force: true),
      scroll: () => widget.scrollController ?? _ownedScroll);

  @override
  void didUpdateWidget(covariant HotSearchFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabController != widget.tabController) {
      oldWidget.tabController?.detach(this);
      _bindTab();
    }
    if (oldWidget.initialCategory != widget.initialCategory &&
        widget.initialCategory != _selected) {
      _selected = widget.initialCategory;
    }
    if (!identical(oldWidget.api, widget.api)) {
      // A different API (session) owns new data: drop everything the old one
      // produced and invalidate its in-flight requests.
      for (final board in HotSearchBoard.values) {
        _revisions[board] = (_revisions[board] ?? 0) + 1;
      }
      _rows.clear();
      _loading.clear();
      _errors.clear();
      _restoreFromCache();
      if (!_rows.containsKey(_selected)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_rows.containsKey(_selected)) _load(_selected);
        });
      }
    } else if (oldWidget.initialCategory != widget.initialCategory &&
        !_rows.containsKey(_selected) &&
        !_errors.containsKey(_selected)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            !_rows.containsKey(_selected) &&
            !_errors.containsKey(_selected)) {
          _load(_selected);
        }
      });
    }
  }

  @override
  void dispose() {
    widget.tabController?.detach(this);
    _ownedScroll.dispose();
    super.dispose();
  }

  Future<void> _load(HotSearchBoard board, {bool force = false}) async {
    if (!mounted) return;
    if (_loading.contains(board) && !force) return;
    final api = widget.api;
    if (!force) {
      final entry = _boardCache[api]?[board];
      if (entry != null &&
          DateTime.now().difference(entry.fetchedAt) < _cacheTtl) {
        setState(() => _rows[board] = entry.rows);
        return;
      }
    }
    final revision = (_revisions[board] ?? 0) + 1;
    _revisions[board] = revision;
    bool current() =>
        mounted && identical(api, widget.api) && _revisions[board] == revision;
    setState(() {
      _loading.add(board);
      _errors.remove(board);
    });
    try {
      final rows = await api.fetch(board);
      final cache = _boardCache[api] ??= {};
      cache[board] = (rows: rows, fetchedAt: DateTime.now());
      if (current()) setState(() => _rows[board] = rows);
    } catch (error) {
      if (current()) {
        final message = error is FeedException
            ? error.displayMessage
            : Copy.searchFailedCheckYourConnectionAndTry;
        final cachedRows = _rows[board] ?? _boardCache[api]?[board]?.rows;
        if (cachedRows != null && cachedRows.isNotEmpty) {
          setState(() {
            _rows[board] = cachedRows;
            _errors.remove(board);
          });
          if (board == _selected) {
            showAppToast(context, ui(context, message),
                tone: AppToastTone.error);
          }
        } else {
          setState(() => _errors[board] = message);
        }
      }
    } finally {
      if (current()) setState(() => _loading.remove(board));
    }
  }

  void _select(HotSearchBoard board) {
    if (board == _selected) return;
    setState(() => _selected = board);
    widget.onCategoryChanged?.call(board);
    if (!_rows.containsKey(board) && !_errors.containsKey(board)) _load(board);
  }

  String _label(AppLocalizations strings, HotSearchBoard board) =>
      switch (board) {
        HotSearchBoard.realtime => strings.searchHotRealtime,
        HotSearchBoard.entertainment => strings.searchHotEntertainment,
        HotSearchBoard.social => strings.searchHotSocial,
        HotSearchBoard.technology => strings.searchHotTechnology,
        HotSearchBoard.life => strings.searchHotLife,
        HotSearchBoard.sports => strings.searchHotSports,
        HotSearchBoard.acg => strings.searchHotAcg,
      };

  Widget _boardMenu(BuildContext context, AppLocalizations strings) {
    final theme = Theme.of(context);
    return Tooltip(
      message: strings.searchHotSwitch,
      child: AppPressable(
        onPressed: () async {
          final board = await showAppActionSheet(
            context,
            title: strings.searchHotSwitch,
            selectionFeedback: true,
            actions: [
              for (final board in HotSearchBoard.values)
                AppSheetAction(
                    value: board,
                    label: _label(strings, board),
                    selected: board == _selected),
            ],
          );
          if (mounted && board != null) _select(board);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(_label(strings, _selected), style: theme.textTheme.titleSmall),
            const SizedBox(width: 4),
            const Icon(Icons.arrow_drop_down, size: 20),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final theme = Theme.of(context);
    final board = _selected;
    final rows = _rows[board] ?? const [];
    final error = _errors[board];
    final loading = _loading.contains(board);
    final showFooter = loading || error != null || rows.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: _boardMenu(context, strings),
        ),
        Expanded(
          child: AppRefreshIndicator(
            onRefresh: () => _load(board, force: true),
            child: ListView.builder(
              controller: widget.scrollController ?? _ownedScroll,
              key: PageStorageKey(board),
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: rows.length +
                  (showFooter ? 1 : 0) +
                  (widget.leading == null ? 0 : 1),
              itemBuilder: (context, index) {
                if (widget.leading case final leading?) {
                  if (index == 0) return leading;
                  index--;
                }
                if (index == rows.length) {
                  return PaginationFooter(
                    loading: loading,
                    hasMore: false,
                    error: error,
                    onRetry: () => _load(board, force: true),
                    onLoadMore: () => _load(board, force: true),
                    endLabel: Copy.noResultsFound,
                  );
                }
                final item = rows[index];
                return AppRow(
                  padding: const EdgeInsets.symmetric(
                      horizontal: appPageGutter, vertical: 8),
                  leading: SizedBox(
                    width: 24,
                    child: Text(
                      '${item.rank}',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: item.rank <= 3
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  titleWidget: SafeEmojiText(item.title),
                  trailing: item.badge == null
                      ? null
                      : Text(
                          item.badge!,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                  showChevron: false,
                  onTap: () => widget.onSearch(item.query),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
