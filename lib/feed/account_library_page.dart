import '../navigation/home_board_navigation.dart' show SnappyPageScrollPhysics;
import '../navigation/tab_swipe_settings.dart';
import '../session/app_mutation_bus.dart';
import '../ui/app_ui.dart';
import 'dart:async';
import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';
import '../widgets/status_bar_scroll_to_top.dart';
import '../l10n/ui_text.dart';
import '../l10n/app_localizations.dart';
import '../emoji/safe_emoji_text.dart';
import '../detail/post_detail_api.dart';
import '../reading/reading_history.dart';
import '../reading/reading_store.dart';
import 'account_library_api.dart';
import 'favorite_tags_controller.dart';
import 'favorite_tag_picker.dart';
import 'favorite_tag_editor.dart';
import 'feed_data.dart';
import 'feed_controller.dart';
import 'feed_list.dart';

class AccountLibraryPage extends StatefulWidget {
  const AccountLibraryPage(
      {super.key,
      required this.uid,
      required this.api,
      required this.detailApi,
      required this.onLogin,
      this.embeddedTab,
      this.revisitRefreshInterval = const Duration(minutes: 3)});
  final String uid;

  /// Shows only this tab without its own app bar, for the 「我的」 profile.
  final AccountLibraryTab? embeddedTab;
  final AccountLibraryApi api;
  final PostDetailApi detailApi;
  final VoidCallback onLogin;
  final Duration revisitRefreshInterval;
  @override
  State<AccountLibraryPage> createState() => _AccountLibraryPageState();
}

class _LibraryRange {
  _LibraryRange(this.tab, this.uid, this.feed) {
    feed.addListener(_trackRefresh);
  }

  final AccountLibraryTab tab;
  final String uid;
  AppMutationDomain get domain => tab == AccountLibraryTab.likes
      ? AppMutationDomain.myLikes
      : AppMutationDomain.myFavorites;
  String get scope => 'library:${tab.name}:$uid';
  final FeedController feed;
  final scroll = ScrollController();
  bool tagStateChanged = false;
  bool reloadOnOpen = false;
  DateTime? _refreshStartedAt;

  // Observe the controller so pull-to-refresh and footer retries use the same
  // success and rate-limit handling as a visibility refresh.
  void _trackRefresh() {
    if (feed.refreshing) {
      _refreshStartedAt ??= clock.now();
      return;
    }
    final startedAt = _refreshStartedAt;
    _refreshStartedAt = null;
    if (startedAt == null || !feed.attempted) return;
    final bus = AppMutationBus.instance;
    if (feed.error?.rateLimited == true) {
      bus.recordRateLimit(scope);
    } else if (feed.error == null) {
      feed.lastRefreshedAt = clock.now();
      bus.recordSuccess(scope);
      if (bus.isDirty(domain, since: startedAt, ownerUid: uid)) {
        reloadOnOpen = true;
      }
    }
  }

  void detach() => feed.removeListener(_trackRefresh);

  void dispose() {
    feed.dispose();
    scroll.dispose();
  }
}

