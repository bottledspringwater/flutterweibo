import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart';

import '../feed/feed_list.dart' show ReadingFeedButton;
import '../navigation/glass_bottom_navigation.dart';
import '../reading/reading_position.dart';
import '../ui/app_ui.dart';
import '../l10n/app_localizations.dart';
import '../navigation/home_board_navigation.dart';
import '../identity/user_name.dart';
import '../reading/cached_image.dart';
import '../feed/filtered_content.dart';
import '../detail/comment_images.dart';
import '../widgets/auto_pagination.dart';
import '../widgets/status_bar_scroll_to_top.dart';
import '../l10n/ui_text.dart';
import '../emoji/emoji_text.dart';
import 'package:material_ui/material_ui.dart';
import '../detail/post_detail_api.dart';
import '../detail/post_detail_page.dart';
import '../feed/feed_data.dart';
import '../feed/post_card.dart';
import '../feed/post_embed_cards.dart';
import '../profile/profile_page.dart';
import 'messages_api.dart';
import 'message_list_row.dart';
import 'notification_category_selector.dart';
import 'messages_controller.dart';
import 'message_cache.dart';
import 'message_sync.dart';

/// The shell owns the selected inbox, keeping its state across destinations.
class MessagesTopBar extends StatelessWidget implements PreferredSizeWidget {
  const MessagesTopBar({
    super.key,
    required this.selected,
    required this.hasChats,
    required this.category,
    required this.onSelected,
    required this.onCategoryChanged,
    required this.labelBuilder,
    this.selectedTabKey,
    this.markAllReadAction,
  });

  final MessageKind? selected;
  final bool hasChats;
  final int category;
  final ValueChanged<MessageKind?> onSelected;
  final ValueChanged<int> onCategoryChanged;
  final Widget Function(MessageKind?, Widget) labelBuilder;
  final GlobalKey? selectedTabKey;
  final Widget? markAllReadAction;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    return LayoutBuilder(builder: (context, constraints) {
      final kind = selected;
      final width = constraints.maxWidth;
      final compact = markAllReadAction != null && width <= 400;
      return HomeStyleTopBar(
        tabs: HomeStyleTabs<MessageKind?>(
          id: 'messages',
          compact: compact,
          selected: kind,
          selectedTabKey: selectedTabKey,
          labels: {
            if (hasChats) null: strings.chatTab,
            MessageKind.reposts: ui(context, Copy.mentions),
            MessageKind.comments: ui(context, Copy.comment),
            MessageKind.likes: ui(context, Copy.likes),
          },
          labelBuilder: labelBuilder,
          onSelected: onSelected,
        ),
        actions: [
          if (kind != null && kind != MessageKind.likes)
            Padding(
              padding: EdgeInsetsDirectional.only(
                  end: markAllReadAction == null ? 8 : 0),
              child: SizedBox(
                width: compact ? 72 : (width * .25).clamp(76.0, 112.0),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: NotificationCategorySelector(
                    key: ValueKey(kind),
                    kind: kind,
                    selected: category,
                    onChanged: onCategoryChanged,
                  ),
                ),
              ),
            ),
          if (markAllReadAction case final action?) action,
        ],
      );
    });
  }
}

class MessagesTabPages extends StatefulWidget {
  const MessagesTabPages({
    super.key,
    required this.selected,
    required this.hasChats,
    required this.swipeEnabled,
    required this.onSelected,
    required this.pageBuilder,
  });

  final MessageKind? selected;
  final bool hasChats, swipeEnabled;
  final ValueChanged<MessageKind?> onSelected;
  final Widget Function(BuildContext, MessageKind?) pageBuilder;

  @override
  State<MessagesTabPages> createState() => _MessagesTabPagesState();
}

class _MessagesTabPagesState extends State<MessagesTabPages> {
  List<MessageKind?> get _tabs => [
        if (widget.hasChats) null,
        ...MessageKind.values,
      ];

  late final _pages = PageController(
    initialPage: _tabs.indexOf(widget.selected),
    keepPage: false,
  );
  final _visited = <MessageKind?>{};
  bool _syncing = false;

