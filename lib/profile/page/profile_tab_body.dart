import 'package:material_ui/material_ui.dart';

import '../../detail/post_detail_page.dart';
import '../../feed/card/post_card_parts.dart' show ProfileLikedPostsTapScope;
import '../../feed/feed_data.dart';
import '../../feed/post_card.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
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
import '../profile_reading.dart';
import 'profile_page_controller.dart';
import 'profile_pinned_sliver.dart';
import 'profile_reading_controller.dart';
import 'profile_scroll_controller.dart';
import 'profile_section_coordinator.dart';
import 'profile_tab_widgets.dart';

export 'profile_tab_widgets.dart';

extension ProfileTabBody on ProfilePageController {
  Widget _lastSeenBanner(BuildContext context, LatestSeenPost saved) {
    final strings = AppLocalizations.of(context)!;
    return Positioned(
      left: 16,
      right: 16,
      bottom: profileReadingBottomInset(context, embedded: widget.embedded),
      child: ProfileLastSeenPill(
        saved: saved,
        strings: strings,
        busy: jumpingToLastSeen || feed.loading,
        dismissHaptic: !routeGestureInProgress,
        onJump: jumpToLastSeen,
        onDismiss: () {
          if (!routeGestureInProgress) {
            update(() => lastSeenDismissed = true);
          }
        },
      ),
    );
  }

  bool get _hidePostFilterForProfileError =>
      postFilterMode == ProfilePostFilter.all &&
      profileError != null &&
      feed.posts.isEmpty;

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
            profileTabStripHeight(context);
        return SliverToBoxAdapter(
          child: ProfileSelfTabViewport(
            height: height,
            ids: ids,
            selected: selected,
            wasVisible: wasVisible,
            selfTabs: widget.selfTabs,
            canExpandOuter: () =>
                outerScroll.hasClients &&
                outerScroll.position.pixels > 0 &&
                nestedDragStartedAtTop,
            canCollapseOuter: () =>
                outerScroll.hasClients &&
                outerScroll.position.pixels <
                    outerScroll.position.maxScrollExtent,
            onScrollNotification: coordinateNested,
            refreshControllerFor: (id) => selfTabRefreshControllers.putIfAbsent(
                id, AppRefreshController.new),
            buildEmbeddedAlbum: _embeddedAlbum,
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
                child: ProfileOriginalFilterHeader(child: postFilter(context)),
              ),
            SliverList.builder(
                key: ValueKey('profile-feed-$readingScope'),
                itemCount: feed.posts.length,
                itemBuilder: (context, index) {
                  final post = feed.posts[index];
                  final card = PostCard(
                      key: ValueKey(post.id),
                      post: post,
                      getJson: sessionJson,
                      onOpen: () => _openPost(post),
                      onOpenRetweet: _openPost);
                  return readingViewport.item(
                      'post:${post.id}',
                      widget.embedded
                          ? card
                          : ProfileLikedPostsTapScope(
                              onTap: () =>
                                  selectPostFilter(ProfilePostFilter.liked),
                              child: card));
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
              endLabel: postFilterMode == ProfilePostFilter.liked &&
                      feed.posts.isEmpty
                  ? Copy.noLikedPostsYet
                  : userProfile?.containerId == null &&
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
          child: ProfileSectionFilterCard(
            label: profileSectionLabel(context, section),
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
          child: ProfileUnsupportedSectionBox(
            message: strings.profileSectionUnsupported,
            openWebLabel: strings.profileSectionOpenWeb,
            onOpenWeb: () => openProfileSectionLink(
                context,
                widget.uid,
                ProfileSectionLink(
                    title: _localizedSectionTabLabel(context, section),
                    url: Uri.https('weibo.com', '/u/${widget.uid}',
                        {'tabtype': section.desktopName ?? 'feed'}).toString()),
                sessionJson),
          ),
        ),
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
      : ProfileSessionUnavailableScaffold(
          showSettings: widget.embedded && widget.onOpenSettings != null,
          onOpenSettings: widget.onOpenSettings,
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
                        final tabs = currentTabIds;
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
                                            const SliverToBoxAdapter(
                                              child:
                                                  ProfileFeedLoadingIndicator(),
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
                                              ProfileEmbeddedBottomSpacerSliver(
                                                collapseOffsetOf:
                                                    selfTabsCollapseOffset,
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
                ProfileEmbeddedStatusBarOverlay(pinnedProgress: selfTabsPinned)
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
          return Positioned(
            left: 16,
            right: 16,
            bottom:
                profileReadingBottomInset(context, embedded: widget.embedded),
            child: ProfileResumeReadingPill(
              strings: profileStrings(context),
              busy: loading,
              dismissHaptic: !routeGestureInProgress,
              onResume: resumeReading,
              onDismiss: () {
                if (!routeGestureInProgress) {
                  update(() => resumeDismissed = true);
                }
              },
            ),
          );
        },
      );
}
