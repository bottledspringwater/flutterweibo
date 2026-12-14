import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../detail/post_detail_api.dart';
import '../feed/feed_data.dart';
import '../feed/media_saver.dart';
import '../feed/post_snapshot.dart';
import '../l10n/app_localizations.dart';
import '../reading/media_cache.dart';
import '../reading/reading_store.dart';
import '../ui/app_ui.dart';
import 'post_share_poster.dart';

typedef PosterGetJson = Future<Map<String, dynamic>> Function(Uri);

class PosterSession {
  PosterSession(this.store, [this._sessionGeneration])
      : owner = store?.owner.value,
        _storeGeneration = store?.generation,
        _generation = _sessionGeneration?.call();

  final ReadingStore? store;
  final String? owner;
  final int? Function()? _sessionGeneration;
  final int? _storeGeneration, _generation;

  bool get isCurrent =>
      _sessionGeneration?.call() == _generation &&
      store?.owner.value == owner &&
      store?.generation == _storeGeneration &&
      (owner == null || store!.isCurrent(owner!, _storeGeneration!));
}

class PostSharePage extends StatefulWidget {
  const PostSharePage({
    super.key,
    required this.initial,
    this.getJson,
    this.initialHotComments = const [],
    this.session,
    this.store,
    this.systemShare,
    this.directory,
  });

  final WeiboPost initial;
  final PosterGetJson? getJson;
  final List<DetailEntry> initialHotComments;
  final PosterSession? session;
  final ReadingStore? store;
  final Future<ShareResult> Function(ShareParams)? systemShare;
  final Future<Directory> Function()? directory;

  @override
  State<PostSharePage> createState() => _PostSharePageState();
}

enum _ExportAction { save, share }

class _PostSharePageState extends State<PostSharePage> {
  final _boundary = GlobalKey();
  final _canvas = GlobalKey();
  final _shareButton = GlobalKey();
  late final _session = widget.session ?? PosterSession(widget.store);
  late WeiboPost _post = widget.initial;
  final _options = ValueNotifier<PosterOptions>(defaultPosterOptions);
  final _multiImage = ValueNotifier<bool>(false);
  var _ratio = posterBasePixelRatio;
  ModalRoute<void>? _route;
  Future<void>? _refresh;
  WeiboPost? _deferredPost;
  _ExportAction? _exporting;
  bool _capturing = false;
  late List<DetailEntry> _hotComments =
      widget.initialHotComments.where(_hasCommentText).toList();
  List<DetailEntry> _capturedComments = const [];
  Future<void>? _hotCommentsRequest;
  String? _hotCommentsNotice;

  static bool _hasCommentText(DetailEntry entry) =>
      entry.text.trim().isNotEmpty;
  bool _closing = false;
  String? _notice;
  Timer? _noticeTimer;

  bool get _active =>
      mounted && !_closing && _session.isCurrent && (_route?.isActive ?? true);

