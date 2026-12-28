import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ui/app_ui.dart';
import '../detail/original_post_draft.dart';
import '../detail/post_actions.dart';
import '../feed/feed_data.dart';
import '../l10n/ui_text.dart';
import '../navigation/tab_page_controller.dart';
import '../profile/profile_page.dart';
import '../reading/reading_store.dart';
import '../search/search_api.dart';
import '../search/search_page.dart';
import '../session/account_session.dart';
import '../session/weibo_site.dart';
import '../supertopics/device_timezone.dart';
import '../supertopics/followed_supertopics_strip.dart';
import '../supertopics/super_topics_page.dart';
import '../supertopics/supertopic_actions.dart';
import '../supertopics/supertopic_api.dart';
import '../supertopics/supertopic_cache.dart';
import 'account_switching_helper.dart';
import 'board_catalog_cache.dart';
import 'desktop_session_coordinator.dart';
import 'feed_probe_state.dart';

mixin DiscoveryCoordinator
    on
        FeedProbeState,
        BoardCatalogCoordinator,
        DesktopSessionCoordinator,
        AccountSwitchingHelper {
  Widget? _createSuperTopicsPage({String? containerId}) {
    if (restoring || changingSession || !mounted) return null;
    final uid = accountSession.uid;
    final mobile = mobileSession.generation;
    final desktop = desktopSession.generation;
    final language = Localizations.localeOf(context).languageCode == 'zh'
        ? 'zh-CN'
        : 'en-US';
    final postActions = PostActions.maybeOf(context);
    bool current() =>
        mounted &&
        !changingSession &&
        accountSession.uid == uid &&
        mobileSession.generation == mobile &&
        desktopSession.generation == desktop;
    void requireCurrent() {
      if (!current()) throw const FeedException(Copy.yourAccountHasChanged);
    }

    late final timezone = deviceTimezone();
    final api = SuperTopicApi(
        expectedUid: () => accountSession.uid,
        getJson: (uri) async {
          requireCurrent();
          final json = await getSessionJson(uri);
          requireCurrent();
          return json;
        });
    final actions = uid == null || postActions == null
        ? null
        : SuperTopicActionsApi(
            postActions: postActions,
            loadTimezone: () => timezone,
            platform: 'MacIntel',
            userAgent: WeiboSite.desktopUserAgent,
            language: language);
    final cache =
        widget.reading == null ? null : SuperTopicCache(widget.reading!);
    OriginalPostDraftStore draftStore(String id) =>
        OriginalPostDraftStore(draftStorage, uid!, scope: 'topic-$id');
    final page = containerId == null
        ? SuperTopicsPage(
            api: api,
            uid: uid,
            generation: () => (
                  accountSession.uid,
                  mobileSession.generation,
                  desktopSession.generation
                ),
            detailApi: detailApi,
            actions: actions,
            cache: cache,
            draftStoreForTopic: uid == null ? null : draftStore)
        : SuperTopicDetailPage(
            containerId: containerId,
            api: api,
            uid: uid,
            generation: () => (
                  accountSession.uid,
                  mobileSession.generation,
                  desktopSession.generation
                ),
            detailApi: detailApi,
            actions: actions,
            cache: cache,
            draftStoreForTopic: uid == null ? null : draftStore);
    return ListenableBuilder(
        listenable:
            Listenable.merge([mobileSession, desktopSession, accountSession]),
        builder: (context, _) => current()
            ? page
            : Scaffold(
                appBar: const AppPageBar(title: UiText(Copy.superTopics)),
                body: const Center(
                    child: UiText(Copy.yourLoginHasChangedGoBackAnd))));
  }

  Future<void> openSuperTopics({String? containerId}) async {
    final page = _createSuperTopicsPage(containerId: containerId);
    if (!mounted || page == null) return;
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => page));
  }

  int _followedTopicsRevision = 0;
  ((String, int, int), int)? _followedTopicsRequestKey;
  Future<SuperTopicListPage>? _followedTopicsRequest;

  bool _hasFollowedTopicsHeader(int index) =>
      boards[index]?.key == 'super-topic' &&
      accountSession.isLoggedIn &&
      !restoring &&
      !changingSession;

  void refreshFollowedTopics(int index) {
    if (_hasFollowedTopicsHeader(index)) {
      setState(() => _followedTopicsRevision++);
    }
  }

  Widget? followedTopicsHeader(int index) {
    if (!_hasFollowedTopicsHeader(index) || accountSession.uid == null)
      return null;
    final session = (
      accountSession.uid!,
      mobileSession.generation,
      desktopSession.generation
    );
    bool current() =>
        mounted &&
        _hasFollowedTopicsHeader(index) &&
        session ==
            (
              accountSession.uid,
              mobileSession.generation,
              desktopSession.generation
            );
    final requestKey = (session, _followedTopicsRevision);
    return FollowedSuperTopicsStrip(
      session: session,
      isCurrent: current,
      refreshRevision: _followedTopicsRevision,
      load: () {
        if (_followedTopicsRequestKey == requestKey)
          return _followedTopicsRequest!;
        final api = SuperTopicApi(
          expectedUid: () => current() ? session.$1 : null,
          getJson: (uri) async {
            if (!current())
              throw const FeedException(Copy.yourAccountHasChanged);
            final data = await getSessionJson(uri);
            if (!current())
              throw const FeedException(Copy.yourAccountHasChanged);
            return data;
          },
        );
        _followedTopicsRequestKey = requestKey;
        return _followedTopicsRequest = api.followed();
      },
      onOpenSuperTopic: (id) {
        if (current()) unawaited(openSuperTopics(containerId: id));
      },
      onOpenAll: () {
        if (current()) unawaited(openSuperTopics());
      },
    );
  }

  Widget buildSearchTab(BuildContext context, TabPageController controller,
          bool showHotSearch) =>
      searchForCurrentAccount('',
          showHotSearch: showHotSearch, tabController: controller);

  void openSearch(String query, bool showHotSearch) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) =>
              searchForCurrentAccount(query, showHotSearch: showHotSearch)));

  Widget searchForCurrentAccount(String query,
      {required bool showHotSearch,
      SearchKind? initialKind,
      TabPageController? tabController}) {
    final reading = widget.reading;
    return ListenableBuilder(
        listenable:
            Listenable.merge([accountSession, desktopSession, reading?.owner]),
        builder: (_, __) => _searchPage(query,
            reading: reading,
            uid: reading?.owner.value,
            initialKind: initialKind,
            showHotSearch: showHotSearch,
            tabController: tabController));
  }

  Future<Map<String, dynamic>> searchJson(Uri uri) async {
    if (uri.path != '/ajax/statuses/search') return getSessionJson(uri);
    final uid = accountSession.uid;
    final mobile = mobileSession.generation;
    var desktop = desktopSession.generation;
    if (!accountSession.isLoggedIn || uid == null || changingSession) {
      throw const FeedException(Copy.logInToViewYourFollowingFeed,
          needsSession: true);
    }
    void checkAccount() {
      if (changingSession ||
          accountSession.uid != uid ||
          mobileSession.generation != mobile ||
          desktopSession.generation != desktop) {
        throw const FeedException(Copy.yourAccountHasChanged,
            needsSession: true);
      }
    }

    Future<Map<String, dynamic>> fetch() async {
      checkAccount();
      final identity = await desktopTransport.getJson(
          Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
      requireSuccess(identity);
      checkAccount();
      if ('${identity['data']}' != uid) {
        throw const FeedException(Copy.yourDesktopLoginBelongsToADifferent,
            needsSession: true);
      }
      final result = await getSessionJson(uri);
      checkAccount();
      return result;
    }

    try {
      return await fetch();
    } on FeedException catch (error) {
      if (!await renewDesktopRead(error, uid, mobile)) rethrow;
      desktop = desktopSession.generation;
      return fetch();
    }
  }

  SearchPage _searchPage(String query,
      {ReadingStore? reading,
      String? uid,
      required bool showHotSearch,
      SearchKind? initialKind,
      TabPageController? tabController}) {
    final historyUid = accountSession.verifiedUid;
    final mobile = mobileSession.generation;
    final desktop = desktopSession.generation;
    final hasOwner =
        historyUid != null || accountSession.status == AccountStatus.guest;
    bool current() =>
        mounted &&
        !changingSession &&
        accountSession.verifiedUid == historyUid &&
        mobileSession.generation == mobile &&
        desktopSession.generation == desktop;
    return SearchPage(
        key: ValueKey((uid, historyUid, hasOwner, mobile, desktop)),
        embedded: tabController != null,
        tabController: tabController,
        initialQuery: query,
        initialKind: initialKind,
        showHotSearch: showHotSearch,
        historyUid: historyUid,
        historyStore: hasOwner ? searchHistory : null,
        isCurrentSession: current,
        onOpenSuperTopic: (id) => openSuperTopics(containerId: id),
        api: SearchApi(
            getJson: searchJson, getSearchHtml: desktopTransport.getSearchHtml),
        detailApi: detailApi,
        onOpenSession: openSession,
        onOpenUser: (uid) => Navigator.of(context).push<void>(MaterialPageRoute(
            builder: (_) => ProfilePage(uid: uid, getJson: getSessionJson))),
        sessionGeneration: () =>
            mobileSession.generation + desktopSession.generation);
  }
}
