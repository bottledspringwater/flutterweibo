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
import '../l10n/app_localizations.dart';
import '../reading/media_cache.dart';
import '../reading/reading_store.dart';
import '../ui/app_ui.dart';
import 'post_share_poster.dart';
import 'post_share_widgets.dart';

export 'post_share_widgets.dart'
    show
        PostShareBottomBar,
        PostShareExportAction,
        PostShareOptionsSheet,
        PostSharePreviewCanvas;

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

class _PostSharePageState extends State<PostSharePage> {
  static const _fallbackLocale = Locale('zh');
  static const _requestTimeout = Duration(seconds: 6);
  static const _closeIcon = Icon(Icons.close);
  static const _moreIcon = Icon(Icons.more_horiz);
  static const _actionsTrailingGap = SizedBox(width: 4);

  final _boundary = GlobalKey();
  final _canvas = GlobalKey();
  final _shareButton = GlobalKey();
  late final _session = widget.session ?? PosterSession(widget.store);
  late WeiboPost _post = widget.initial;
  final _options =
      ValueNotifier<PosterOptions>(PosterOptionsSettings.current);
  final _multiImage = ValueNotifier<bool>(false);
  var _ratio = posterBasePixelRatio;
  ModalRoute<void>? _route;
  Future<void>? _refresh;
  WeiboPost? _deferredPost;
  PostShareExportAction? _exporting;
  bool _capturing = false;
  late List<DetailEntry> _hotComments =
      _nonEmptyComments(widget.initialHotComments);
  List<DetailEntry> _capturedComments = const [];
  Future<void>? _hotCommentsRequest;
  String? _hotCommentsNotice;
  bool _autoLoadedHotComments = false;
  bool _closing = false;

  static List<DetailEntry> _nonEmptyComments(List<DetailEntry> entries) {
    if (entries.isEmpty) return const [];
    return [
      for (final entry in entries)
        if (entry.text.trim().isNotEmpty) entry,
    ];
  }

  bool get _active =>
      mounted && !_closing && _session.isCurrent && (_route?.isActive ?? true);

