import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../feed/feed_list.dart' show ReadingFeedButton;
import '../navigation/glass_bottom_navigation.dart';
import '../reading/reading_position.dart';
import '../reading/return_to_reading_controller.dart';
import '../session/app_mutation_bus.dart';
import '../ui/app_theme_data.dart' show appInputRadius;
import '../ui/app_ui.dart';
import '../l10n/app_localizations.dart';
import '../navigation/home_board_navigation.dart';
import '../navigation/tab_swipe_pages.dart';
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
    this.onDoubleTapSelected,
    required this.onCategoryChanged,
    required this.labelBuilder,
    this.selectedTabKey,
    this.markAllReadAction,
    this.markingAllRead = false,
    this.page,
  });

  final MessageKind? selected;
  final bool hasChats;
  final int category;
  final ValueChanged<MessageKind?> onSelected;
  final VoidCallback? onDoubleTapSelected;
  final ValueChanged<int> onCategoryChanged;
  final Widget Function(MessageKind?, Widget) labelBuilder;
  final GlobalKey? selectedTabKey;
  final Widget? markAllReadAction;
  final bool markingAllRead;
  final ValueListenable<double?>? page;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    return LayoutBuilder(builder: (context, constraints) {
      final kind = selected;
      final width = constraints.maxWidth;
      final narrow = width <= 400;
      final hasMarkAction = markAllReadAction != null || markingAllRead;
      final showCategory = kind != null && kind != MessageKind.likes;
      return HomeStyleTopBar(
        tabs: HomeStyleTabs<MessageKind?>(
          id: 'messages',
          compact: narrow,
          selected: kind,
          selectedTabKey: selectedTabKey,
          page: page,
          labels: {
            if (hasChats) null: strings.chatTab,
            MessageKind.reposts: ui(context, Copy.mentions),
            MessageKind.comments: ui(context, Copy.comment),
            MessageKind.likes: ui(context, Copy.likes),
          },
          labelBuilder: labelBuilder,
          onSelected: onSelected,
          onDoubleTapSelected: onDoubleTapSelected,
        ),
        actions: [
          if (showCategory)
            Padding(
              padding: EdgeInsetsDirectional.only(
                end: hasMarkAction ? 0 : (narrow ? 4 : 8),
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: narrow
                      ? (hasMarkAction ? 96 : 112)
                      : (width * .28).clamp(88.0, 128.0),
                ),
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
          if (hasMarkAction)
            Padding(
              padding: EdgeInsetsDirectional.only(end: narrow ? 2 : 4),
              child: _MarkAllReadActionHost(
                action: markAllReadAction,
                busy: markingAllRead,
                compact: narrow,
              ),
            ),
        ],
      );
    });
  }
}

class _MarkAllReadActionHost extends StatefulWidget {
  const _MarkAllReadActionHost({
    required this.action,
    required this.busy,
    required this.compact,
  });

  final Widget? action;
  final bool busy;
  final bool compact;

  @override
  State<_MarkAllReadActionHost> createState() => _MarkAllReadActionHostState();
}

class _MarkAllReadActionHostState extends State<_MarkAllReadActionHost> {
  bool _inFlight = false;

  void _invoke(VoidCallback callback) {
    if (_inFlight) return;
    final Object? result = (callback as dynamic)();
    if (result is Future) {
      setState(() => _inFlight = true);
      unawaited(result.whenComplete(() {
        if (mounted) setState(() => _inFlight = false);
      }));
    }
  }

  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    final iconButton = action is IconButton ? action : null;
    final clearing = widget.busy ||
        _inFlight ||
        (iconButton != null && iconButton.onPressed == null);
    const spinner = SizedBox(
      width: 18,
      height: 18,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
    Widget built;
    if (iconButton != null) {
      final originalOnPressed = iconButton.onPressed;
      built = IconButton(
        key: iconButton.key,
        tooltip: iconButton.tooltip,
        style: iconButton.style,
        onPressed: clearing || originalOnPressed == null
            ? null
            : () => _invoke(originalOnPressed),
        icon: clearing ? spinner : iconButton.icon,
      );
    } else if (clearing) {
      built = const IconButton(
        onPressed: null,
        icon: spinner,
      );
    } else {
      built = action!;
    }
    if (!widget.compact) return built;
    return IconButtonTheme(
      data: IconButtonThemeData(
        style: IconButton.styleFrom(
          padding: const EdgeInsets.all(6),
          minimumSize: const Size(34, 34),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
        ),
      ),
      child: built,
    );
  }
}

