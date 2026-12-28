import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../detail/post_detail_api.dart';
import '../../detail/post_detail_page.dart';
import '../../diagnostics/diagnostic_log.dart';
import '../../emoji/safe_emoji_text.dart';
import '../../feed/feed_data.dart';
import '../../l10n/ui_text.dart';
import '../../navigation/tab_swipe_pages.dart';
import '../../ui/app_ui.dart';
import '../supertopic_actions.dart';
import '../supertopic_api.dart';
import '../supertopic_cache.dart';

import 'super_topic_channel_list.dart';
import 'super_topic_composer.dart';
import 'super_topic_header.dart';
import 'topic_shared.dart';

class SuperTopicDetailPage extends StatefulWidget {
  const SuperTopicDetailPage({
    super.key,
    required this.containerId,
    required this.api,
    this.uid,
    this.generation,
    this.detailApi,
    this.actions,
    this.cache,
    this.draftStoreForTopic,
  });

  final String containerId;
  final SuperTopicApi api;
  final String? uid;
  final Object? Function()? generation;
  final PostDetailApi? detailApi;
  final SuperTopicActionsApi? actions;
  final SuperTopicCache? cache;
  final SuperTopicDraftStoreFactory? draftStoreForTopic;

  @override
  State<SuperTopicDetailPage> createState() => _SuperTopicDetailPageState();
}

class _SuperTopicDetailPageState extends State<SuperTopicDetailPage> {
  final _channelPageProgress = ValueNotifier<double?>(null);
  final _activeChannelPill = GlobalKey();
  final _feeds = <String, TopicFeedState>{};
  final _filterParents = <String, String>{};
  late String _selected = widget.containerId;
  SuperTopicPage? _metadata;
  SuperTopicActionState? _actionState;
  bool _acting = false;
  Object? _ownerGeneration;
  int _actionRevision = 0;
  TopicFeedState get _feed =>
      _feeds.putIfAbsent(_selected, TopicFeedState.new);

  void _discardChangedAccount() {
    if (!mounted || _ownerGeneration == widget.generation?.call()) return;
    setState(() {
      for (final feed in _feeds.values) {
        feed.revision++;
      }
      _feeds.clear();
      _filterParents.clear();
      _metadata = null;
      _actionState = null;
      _actionRevision++;
      _acting = false;
      _feed.error = Copy.yourLoginHasChangedTryAgain2;
      _feed.attempted = true;
    });
  }

  @override
  void initState() {
    super.initState();
    _ownerGeneration = widget.generation?.call();
    unawaited(_load(reset: true));
  }

