import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

import '../feed/feed_data.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../profile/profile_page.dart';
import '../reading/reading_position.dart';
import '../reading/return_to_reading_controller.dart';
import '../session/app_mutation_bus.dart';
import '../ui/app_ui.dart';
import '../widgets/status_bar_scroll_to_top.dart';
import 'message_cache.dart';
import 'message_sync.dart';
import 'messages_api.dart';
import 'messages_controller.dart';
import 'notification_category_selector.dart';
import 'page/messages_list_view.dart';
import 'page/notification_detail_page.dart';

export 'page/message_row_body.dart' show visibleNotificationBody;
export 'page/messages_top_bar.dart';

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
    if (oldWidget.sessionListenable != widget.sessionListenable) {
      _watchSession();
    }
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

  void _openProfile(MessageEntry entry) {
    final uid = entry.uid;
    if (uid == null) return;
    _open(ProfilePage(
      uid: uid,
      getJson: widget.api.getJson,
      initialName: entry.author,
      initialAvatar: entry.avatar,
    ));
  }

  void _openNotification(MessageEntry entry) {
    final page = notificationDetailPage(entry,
        kind: widget.kind, category: _category, api: widget.api);
    if (page != null) _open(page);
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
    final list = MessagesNotificationListView(
      controller: _controller,
      scrollController: _scroll,
      cacheUid: widget.cacheUid,
      kind: widget.kind,
      category: _category,
      generation: _generation,
      embedded: widget.embedded,
      allowRelogin: widget.allowRelogin,
      supportsReadingMemory: _supportsReadingMemory,
      readingViewport: _readingViewport,
      strings: _strings(context),
      returnTarget: () => _catState().target,
      returning: _returning,
      itemViewportIds: _itemViewportIds,
      entryViewportId: _entryViewportId,
      onScrollNotification: _onScroll,
      onRefresh: _refresh,
      onLogin: _login,
      onReturnToReading: _returnToReading,
      onDismissReturnToReading: _dismissReturnToReading,
      onOpenProfile: _openProfile,
      onOpenNotification: _openNotification,
    );
    return MessagesPageScaffold(
      embedded: widget.embedded,
      title: widget.mentionsOnly ? Copy.mentions : widget.kind.label,
      filters: filters,
      scrollController: () => _scroll,
      body: list,
    );
  }
}