  @override
  void didUpdateWidget(covariant MessagesTabPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_syncing ||
        (oldWidget.selected == widget.selected &&
            oldWidget.hasChats == widget.hasChats)) {
      return;
    }
    _syncing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final index = _tabs.indexOf(widget.selected);
      if (_pages.hasClients &&
          (_pages.page != index || _pages.position.isScrollingNotifier.value)) {
        _pages.jumpToPage(index);
      }
      _syncing = false;
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs;
    _visited.add(widget.selected);
    return NotificationListener<ScrollEndNotification>(
      onNotification: (event) {
        // Commit only the settled page so a swipe past a tab never opens it.
        if (event.metrics case PageMetrics(:final page?)
            when !_syncing && event.depth == 0 && widget.swipeEnabled) {
          final index = page.round();
          if ((page - index).abs() < .001 &&
              index >= 0 &&
              index < tabs.length &&
              tabs[index] != widget.selected) {
            widget.onSelected(tabs[index]);
          }
        }
        return false;
      },
      child: PageView.builder(
        key: const ValueKey('messages-tab-pages'),
        controller: _pages,
        physics: widget.swipeEnabled
            ? const PageScrollPhysics()
            : const NeverScrollableScrollPhysics(),
        itemCount: tabs.length,
        findChildIndexCallback: (key) {
          final index = tabs.indexOf((key as ValueKey<MessageKind?>).value);
          return index < 0 ? null : index;
        },
        itemBuilder: (context, index) {
          final kind = tabs[index];
          if (!_visited.contains(kind)) {
            return SizedBox.expand(key: ValueKey<MessageKind?>(kind));
          }
          return _KeptMessageTab(
            key: ValueKey<MessageKind?>(kind),
            child: TickerMode(
              enabled: kind == widget.selected,
              child: Builder(
                  builder: (context) => widget.pageBuilder(context, kind)),
            ),
          );
        },
      ),
    );
  }
}

class _KeptMessageTab extends StatefulWidget {
  const _KeptMessageTab({super.key, required this.child});

  final Widget child;

  @override
  State<_KeptMessageTab> createState() => _KeptMessageTabState();
}

class _KeptMessageTabState extends State<_KeptMessageTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class MessagesPage extends StatefulWidget {
  const MessagesPage(
      {super.key,
      required this.kind,
      required this.api,
      required this.onLogin,
      required this.sessionGeneration,
      this.mentionsOnly = false,
      this.embedded = false,
      this.embeddedCategory,
      this.initialCategory,
      this.onCategoryChanged,
      this.scroll,
      this.cache,
      this.cacheUid,
      this.verifyIdentity,
      this.sessionListenable,
      this.isSessionVerified,
      this.allowRelogin = true,
      this.enableReturnToReading = true});
  final bool mentionsOnly;
  final bool embedded;
  final int? embeddedCategory;
  final int? initialCategory;
  final ValueChanged<int>? onCategoryChanged;
  final bool allowRelogin;
  final bool enableReturnToReading;
  final ScrollController? scroll;
  final MessageCache? cache;
  final String? cacheUid;
  final Future<void> Function()? verifyIdentity;
  final Listenable? sessionListenable;
  final bool Function()? isSessionVerified;
  final MessageKind kind;
  final MessagesApi api;
  final Future<void> Function() onLogin;
  final int Function() sessionGeneration;
  @override
  State<MessagesPage> createState() => _MessagesPageState();
}

class _MessageCategoryReadingState {
  ReadingPosition? returnPosition;
  ReadingPosition? upwardAnchor;
  bool returnDismissed = false;
  double? dismissedAtPixels;
}

