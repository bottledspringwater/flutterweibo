import 'dart:async';

import '../../messages/chat_links.dart';
import '../../navigation/tab_page_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/app_ui.dart';
import '../../ui/app_theme_data.dart' show appCapsuleRadius;
import 'package:material_ui/material_ui.dart';
import '../../emoji/safe_emoji_text.dart';
import '../hot_search_api.dart';
import '../search_api.dart';
import '../search_controller.dart';
import '../search_page.dart';

// HotSearchFeed exposes a forced reload of its selected board through its tab
// controller. Run that reload inside the indicator so the spinner awaits it.
class HotSearchRefreshController extends AppRefreshController {
  final tab = TabPageController();

  @override
  Future<void> runRefresh(Future<void> Function() action) =>
      super.runRefresh(tab.refresh);
}

/// Parents rebuild SearchApi on every build; treat instances wrapping the
/// same transport callbacks as the same API.
bool sameSearchApi(SearchApi a, SearchApi b) =>
    identical(a, b) ||
    (a.getJson == b.getJson &&
        a.getSearchHtml == b.getSearchHtml &&
        a.profileUid == b.profileUid &&
        a.readHistory == b.readHistory);

abstract class SearchPageStateBase extends State<SearchPage> {
  final queryText = EmojiSafeTextEditingController();
  final searchFocus = FocusNode();
  final selectedTabKey = GlobalKey();
  final scrolls = <SearchKind, ScrollController>{};
  final tabPageProgress = ValueNotifier<double?>(null);
  final hotScroll = ScrollController();
  final suggestionScroll = ScrollController();
  HotSearchBoard hotBoard = HotSearchBoard.realtime;
  Timer? suggestionTimer;
  SearchSuggestions suggestionData = const SearchSuggestions();
  int suggestionRequest = 0;
  int? suggestionGeneration;
  late int? observedGeneration = widget.sessionGeneration?.call();
  int historyRead = 0;
  int? historyGeneration;
  List<String> recentTerms = const [];
  bool recentExpanded = false;
  bool recentOverflows = false;
  bool get sessionCurrent => widget.isCurrentSession?.call() != false;
  bool get globalScope =>
      widget.api.profileUid == null &&
      search.kind != SearchKind.profile &&
      search.kind != SearchKind.history;
  ({String id, String slug})? get sharedPost =>
      sessionCurrent && search.kind != SearchKind.history
          ? firstSharedWeiboPost(queryText.text)
          : null;
  bool openingSharedPost = false;

  bool get suggestionsVisible =>
      globalScope &&
      sessionCurrent &&
      suggestionGeneration == widget.sessionGeneration?.call() &&
      !suggestionData.isEmpty;
  bool get recentVisible =>
      globalScope &&
      sessionCurrent &&
      queryText.text.trim().isEmpty &&
      historyGeneration == widget.sessionGeneration?.call() &&
      recentTerms.isNotEmpty;

  ScrollController get activeScroll => suggestionsVisible
      ? suggestionScroll
      : hotVisible
          ? hotScroll
          : resultScroll(search.kind);
  final hotRefreshController = HotSearchRefreshController();
  final resultRefreshControllers = <SearchKind, AppRefreshController>{};
  AppRefreshController? shellRefresh;
  AppRefreshController resultRefresh(SearchKind kind) =>
      resultRefreshControllers.putIfAbsent(kind, AppRefreshController.new);

  Future<void> manualRefreshActive() async {
    if (!mounted || !sessionCurrent || suggestionsVisible) return;
    final active =
        hotVisible ? hotRefreshController : resultRefresh(search.kind);
    await active.trigger();
  }

  ScrollController resultScroll(SearchKind kind) =>
      scrolls.putIfAbsent(kind, ScrollController.new);
  bool get hotVisible =>
      widget.showHotSearch &&
      search.kind == SearchKind.posts &&
      !search.advancedFilter.isActive &&
      !search.hasSearch;
  bool get canReturnToDiscovery =>
      widget.api.profileUid == null &&
      widget.showHotSearch &&
      (widget.initialQuery?.trim().isEmpty ?? true);
  void bindTab() => widget.tabController
      ?.attach(this, refresh: manualRefreshActive, scroll: () => activeScroll);

  late WeiboSearchController search = WeiboSearchController(api: widget.api);
  // Stable so HotSearchFeed's per-API board cache survives rebuilds; replaced
  // only when the underlying transport changes.
  late HotSearchApi hotApi = HotSearchApi(widget.api.getJson);

  final profileTypes = <String>{};
  bool advancedOpen = false;
  DateTime? startDate;
  DateTime? endDate;
  AppLocalizations l10n(BuildContext context) =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));

  List<SearchKind> get kinds => widget.api.profileUid != null
      ? const [SearchKind.profile]
      : [
          SearchKind.posts,
          SearchKind.realtime,
          SearchKind.users,
          SearchKind.images,
          SearchKind.videos,
          SearchKind.following,
          SearchKind.hot,
          SearchKind.topics,
          SearchKind.superTopics,
          if (widget.api.readHistory != null) SearchKind.history,
        ];
  void revealSelectedTab() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (selectedTabKey.currentContext case final tab?) {
        unawaited(Scrollable.ensureVisible(tab, alignment: .35));
      }
    });
  }

  Widget iconAction({
    required String tooltip,
    required VoidCallback onPressed,
    required Icon icon,
  }) =>
      Tooltip(
        message: tooltip,
        child: AppPressable(
          onPressed: onPressed,
          borderRadius: BorderRadius.circular(appCapsuleRadius),
          child: SizedBox.square(dimension: 44, child: Center(child: icon)),
        ),
      );
  double bottomPadding(BuildContext context) =>
      12 + (widget.embedded ? MediaQuery.paddingOf(context).bottom : 0);
}