  @override
  void didUpdateWidget(covariant SuperTopicDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid ||
        oldWidget.api != widget.api ||
        oldWidget.containerId != widget.containerId ||
        _ownerGeneration != widget.generation?.call()) {
      for (final feed in _feeds.values) {
        feed.revision++;
      }
      _actionRevision++;
      _feeds.clear();
      _filterParents.clear();
      _metadata = null;
      _actionState = null;
      _acting = false;
      _selected = widget.containerId;
      _ownerGeneration = widget.generation?.call();
      unawaited(_load(reset: true));
    }
  }

  @override
  void dispose() {
    _actionRevision++;
    for (final feed in _feeds.values) {
      feed.revision++;
    }
    _channelPageProgress.dispose();
    super.dispose();
  }

  bool _sameScope(SuperTopicApi api, String? uid, Object? generation) =>
      mounted &&
      api == widget.api &&
      uid == widget.uid &&
      generation == widget.generation?.call();

  Future<void> _load({bool reset = false}) async {
    if (_ownerGeneration != widget.generation?.call()) {
      _discardChangedAccount();
      return;
    }
    final container = _selected;
    final state = _feed;
    if (state.loading || (!reset && state.next == null)) return;
    final api = widget.api;
    final uid = widget.uid;
    final generation = widget.generation?.call();
    final revision = ++state.revision;
    bool current() =>
        _sameScope(api, uid, generation) && revision == state.revision;
    final cursor = reset ? null : state.next;
    final storeGeneration = widget.cache?.store.generation;
    setState(() {
      state.loading = true;
      state.error = null;
      state.errorDiagnosticTag = null;
      state.retryReset = reset;
      // Secondary channel/filter switches keep the topic's action state until
      // `_loadActions` resolves; only a reload of the topic itself clears it.
      if (reset && !_acting && container == widget.containerId) {
        _actionState = null;
        _actionRevision++;
      }
    });
    try {
      if (!state.attempted && uid != null && widget.cache != null) {
        try {
          final saved = await widget.cache!.load(uid, container);
          if (!current()) return;
          if (saved != null) {
            setState(() {
              state.page = saved;
              for (final filter in saved.filters) {
                if (filter.containerId != container)
                  _filterParents[filter.containerId] = container;
              }
              state.posts
                  .addEntries(saved.feed.posts.map((p) => MapEntry(p.id, p)));
              state.images.addEntries(
                  saved.mediaImages.map((p) => MapEntry(p.fullUrl, p)));
              state.offline = true;
              if (container == widget.containerId) _metadata = saved;
            });
          }
        } catch (_) {
          // Live reads remain available if a saved copy cannot be decoded.
        }
      }
      if (!current()) return;
      final result = await api.fetch(container, cursor: cursor);
      if (!current()) return;
      setState(() {
        if (reset) {
          state.posts.clear();
          state.images.clear();
          state.seenCursors.clear();
        }
        for (final post in result.feed.posts) {
          state.posts[post.id] = post;
        }
        for (final image in result.mediaImages) {
          state.images[image.fullUrl] = image;
        }
        // A valid new cursor can lead past overlapping or pinned posts even
        // when this page does not increase the number of unique visible rows.
        state.next = result.feed.next != null &&
                !result.feed.next!.sameAs(cursor) &&
                state.seenCursors.add(cursorKey(result.feed.next!))
            ? result.feed.next
            : null;
        final previous = state.page;
        state.page = SuperTopicPage(
          topic: result.topic.name.isNotEmpty
              ? result.topic
              : previous?.topic ?? result.topic,
          feed: result.feed,
          channels: !reset && result.channels.isEmpty
              ? previous?.channels ?? const []
              : result.channels,
          filters: !reset && result.filters.isEmpty
              ? previous?.filters ?? const []
              : result.filters,
          notice: result.notice ?? (!reset ? previous?.notice : null),
          rules: result.rules ?? (!reset ? previous?.rules : null),
          mediaImages: result.mediaImages,
        );
        for (final filter in result.filters) {
          if (filter.containerId != container)
            _filterParents[filter.containerId] = container;
        }
        state.offline = false;
        if (container == widget.containerId || _metadata == null) {
          _metadata = state.page;
        }
      });
      if (uid != null && widget.cache != null && current()) {
        try {
          await widget.cache!.saveAt(
              uid,
              container,
              SuperTopicPage(
                topic: state.page!.topic,
                feed: FeedPage(
                    posts: state.posts.values.toList(), next: state.next),
                channels: state.page!.channels,
                filters: state.page!.filters,
                notice: state.page!.notice,
                rules: state.page!.rules,
                rawPageInfo: result.rawPageInfo,
                mediaImages: state.images.values.toList(),
              ),
              expectedGeneration: storeGeneration);
        } catch (_) {
          // Cache failure does not turn a successful server read into an error.
        }
      }
      if (current() &&
          reset &&
          (_actionState == null || container == widget.containerId)) {
        unawaited(_loadActions());
      }
    } catch (error) {
      if (current()) {
        final classified = classifyUnexpectedError(
          error,
          fallbackMessage: Copy.unableToLoadCheckYourConnectionAnd,
          diagnostics: DiagnosticLog.app,
        );
        setState(() {
          state.error = classified.displayMessage;
          state.errorDiagnosticTag = classified.diagnosticTag;
        });
      }
    } finally {
      _discardChangedAccount();
      if (current()) {
        setState(() {
          state.loading = false;
          state.attempted = true;
        });
      }
    }
  }

  Future<void> _loadActions() async {
    if (_acting) return;
    final actions = widget.actions;
    final uid = widget.uid;
    if (actions == null || uid == null) return;
    final generation = widget.generation?.call();
    final revision = ++_actionRevision;
    try {
      final state =
          await actions.readState(widget.containerId, expectedUid: uid);
      if (mounted &&
          revision == _actionRevision &&
          actions == widget.actions &&
          uid == widget.uid &&
          generation == widget.generation?.call()) {
        setState(() => _actionState = state);
      }
    } catch (_) {
      // Unknown permission is represented by disabled actions, never success.
    } finally {
      _discardChangedAccount();
    }
  }

  void _select(String container) {
    setState(() => _selected = container);
    if (!_feed.attempted && !_feed.loading) unawaited(_load(reset: true));
  }

  Future<void> _toggleFollow() async {
    final state = _actionState;
    final actions = widget.actions;
    if (_acting || state == null || actions == null || !state.canFollow) return;
    final unfollowing = state.following == true;
    if (unfollowing) {
      final topicName = (_metadata?.topic.name ?? state.name).trim();
      final confirmed = await showAppConfirmDialog(
        context,
        title: ui(context, Copy.superTopicUnfollowQuestion),
        message: topicName.isEmpty ? null : topicName,
        cancelLabel: ui(context, Copy.cancel),
        confirmLabel: ui(context, Copy.unfollowUser),
        destructive: true,
      );
      if (!mounted || !confirmed) return;
    }
    await _act((s) => actions.setFollowing(s, !unfollowing));
    if (mounted && _actionState?.following == !unfollowing) {
      if (!unfollowing) unawaited(AppHaptics.light(context));
      showAppToast(
        context,
        ui(context,
            unfollowing ? Copy.superTopicUnfollowed : Copy.superTopicFollowing),
        tone: AppToastTone.success,
      );
    }
  }

  Future<void> _act(
      Future<SuperTopicActionResult> Function(SuperTopicActionState)
          action) async {
    final state = _actionState;
    if (_acting || state == null) return;
    final actions = widget.actions;
    final uid = widget.uid;
    final generation = widget.generation?.call();
    final revision = ++_actionRevision;
    bool current() =>
        mounted &&
        revision == _actionRevision &&
        actions == widget.actions &&
        uid == widget.uid &&
        generation == widget.generation?.call();
    setState(() => _acting = true);
    var failed = false;
    try {
      final result = await action(state);
      if (current()) setState(() => _actionState = result.state);
    } catch (error) {
      if (current()) {
        failed = true;
        setState(() => _actionState = null);
        showAppToast(context, ui(context, actionMessage(error)),
            tone: AppToastTone.error);
      }
    } finally {
      _discardChangedAccount();
      if (current()) {
        setState(() => _acting = false);
        // Re-read the real permission/follow state so actions do not stay
        // disabled after a failed write.
        if (failed) unawaited(_loadActions());
      }
    }
  }

  Future<void> _compose() async {
    final state = _actionState;
    final actions = widget.actions;
    final factory = widget.draftStoreForTopic;
    if (_acting ||
        state == null ||
        !state.canPublish ||
        actions == null ||
        factory == null) return;
    final uid = widget.uid;
    final generation = widget.generation?.call();
    bool current() =>
        mounted && uid == widget.uid && generation == widget.generation?.call();
    final store = factory(widget.containerId);
    setState(() => _acting = true);
    var reloaded = false;
    try {
      final sent = await composeSuperTopicPost(
        context: context,
        state: state,
        actions: actions,
        store: store,
        isCurrent: current,
      );
      if (sent) {
        reloaded = true;
        await _load(reset: true);
      }
    } catch (error) {
      if (mounted &&
          uid == widget.uid &&
          generation == widget.generation?.call()) {
        showAppToast(context, ui(context, actionMessage(error)),
            tone: AppToastTone.error);
      }
    } finally {
      _discardChangedAccount();
      if (mounted &&
          uid == widget.uid &&
          generation == widget.generation?.call()) {
        setState(() => _acting = false);
        if (!reloaded) unawaited(_loadActions());
      }
    }
  }

  void _openPost(WeiboPost post) {
    final api = widget.detailApi;
    if (api == null) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PostDetailPage(initial: post, api: api)));
  }

  Widget _topicHeader({
    required SuperTopicPage? page,
    required SuperTopicSummary topic,
    required SuperTopicActionState? action,
    required bool canAct,
  }) =>
      SuperTopicHeader(
        page: page,
        topic: topic,
        action: action,
        canAct: canAct,
        onToggleFollow: _toggleFollow,
        onCheckIn: () => _act(widget.actions!.checkIn),
      );

  @override
  Widget build(BuildContext context) {
    final state = _feed;
    final page = _metadata;
    final topic = page?.topic;
    final action = _actionState;
    final canAct = !_acting &&
        !state.offline &&
        state.error == null &&
        _ownerGeneration == widget.generation?.call();
    final channels = <String, SuperTopicChannel>{
      for (final c in [
        ...?page?.channels,
        ...?(state.page?.filters.isNotEmpty == true
            ? state.page?.filters
            : _feeds[_filterParents[_selected]]?.page?.filters)
      ])
        c.containerId: c,
    };
    final channelIds = channels.keys.toList();
    // A topic's entry container can be the default channel under a shorter ID.
    final defaultChannel = channelIds.firstOrNull;
    final selectedChannel =
        _selected == widget.containerId && !channels.containsKey(_selected)
            ? defaultChannel ?? _selected
            : _selected;
    if (!channelIds.contains(selectedChannel)) channelIds.add(selectedChannel);
    return Scaffold(
      appBar: AppPageBar(
          allowGlass: false,
          showBottomDivider: false,
          automaticallyImplyLeading: false,
          leading: GlassCircleButton.maybeLeadingOf(context),
          title: topic == null || topic.name.isEmpty
              ? const UiText(Copy.superTopics)
              : SafeEmojiText(topic.name)),
      body: NestedScrollView(
        headerSliverBuilder: (context, _) => [
          if (topic != null)
            SliverToBoxAdapter(
              child: _topicHeader(
                page: page,
                topic: topic,
                action: action,
                canAct: canAct,
              ),
            ),
        ],
        body: Column(children: [
          if (channels.isNotEmpty)
            ColoredBox(
              color: Theme.of(context).colorScheme.surface,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(children: [
                    for (final channel in channels.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: AppPillButton(
                          key: selectedChannel == channel.containerId
                              ? _activeChannelPill
                              : null,
                          label: SafeEmojiText(channel.name),
                          selected: selectedChannel == channel.containerId,
                          onPressed: () => _select(channel.containerId),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
          Expanded(
            child: channels.length > 1
                ? SwipeableTabPages<String>(
                    tabs: channelIds,
                    selected: selectedChannel,
                    pageProgress: _channelPageProgress,
                    onSelected: (channel) {
                      _select(channel);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (_activeChannelPill.currentContext
                            case final pill?) {
                          unawaited(Scrollable.ensureVisible(pill,
                              alignment: .5,
                              duration: appReduceMotion(pill)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 220)));
                        }
                      });
                    },
                    pageBuilder: (context, channel) => _channelList(
                      context,
                      channel == defaultChannel && !_feeds.containsKey(channel)
                          ? widget.containerId
                          : channel,
                    ),
                  )
                : _channelList(context, _selected),
          ),
        ]),
      ),
      floatingActionButton: topic == null
          ? null
          : AppPillButton(
              prominent: true,
              onPressed: !canAct ||
                      action?.canPublish != true ||
                      widget.draftStoreForTopic == null
                  ? null
                  : _compose,
              icon: Icons.edit_outlined,
              label: const UiText(Copy.superTopicPublish),
            ),
    );
  }

  Widget _channelList(BuildContext context, String container) =>
      SuperTopicChannelList(
        container: container,
        state: _feeds[container] ?? TopicFeedState(),
        active: container == _selected,
        uid: widget.uid,
        detailApi: widget.detailApi,
        load: _load,
        onOpenPost: _openPost,
      );
}