class MessagesTabPages extends StatelessWidget {
  const MessagesTabPages({
    super.key,
    required this.selected,
    required this.hasChats,
    required this.swipeEnabled,
    required this.onSelected,
    required this.pageBuilder,
    this.pageProgress,
  });

  final MessageKind? selected;
  final bool hasChats, swipeEnabled;
  final ValueChanged<MessageKind?> onSelected;
  final Widget Function(BuildContext, MessageKind?) pageBuilder;
  final ValueNotifier<double?>? pageProgress;

  @override
  Widget build(BuildContext context) => SwipeableTabPages<MessageKind?>(
        key: const ValueKey('messages-tab-pages'),
        tabs: [if (hasChats) null, ...MessageKind.values],
        selected: selected,
        swipeEnabled: swipeEnabled,
        onSelected: onSelected,
        pageBuilder: pageBuilder,
        pageProgress: pageProgress,
      );
}

/// Removes a leading `回复@<replyAuthor>:` prefix already shown in the context card.
({String text, int trimOffset}) visibleNotificationBody(MessageEntry entry) {
  if (entry.systemText || entry.reply.isEmpty) {
    return (text: entry.text, trimOffset: 0);
  }
  final author = entry.replyAuthor?.trim() ?? '';
  if (author.isEmpty) {
    return (text: entry.text, trimOffset: 0);
  }
  final prefix = RegExp(
    '^回复\\s*@${RegExp.escape(author)}\\s*[:：]\\s*',
    caseSensitive: false,
  ).firstMatch(entry.text);
  if (prefix == null) {
    return (text: entry.text, trimOffset: 0);
  }
  final trimmed = entry.text.substring(prefix.end);
  if (trimmed.isEmpty && entry.images.isEmpty) {
    return (text: entry.text, trimOffset: 0);
  }
  return (text: trimmed, trimOffset: prefix.end);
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
      this.onSynced,
      this.scroll,
      this.cache,
      this.cacheUid,
      this.verifyIdentity,
      this.sessionListenable,
      this.isSessionVerified,
      this.allowRelogin = true,
      this.enableReturnToReading = true,
      this.unreadCount = 0,
      this.syncRevision = 0});
  final bool mentionsOnly;
  final bool embedded;
  final int? embeddedCategory;
  final int? initialCategory;
  final ValueChanged<int>? onCategoryChanged;
  final void Function(Enum category)? onSynced;
  final bool allowRelogin;
  final bool enableReturnToReading;
  final int unreadCount;
  final int syncRevision;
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