class _AccountLibraryPageState extends State<AccountLibraryPage>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(
      length: AccountLibraryTab.values.length,
      initialIndex: widget.embeddedTab?.index ?? 0,
      animationDuration: const Duration(milliseconds: 180),
      vsync: this);
  final _ranges = <(AccountLibraryTab, String), _LibraryRange>{};
  late FavoriteTagsController _tags;
  String _selected = '0', _selectedName = '';
  int _lastTab = 0, _tapIndex = 0;
  Route<dynamic>? _pickerRoute;
  NavigatorState? _pickerNavigator;
  bool _picking = false;
  bool _wasVisible = false;
  ReadingStore? _readingStore;
  final _seenFavoriteStates = <String, PostFavorite>{};
  ({String tag, int observedAt})? _recordingFavorites;

  _LibraryRange _range(AccountLibraryTab tab) {
    final tag = tab == AccountLibraryTab.favorites ? _selected : '0';
    final api = widget.api, uid = widget.uid;
    return _ranges.putIfAbsent(
        (tab, tag),
        () => _LibraryRange(tab, uid, FeedController(load: (cursor) async {
              if (tab != AccountLibraryTab.favorites) {
                return api.fetch(tab, uid, cursor, tagId: tag);
              }
              final store = _readingStore;
              final generation = store?.generation;
              final startedAt = DateTime.now().microsecondsSinceEpoch;
              final page = await api.fetch(tab, uid, cursor, tagId: tag);
              if (!mounted ||
                  widget.uid != uid ||
                  !identical(widget.api, api) ||
                  !identical(_readingStore, store) ||
                  store?.owner.value != uid ||
                  store?.generation != generation) return page;
              final previousRecording = _recordingFavorites;
              _recordingFavorites = (tag: tag, observedAt: startedAt);
              try {
                store!.recordFavorites(
                    uid, {for (final post in page.posts) post.id: true},
                    observedAt: startedAt);
              } finally {
                _recordingFavorites = previousRecording;
              }
              // A removal during this request may have had no row to remove.
              final states = store.favorites.value;
              return FeedPage(
                posts: [
                  for (final post in page.posts)
                    if (states[post.id]?.favorited != false) post,
                ],
                next: page.next,
              );
            })));
  }

  void _reset() {
    _tapIndex = _tabs.index;
    _selected = '0';
    _selectedName = '';
    _tags = FavoriteTagsController(uid: widget.uid, api: widget.api)
      ..addListener(_catalogChanged);
    if (_wasVisible) _loadSelected();
  }

  @override
  void initState() {
    super.initState();
    _lastTab = _tapIndex = _tabs.index;
    _reset();
    _tabs.addListener(_tabChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = ReadingScope.of(context);
    if (!identical(_readingStore, store)) {
      _readingStore?.favorites.removeListener(_favoritesChanged);
      _readingStore = store;
      _seenFavoriteStates.clear();
      store?.favorites.addListener(_favoritesChanged);
      _favoritesChanged();
    }
    final visible = TickerMode.valuesOf(context).enabled;
    final becameVisible = visible && !_wasVisible;
    _wasVisible = visible;
    if (becameVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _wasVisible) _loadSelected(allowStaleRefresh: true);
      });
    }
  }

  void _favoritesChanged() {
    final store = _readingStore;
    if (store?.owner.value != widget.uid) {
      _seenFavoriteStates.clear();
      return;
    }
    final states = store!.favorites.value;
    _seenFavoriteStates.removeWhere((id, _) => !states.containsKey(id));
    final activeTab =
        widget.embeddedTab ?? AccountLibraryTab.values[_tabs.index];
    for (final entry in states.entries) {
      final previous = _seenFavoriteStates[entry.key];
      final state = entry.value;
      if (previous != null &&
          (state.observedAt < previous.observedAt || state == previous)) {
        continue;
      }
      _seenFavoriteStates[entry.key] = state;
      if (!state.favorited) {
        for (final range in _ranges.entries) {
          if (range.key.$1 != AccountLibraryTab.favorites) continue;
          range.value.feed.removePost(entry.key);
          if (!_wasVisible ||
              activeTab != AccountLibraryTab.favorites ||
              range.key.$2 != _selected) {
            range.value.reloadOnOpen = true;
          }
        }
      } else if (previous?.favorited != true) {
        for (final tag in ['0', '-1']) {
          if (_recordingFavorites == (tag: tag, observedAt: state.observedAt)) {
            continue;
          }
          if (_ranges[(AccountLibraryTab.favorites, tag)] case final range?) {
            range.reloadOnOpen = true;
          }
        }
      }
    }
  }

  void _tabChanged() {
    if (!_tabs.indexIsChanging) _tapIndex = _tabs.index;
    if (_lastTab == _tabs.index) return;
    _lastTab = _tabs.index;
    _loadSelected(allowStaleRefresh: true);
    if (mounted) setState(() {});
  }

  void _loadSelected({bool allowStaleRefresh = false}) {
    final tab = widget.embeddedTab ?? AccountLibraryTab.values[_tabs.index];
    final range = _range(tab);
    if (range.reloadOnOpen || !range.feed.attempted) {
      final restart = range.reloadOnOpen;
      range.reloadOnOpen = false;
      unawaited(range.feed.refresh(restart: restart));
    } else if (allowStaleRefresh && !range.feed.loading) {
      final bus = AppMutationBus.instance;
      final dirty = bus.isDirty(range.domain,
          since: range.feed.lastRefreshedAt, ownerUid: widget.uid);
      if (dirty ||
          (!bus.isBackedOff(range.scope) &&
              (range.feed.error != null ||
                  range.feed.isRefreshStale(widget.revisitRefreshInterval,
                      now: clock.now())))) {
        unawaited(range.feed.refresh());
      }
    }
  }

  void _catalogChanged() {
    if (!mounted) return;
    final renamed = _tags.tags.where((t) => t.id == _selected).firstOrNull;
    if (renamed != null && renamed.name != _selectedName)
      setState(() => _selectedName = renamed.name);
    if (_tags.complete &&
        _selected != '0' &&
        _selected != '-1' &&
        !_tags.tags.any((t) => t.id == _selected)) {
      final removed = _ranges.remove((AccountLibraryTab.favorites, _selected));
      setState(() {
        _selected = '0';
        _selectedName = '';
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        removed?.dispose();
      });
      _loadSelected(allowStaleRefresh: true);
    }
  }

  void _dismissPicker() {
    final route = _pickerRoute, nav = _pickerNavigator;
    _pickerRoute = null;
    _pickerNavigator = null;
    if (route != null && nav != null)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (nav.mounted && route.isActive) nav.removeRoute(route);
      });
  }

  void _clear() {
    _dismissPicker();
    final oldTags = _tags;
    final oldRanges = _ranges.values.toList();
    oldTags.removeListener(_catalogChanged);
    for (final range in oldRanges) {
      range.detach();
    }
    _ranges.clear();
    // The old list and picker can still use their controllers this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      oldTags.dispose();
      for (final range in oldRanges) {
        range.dispose();
      }
    });
  }

  @override
  void didUpdateWidget(AccountLibraryPage old) {
    super.didUpdateWidget(old);
    if (old.uid != widget.uid || old.api != widget.api) {
      _clear();
      _seenFavoriteStates.clear();
      _picking = false;
      _reset();
    }
  }

  Future<void> _favoritesTap() async {
    if (_tabs.index != 0) {
      _tabs.animateTo(0);
      return;
    }
    final catalog = _tags;
    final selected = await _openTagSheet<String>((_) => FavoriteTagPicker(
        controller: catalog, selected: _selected, onLogin: widget.onLogin));
    if (!mounted || catalog != _tags) return;
    if (selected == null || selected == _selected) return;
    final name =
        catalog.tags.where((t) => t.id == selected).firstOrNull?.name ?? '';
    setState(() {
      _selected = selected;
      _selectedName = name;
    });
    _loadSelected(allowStaleRefresh: true);
  }

  Future<T?> _openTagSheet<T>(WidgetBuilder builder) async {
    if (_picking || _tags.writing) return null;
    _picking = true;
    final catalog = _tags;
    try {
      return await showAppBottomSheet<T>(context, builder: (context) {
        _pickerRoute = ModalRoute.of(context);
        _pickerNavigator = Navigator.of(context);
        return builder(context);
      });
    } finally {
      if (mounted && catalog == _tags) {
        _picking = false;
        _pickerRoute = null;
        _pickerNavigator = null;
      }
    }
  }

  Future<void> _editTags([WeiboPost? post]) async {
    if (post != null) {
      final range = _range(AccountLibraryTab.favorites);
      if (post.favoriteTags == null ||
          range.feed.refreshing ||
          range.tagStateChanged && range.feed.error != null) {
        showAppToast(context,
            AppLocalizations.of(context)!.favoriteTagAssignmentUnavailable,
            tone: AppToastTone.error);
        return;
      }
    }
    final catalog = _tags;
    await _openTagSheet<void>((_) => FavoriteTagEditor(
          catalog: catalog,
          post: post,
          onWritten: (id, tags) {
            if (mounted && catalog == _tags) _tagsWritten(id, tags);
          },
        ));
  }

  void _tagsWritten(String? replacedId, List<FavoriteTag> confirmed) {
    final replacement = replacedId == null ? null : confirmed.firstOrNull;
    if (replacedId != null && replacedId != replacement?.id) {
      final removed = _ranges.remove((AccountLibraryTab.favorites, replacedId));
      if (removed != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
      }
    }
    if (replacedId == _selected) {
      setState(() {
        _selected = replacement?.id ?? '0';
        _selectedName = replacement?.name ?? '';
      });
    }
    unawaited(_tags.reconcile(replacedId: replacedId, confirmed: confirmed));
    for (final entry in _ranges.entries) {
      if (entry.key.$1 != AccountLibraryTab.favorites) continue;
      entry.value
        ..tagStateChanged = true
        ..reloadOnOpen = true;
    }
    _loadSelected();
  }

  Widget _manageTagsButton(AppLocalizations strings) => AppPillButton(
        key: const ValueKey('manage-favorite-tags'),
        label: Text(strings.manageFavoriteTags,
            maxLines: 2, overflow: TextOverflow.ellipsis),
        icon: Icons.sell_outlined,
        onPressed: () => unawaited(_editTags()),
      );

  Widget _postTagAction(BuildContext context, WeiboPost post) {
    final strings = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Semantics(
        button: true,
        child: AppPressable(
          key: ValueKey('edit-favorite-tags-${post.id}'),
          onPressed: () => unawaited(_editTags(post)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.sell_outlined,
                  size: 16, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Flexible(
                  child: Text(strings.editFavoriteTags,
                      style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant))),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _readingStore?.favorites.removeListener(_favoritesChanged);
    _tabs.dispose();
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final label = switch (_selected) {
      '0' => ui(context, Copy.bookmark),
      '-1' => strings.untaggedFavorites,
      _ => _selectedName,
    };
    if (widget.embeddedTab case final tab?) {
      final list = _list(context, tab);
      if (tab != AccountLibraryTab.favorites) return list;
      return Column(children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 4),
          child: Row(children: [
            Flexible(
              child: AppPillButton(
                key: const ValueKey('account-library-tag-filter'),
                label: SafeEmojiText(label,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                icon: Icons.arrow_drop_down,
                onPressed: () => unawaited(_favoritesTap()),
              ),
            ),
            if (widget.api.postForm != null) ...[
              const SizedBox(width: 8),
              Flexible(child: _manageTagsButton(strings)),
            ],
          ]),
        ),
        Expanded(child: list),
      ]);
    }
    return StatusBarScrollToTop(
        controller: () => _range(AccountLibraryTab.values[_tabs.index]).scroll,
        child: Scaffold(
            appBar: AppBar(
                title: const UiText(Copy.bookmarksAndLikes),
                actions: [
                  if (_tabs.index == AccountLibraryTab.favorites.index &&
                      widget.api.postForm != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 12),
                      child: _manageTagsButton(strings),
                    ),
                ],
                bottom: TabBar(
                    controller: _tabs,
                    onTap: (index) {
                      final repeated = _tapIndex == index;
                      _tapIndex = index;
                      if (index == 0 && repeated) unawaited(_favoritesTap());
                    },
                    tabs: [
                      Tab(
                          child: SizedBox(
                              width: double.infinity,
                              child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Flexible(
                                        child: SafeEmojiText(label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis)),
                                    const Icon(Icons.arrow_drop_down, size: 20),
                                  ]))),
                      Tab(text: ui(context, Copy.myLikes)),
                    ])),
            body: ValueListenableBuilder<bool>(
              valueListenable: TabSwipeSettings.enabled,
              builder: (context, enabled, _) => TabBarView(
                controller: _tabs,
                physics: enabled
                    ? const SnappyPageScrollPhysics()
                    : const NeverScrollableScrollPhysics(),
                children: [
                  for (final tab in AccountLibraryTab.values)
                    _list(context, tab),
                ],
              ),
            )));
  }

  Widget _list(BuildContext context, AccountLibraryTab tab) {
    final strings = AppLocalizations.of(context)!;
    final tag = tab == AccountLibraryTab.favorites ? _selected : '0';
    final range = _range(tab);
    return FeedList(
        key: ValueKey('${widget.uid}:${tab.name}:$tag'),
        controller: range.feed,
        scrollController: range.scroll,
        storageKey: 'account-library-${widget.uid}-${tab.name}-$tag',
        enableReturnToReading: false,
        hasSession: true,
        emptyTitle: tab == AccountLibraryTab.likes
            ? Copy.noLikedPostsYet
            : _selected == '0'
                ? Copy.noBookmarksYet
                : strings.emptyFavoriteTag,
        onOpenSession: widget.onLogin,
        detailApi: widget.detailApi,
        postFooter:
            tab == AccountLibraryTab.favorites && widget.api.postForm != null
                ? _postTagAction
                : null);
  }
}
