import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../ui/app_ui.dart';
import 'emoji_catalog.dart';
import 'emoji_catalog_store.dart';
import 'emoji_picker_preferences.dart';
import 'emoji_text.dart';
import 'safe_emoji_text.dart';

export 'emoji_picker_preferences.dart' show EmojiPickerTab;

AppLocalizations _strings(BuildContext context) =>
    AppLocalizations.of(context) ??
    lookupAppLocalizations(
        Localizations.maybeLocaleOf(context) ?? const Locale('zh'));

String _localizeEmojiCategory(BuildContext context, String? category) {
  final strings = _strings(context);
  return switch (category?.trim()) {
    null => strings.recent,
    '默认' => strings.emojiCategoryDefault,
    '热门' => strings.emojiCategoryPopular,
    '心情' => strings.emojiCategoryMood,
    '动漫' => strings.emojiCategoryAnime,
    '其他' => strings.emojiCategoryOthers,
    '主题' => strings.emojiCategoryThemes,
    '更多' => strings.emojiCategoryMore,
    final title => title,
  };
}

String _localizeThemeTitle(
    BuildContext context, AppLocalizations strings, String title) {
  const english = {
    '哆啦A梦': 'Doraemon',
    '小黄人': 'Minions',
    '复仇者联盟': 'Avengers',
    '愤怒的小鸟': 'Angry Birds',
    '星球大战': 'Star Wars',
    '罗小黑': 'Luo Xiaohei',
    '影视': 'Movies & TV',
    '绿植': 'Plants',
    '掌宝': 'Zhangbao',
    '哪吒': 'Ne Zha',
  };
  if (strings.localeName.startsWith('en') && english.containsKey(title)) {
    return english[title]!;
  }
  return _localizeEmojiCategory(context, title);
}

