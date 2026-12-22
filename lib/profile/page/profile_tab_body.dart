import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../detail/post_detail_page.dart';
import '../../feed/feed_data.dart';
import '../../feed/post_card.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../navigation/glass_bottom_navigation.dart'
    show GlassBottomNavigation;
import '../../reading/reading_position.dart';
import '../../ui/app_ui.dart';
import '../../widgets/auto_pagination.dart';
import '../../widgets/status_bar_scroll_to_top.dart';
import '../profile_chrome.dart';
import '../profile_page.dart';
import '../profile_section_view.dart';
import '../profile_sections.dart';
import 'profile_filter_and_menus.dart';
import 'profile_header_view.dart';
import 'profile_page_controller.dart';
import 'profile_pinned_sliver.dart';
import 'profile_reading_controller.dart';
import 'profile_scroll_controller.dart';
import 'profile_section_coordinator.dart';

extension ProfileTabBody on ProfilePageController {
  double _readingBottomInset(BuildContext context) {
    final paddingBottom = MediaQuery.paddingOf(context).bottom;
    if (!widget.embedded) return 12 + paddingBottom;
    return 12 +
        math.max(
          paddingBottom,
          MediaQuery.viewPaddingOf(context).bottom +
              GlassBottomNavigation.overlayClearance,
        );
  }

