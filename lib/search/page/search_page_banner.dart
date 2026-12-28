import '../../navigation/home_board_navigation.dart';
import 'dart:async';

import '../../widgets/status_bar_scroll_to_top.dart';
import '../../navigation/top_tab_double_tap_settings.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../advanced_search.dart';
import '../advanced_search_sheet.dart';
import '../search_api.dart';
import 'search_page_actions.dart';
import 'search_page_base.dart';

mixin SearchPageBanner on SearchPageStateBase, SearchPageActions {
  Future<void> pickDate({required bool start}) async {
    final now = DateUtils.dateOnly(DateTime.now());
    final first = start ? DateTime(2009) : startDate ?? DateTime(2009);
    final last = start ? endDate ?? now : now;
    final selected = start ? startDate : endDate;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    FocusScope.of(context).unfocus();
    final value = await showAppDatePicker(
      context,
      firstDate: first,
      lastDate: last,
      initialDate: selected ?? last,
      helpText: start ? strings.profileSearchStart : strings.profileSearchEnd,
    );
    if (!mounted || value == null) return;
    setState(() {
      if (start) {
        startDate = value;
      } else {
        endDate = value;
      }
    });
  }

  Widget advancedSearch(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    final options = {
      'hasori': strings.profileOriginalPosts,
      'hasret': strings.profileSearchReposts,
      'hastext': strings.profileSearchTextOnly,
      'haspic': strings.profileSearchImages,
      'hasvideo': strings.profileSearchVideos,
      'hasmusic': strings.profileSearchMusic,
    };
    final dates = MaterialLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(appPageGutter, 4, appPageGutter, 8),
      child: AppDisclosure(
        icon: Icons.tune,
        title: strings.profileAdvancedSearch,
        expanded: advancedOpen,
        onExpandedChanged: (expanded) {
          FocusScope.of(context).unfocus();
          setState(() => advancedOpen = expanded);
        },
        children: [
          Flexible(
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.fromLTRB(
                  appPageGutter, 4, appPageGutter, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final option in options.entries)
                      AppPillButton(
                        label: Text(option.value),
                        selected: profileTypes.contains(option.key),
                        onPressed: () => setState(() {
                          if (!profileTypes.remove(option.key)) {
                            profileTypes.add(option.key);
                          }
                        }),
                      ),
                  ]),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    dateFilter(strings.profileSearchStart, startDate, dates,
                        start: true),
                    dateFilter(strings.profileSearchEnd, endDate, dates,
                        start: false),
                    AppPillButton(
                      onPressed: () {
                        setState(() {
                          profileTypes.clear();
                          startDate = null;
                          endDate = null;
                        });
                        clearQuery(unfocus: true);
                      },
                      label: Text(strings.profileSearchReset),
                    ),
                  ]),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget dateFilter(String label, DateTime? date, MaterialLocalizations dates,
          {required bool start}) =>
      AppPillButton(
        icon: Icons.calendar_today_outlined,
        label: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            if (date != null) Text(dates.formatCompactDate(date)),
          ],
        ),
        onPressed: () => pickDate(start: start),
      );

  Widget scopeTabs(BuildContext context) {
    final strings = l10n(context);
    return Semantics(
      label: strings.searchScope,
      child: HomeStyleTabs<SearchKind>(
        id: 'search',
        compact: true,
        labels: {
          for (final kind in kinds)
            kind: switch (kind) {
              SearchKind.posts ||
              SearchKind.profile =>
                strings.searchScopePosts,
              SearchKind.realtime => strings.searchScopeRealtime,
              SearchKind.users => strings.searchScopePeople,
              SearchKind.images => strings.searchScopeImages,
              SearchKind.videos => strings.searchScopeVideos,
              SearchKind.following => strings.searchScopeFollowing,
              SearchKind.hot => strings.searchScopeHot,
              SearchKind.topics => strings.searchScopeTopics,
              SearchKind.superTopics => strings.searchScopeSuperTopics,
              SearchKind.history => strings.searchScopeHistory,
            },
        },
        selected: search.kind,
        selectedTabKey: selectedTabKey,
        onDoubleTapSelected: () => unawaited(performTopTabDoubleTap(
          scroll: activeScroll,
          scrollToTop: () => scrollControllerToTop(activeScroll),
          onRefresh: manualRefreshActive,
        )),
        page: tabPageProgress,
        onSelected: selectKind,
      ),
    );
  }

  Widget filterButton(BuildContext context) {
    final filter = search.advancedFilter;
    final label = l10n(context).searchFilter;
    return AppPillButton(
      key: const ValueKey('search-filter'),
      compact: true,
      icon: filter.isActive ? Icons.filter_alt : Icons.filter_alt_outlined,
      selected: filter.isActive,
      label: Text(filter.isActive ? '$label·${filter.activeCount}' : label,
          maxLines: 1, overflow: TextOverflow.ellipsis),
      onPressed: openFilters,
    );
  }

  Widget activeFilters(
    BuildContext context,
    AdvancedSearchFilter filter, {
    String? clearLabel,
  }) {
    final strings = l10n(context);
    Widget removable(String label, AdvancedSearchFilter updated) =>
        AppPillButton(
          label: Text('$label ×'),
          selected: true,
          onPressed: () => search.setAdvancedFilter(updated),
        );

    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(appPageGutter, 3, appPageGutter, 3),
      children: [
        Wrap(
          spacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (filter.type != AdvancedSearchType.all)
              removable(filter.type.label(strings),
                  filter.copyWith(type: AdvancedSearchType.all)),
            if (filter.media != AdvancedSearchMedia.all)
              removable(filter.media.label(strings),
                  filter.copyWith(media: AdvancedSearchMedia.all)),
            if (filter.timePreset != AdvancedSearchTimePreset.any)
              removable(filter.timePreset.label(strings),
                  filter.copyWith(timePreset: AdvancedSearchTimePreset.any)),
            AppPillButton(
              label: Text(clearLabel ?? strings.searchClearFilters),
              onPressed: () =>
                  search.setAdvancedFilter(const AdvancedSearchFilter()),
            ),
          ],
        ),
      ],
    );
  }

  PreferredSizeWidget searchBanner(BuildContext context) {
    final shell = widget.embedded ? Scaffold.maybeOf(context) : null;
    final textHeight = MediaQuery.textScalerOf(context).scale(16);
    final metrics = TopBarMetrics.of(context);
    final searchBar = TopBarMetrics.searchToolbar(
      platform: Theme.of(context).platform,
      safeTop: MediaQuery.paddingOf(context).top,
      scaledText16: textHeight,
    );
    final leading = shell?.hasDrawer == true
        ? iconAction(
            tooltip: ui(context, Copy.openNavigationMenu),
            onPressed: shell!.openDrawer,
            icon: const Icon(Icons.menu),
          )
        : widget.embedded && canReturnToDiscovery && search.hasSearch
            ? BackButton(onPressed: returnToDiscovery)
            : null;
    final field = AppSearchField(
        controller: queryText,
        focusNode: searchFocus,
        capsule: true,
        autofocus: !widget.embedded &&
            !widget.showHotSearch &&
            widget.initialQuery?.isNotEmpty != true,
        onChanged: editQuery,
        onSubmitted: (_) => submit(),
        hintText: ui(context, Copy.keywordsNameOrUserId),
        prefixIcon: const Icon(Icons.search),
        clearTooltip: ui(context, Copy.clear),
        clearIcon: Icons.clear,
        showClear: search.query.isNotEmpty,
        onClear: clearQuery,
        trailing: iconAction(
            tooltip: ui(context, Copy.search),
            onPressed: submit,
            icon: const Icon(Icons.arrow_forward_rounded)));
    if (kinds.length == 1) {
      return AppPageBar(
        allowGlass: false,
        showBottomDivider: false,
        automaticallyImplyLeading: !widget.embedded,
        leading: leading,
        centerTitle: false,
        titleSpacing: appPageGutter,
        toolbarHeight: searchBar.outerHeight,
        topPullUp: searchBar.topPullUp,
        title: field,
      );
    }
    final filter = search.advancedFilter;
    final showScopes = kinds.length > 1;
    final chipHeight =
        filter.isActive ? (textHeight + 22).clamp(50.0, 88.0) : 0.0;
    final bottomHeight = (showScopes ? metrics.scopeStripHeight : 0.0) + chipHeight;
    final strings = l10n(context);
    return HomeStyleTopBar(
      tabs: Padding(
        padding: const EdgeInsets.symmetric(horizontal: appPageGutter),
        child: field,
      ),
      toolbarHeight: searchBar.outerHeight,
      topPullUp: searchBar.topPullUp,
      automaticallyImplyLeading: !widget.embedded,
      leading: leading,
      bottom: bottomHeight == 0
          ? null
          : PreferredSize(
              preferredSize: Size.fromHeight(bottomHeight),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showScopes)
                    SizedBox(
                      height: metrics.scopeStripHeight,
                      child: LayoutBuilder(
                        builder: (context, constraints) => Row(
                              children: [
                                Expanded(child: scopeTabs(context)),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: appTopBarEdgeInset),
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                        maxWidth: constraints.maxWidth * .45),
                                    child: filterButton(context),
                                  ),
                                ),
                              ],
                            ),
                      ),
                    ),
                  if (filter.isActive)
                    SizedBox(
                        height: chipHeight,
                        child: activeFilters(context, filter,
                            clearLabel: showScopes
                                ? strings.searchClearFilters
                                : strings.searchClearActiveFilters)),
                ],
              ),
            ),
    );
  }
}