class _MessagesPageState extends State<MessagesPage>
    with MessageSync<MessagesPage> {
  static const _autoSyncInterval = Duration(seconds: 90);
  // Unread count unchanged since the last sync: back off background re-reads.
  static const _unchangedSyncInterval = Duration(minutes: 5);

  String get _scope =>
      'messages:${widget.cacheUid ?? 'guest'}:${widget.kind.name}:${_category.name}';

  late int _generation = widget.sessionGeneration();
  late int _selected = widget.embeddedCategory ?? widget.initialCategory ?? 0;
  Enum get _category => switch (widget.kind) {
        MessageKind.comments => CommentCategory.values[_selected],
        MessageKind.reposts => MentionCategory.values[_selected],
        MessageKind.likes => CommentCategory.received,
      };
  final _controllers = <Enum, MessagesController>{};
  final _loaded = <Enum>{};
  final _syncedUnread = <Enum, int>{};
  bool _wasVisible = false;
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
  final _categoryReading = <Enum, ReturnToReadingController>{};
  int _readingRevision = 0;
  bool _returning = false, _jumpingProgrammatically = false;

  AppLocalizations _strings(BuildContext context) =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(
          Localizations.maybeLocaleOf(context) ?? const Locale('zh'));

  bool get _supportsReadingMemory =>
      widget.enableReturnToReading && widget.kind == MessageKind.reposts;

  ReturnToReadingController _catState([Enum? category]) =>
      _categoryReading.putIfAbsent(category ?? _category,
          () => ReturnToReadingController(() => setState(() {})));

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

  void _handleScrollToTop() {
    if (!_hasAttachedScroll) return;
    final position = _scroll.position;
    if (_supportsReadingMemory) {
      _catState().beforeJump(position, _captureCurrentReadingPosition);
    }
    _readingRevision++;
    _scroll.jumpTo(position.minScrollExtent);
  }

  void _clearReading() {
    for (final state in _categoryReading.values) {
      state.dispose();
    }
    _categoryReading.clear();
  }

  void _dismissReturnToReading() {
    _catState().dismiss();
  }

  Future<void> _returnToReading() async {
    BottomTabTapGuardScope.maybeOf(context)?.call();
    final category = _category;
    if (!_supportsReadingMemory || _returning) return;
    final state = _catState(category);
    final saved = state.target;
    if (saved == null) return;
    unawaited(AppHaptics.light(context));
    final revision = ++_readingRevision;
    setState(() => _returning = true);
    state.dismiss();
    await _readingViewport.restore(
      saved,
      _scroll,
      _itemViewportIds(category),
      isCurrent: () =>
          mounted && revision == _readingRevision && _category == category,
    );
    if (!mounted) return;
    setState(() => _returning = false);
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth == 0 && notification.metrics.axis == Axis.vertical) {
      if ((notification is ScrollStartNotification &&
              notification.dragDetails != null) ||
          (notification is UserScrollNotification &&
              notification.direction != ScrollDirection.idle)) {
        _readingRevision++;
      }
      if (_supportsReadingMemory && !_returning && !_jumpingProgrammatically) {
        _catState().observe(notification, _captureCurrentReadingPosition);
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
    final returnPos = _supportsReadingMemory ? _catState().target : null;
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
      checkPostDeleted: MessagesApi.knownDeletedPost,
      validationInterval: const Duration(minutes: 3),
      retainOnRefresh: kind == MessageKind.likes,
      load: (page, cursor) async {
        ensureCurrent();
        final bus = AppMutationBus.instance;
        try {
          await widget.verifyIdentity?.call();
          ensureCurrent();
          final result = await api.fetch(kind, page,
              cursor: cursor,
              commentCategory: category is CommentCategory
                  ? category
                  : CommentCategory.received,
              mentionCategory: category is MentionCategory
                  ? category
                  : MentionCategory.posts);
          ensureCurrent();
          bus.recordSuccess(_scope);
          if (page == 1 &&
              _category == category &&
              TickerMode.valuesOf(context).enabled) {
            widget.onSynced?.call(category);
          }
          return result;
        } on FeedException catch (error) {
          if (current() && error.rateLimited) bus.recordRateLimit(_scope);
          rethrow;
        }
      },
    );
  }

  late final _topHandler = _handleScrollToTop;

  @override
  void initState() {
    super.initState();
    registerScrollToTopHandler(_scroll, _topHandler);
    if (widget.cache != null) {
      startMessageSync(() {
        if (AppMutationBus.instance.isBackedOff(_scope)) {
          _syncCategoryIfNeeded();
        } else {
          _sync();
        }
      }, hasFailed: () {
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
    _syncedUnread[_category] = widget.unreadCount;
    if (_loaded.add(_category)) {
      unawaited(_controller.open());
    } else {
      unawaited(_controller.sync());
    }
  }

  void _syncCategoryIfNeeded({bool unreadIncreased = false}) {
    _checkSession();
    final category = _category;
    final controller = _controller;
    if (_loaded.add(category)) {
      _syncedUnread[category] = widget.unreadCount;
      unawaited(controller.open());
      return;
    }
    if (controller.loading || controller.opening) return;
    final syncedUnread = _syncedUnread[category] ?? 0;
    final backedOff = AppMutationBus.instance.isBackedOff(_scope);
    final shouldSync = unreadIncreased ||
        widget.unreadCount > syncedUnread ||
        (!backedOff &&
            (controller.hasRefreshError ||
                controller.isSyncStale(widget.unreadCount == syncedUnread
                    ? _unchangedSyncInterval
                    : _autoSyncInterval)));
    if (!shouldSync) return;
    _syncedUnread[category] = widget.unreadCount;
    unawaited(controller.sync());
  }

  void _recover() {
    _checkSession();
    if (_controller.error != null || !_controller.loadedOnline) _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    final becameVisible = visible && !_wasVisible;
    if (!visible && _wasVisible) _clearReading();
    _wasVisible = visible;
    if (becameVisible) {
      _syncCategoryIfNeeded();
    }
  }

  @override
  void didUpdateWidget(covariant MessagesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scroll != widget.scroll) {
      _clearReading();
      final oldScroll = oldWidget.scroll ?? _ownedScroll;
      if (oldScroll != null) {
        unregisterScrollToTopHandler(oldScroll, _topHandler);
      }
      if (widget.scroll != null) {
        _ownedScroll?.dispose();
        _ownedScroll = null;
      }
      registerScrollToTopHandler(_scroll, _topHandler);
    }
    if (oldWidget.sessionListenable != widget.sessionListenable)
      _watchSession();
    if (oldWidget.enableReturnToReading != widget.enableReturnToReading &&
        !widget.enableReturnToReading) {
      _readingRevision++;
      _clearReading();
    }
    if (widget.unreadCount < oldWidget.unreadCount) {
      if (widget.unreadCount <= 0) {
        _syncedUnread.clear();
      } else {
        _syncedUnread
            .updateAll((_, value) => math.min(value, widget.unreadCount));
      }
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
      if (TickerMode.valuesOf(context).enabled) {
        _syncCategoryIfNeeded();
      }
    } else {
      if (category != null && category != _selected) {
        _select(category);
      }
      if (oldWidget.syncRevision != widget.syncRevision) {
        _sync();
      } else if (widget.unreadCount > oldWidget.unreadCount &&
          TickerMode.valuesOf(context).enabled) {
        _syncCategoryIfNeeded(unreadIncreased: true);
      }
    }
  }

  @override
  void dispose() {
    unregisterScrollToTopHandler(_scroll, _topHandler);
    _clearReading();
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
    _clearReading();
    _loaded.clear();
    _syncedUnread.clear();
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
    setState(_catState().reset);
    _loaded.add(_category);
    _syncedUnread[_category] = widget.unreadCount;
    return _controller.refresh();
  }

  void _select(int index) {
    _checkSession();
    _readingRevision++;
    _categoryReading[_category]?.reset();
    _jumpingProgrammatically = true;
    setState(() => _selected = index);
    if (widget.embeddedCategory == null) widget.onCategoryChanged?.call(index);
    if (_loaded.add(_category)) {
      _syncedUnread[_category] = widget.unreadCount;
      unawaited(_controller.open());
    } else if (TickerMode.valuesOf(context).enabled) {
      _syncCategoryIfNeeded();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _jumpingProgrammatically = false;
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

  Widget? _contextCard(
    BuildContext context,
    MessageEntry entry,
    WeiboPost? post,
  ) {
    final hasReply = entry.reply.isNotEmpty;
    if (!hasReply && post == null) return null;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bodyStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      height: 1.4,
    );
    final isZh = Localizations.maybeLocaleOf(context)?.languageCode == 'zh';
    final colonSep = isZh ? '：' : ': ';
    late final Widget content;
    if (hasReply) {
      final quotedAuthor = entry.replyAuthor?.trim() ?? '';
      late final String quotedLabel;
      late final int quotedOffset;
      if (quotedAuthor.isNotEmpty) {
        quotedLabel = '$quotedAuthor$colonSep${entry.reply}';
        quotedOffset = quotedAuthor.length + colonSep.length;
      } else if (widget.kind == MessageKind.likes) {
        quotedLabel = entry.reply;
        quotedOffset = 0;
      } else {
        quotedLabel = ui(context, Copy.reply0, [entry.reply]);
        quotedOffset = quotedLabel.lastIndexOf(entry.reply);
      }
      content = EmojiText(
        quotedLabel,
        observed: entry.emojiImages,
        mentions: entry.replyMentionLinks,
        mentionOffset: quotedOffset,
        style: bodyStyle,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      );
    } else {
      final target = post!;
      final embed =
          target.shortLinks.isEmpty ? null : PostEmbedScope.of(context);
      final postOffset = target.author.length + colonSep.length;
      final postText = EmojiText(
        '${target.author}$colonSep${target.text}',
        observed: target.emojiImages,
        mentions: target.mentionLinks,
        webLinks: target.shortLinks,
        superTopicLinks: target.superTopicLinks,
        onOpenWeb:
            embed == null ? null : (uri) => embed.onOpenWeb(context, uri),
        imageLinkAction: (label, uri) =>
            label == postImageLinkLabel && isPostImageLink(uri)
                ? () => unawaited(openInlineImageLink(context, uri))
                : null,
        mentionOffset: postOffset,
        linkOffset: postOffset,
        style: bodyStyle,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      );
      content = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (target.images.firstOrNull case final image?) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(appMediaThumbRadius),
              child: CachedImage(
                image.thumbnailUrl,
                width: 44,
                height: 44,
                cacheWidth: 160,
                thumbnail: true,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(child: postText),
        ],
      );
    }
    return Container(
      key: ValueKey('notification-context-card-${entry.id}'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8, bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        border: Border.fromBorderSide(appSurfaceBorder(colors)),
        borderRadius: BorderRadius.circular(appInputRadius),
      ),
      child: content,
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
        focusComment: DetailEntry(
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
        ),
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
                          child: Builder(builder: (context) {
                            final items = _controller.items;
                            return ListView.builder(
                              key: PageStorageKey(
                                  (widget.cacheUid, widget.kind, _category)),
                              controller: _scroll,
                              physics: const AlwaysScrollableScrollPhysics(),
                              itemCount: items.length + 1,
                              itemBuilder: (context, index) {
                                if (index == items.length) {
                                  final needsLogin = widget.allowRelogin &&
                                      _controller.needsSession;
                                  if (needsLogin &&
                                      !_controller.loading &&
                                      _controller.error != null) {
                                    return AppStateView(
                                      title: _controller.error!,
                                      diagnosticTag:
                                          _controller.errorDiagnosticTag,
                                      actions: [
                                        FilledButton(
                                          onPressed: _login,
                                          child:
                                              const UiText(Copy.logInToWeibo),
                                        ),
                                        TextButton(
                                          onPressed: _controller.retry,
                                          child: const UiText(Copy.retry),
                                        ),
                                      ],
                                    );
                                  }
                                  return PaginationFooter(
                                    loading: _controller.loading,
                                    hasMore: _controller.hasMore,
                                    error: _controller.error,
                                    diagnosticTag:
                                        _controller.errorDiagnosticTag,
                                    onLoadMore: _controller.more,
                                    onRetry: _controller.retry,
                                    endLabel: items.isEmpty
                                        ? Copy.noNotificationsYet
                                        : Copy.youReAllCaughtUp,
                                    actions: [
                                      if (needsLogin)
                                        FilledButton(
                                          onPressed: _login,
                                          child:
                                              const UiText(Copy.logInToWeibo),
                                        ),
                                    ],
                                  );
                                }
                                final entry = items[index];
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
                                      body: (() {
                                        final body =
                                            visibleNotificationBody(entry);
                                        final theme = Theme.of(context);
                                        final colors = theme.colorScheme;
                                        final timeStyle =
                                            theme.textTheme.bodySmall?.copyWith(
                                          color: colors.onSurfaceVariant
                                              .withValues(alpha: 0.72),
                                        );
                                        final contextCard = _contextCard(
                                          context,
                                          entry,
                                          _referencePost(entry),
                                        );
                                        return Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              if (!widget.embedded &&
                                                  entry.time.isNotEmpty) ...[
                                                UiText(
                                                    formatWeiboTime(entry.time),
                                                    style: timeStyle),
                                                const SizedBox(height: 6)
                                              ],
                                              if (entry.systemText ||
                                                  body.text.isNotEmpty)
                                                Builder(builder: (linkContext) {
                                                  final scope =
                                                      !entry.systemText &&
                                                              entry.webLinks
                                                                  .isNotEmpty
                                                          ? PostEmbedScope.of(
                                                              linkContext)
                                                          : null;
                                                  return EmojiText(entry.systemText ? ui(context, entry.text) : body.text,
                                                      style: entry.systemText
                                                          ? theme.textTheme.bodySmall?.copyWith(
                                                              color: colors
                                                                  .onSurfaceVariant)
                                                          : theme.textTheme.bodyMedium?.copyWith(
                                                              color: colors
                                                                  .onSurface,
                                                              height: 1.4),
                                                      observed:
                                                          entry.emojiImages,
                                                      mentions:
                                                          entry.mentionLinks,
                                                      webLinks: entry.systemText
                                                          ? const {}
                                                          : entry.webLinks,
                                                      mentionOffset: entry.systemText
                                                          ? 0
                                                          : -body.trimOffset,
                                                      linkOffset: entry.systemText
                                                          ? 0
                                                          : -body.trimOffset,
                                                      onOpenWeb: scope == null
                                                          ? null
                                                          : (uri) => scope.onOpenWeb(
                                                              linkContext, uri),
                                                      imageLinkAction: (label, uri) =>
                                                          label == postImageLinkLabel && isPostImageLink(uri) ? () => unawaited(openInlineImageLink(linkContext, uri)) : null);
                                                }),
                                              if (entry.images.isNotEmpty)
                                                CommentImages(
                                                    padding: EdgeInsets.only(
                                                        top:
                                                            body.text.isNotEmpty
                                                                ? 6
                                                                : 0),
                                                    images: entry.images),
                                              if (contextCard != null)
                                                contextCard,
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
                                                Padding(
                                                  padding: EdgeInsets.only(
                                                    top: contextCard == null
                                                        ? 2
                                                        : 0,
                                                  ),
                                                  child: UiText(
                                                      formatWeiboTime(
                                                          entry.time),
                                                      style: timeStyle),
                                                ),
                                            ]);
                                      })(),
                                      onTap: entry.post == null ||
                                              entry.deleted ||
                                              entry.postDeleted
                                          ? null
                                          : () => _openNotification(entry),
                                    ));
                                return _supportsReadingMemory
                                    ? _readingViewport.item(
                                        _entryViewportId(_category, entry.id),
                                        row,
                                      )
                                    : row;
                              },
                            );
                          })))),
              Builder(builder: _readingOverlay),
            ],
          );
        });
    final narrow = MediaQuery.sizeOf(context).width <= 400;
    if (widget.embedded) {
      return Column(children: [
        if (filters != null)
          Padding(
            padding: EdgeInsetsDirectional.only(end: narrow ? 6 : 12),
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
                padding: EdgeInsetsDirectional.only(end: narrow ? 6 : 12),
                child: Center(
                    child: SizedBox(
                        width: narrow ? 112 : 130,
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