  Widget _lastSeenBanner(BuildContext context, LatestSeenPost saved) {
    final strings = AppLocalizations.of(context)!;
    return Positioned(
      left: 16,
      right: 16,
      bottom: _readingBottomInset(context),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: AppFloatingPill(
              icon: Icons.arrow_downward,
              label: saved.preview.isEmpty
                  ? strings.profileLastSeenPost
                  : strings.profileLastSeen(saved.preview),
              trailingLabel: strings.profileLastSeenJump,
              onPressed:
                  jumpingToLastSeen || feed.loading ? null : jumpToLastSeen,
              dismissTooltip: strings.profileLastSeenDismiss,
              dismissHaptic: !routeGestureInProgress,
              onDismiss: () {
                if (!routeGestureInProgress)
                  update(() => lastSeenDismissed = true);
              }),
        ),
      ),
    );
  }

  bool get _hidePostFilterForProfileError =>
      !originalOnly && profileError != null && feed.posts.isEmpty;

  String _localizedSectionTabLabel(
    BuildContext context,
    ProfileSection section,
  ) {
    final strings = profileStrings(context);
    return switch (section.label.trim()) {
      '微博' => strings.profileSectionPosts,
      '精选' => strings.profileSectionFeatured,
      '视频' => strings.profileSectionVideos,
      '相册' || 'album' => strings.profileSectionAlbum,
      '超话' => strings.profileSectionSuperTopics,
      '文章' => strings.profileSectionArticles,
      _ => profileSectionLabel(context, section),
    };
  }

  String? get offlineSelfTabId {
    for (final tab in widget.selfTabs) {
      final id = tab.id.toLowerCase();
      final label = tab.label.toLowerCase();
      if (id == 'offline' ||
          id == 'history' ||
          id.contains('offline') ||
          id.contains('history') ||
          label.contains('离线') ||
          label.contains('历史') ||
          label.contains('offline') ||
          label.contains('history')) {
        return tab.id;
      }
    }
    return null;
  }

  Widget _sectionTabs(BuildContext context) => ProfileTabStrip(
        labels: {
          for (final section in sections)
            section.id: _localizedSectionTabLabel(context, section),
        },
        selected: sectionId,
        page: tabSwipeProgress,
        onSelected: (id) => selectSection(id),
        onDoubleTapSelected: handleTopTabDoubleTap,
        trailing: showPosts && !_hidePostFilterForProfileError
            ? postFilter(context, compact: true)
            : null,
      );

  Widget _selfTabs(BuildContext context) => ProfileTabStrip(
        labels: {for (final tab in widget.selfTabs) tab.id: tab.label},
        selected: selfSelected,
        page: tabSwipeProgress,
        onSelected: selectSelfTab,
        onDoubleTapSelected: handleTopTabDoubleTap,
        trailing:
            innerSelfTab == null && showPosts && !_hidePostFilterForProfileError
                ? postFilter(context, compact: true)
                : null,
        pinnedProgress: selfTabsPinned,
        onPinnedBack: returnToActualTopAndPosts,
        pinnedBackTooltip: profileStrings(context).profileBackToTop,
      );

  /// Embedded self tabs stay alive while hidden so switching keeps state.
  Widget _selfTabBody(BuildContext context) {
    final selected = innerSelfTab;
    final ids = [
      ...visitedSelfTabs,
      if (selected == ProfileSelfTab.album &&
          !visitedSelfTabs.contains(ProfileSelfTab.album))
        ProfileSelfTab.album,
    ];
    return SliverOffstage(
      key: const ValueKey('profile-self-body'),
      offstage: selected == null,
      sliver: SliverLayoutBuilder(builder: (context, constraints) {
        final height = constraints.viewportMainAxisExtent -
            MediaQuery.paddingOf(context).top -
            tabStripHeight;
        final index = ids.indexOf(selected ?? '');
        return SliverToBoxAdapter(
          child: SizedBox(
            height: height < 240 ? 240 : height,
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: ScrollConfiguration(
                behavior: ProfileInnerScrollBehavior(
                  canExpandOuter: () =>
                      outerScroll.hasClients &&
                      outerScroll.position.pixels > 0 &&
                      nestedDragStartedAtTop,
                  canCollapseOuter: () =>
                      outerScroll.hasClients &&
                      outerScroll.position.pixels <
                          outerScroll.position.maxScrollExtent,
                ),
                child: IndexedStack(
                  index: index < 0 ? null : index,
                  sizing: StackFit.expand,
                  children: [
                    for (final id in ids)
                      if (widget.selfTabs.where((t) => t.id == id).firstOrNull
                          case final tab?)
                        TickerMode(
                          key: ValueKey('profile-self-$id'),
                          enabled: wasVisible && selected == id,
                          child: NotificationListener<ScrollNotification>(
                            onNotification: (notification) =>
                                coordinateNested(id, notification),
                            child: AppRefreshSlot(
                              controller: selfTabRefreshControllers.putIfAbsent(
                                  id, AppRefreshController.new),
                              child: Builder(
                                builder: (context) => id == ProfileSelfTab.album
                                    ? _embeddedAlbum(context)
                                    : tab.builder!(
                                        context, wasVisible && selected == id),
                              ),
                            ),
                          ),
                        )
                      else
                        SizedBox.shrink(key: ValueKey('profile-self-$id')),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _embeddedAlbum(BuildContext context) {
    final section = filteredSection(albumSection);
    final state = sectionStateFor(section);
    return AppRefreshIndicator(
      onRefresh: () => manualRefresh(fromAlbumIndicator: true),
      child: AutoPagination(
        enabled: innerSelfTab == ProfileSelfTab.album && canLoadMore,
        progress: (
          section == null ? null : sectionKey(section),
          state?.pages,
          state?.data.next?.parameters.toString(),
        ),
        onLoadMore: () async => await state?.more(),
        child: CustomScrollView(
          primary: false,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: _otherSectionSlivers(context, embeddedAlbum: true),
        ),
      ),
    );
  }

  List<Widget> _tabBodySlivers(BuildContext context) => [
        if (visitedSelfTabs.isNotEmpty || innerSelfTab != null)
          _selfTabBody(context),
        if (innerSelfTab == null)
          if (!showPosts)
            ..._otherSectionSlivers(context)
          else ...[
            if (!widget.embedded &&
                sections.length <= 1 &&
                !_hidePostFilterForProfileError)
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Divider(height: 1),
                    Padding(
                      padding:
                          const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 8),
                      child: postFilter(context),
                    ),
                  ],
                ),
              ),
            SliverList.builder(
                key: ValueKey('profile-feed-$readingScope'),
                itemCount: feed.posts.length,
                itemBuilder: (context, index) {
                  final post = feed.posts[index];
                  return readingViewport.item(
                      'post:${post.id}',
                      PostCard(
                          key: ValueKey(post.id),
                          post: post,
                          getJson: sessionJson,
                          onOpen: () => _openPost(post),
                          onOpenRetweet: _openPost));
                }),
            SliverToBoxAdapter(
                child: PaginationFooter(
              loading: feed.loading,
              hasMore: feed.hasMore,
              error: feed.error?.displayMessage,
              diagnosticTag: feed.error?.diagnosticTag,
              onLoadMore: feed.loadMore,
              onRetry: feed.retry,
              showEnd: userProfile != null,
              endLabel: userProfile?.containerId == null &&
                      !sections.any((s) => s.isPosts)
                  ? Copy.postsAreUnavailableForThisUser2
                  : feed.posts.isEmpty
                      ? Copy.noPostsAvailable
                      : Copy.youReAllCaughtUp,
            )),
          ],
      ];

  List<Widget> _otherSectionSlivers(BuildContext context,
      {bool embeddedAlbum = false}) {
    final primary = embeddedAlbum ? albumSection : primarySection;
    final section = filteredSection(primary);
    if (section == null) return const [];
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final state = sectionStateFor(section);
    return [
      if (primary != null && primary.filters.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: AppSection(children: [
              AppRow(
                title: profileSectionLabel(context, section),
                onTap: () async {
                  final id = await showAppActionSheet<String>(
                    context,
                    title: _localizedSectionTabLabel(context, primary),
                    selectionFeedback: true,
                    actions: [
                      for (final option in [primary, ...primary.filters])
                        AppSheetAction(
                            value: option.id,
                            label: profileSectionLabel(context, option),
                            selected: option.id == section.id),
                    ],
                  );
                  if (mounted && id != null && primarySection == primary) {
                    selectSection(sectionId, filter: id);
                  }
                },
              ),
            ]),
          ),
        ),
      if (state != null)
        ...profileSectionSlivers(context,
            uid: widget.uid,
            state: state,
            getJson: sessionJson,
            section: section,
            reading: embeddedAlbum ? null : readingViewport,
            keyPrefix: embeddedAlbum ? sectionKey(section) : readingScope)
      else
        SliverToBoxAdapter(
            child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(children: [
                  Text(strings.profileSectionUnsupported),
                  TextButton.icon(
                      icon: const Icon(Icons.open_in_new),
                      label: Text(strings.profileSectionOpenWeb),
                      onPressed: () => openProfileSectionLink(
                          context,
                          widget.uid,
                          ProfileSectionLink(
                              title:
                                  _localizedSectionTabLabel(context, section),
                              url: Uri.https('weibo.com', '/u/${widget.uid}', {
                                'tabtype': section.desktopName ?? 'feed'
                              }).toString()),
                          sessionJson)),
                ]))),
    ];
  }

  void _openPost(WeiboPost post) {
    captureReading();
    commitReading();
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PostDetailPage(initial: post, api: detailApi)));
  }

  Widget buildPage(BuildContext context) => isSessionCurrent
      ? _buildProfile(context)
      : Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: false,
            leading: GlassCircleButton.maybeLeadingOf(context),
            actions: [
              if (widget.embedded && widget.onOpenSettings != null)
                IconButton(
                  tooltip: ui(context, Copy.settings),
                  onPressed: widget.onOpenSettings,
                  icon: const Icon(Icons.settings_outlined),
                ),
            ],
          ),
          body: const SizedBox.shrink(),
        );

  Widget _buildProfile(BuildContext context) => StatusBarScrollToTop(
      controller: () => outerScroll,
      child: Scaffold(
        body: SafeArea(
            top: false,
            bottom: false,
            child: Stack(fit: StackFit.expand, children: [
              NotificationListener<ScrollNotification>(
                  onNotification: observeReading,
                  child: AnimatedBuilder(
                      animation: feed,
                      builder: (context, _) {
                        scheduleRecordSeen();
                        final tabs = widget.embedded
                            ? widget.selfTabs.map((tab) => tab.id).toList()
                            : sections.map((section) => section.id).toList();
                        final selected =
                            widget.embedded ? selfSelected : sectionId;
                        return AppRefreshIndicator(
                            controller: profileRefreshController,
                            attachToSlot: innerSelfTab == null,
                            onRefresh: load,
                            edgeOffset: MediaQuery.paddingOf(context).top,
                            child: AutoPagination(
                                enabled: innerSelfTab == null && canLoadMore,
                                progress: innerSelfTab != null
                                    ? ('self', innerSelfTab)
                                    : showPosts
                                        ? (
                                            sectionId,
                                            feed.posts.length,
                                            feed.nextCursor?.parameters
                                                .toString()
                                          )
                                        : (
                                            selectedSection?.id,
                                            sectionState?.pages,
                                            sectionState?.data.next?.parameters
                                                .toString()
                                          ),
                                onLoadMore: moreSection,
                                child: ProfileTabSwipeDetector(
                                    pageProgress: tabSwipeProgress,
                                    tabIds: tabs,
                                    selected: selected,
                                    onSelect: widget.embedded
                                        ? (id) =>
                                            selectSelfTab(id, haptic: false)
                                        : (id) =>
                                            selectSection(id, haptic: false),
                                    child: CustomScrollView(
                                        controller: outerScroll,
                                        physics:
                                            const AlwaysScrollableScrollPhysics(),
                                        slivers: [
                                          SliverToBoxAdapter(
                                              child: buildHeader(context)),
                                          if (loading && userProfile == null)
                                            SliverToBoxAdapter(
                                              child: LinearProgressIndicator(
                                                minHeight: 1.5,
                                                backgroundColor:
                                                    Colors.transparent,
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .primary
                                                    .withValues(alpha: 0.45),
                                              ),
                                            ),
                                          if (profileError != null)
                                            SliverToBoxAdapter(
                                                child: AppStateView(
                                                    title: profileError!,
                                                    onRetry: load,
                                                    diagnosticTag:
                                                        errorDiagnosticTag)),
                                          if (restricted)
                                            SliverToBoxAdapter(
                                                child: restriction(context))
                                          else ...[
                                            if (widget.embedded)
                                              PinnedBelowStatusBarSliver(
                                                key: pinnedTabsKey,
                                                topInset: MediaQuery.paddingOf(
                                                        context)
                                                    .top,
                                                child: _selfTabs(context),
                                              )
                                            else if (sections.length > 1)
                                              SliverToBoxAdapter(
                                                  child: _sectionTabs(context)),
                                            SliverHorizontalSlide(
                                              progress: tabSwipeProgress,
                                              activeIndex:
                                                  tabs.indexOf(selected),
                                              sliver: SliverMainAxisGroup(
                                                slivers:
                                                    _tabBodySlivers(context),
                                              ),
                                            ),
                                          ],
                                          if (innerSelfTab == null)
                                            if (widget.embedded)
                                              SliverLayoutBuilder(
                                                builder:
                                                    (context, constraints) {
                                                  final topPadding =
                                                      MediaQuery.paddingOf(
                                                              context)
                                                          .top;
                                                  final minBody = math.max(
                                                    0.0,
                                                    constraints
                                                            .viewportMainAxisExtent -
                                                        topPadding -
                                                        tabStripHeight,
                                                  );
                                                  final headerAndTabs =
                                                      selfTabsCollapseOffset(
                                                              context) +
                                                          topPadding +
                                                          tabStripHeight;
                                                  final currentBody = math.max(
                                                    0.0,
                                                    constraints
                                                            .precedingScrollExtent -
                                                        headerAndTabs,
                                                  );
                                                  final pad = math.max(
                                                    MediaQuery.paddingOf(
                                                            context)
                                                        .bottom,
                                                    minBody - currentBody,
                                                  );
                                                  return SliverToBoxAdapter(
                                                      child: SizedBox(
                                                          height: pad));
                                                },
                                              )
                                            else
                                              SliverToBoxAdapter(
                                                child: SizedBox(
                                                    height:
                                                        MediaQuery.paddingOf(
                                                                context)
                                                            .bottom),
                                              ),
                                        ]))));
                      })),
              if (widget.embedded)
                ValueListenableBuilder<double>(
                  valueListenable: selfTabsPinned,
                  builder: (context, pinned, _) => Stack(
                    children: [
                      if (pinned < 1)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: IgnorePointer(
                            child: Opacity(
                              opacity: 1 - pinned,
                              child: const StatusBarScrim(extraFade: 44),
                            ),
                          ),
                        ),
                      if (pinned > 0)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: MediaQuery.paddingOf(context).top,
                          child: IgnorePointer(
                            child: Opacity(
                              opacity: pinned,
                              child: ColoredBox(
                                color:
                                    Theme.of(context).scaffoldBackgroundColor,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                )
              else
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: StatusBarScrim(extraFade: 44),
                ),
              if (!widget.embedded) ...otherTopActions(context),
              AnimatedBuilder(
                animation: feed,
                builder: (context, _) => switch (lastSeenPrompt) {
                  final saved? => _lastSeenBanner(context, saved),
                  null => const SizedBox.shrink(),
                },
              ),
              if (widget.embedded) selfTopActions(context),
              _resumePill(context),
            ])),
      ));

  Widget _resumePill(BuildContext context) => AnimatedBuilder(
        animation: feed,
        builder: (context, _) {
          if (resumeEntry == null ||
              lastSeenPrompt != null ||
              resumeDismissed ||
              restricted) {
            return const SizedBox.shrink();
          }
          final strings = profileStrings(context);
          return Positioned(
            left: 16,
            right: 16,
            bottom: _readingBottomInset(context),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: AppFloatingPill(
                dismissHaptic: !routeGestureInProgress,
                buttonKey: const ValueKey('profile-resume-pill'),
                label: strings.profileContinueReading,
                icon: Icons.arrow_downward,
                onPressed: loading ? null : resumeReading,
                onDismiss: () {
                  if (!routeGestureInProgress) {
                    update(() => resumeDismissed = true);
                  }
                },
                dismissKey: const ValueKey('profile-resume-dismiss'),
                dismissTooltip: strings.profileLastSeenDismiss,
              ),
            ),
          );
        },
      );
}
