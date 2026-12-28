import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../detail/post_detail_api.dart';
import '../../emoji/safe_emoji_text.dart';
import '../../feed/feed_controller.dart';
import '../../feed/feed_refresh_settings.dart';
import '../../feed/home_boards.dart';
import '../../feed/feed_list.dart';
import '../../reading/reading_store.dart';
import '../../widgets/status_bar_scroll_to_top.dart';
import '../follow_groups.dart';

import '../../ui/app_ui.dart';
import 'group_account_view.dart';

class FollowGroupTimeline extends StatelessWidget {
  const FollowGroupTimeline({
    required this.groups,
    required this.group,
    required this.owner,
    this.readingStore,
    this.timelineRefreshPageLimit = 1,
    this.detailApi,
  });

  final FollowGroups groups;
  final FollowGroup group;
  final FollowGroupsOwner owner;
  final ReadingStore? readingStore;
  final int timelineRefreshPageLimit;
  final PostDetailApi? detailApi;

  @override
  Widget build(BuildContext context) => GroupAccountView(
        groups: groups,
        uid: owner.$1,
        title: followGroupLabel(context, group),
        builder: (owner) => _TimelineBody(
          key: ValueKey(owner),
          groups: groups,
          owner: owner,
          group: group,
          readingStore: readingStore,
          timelineRefreshPageLimit: timelineRefreshPageLimit,
          detailApi: detailApi,
        ),
      );
}

class _TimelineBody extends StatefulWidget {
  const _TimelineBody({
    super.key,
    required this.groups,
    required this.owner,
    required this.group,
    this.readingStore,
    this.timelineRefreshPageLimit = 1,
    this.detailApi,
  });

  final FollowGroups groups;
  final FollowGroupsOwner owner;
  final FollowGroup group;
  final ReadingStore? readingStore;
  final int timelineRefreshPageLimit;
  final PostDetailApi? detailApi;

  @override
  State<_TimelineBody> createState() => _TimelineBodyState();
}

class _TimelineBodyState extends State<_TimelineBody> {
  final _scroll = ScrollController();
  late final _feed = FeedController(
      readingStore: widget.readingStore,
      readingKey: widget.group.board.key,
      load: (cursor) =>
          widget.groups.timeline(widget.owner, widget.group, cursor))
    ..timelineRefreshPageLimit = widget.timelineRefreshPageLimit;

  @override
  void initState() {
    super.initState();
    unawaited(_initTimeline());
  }

  Future<void> _initTimeline() async {
    final newestFirst =
        FeedRefreshSettings.refreshOrder.value == FeedRefreshOrder.newestFirst;
    if (widget.readingStore != null) {
      await _feed
          .restoreTimeline(widget.owner.$1, snapToNewest: newestFirst)
          .catchError((Object _) {});
      if (!mounted) return;
    }
    await _feed.refresh(snapToNewest: newestFirst);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _feed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StatusBarScrollToTop(
        controller: () => _scroll,
        child: Scaffold(
          appBar: AppPageBar(
              title: SafeEmojiText(followGroupLabel(context, widget.group))),
          body: FeedList(
            scrollController: _scroll,
            controller: _feed,
            storageKey:
                'follow-group:${widget.owner}:${widget.group.board.key}',
            hasSession: true,
            onOpenSession: () => _feed.refresh(
                snapToNewest: FeedRefreshSettings.refreshOrder.value ==
                    FeedRefreshOrder.newestFirst),
            detailApi: widget.detailApi ??
                PostDetailApi(
                    getJson: (uri) =>
                        widget.groups.readForOwner(widget.owner, uri)),
            showFullTextLink: true,
          ),
        ),
      );
}
