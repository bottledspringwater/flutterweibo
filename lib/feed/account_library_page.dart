import '../ui/app_ui.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../widgets/status_bar_scroll_to_top.dart';
import '../l10n/ui_text.dart';
import '../l10n/app_localizations.dart';
import '../detail/post_detail_api.dart';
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
      this.embeddedTab});
  final String uid;

  /// Shows only this tab without its own app bar, for the 「我的」 profile.
  final AccountLibraryTab? embeddedTab;
  final AccountLibraryApi api;
  final PostDetailApi detailApi;
  final VoidCallback onLogin;
  @override
  State<AccountLibraryPage> createState() => _AccountLibraryPageState();
}

class _LibraryRange {
  _LibraryRange(this.feed);
  final FeedController feed;
  final scroll = ScrollController();
  bool tagStateChanged = false;
  bool reloadOnOpen = false;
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
      vsync: this);
  final _ranges = <(AccountLibraryTab, String), _LibraryRange>{};
  late FavoriteTagsController _tags;
  String _selected = '0', _selectedName = '';
  int _lastTab = 0, _tapIndex = 0;
  Route<dynamic>? _pickerRoute;
  NavigatorState? _pickerNavigator;
  bool _picking = false;

  _LibraryRange _range(AccountLibraryTab tab) {
    final tag = tab == AccountLibraryTab.favorites ? _selected : '0';
    final api = widget.api, uid = widget.uid;
    return _ranges.putIfAbsent(
        (tab, tag),
        () => _LibraryRange(FeedController(
            load: (cursor) => api.fetch(tab, uid, cursor, tagId: tag))));
  }

  void _reset() {
    _tapIndex = _tabs.index;
    _selected = '0';
    _selectedName = '';
    _tags = FavoriteTagsController(uid: widget.uid, api: widget.api)
      ..addListener(_catalogChanged);
    _loadSelected();
  }

  @override
  void initState() {
    super.initState();
    _lastTab = _tapIndex = _tabs.index;
    _tabs.addListener(_tabChanged);
    _reset();
  }

  void _tabChanged() {
    if (_lastTab == _tabs.index) return;
    _lastTab = _tabs.index;
    _loadSelected();
    if (mounted) setState(() {});
  }

  void _loadSelected() {
    final range = _range(AccountLibraryTab.values[_tabs.index]);
    if (range.reloadOnOpen || !range.feed.attempted) {
      final restart = range.reloadOnOpen;
      range.reloadOnOpen = false;
      unawaited(range.feed.refresh(restart: restart));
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
      _loadSelected();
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
    _tags.removeListener(_catalogChanged);
    _tags.dispose();
    for (final range in _ranges.values) {
      range.dispose();
    }
    _ranges.clear();
  }

  @override
  void didUpdateWidget(AccountLibraryPage old) {
    super.didUpdateWidget(old);
    if (old.uid != widget.uid || old.api != widget.api) {
      _clear();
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
    _loadSelected();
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
                label:
                    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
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
                                        child: Text(label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis)),
                                    const Icon(Icons.arrow_drop_down, size: 20),
                                  ]))),
                      Tab(text: ui(context, Copy.myLikes)),
                    ])),
            body: TabBarView(
                controller: _tabs,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (final tab in AccountLibraryTab.values)
                    _list(context, tab),
                ])));
  }

  Widget _list(BuildContext context, AccountLibraryTab tab) {
    final strings = AppLocalizations.of(context)!;
    final tag = tab == AccountLibraryTab.favorites ? _selected : '0';
    return FeedList(
        key: ValueKey('${widget.uid}:${tab.name}:$tag'),
        controller: _range(tab).feed,
        scrollController: _range(tab).scroll,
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