  AppLocalizations get _strings =>
      AppLocalizations.of(context) ?? lookupAppLocalizations(_fallbackLocale);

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
    if (!_autoLoadedHotComments &&
        _options.value.includeHotComments &&
        _hotComments.isEmpty &&
        widget.getJson != null) {
      _autoLoadedHotComments = true;
      _loadHotComments(silent: true);
    }
  }

  @override
  void dispose() {
    _session.store?.owner.removeListener(_ownerChanged);
    _options.dispose();
    _multiImage.dispose();
    super.dispose();
  }

  void _ownerChanged() {
    if (mounted && !_session.isCurrent) {
      setState(() => _exporting = null);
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
          final supplemented = supplementSharePost(current, cached);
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
      _showPost(supplementSharePost(detail.post, _deferredPost ?? _post));
    } catch (_) {
      // Leave the current poster usable if the detail request fails.
    }
    if (_active && _incomplete(_deferredPost ?? _post) > 0) await cache;
  }

  void _updateOption({
    PosterBackground? background,
    bool? stackImages,
    bool? showImages,
    bool? showCounts,
    bool? showQr,
    bool? includeHotComments,
  }) {
    if (!_active) return;
    final current = _options.value;
    final updated = (
      background: background ?? current.background,
      stackImages: stackImages ?? current.stackImages,
      showImages: showImages ?? current.showImages,
      showCounts: showCounts ?? current.showCounts,
      showQr: showQr ?? current.showQr,
      includeHotComments: includeHotComments ?? current.includeHotComments,
    );
    _options.value = updated;
    unawaited(PosterOptionsSettings.save(updated).catchError((Object _) {}));
    if (includeHotComments == true) _loadHotComments();
    if (includeHotComments == false) _hotCommentsNotice = null;
  }

  Future<void> _showOptions() async {
    await showAppBottomSheet<void>(
      context,
      builder: (_) => PostShareOptionsSheet(
        optionsListenable: _options,
        multiImageListenable: _multiImage,
        strings: _strings,
        onUpdate: _updateOption,
      ),
    );
    if (_hotCommentsNotice case final message? when _active) {
      _hotCommentsNotice = null;
      showAppToast(context, message);
    }
  }

  void _loadHotComments({bool silent = false}) {
    if (_hotComments.isNotEmpty || _hotCommentsRequest != null) return;
    _hotCommentsRequest = _fetchHotComments(silent: silent).whenComplete(() {
      _hotCommentsRequest = null;
    });
  }

  Future<void> _fetchHotComments({bool silent = false}) async {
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
        final comments = _nonEmptyComments(result.entries);
        if (comments.isNotEmpty) {
          setState(() => _hotComments = comments);
          return;
        }
      }
      if (_active && !silent) message = _strings.posterHotCommentsEmpty;
    } catch (error) {
      if (_active) {
        debugPrint('Post poster hot comments failed: ${error.runtimeType}');
        if (!silent) message = _strings.posterHotCommentsFailed;
      }
    }
    if (message == null || !_options.value.includeHotComments) return;
    if (_route?.isCurrent == false) {
      _hotCommentsNotice = message;
    } else {
      showAppToast(context, message);
    }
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

  Future<void> _export(PostShareExportAction action) async {
    if (!_active || _exporting != null) return;
    final anchor = _shareButton.currentContext?.findRenderObject();
    final origin = anchor is RenderBox && anchor.hasSize
        ? anchor.localToGlobal(Offset.zero) & anchor.size
        : null;
    setState(() => _exporting = action);
    Directory? temporary;
    try {
      // Let the same detail request finish when the user taps immediately.
      await _refresh?.timeout(_requestTimeout, onTimeout: () {});
      _ensureActive();
      // Hot comments requested from the options sheet may still be loading.
      if (_options.value.includeHotComments) {
        await _hotCommentsRequest?.timeout(_requestTimeout, onTimeout: () {});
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
        if (!mounted) return;
        image = await renderOpaquePosterImage(
          boundary,
          pixelRatio: ratio,
          backgroundColor: resolvePosterBackground(
                  _options.value, Theme.of(context).brightness)
              .color,
        );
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
        case PostShareExportAction.save:
          await MediaSaver(store: _session.store, isActive: () => _active)
              .publishLocalPng(file);
          if (_active) {
            unawaited(AppHaptics.medium(context));
            showAppToast(context, _strings.posterSaved,
                tone: AppToastTone.success);
          }
        case PostShareExportAction.share:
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
        showAppToast(
          context,
          action == PostShareExportAction.save
              ? _strings.mediaSaveFailed
              : _strings.posterShareFailed,
          tone: AppToastTone.error,
        );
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
        appBar: AppPageBar(
          leading: IconButton(
            tooltip: strings.posterClose,
            icon: _closeIcon,
            onPressed: () => Navigator.maybePop(context),
          ),
          title:
              Text(strings.shareLongImage, style: theme.textTheme.titleMedium),
          actions: [
            IconButton(
              tooltip: strings.moreOptions,
              icon: _moreIcon,
              onPressed: current && _exporting == null ? _showOptions : null,
            ),
            _actionsTrailingGap,
          ],
        ),
        body: current
            ? PostSharePreviewCanvas(
                boundaryKey: _boundary,
                canvasKey: _canvas,
                post: _post,
                options: _options,
                hotComments: _capturing ? _capturedComments : _hotComments,
                exportPixelRatio: _ratio,
                store: _session.store,
                isActive: () => _active,
              )
            : null,
        bottomNavigationBar: PostShareBottomBar(
          shareButtonKey: _shareButton,
          enabled: current && _exporting == null,
          exporting: _exporting,
          saveLabel: strings.posterSave,
          shareLabel: strings.share,
          onSave: () => _export(PostShareExportAction.save),
          onShare: () => _export(PostShareExportAction.share),
        ),
      ),
    );
  }
}