  AppLocalizations get _strings =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('zh'));

  bool _hasMultipleImages(WeiboPost post) =>
      post.images.length > 1 || (post.retweet?.images.length ?? 0) > 1;

  @override
  void initState() {
    super.initState();
    _multiImage.value = _hasMultipleImages(_post);
    _session.store?.owner.addListener(_ownerChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of<void>(context);
    _refresh ??= _completePost();
  }

  @override
  void dispose() {
    _session.store?.owner.removeListener(_ownerChanged);
    _noticeTimer?.cancel();
    _options.dispose();
    _multiImage.dispose();
    super.dispose();
  }

  void _ownerChanged() {
    if (mounted && !_session.isCurrent) {
      _noticeTimer?.cancel();
      setState(() {
        _exporting = null;
        _notice = null;
      });
    }
  }

  void _ensureActive() {
    if (!_active) throw const MediaCacheCancelled();
  }

  void _showPost(WeiboPost post) {
    if (!_active) return;
    if (_capturing) {
      _deferredPost = post;
      return;
    }
    setState(() => _post = post);
    _multiImage.value = _hasMultipleImages(post);
  }

  int _incomplete(WeiboPost post) =>
      (post.isLongText ? 2 : 0) + (post.retweet?.isLongText == true ? 1 : 0);

  Future<void> _completePost() async {
    final getJson = widget.getJson;
    if (getJson == null) return;
    final store = _session.store;
    final owner = _session.owner;
    // Run the cache lookup alongside the fetch so startup is never blocked by
    // disk. A cache hit can fill in truncated text while the network is slow.
    Future<void>? cache;
    if (store != null && owner != null && _incomplete(_post) > 0) {
      cache = () async {
        try {
          final history = await store.history(owner);
          if (!_active) return;
          final current = _deferredPost ?? _post;
          final cached =
              history.where((post) => post.id == current.id).firstOrNull;
          if (cached == null || _incomplete(current) == 0) return;
          final supplemented = _supplement(current, cached);
          if (_incomplete(supplemented) < _incomplete(current)) {
            _showPost(supplemented);
          }
        } catch (_) {
          // The initial post can still be previewed when storage is unavailable.
        }
      }();
    }
    try {
      final detail = await PostDetailApi(getJson: (uri) async {
        _ensureActive();
        final result = await getJson(uri);
        _ensureActive();
        return result;
      }).fetchPost(widget.initial.id, initial: _deferredPost ?? _post);
      if (!_active) return;
      _showPost(_supplement(detail.post, _deferredPost ?? _post));
    } catch (_) {
      // Leave the current poster usable if the detail request fails.
    }
    if (_active && _incomplete(_deferredPost ?? _post) > 0) await cache;
  }

  WeiboPost _supplement(WeiboPost detail, WeiboPost existing) {
    if (detail.id != existing.id ||
        (detail.authorUid != null &&
            existing.authorUid != null &&
            detail.authorUid != existing.authorUid)) {
      return detail;
    }
    final text = (!existing.isLongText && detail.isLongText) ||
            (detail.text.isEmpty && existing.text.isNotEmpty)
        ? existing
        : detail;
    final media = reconcilePostMedia(detail, existing);
    final quoted = media.retweet;
    final previousQuote = existing.retweet;
    return WeiboPost(
      id: detail.id,
      author: detail.authorUid == null && existing.author.isNotEmpty
          ? existing.author
          : detail.author,
      authorUid: detail.authorUid ?? existing.authorUid,
      identity: detail.identity.supplementFrom(existing.identity),
      avatarUrl: detail.avatarUrl ?? existing.avatarUrl,
      text: text.text,
      isLongText: text.isLongText,
      mentionLinks: text.mentionLinks,
      shortLinks: text.shortLinks,
      emojiImages: {...existing.emojiImages, ...detail.emojiImages},
      superTopicLinks: text.superTopicLinks,
      rawTime: detail.rawTime.isEmpty ? existing.rawTime : detail.rawTime,
      createdAt: detail.createdAt ?? existing.createdAt,
      source: detail.source.isEmpty ? existing.source : detail.source,
      region: detail.region.isEmpty ? existing.region : detail.region,
      mediaItems: media.mediaItems,
      hasStructuredMedia: media.hasStructuredMedia,
      retweet: switch ((quoted, previousQuote)) {
        (final current?, final previous?) => _supplement(current, previous),
        _ => quoted ?? previousQuote,
      },
      reposts: detail.reposts,
      comments: detail.comments,
      likes: detail.likes,
    );
  }

  Future<void> _showOptions() async {
    await showAppBottomSheet<void>(
      context,
      builder: (context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: ValueListenableBuilder<PosterOptions>(
          valueListenable: _options,
          builder: (context, options, _) => ValueListenableBuilder<bool>(
            valueListenable: _multiImage,
            builder: (context, multiImage, _) =>
                _optionsPanel(context, options, multiImage),
          ),
        ),
      ),
    );
    if (_hotCommentsNotice case final message? when _active) {
      _hotCommentsNotice = null;
      showAppToast(context, message);
    }
  }

  void _loadHotComments() {
    if (_hotComments.isNotEmpty || _hotCommentsRequest != null) return;
    _hotCommentsRequest = _fetchHotComments().whenComplete(() {
      _hotCommentsRequest = null;
    });
  }

  Future<void> _fetchHotComments() async {
    final getJson = widget.getJson;
    String? message;
    try {
      if (getJson != null) {
        _ensureActive();
        final result = await PostDetailApi(getJson: getJson).fetchEntries(
          widget.initial.id,
          DetailTab.comments,
          order: DetailOrder.hot,
        );
        if (!_active) return;
        final comments = result.entries.where(_hasCommentText).toList();
        if (comments.isNotEmpty) {
          setState(() => _hotComments = comments);
          return;
        }
      }
      if (_active) message = _strings.posterHotCommentsEmpty;
    } catch (error) {
      if (_active) {
        debugPrint('Post poster hot comments failed: ${error.runtimeType}');
        message = _strings.posterHotCommentsFailed;
      }
    }
    if (message == null || !_options.value.includeHotComments) return;
    if (_route?.isCurrent == false) {
      _hotCommentsNotice = message;
    } else {
      showAppToast(context, message);
    }
  }

  PosterBackground _defaultBackground(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? PosterBackground.dark
          : PosterBackground.white;

  Widget _optionsPanel(
      BuildContext context, PosterOptions options, bool multiImage) {
    final strings = _strings;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final background = options.background ?? _defaultBackground(context);
    void update({
      PosterBackground? background,
      bool? stackImages,
      bool? showImages,
      bool? showCounts,
      bool? showQr,
      bool? includeHotComments,
    }) {
      if (!_active) return;
      final current = _options.value;
      _options.value = (
        background: background ?? current.background,
        stackImages: stackImages ?? current.stackImages,
        showImages: showImages ?? current.showImages,
        showCounts: showCounts ?? current.showCounts,
        showQr: showQr ?? current.showQr,
        includeHotComments: includeHotComments ?? current.includeHotComments,
      );
      setState(() {});
      if (includeHotComments == true) _loadHotComments();
      if (includeHotComments == false) _hotCommentsNotice = null;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child:
              Text(strings.posterBackground, style: theme.textTheme.titleSmall),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              for (final choice in PosterBackground.values)
                IconButton(
                  tooltip: choice.label(strings),
                  isSelected: choice == background,
                  style: IconButton.styleFrom(
                    backgroundColor: choice.color,
                    foregroundColor: choice == PosterBackground.dark
                        ? Colors.white
                        : const Color(0xff25262b),
                    side: BorderSide(
                      color: choice == background
                          ? scheme.primary
                          : scheme.outlineVariant,
                      width: choice == background ? 2 : 1,
                    ),
                  ),
                  onPressed: () {
                    unawaited(AppHaptics.selection(context));
                    update(background: choice);
                  },
                  icon: const SizedBox(width: 20, height: 20),
                  selectedIcon: const Icon(Icons.check, size: 20),
                ),
            ],
          ),
        ),
        AppSection(children: [
          AppSwitchRow(
            title: strings.posterStackImages,
            value: options.showImages && multiImage && options.stackImages,
            onChanged: options.showImages && multiImage
                ? (value) => update(stackImages: value)
                : null,
          ),
          AppSwitchRow(
            title: strings.posterShowImages,
            value: options.showImages,
            onChanged: (value) => update(showImages: value),
          ),
          AppSwitchRow(
            title: strings.posterCounts,
            value: options.showCounts,
            onChanged: (value) => update(showCounts: value),
          ),
          AppSwitchRow(
            title: strings.posterIncludeHotComments,
            value: options.includeHotComments,
            onChanged: (value) => update(includeHotComments: value),
          ),
          AppSwitchRow(
            title: strings.posterQr,
            value: options.showQr,
            onChanged: (value) => update(showQr: value),
          ),
        ]),
      ],
    );
  }

  Future<RenderRepaintBoundary> _paintedCanvas() async {
    await WidgetsBinding.instance.endOfFrame;
    _ensureActive();
    await PostSharePoster.preload(_canvas.currentContext!);
    _ensureActive();
    await WidgetsBinding.instance.endOfFrame;
    _ensureActive();
    return _boundary.currentContext!.findRenderObject()!
        as RenderRepaintBoundary;
  }

  Future<void> _export(_ExportAction action) async {
    if (!_active || _exporting != null) return;
    final anchor = _shareButton.currentContext?.findRenderObject();
    final origin = anchor is RenderBox && anchor.hasSize
        ? anchor.localToGlobal(Offset.zero) & anchor.size
        : null;
    setState(() {
      _exporting = action;
      _notice = null;
    });
    _noticeTimer?.cancel();
    Directory? temporary;
    try {
      // Let the same detail request finish when the user taps immediately.
      await _refresh?.timeout(const Duration(seconds: 6), onTimeout: () {});
      _ensureActive();
      // Hot comments requested from the options sheet may still be loading.
      if (_options.value.includeHotComments) {
        await _hotCommentsRequest
            ?.timeout(const Duration(seconds: 6), onTimeout: () {});
        _ensureActive();
      }
      _capturedComments = _hotComments;
      _capturing = true;
      var boundary = await _paintedCanvas();
      final target = posterPixelRatioFor(boundary.size.height);
      if (target != _ratio) {
        setState(() => _ratio = target);
        boundary = await _paintedCanvas();
      }
      final ratio = posterPixelRatioFor(boundary.size.height);
      if (boundary.size.height * ratio > posterMaxPixelHeight) {
        throw const FeedException('Poster exceeds the maximum export height');
      }
      final ui.Image image;
      try {
        image = await boundary.toImage(pixelRatio: ratio);
      } on FeedException {
        rethrow;
      } catch (_) {
        throw const FeedException('Poster could not be rendered at this size');
      }
      final ByteData? png;
      try {
        _ensureActive();
        png = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      _ensureActive();
      if (png == null) throw StateError('Poster PNG encoding failed');
      final root = await (widget.directory ?? getTemporaryDirectory)();
      _ensureActive();
      temporary = await root.createTemp('weibo-poster-');
      _ensureActive();
      final file = File('${temporary.path}/weibo-${widget.initial.id}.png');
      await file.writeAsBytes(
        png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
        flush: true,
      );
      _ensureActive();
      switch (action) {
        case _ExportAction.save:
          await MediaSaver(store: _session.store, isActive: () => _active)
              .publishLocalPng(file);
          if (_active) {
            unawaited(AppHaptics.medium(context));
            _notify(_strings.posterSaved);
          }
        case _ExportAction.share:
          await (widget.systemShare ?? SharePlus.instance.share)(ShareParams(
            files: [XFile(file.path, mimeType: 'image/png')],
            sharePositionOrigin: origin,
          ));
      }
    } on MediaCacheCancelled {
      // The page or account changed while preparing the file.
    } catch (error) {
      if (_active) {
        debugPrint('Post poster export failed: ${error.runtimeType}');
        _notify(action == _ExportAction.save
            ? _strings.mediaSaveFailed
            : _strings.posterShareFailed);
      }
    } finally {
      try {
        await temporary?.delete(recursive: true);
      } on FileSystemException {
        // The temporary folder can be reclaimed by the system.
      }
      _capturing = false;
      // Always clear the busy state, even when the session or route changed
      // mid-export, so a surviving page never stays stuck on "exporting".
      if (mounted) {
        setState(() => _exporting = null);
        if (_active && _deferredPost != null) {
          final post = _deferredPost!;
          _deferredPost = null;
          _showPost(post);
        }
      }
    }
  }

  void _notify(String message) {
    _noticeTimer?.cancel();
    setState(() => _notice = message);
    _noticeTimer = Timer(const Duration(seconds: 2), () {
      if (_active) setState(() => _notice = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = _strings;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final current = _session.isCurrent;
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _closing = true;
      },
      child: Scaffold(
        backgroundColor: scheme.surface,
        appBar: AppBar(
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
          backgroundColor: scheme.surface,
          centerTitle: true,
          leading: IconButton(
            tooltip: strings.posterClose,
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.maybePop(context),
          ),
          title:
              Text(strings.shareLongImage, style: theme.textTheme.titleMedium),
          actions: [
            IconButton(
              tooltip: strings.moreOptions,
              icon: const Icon(Icons.more_horiz),
              onPressed: current && _exporting == null ? _showOptions : null,
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: current
            ? LayoutBuilder(builder: (context, constraints) {
                final available = (constraints.maxWidth - 24).clamp(1.0, 510.0);
                return Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    ColoredBox(
                      color: scheme.surfaceContainerLow,
                      child: SizedBox.expand(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Center(
                            child: SizedBox(
                              width: available,
                              child: FittedBox(
                                fit: BoxFit.fitWidth,
                                alignment: Alignment.topCenter,
                                child: RepaintBoundary(
                                  key: _boundary,
                                  child: PostSharePoster(
                                    key: _canvas,
                                    post: _post,
                                    options: _options.value,
                                    hotComments: _capturing
                                        ? _capturedComments
                                        : _hotComments,
                                    exportPixelRatio: _ratio,
                                    store: _session.store,
                                    isActive: () => _active,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_notice case final message?)
                      Positioned(
                        bottom: 16,
                        left: 16,
                        right: 16,
                        child: Center(
                          child: Semantics(
                            liveRegion: true,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: scheme.inverseSurface,
                                borderRadius: BorderRadius.circular(32),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 8),
                                child: Text(
                                  message,
                                  textAlign: TextAlign.center,
                                  style:
                                      TextStyle(color: scheme.onInverseSurface),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              })
            : null,
        bottomNavigationBar: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        Theme.of(context).colorScheme.surfaceContainerHighest,
                    foregroundColor: Theme.of(context).colorScheme.onSurface,
                  ),
                  onPressed: current && _exporting == null
                      ? () => _export(_ExportAction.save)
                      : null,
                  child: _actionLabel(_ExportAction.save, strings.posterSave),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  key: _shareButton,
                  onPressed: current && _exporting == null
                      ? () => _export(_ExportAction.share)
                      : null,
                  child: _actionLabel(_ExportAction.share, strings.share),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionLabel(_ExportAction action, String label) =>
      _exporting == action
          ? SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                  strokeWidth: 2, semanticsLabel: label),
            )
          : Text(label, textAlign: TextAlign.center);
}