class _MessagesPageState extends State<MessagesPage>
    with MessageSync<MessagesPage> {
  static const _upwardReturnThreshold = 120.0;
  static const _returnClearTolerance = 40.0;

  late int _generation = widget.sessionGeneration();
  late int _selected = widget.embeddedCategory ?? widget.initialCategory ?? 0;
  Enum get _category => switch (widget.kind) {
        MessageKind.comments => CommentCategory.values[_selected],
        MessageKind.reposts => MentionCategory.values[_selected],
        MessageKind.likes => CommentCategory.received,
      };
  final _controllers = <Enum, MessagesController>{};
  final _loaded = <Enum>{};
  MessagesController get _controller =>
      _controllers.putIfAbsent(_category, () => _makeController(_category));

  ScrollController? _ownedScroll;
  ScrollController get _scroll =>
      widget.scroll ?? (_ownedScroll ??= ScrollController());
  bool get _hasAttachedScroll =>
      _scroll.hasClients &&
      _scroll.positions.length == 1 &&
      _scroll.position.hasContentDimensions;

  final _readingViewport = ReadingViewport();
  final _categoryReading = <Enum, _MessageCategoryReadingState>{};
  int _readingRevision = 0;
  bool _returning = false, _jumpingProgrammatically = false;
  double? _lastScrollPixels;

  AppLocalizations _strings(BuildContext context) =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(
          Localizations.maybeLocaleOf(context) ?? const Locale('zh'));

  bool get _supportsReadingMemory =>
      widget.enableReturnToReading &&
      (widget.kind == MessageKind.reposts || widget.kind == MessageKind.comments);

  _MessageCategoryReadingState _catState([Enum? category]) =>
      _categoryReading.putIfAbsent(
          category ?? _category, _MessageCategoryReadingState.new);

  String _entryViewportId(Enum category, String id) => '${category.name}:$id';

  List<String> _itemViewportIds([Enum? category]) {
    final target = category ?? _category;
    final controller = _controllers[target];
    if (controller == null) return const [];
    return [
      for (final entry in controller.items) _entryViewportId(target, entry.id),
    ];
  }

  ReadingPosition? _captureCurrentReadingPosition([Enum? category]) {
    final target = category ?? _category;
    if (!_supportsReadingMemory || !_hasAttachedScroll) return null;
    final ids = _itemViewportIds(target);
    if (ids.isEmpty) return null;
    return _readingViewport.capture(_scroll, ids);
  }

  void _refreshUpwardAnchor(Enum category, _MessageCategoryReadingState state) {
    if (_returning ||
        _jumpingProgrammatically ||
        !_supportsReadingMemory ||
        _category != category ||
        state.returnPosition != null ||
        state.returnDismissed ||
        !_hasAttachedScroll) {
      return;
    }
    final pixels =
        math.max(_scroll.position.pixels, _scroll.position.minScrollExtent);
    if (state.upwardAnchor == null ||
        pixels >= state.upwardAnchor!.pixels - 20) {
      final captured = _captureCurrentReadingPosition(category);
      if (captured != null) {
        state.upwardAnchor = captured;
      } else if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _refreshUpwardAnchor(category, state);
        });
      }
    }
  }

  void _dismissReturnToReading() {
    unawaited(AppHaptics.selection(context));
    final state = _catState();
    setState(() {
      state.returnPosition = null;
      state.upwardAnchor = null;
      state.returnDismissed = true;
      state.dismissedAtPixels = _hasAttachedScroll
          ? math.max(_scroll.position.pixels, _scroll.position.minScrollExtent)
          : null;
    });
  }

  Future<void> _returnToReading() async {
    final category = _category;
    if (!_supportsReadingMemory || _returning) return;
    final state = _catState(category);
    final saved = state.returnPosition;
    if (saved == null) return;
    unawaited(AppHaptics.light(context));
    final revision = ++_readingRevision;
    setState(() => _returning = true);
    final restored = await _readingViewport.restore(
      saved,
      _scroll,
      _itemViewportIds(category),
      isCurrent: () =>
          mounted && revision == _readingRevision && _category == category,
    );
    if (!mounted) return;
    setState(() {
      _returning = false;
      if (restored && revision == _readingRevision) {
        state.returnPosition = null;
        state.upwardAnchor = null;
        state.returnDismissed = false;
        state.dismissedAtPixels = null;
      }
    });
    if (restored && revision == _readingRevision && _hasAttachedScroll) {
      _lastScrollPixels = _scroll.position.pixels;
      state.upwardAnchor = _captureCurrentReadingPosition(category);
    }
  }

  void _updateScrollState() {
    if (!mounted || !_hasAttachedScroll) return;
    final position = _scroll.position;
    final pixels = position.pixels;
    final prev = _lastScrollPixels;
    _lastScrollPixels = pixels;
    if (_returning ||
        _jumpingProgrammatically ||
        !_supportsReadingMemory ||
        _controller.items.isEmpty) {
      return;
    }

    final state = _catState();
    final clampedPixels = math.max(pixels, position.minScrollExtent);
    final saved = state.returnPosition;
    if (saved != null) {
      if (prev != null &&
          pixels > prev &&
          clampedPixels >= saved.pixels - _returnClearTolerance) {
        setState(() {
          state.returnPosition = null;
          state.upwardAnchor = null;
        });
      }
      return;
    }

    if (state.returnDismissed) {
      final baseline = state.dismissedAtPixels;
      if (baseline == null || clampedPixels < baseline) {
        state.dismissedAtPixels = clampedPixels;
      } else if (clampedPixels > baseline + 60) {
        state.returnDismissed = false;
        state.dismissedAtPixels = null;
      }
      return;
    }

    if (prev != null && pixels > prev + 1) {
      if (state.upwardAnchor != null &&
          clampedPixels > state.upwardAnchor!.pixels + 20) {
        state.upwardAnchor = null;
      }
      return;
    }

    if (prev != null && pixels < prev) {
      final anchor = state.upwardAnchor ??= _captureCurrentReadingPosition();
      if (anchor != null &&
          anchor.pixels - clampedPixels >= _upwardReturnThreshold) {
        setState(() {
          state.returnPosition = anchor;
          state.upwardAnchor = null;
        });
      }
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth == 0 && notification.metrics.axis == Axis.vertical) {
      if ((notification is ScrollStartNotification &&
              notification.dragDetails != null) ||
          (notification is UserScrollNotification &&
              notification.direction != ScrollDirection.idle)) {
        _readingRevision++;
      }
      if (notification is ScrollStartNotification ||
          notification is ScrollEndNotification) {
        final category = _category;
        _refreshUpwardAnchor(category, _catState(category));
      }
    }
    return false;
  }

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

  Widget _readingOverlay(BuildContext context) {
    final returnPos =
        _supportsReadingMemory ? _catState().returnPosition : null;
    if (returnPos == null) {
      return const SizedBox.shrink();
    }
    final strings = _strings(context);
    return Positioned(
      left: 16,
      right: 16,
      bottom: _readingBottomInset(context),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: ReadingFeedButton(
          buttonKey: const ValueKey('messages-return-pill'),
          label: strings.returnToReading,
          icon: Icons.arrow_downward,
          onPressed: _returning ? null : _returnToReading,
          onDismiss: _returning ? null : _dismissReturnToReading,
          dismissKey: const ValueKey('messages-return-dismiss'),
          dismissTooltip: Localizations.of<MaterialLocalizations>(
                    context, MaterialLocalizations)
                ?.closeButtonTooltip ??
              strings.profileLastSeenDismiss,
        ),
      ),
    );
  }

  MessagesController _makeController(Enum category) {
    final generation = _generation, uid = widget.cacheUid;
    final api = widget.api, kind = widget.kind;
    bool current() =>
        mounted &&
        generation == widget.sessionGeneration() &&
        uid == widget.cacheUid &&
        identical(api, widget.api) &&
        kind == widget.kind;
    void ensureCurrent() {
      if (!current()) throw const FeedException(Copy.yourAccountHasChanged);
    }

    return MessagesController(
      isCurrent: current,
      cache:
          uid == null ? null : widget.cache?.notifications(uid, kind, category),
      checkPostDeleted: api.checkPostDeleted,
      retainOnRefresh: kind == MessageKind.likes,
      load: (page, cursor) async {
        ensureCurrent();
        await widget.verifyIdentity?.call();
        ensureCurrent();
        final result = await api.fetch(kind, page,
            cursor: cursor,
            commentCategory: category is CommentCategory
                ? category
                : CommentCategory.received,
            mentionCategory:
                category is MentionCategory ? category : MentionCategory.posts);
        ensureCurrent();
        return result;
      },
    );
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateScrollState);
    if (widget.cache != null) {
      startMessageSync(_sync, hasFailed: () {
        final controller = _controller;
        return controller.error != null ||
            (controller.attempted && !controller.loadedOnline);
      });
    }
    _watchSession();
  }

  void _watchSession() => watchMessageSession(widget.sessionListenable,
      () => widget.isSessionVerified?.call() == true, _recover);

  void _sync() {
    _checkSession();
    if (_loaded.add(_category)) {
      unawaited(_controller.open());
    } else {
      unawaited(_controller.sync());
    }
  }

  void _recover() {
    _checkSession();
    if (_controller.error != null || !_controller.loadedOnline) _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled && _loaded.add(_category)) {
      _controller.open();
    }
  }

  @override
  void didUpdateWidget(covariant MessagesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scroll != widget.scroll) {
      (oldWidget.scroll ?? _ownedScroll)?.removeListener(_updateScrollState);
      if (widget.scroll != null) {
        _ownedScroll?.dispose();
        _ownedScroll = null;
      }
      _scroll.addListener(_updateScrollState);
      _lastScrollPixels =
          _hasAttachedScroll ? _scroll.position.pixels : null;
    }
    if (oldWidget.sessionListenable != widget.sessionListenable)
      _watchSession();
    if (oldWidget.enableReturnToReading != widget.enableReturnToReading &&
        !widget.enableReturnToReading) {
      _readingRevision++;
      _categoryReading.clear();
    }
    final generation = widget.sessionGeneration();
    final sessionChanged = _generation != generation ||
        oldWidget.cacheUid != widget.cacheUid ||
        oldWidget.cache != widget.cache ||
        oldWidget.api != widget.api ||
        oldWidget.kind != widget.kind;
    final category = widget.embeddedCategory;
    if (sessionChanged) {
      _generation = generation;
      _selected = category ??
          (oldWidget.kind == widget.kind
              ? _selected
              : (widget.initialCategory ?? 0));
      _reset();
      if (TickerMode.valuesOf(context).enabled && _loaded.add(_category)) {
        unawaited(_controller.open());
      }
    } else if (category != null && category != _selected) {
      _select(category);
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_updateScrollState);
    _ownedScroll?.dispose();
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _login() async {
    if (!widget.allowRelogin || !_controller.needsSession) return;
    setState(_reset);
    await widget.onLogin();
    if (!mounted) return;
    await _refresh();
  }

  void _reset() {
    _readingRevision++;
    _categoryReading.clear();
    _lastScrollPixels = null;
    _loaded.clear();
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _controllers.clear();
  }

  void _checkSession() {
    if (_generation != widget.sessionGeneration()) {
      setState(() {
        _generation = widget.sessionGeneration();
        _reset();
      });
    }
  }

  Future<void> _refresh() {
    _checkSession();
    final state = _catState();
    state.returnPosition = null;
    state.upwardAnchor = null;
    state.returnDismissed = false;
    state.dismissedAtPixels = null;
    _loaded.add(_category);
    return _controller.refresh();
  }

  void _select(int index) {
    _checkSession();
    _readingRevision++;
    _jumpingProgrammatically = true;
    setState(() => _selected = index);
    if (widget.embeddedCategory == null) widget.onCategoryChanged?.call(index);
    if (_loaded.add(_category)) _controller.open();
    final targetCategory = _category;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _category == targetCategory) {
        _lastScrollPixels =
            _hasAttachedScroll ? _scroll.position.pixels : null;
      }
      _jumpingProgrammatically = false;
    });
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted && _generation != widget.sessionGeneration()) {
      await _refresh();
    }
  }

  WeiboPost? _referencePost(MessageEntry entry) =>
      widget.kind == MessageKind.reposts &&
              !(_category as MentionCategory).isComment
          ? entry.post?.retweet
          : entry.post;

  Widget _postPreview(BuildContext context, WeiboPost post) {
    final embed = post.shortLinks.isEmpty ? null : PostEmbedScope.of(context);
    final text = EmojiText(
      '${post.author}：${post.text}',
      observed: post.emojiImages,
      mentions: post.mentionLinks,
      webLinks: post.shortLinks,
      superTopicLinks: post.superTopicLinks,
      onOpenWeb: embed == null ? null : (uri) => embed.onOpenWeb(context, uri),
      imageLinkAction: (label, uri) =>
          label == postImageLinkLabel && isPostImageLink(uri)
              ? () => unawaited(openInlineImageLink(context, uri))
              : null,
      mentionOffset: post.author.length + 1,
      linkOffset: post.author.length + 1,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
    );
    if (!widget.embedded) {
      return Padding(padding: const EdgeInsets.only(top: 8), child: text);
    }
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(children: [
        if (post.images.firstOrNull case final image?) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: CachedImage(
              image.thumbnailUrl,
              width: 44,
              height: 44,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(child: text),
      ]),
    );
  }

  void _openNotification(MessageEntry entry) {
    final post = entry.post;
    if (post == null) return;
    final isComment = widget.kind == MessageKind.comments ||
        (_category is MentionCategory &&
            (_category as MentionCategory).isComment);
    final original =
        widget.kind == MessageKind.reposts && !isComment ? post.retweet : null;
    final id = entry.targetEntryId;
    final api = PostDetailApi(getJson: widget.api.getJson);
    final rootId = isComment ? entry.threadRootCommentId : null;
    if (rootId != null && id != null) {
      _open(PostDetailPage(
        initial: post,
        api: api,
        focusParentCommentId: rootId,
        focusCommentId: id,
        focusParent: entry.replyId == rootId &&
                (entry.reply.isNotEmpty ||
                    entry.replyAuthor != null ||
                    entry.replyAuthorUid != null)
            ? DetailEntry(
                id: rootId,
                author: entry.replyAuthor ?? '',
                uid: entry.replyAuthorUid,
                avatar: entry.replyAuthorAvatar,
                text: entry.reply,
                mentionLinks: entry.replyMentionLinks,
                emojiImages: entry.emojiImages,
              )
            : null,
      ));
      return;
    }
    final target = id != null && (isComment || original != null)
        ? DetailNotificationTarget(
            tab: isComment ? DetailTab.comments : DetailTab.reposts,
            entry: DetailEntry(
              id: id,
              author: entry.author,
              identity: entry.identity,
              uid: entry.uid,
              text: entry.systemText ? '' : entry.text,
              avatar: entry.avatar,
              time: entry.time,
              emojiImages: entry.emojiImages,
              mentionLinks: entry.mentionLinks,
              images: entry.images,
              post: original == null ? null : post,
            ),
          )
        : null;
    _open(PostDetailPage(
      initial: target != null && original != null ? original : post,
      api: api,
      notificationTarget: target,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final filters =
        widget.embeddedCategory != null || widget.kind == MessageKind.likes
            ? null
            : NotificationCategorySelector(
                kind: widget.kind,
                selected: _selected,
                onChanged: _select,
              );
    VoidCallback? senderTap(MessageEntry entry) {
      final uid = entry.uid;
      if (uid == null) return null;
      return () => _open(ProfilePage(
            uid: uid,
            getJson: widget.api.getJson,
            initialName: entry.author,
            initialAvatar: entry.avatar,
          ));
    }

    final list = AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          if (_supportsReadingMemory) {
            _readingViewport.retain(_itemViewportIds(_category));
          }
          return Stack(
            children: [
              AutoPagination(
                  key: ValueKey((_category, _generation)),
                  enabled: !_controller.loading &&
                      _controller.hasMore &&
                      _controller.error == null &&
                      _controller.attempted,
                  progress: (_controller.items.length, _controller.nextCursor),
                  onLoadMore: _controller.more,
                  child: AppRefreshIndicator(
                      onRefresh: _refresh,
                      child: NotificationListener<ScrollNotification>(
                          onNotification: _onScroll,
                          child: ListView(
                              key: PageStorageKey(
                                  (widget.cacheUid, widget.kind, _category)),
                              controller: _scroll,
                              physics: const AlwaysScrollableScrollPhysics(),
                              children: [
                                for (final entry in _controller.items)
                                  (() {
                                    final row = FilteredContent(
                                        key: ValueKey((_category, entry.id)),
                                        identity: 'notification:${entry.id}',
                                        match: (filters) =>
                                            filters.matchAccount(entry.uid) ??
                                            filters.matchText(
                                                '${entry.text}\n${entry.reply}') ??
                                            (entry.post == null
                                                ? null
                                                : filters.match(entry.post!,
                                                    includeOfficial: false)),
                                        child: MessageListRow(
                                          avatar: GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onTap: senderTap(entry),
                                              child: CachedAvatar(
                                                  url: entry.avatar,
                                                  child: entry.avatar == null
                                                      ? const Icon(
                                                          Icons.person_outline)
                                                      : null)),
                                          title: GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onTap: senderTap(entry),
                                              child: UserName(
                                                  name: entry.author,
                                                  identity: entry.identity)),
                                          body: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                if (!widget.embedded &&
                                                    entry.time.isNotEmpty)
                                                  UiText(
                                                      formatWeiboTime(
                                                          entry.time),
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .bodySmall),
                                                const SizedBox(height: 8),
                                                Builder(builder: (linkContext) {
                                                  final scope = !entry.systemText &&
                                                          entry.webLinks
                                                              .isNotEmpty
                                                      ? PostEmbedScope.of(
                                                          linkContext)
                                                      : null;
                                                  return EmojiText(
                                                      entry.systemText
                                                          ? ui(context,
                                                              entry.text)
                                                          : entry.text,
                                                      observed:
                                                          entry.emojiImages,
                                                      mentions:
                                                          entry.mentionLinks,
                                                      webLinks: entry.systemText
                                                          ? const {}
                                                          : entry.webLinks,
                                                      onOpenWeb: scope == null
                                                          ? null
                                                          : (uri) =>
                                                              scope.onOpenWeb(
                                                                  linkContext,
                                                                  uri),
                                                      imageLinkAction: (label,
                                                              uri) =>
                                                          label == postImageLinkLabel &&
                                                                  isPostImageLink(
                                                                      uri)
                                                              ? () => unawaited(
                                                                  openInlineImageLink(
                                                                      linkContext,
                                                                      uri))
                                                              : null);
                                                }),
                                                if (entry.reply.isNotEmpty)
                                                  EmojiText(
                                                      ui(context, Copy.reply0, [
                                                        entry.replyAuthor ==
                                                                null
                                                            ? entry.reply
                                                            : '${entry.replyAuthor}\n${entry.reply}'
                                                      ]),
                                                      observed:
                                                          entry.emojiImages,
                                                      mentions: entry
                                                          .replyMentionLinks,
                                                      mentionOffset: ui(
                                                          context,
                                                          Copy.reply0, [
                                                        entry.replyAuthor ==
                                                                null
                                                            ? entry.reply
                                                            : '${entry.replyAuthor}\n${entry.reply}'
                                                      ]).lastIndexOf(
                                                          entry.reply)),
                                                if (entry.images.isNotEmpty)
                                                  CommentImages(
                                                      images: entry.images),
                                                if (_referencePost(entry)
                                                    case final post?)
                                                  _postPreview(context, post),
                                                if (entry.deleted ||
                                                    entry.postDeleted)
                                                  const DeletedMessageLabel()
                                                else if (entry.post == null &&
                                                    widget.kind !=
                                                        MessageKind.likes)
                                                  const UiText(Copy
                                                      .originalPostUnavailable),
                                                if (widget.embedded &&
                                                    entry.time.isNotEmpty)
                                                  UiText(
                                                      formatWeiboTime(
                                                          entry.time),
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .bodySmall),
                                              ]),
                                          onTap: entry.post == null ||
                                                  entry.deleted ||
                                                  entry.postDeleted
                                              ? null
                                              : () => _openNotification(entry),
                                        ));
                                    return _supportsReadingMemory
                                        ? _readingViewport.item(
                                            _entryViewportId(
                                                _category, entry.id),
                                            row,
                                          )
                                        : row;
                                  })(),
                                PaginationFooter(
                                  loading: _controller.loading,
                                  hasMore: _controller.hasMore,
                                  error: _controller.error,
                                  onLoadMore: _controller.more,
                                  onRetry: _controller.retry,
                                  endLabel: _controller.items.isEmpty
                                      ? Copy.noNotificationsYet
                                      : Copy.youReAllCaughtUp,
                                  actions: [
                                    if (widget.allowRelogin &&
                                        _controller.needsSession)
                                      TextButton(
                                          onPressed: _login,
                                          child:
                                              const UiText(Copy.logInToWeibo))
                                  ],
                                ),
                              ])))),
              Builder(builder: _readingOverlay),
            ],
          );
        });
    if (widget.embedded) {
      return Column(children: [
        if (filters != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: Align(
                alignment: AlignmentDirectional.centerEnd, child: filters),
          ),
        Expanded(child: list),
      ]);
    }
    return StatusBarScrollToTop(
      controller: () => _scroll,
      child: Scaffold(
        appBar: AppBar(
          title:
              UiText(widget.mentionsOnly ? Copy.mentions : widget.kind.label),
          actions: [
            if (filters != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: Center(
                    child: SizedBox(
                        width: 130,
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: filters,
                        ))),
              ),
          ],
        ),
        body: list,
      ),
    );
  }
}