class EmojiPickerButton extends StatelessWidget {
  const EmojiPickerButton({
    super.key,
    required this.controller,
    required this.onChanged,
    this.enabled = true,
    this.maxLength,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool enabled;
  final int? maxLength;

  @override
  Widget build(BuildContext context) {
    final store = EmojiScope.of(context);
    if (store == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: ui(context, Copy.weiboEmoji),
      icon: const Icon(Icons.sentiment_satisfied_alt_outlined),
      onPressed: enabled
          ? () {
              FocusScope.of(context).unfocus();
              showAppBottomSheet<void>(
                context,
                builder: (_) => FractionallySizedBox(
                  heightFactor: .56,
                  child: EmojiPickerPanel(
                    store: store,
                    controller: controller,
                    onChanged: onChanged,
                    maxLength: maxLength,
                  ),
                ),
              );
            }
          : null,
    );
  }
}

class EmojiPickerPanel extends StatefulWidget {
  const EmojiPickerPanel({
    super.key,
    required this.store,
    required this.controller,
    required this.onChanged,
    this.maxLength,
    this.onSearchFocusChanged,
    this.onSearchModeChanged,
  });

  final EmojiCatalogStore store;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final int? maxLength;
  final ValueChanged<bool>? onSearchFocusChanged;
  final ValueChanged<bool>? onSearchModeChanged;

  @override
  State<EmojiPickerPanel> createState() => _EmojiPickerPanelState();
}

class _EmojiPickerPanelState extends State<EmojiPickerPanel> {
  void _insert(String token, {EmojiPickerTab? activeTab}) {
    if (!context.mounted) return;
    final current = widget.controller.value;
    final selection = current.selection;
    final valid = selection.isValid && selection.end <= current.text.length;
    final start = valid ? selection.start : current.text.length;
    final end = valid ? selection.end : start;
    final next = TextEditingValue(
      text: current.text.replaceRange(start, end, token),
      selection: TextSelection.collapsed(offset: start + token.length),
    );
    if (widget.maxLength case final limit?) {
      if (next.text.characters.length > limit) {
        showAppToast(context, ui(context, Copy.upTo0Characters, [limit]),
            tone: AppToastTone.neutral);
        return;
      }
    }
    if (!_searching && activeTab != null) {
      _selectedTab = activeTab;
      _userSelectedTab = true;
      if (EmojiPickerPreferences.tab.value != activeTab) {
        unawaited(
            EmojiPickerPreferences.setTab(activeTab).catchError((Object _) {}));
      }
    }
    unawaited(AppHaptics.tap(context));
    widget.controller.value = next;
    widget.onChanged(next.text);
    unawaited(widget.store.recordUse(token));
  }

  EmojiPickerTab? _selectedTab = EmojiPickerPreferences.tab.value;
  bool _userSelectedTab = EmojiPickerPreferences.tab.value != null;
  bool _tappedTabInSession = false;
  bool _searching = false;
  final _searchController = EmojiSafeTextEditingController();
  final _searchFocus = FocusNode();

  void _focusChanged() =>
      widget.onSearchFocusChanged?.call(_searchFocus.hasFocus);

  void _openSearch() {
    setState(() => _searching = true);
    widget.onSearchModeChanged?.call(true);
  }

  void _closeSearch() {
    _searchFocus.unfocus();
    _searchController.clear();
    setState(() => _searching = false);
    widget.onSearchModeChanged?.call(false);
  }

  @override
  void dispose() {
    if (_searchFocus.hasFocus) widget.onSearchFocusChanged?.call(false);
    _searchFocus.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(_focusChanged);
    unawaited(widget.store.initialize());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.store.ensureDesktopFresh());
    });
  }

  Widget _tabs(List<EmojiPickerTab> tabs, EmojiPickerTab selected,
      AppLocalizations strings) {
    String? category(EmojiPickerTab tab) => switch (tab) {
          EmojiPickerTab.recent => null,
          EmojiPickerTab.popular => '热门',
          EmojiPickerTab.others => '其他',
          EmojiPickerTab.themes => '主题',
          EmojiPickerTab.more => '更多',
        };
    return Row(children: [
      Expanded(
          child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsetsDirectional.only(start: 12, end: 4),
        child: Row(children: [
          for (final tab in tabs)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: AppPillButton(
                label: Text(_localizeEmojiCategory(context, category(tab))),
                selected: selected == tab,
                onPressed: () {
                  setState(() {
                    _selectedTab = tab;
                    _userSelectedTab = true;
                    _tappedTabInSession = true;
                  });
                  unawaited(
                      EmojiPickerPreferences.setTab(tab).catchError((Object _) {}));
                },
              ),
            ),
        ]),
      )),
      IconButton(
        key: const Key('emoji-picker-search-toggle'),
        tooltip: strings.emojiSearchHint,
        icon: const Icon(Icons.search, size: 20),
        onPressed: _openSearch,
      ),
    ]);
  }

  Widget _searchBar(AppLocalizations strings) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      child: Row(children: [
        Expanded(
            child: Container(
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(appSheetRadius),
            color: theme.colorScheme.surfaceContainerHighest,
          ),
          child: TextField(
            key: const Key('emoji-picker-search-field'),
            controller: _searchController,
            focusNode: _searchFocus,
            autofocus: true,
            textInputAction: TextInputAction.search,
            style: theme.textTheme.bodyMedium,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              isDense: true,
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              prefixIcon: const Icon(Icons.search, size: 18),
              prefixIconConstraints:
                  const BoxConstraints(minWidth: 34, minHeight: 34),
              hintText: strings.emojiSearchHint,
              suffixIconConstraints:
                  const BoxConstraints.tightFor(width: 36, height: 36),
              suffixIcon: _searchController.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip:
                          MaterialLocalizations.of(context).deleteButtonTooltip,
                      icon: const Icon(Icons.cancel_outlined, size: 18),
                      onPressed: () => setState(_searchController.clear),
                    ),
            ),
          ),
        )),
        IconButton(
          key: const Key('emoji-picker-search-close'),
          tooltip: strings.closeSearch,
          icon: const Icon(Icons.close, size: 20),
          onPressed: _closeSearch,
        ),
      ]),
    );
  }

  Widget _emojiTile(String token, {EmojiPickerTab? activeTab}) =>
      SizedBox.expand(
        child: IconButton(
          tooltip: token,
          onPressed: () => _insert(token, activeTab: activeTab),
          icon: EmojiText(token,
              reading: false, style: const TextStyle(fontSize: 21)),
        ),
      );

  Widget _themes(List<EmojiThemeSection> themes, SliverGridDelegate grid,
      AppLocalizations strings) {
    final theme = Theme.of(context);
    return CustomScrollView(
      key: const ValueKey(EmojiPickerTab.themes),
      slivers: [
        for (final section in themes) ...[
          SliverToBoxAdapter(
              child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
            child: Text(_localizeThemeTitle(context, strings, section.title),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                )),
          )),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            sliver: SliverGrid.builder(
              gridDelegate: grid,
              itemCount: section.tokens.length,
              itemBuilder: (_, index) => _emojiTile(section.tokens[index],
                  activeTab: EmojiPickerTab.themes),
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 8)),
      ],
    );
  }

  Widget _panel(BuildContext context, Widget? child) {
    if (!widget.store.initialized) {
      return const AppLoadingIndicator.centered();
    }
    final strings = _strings(context);
    final catalog = widget.store.catalog;
    final language = Localizations.maybeLocaleOf(context)?.languageCode;
    final sections = catalog.pickerSectionsFor(languageCode: language);
    final recent =
        widget.store.recentTokens.where(catalog.entries.containsKey).toList();
    final tabs = [
      EmojiPickerTab.recent,
      if (sections.popular.isNotEmpty) EmojiPickerTab.popular,
      if (sections.others.isNotEmpty) EmojiPickerTab.others,
      if (sections.themes.isNotEmpty) EmojiPickerTab.themes,
      if (sections.more.isNotEmpty) EmojiPickerTab.more,
    ];
    final selected = _userSelectedTab && tabs.contains(_selectedTab)
        ? (_selectedTab == EmojiPickerTab.recent &&
                recent.isEmpty &&
                tabs.length > 1 &&
                !_tappedTabInSession
            ? tabs[1]
            : _selectedTab!)
        : recent.isEmpty && tabs.length > 1
            ? tabs[1]
            : EmojiPickerTab.recent;
    final query = _searchController.text.trim();
    final tokens = switch (selected) {
      _ when _searching && query.isNotEmpty =>
        catalog.searchTokens(query, languageCode: language),
      _ when _searching => recent.isNotEmpty ? recent : sections.popular,
      EmojiPickerTab.recent => recent,
      EmojiPickerTab.popular => sections.popular,
      EmojiPickerTab.others => sections.others,
      EmojiPickerTab.more => sections.more,
      EmojiPickerTab.themes => const <String>[],
    };
    return Column(children: [
      if (_searching) _searchBar(strings) else _tabs(tabs, selected, strings),
      if (widget.store.refreshing) const LinearProgressIndicator(minHeight: 2),
      Expanded(child: LayoutBuilder(builder: (context, constraints) {
        final grid = SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: math.max(1, constraints.maxWidth ~/ 48),
          mainAxisExtent: 48,
        );
        if (!_searching && selected == EmojiPickerTab.themes) {
          return _themes(sections.themes, grid, strings);
        }
        if (tokens.isEmpty) {
          if (_searching && query.isNotEmpty) {
            return Center(child: Text(strings.emojiSearchEmpty));
          }
          return Center(
              child: UiText(sections.isEmpty
                  ? Copy.noEmojiAvailable
                  : Copy.emojiYouUseWillAppearHere));
        }
        return GridView.builder(
          key: _searching
              ? const ValueKey('emoji-search-grid')
              : ValueKey(selected),
          padding: const EdgeInsets.all(8),
          gridDelegate: grid,
          itemCount: tokens.length,
          itemBuilder: (_, index) => _emojiTile(tokens[index],
              activeTab: _searching ? null : selected),
        );
      })),
    ]);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_searching,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _searching) _closeSearch();
        },
        child: SafeArea(
          top: false,
          child: ListenableBuilder(listenable: widget.store, builder: _panel),
        ),
      );
}
