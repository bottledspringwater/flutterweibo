import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

import '../detail/post_detail_api.dart';
import '../emoji/emoji_text.dart';
import '../emoji/safe_emoji_text.dart';
import '../feed/feed_data.dart';
import '../feed/live_photo_indicator.dart';
import '../feed/post_videos.dart';
import '../identity/user_name.dart';
import '../l10n/app_localizations.dart';
import '../reading/cached_image.dart';
import '../reading/media_cache.dart';
import '../reading/reading_store.dart';
import '../ui/app_theme_data.dart' show appDividerThickness;

/// Upgrades known Weibo CDN thumbnail/mid-size variants to `/large/`.
String? upgradeWeiboImageToLarge(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      !uri.host.endsWith('.sinaimg.cn') ||
      uri.pathSegments.length < 2 ||
      !const {
        'thumb150',
        'thumb180',
        'thumbnail',
        'small',
        'square',
        'orj360',
        'orj480',
        'bmiddle',
        'mw690',
        'wap360',
        'wap720',
      }.contains(uri.pathSegments.first)) {
    return null;
  }
  return url.replaceFirst('/${uri.pathSegments.first}/', '/large/');
}

/// Ordered candidate URLs for share posters, strictly preferring the highest
/// available / `/large/` variant before falling back to lower resolutions.
List<String> posterImageCandidates(PostImage image) {
  final resolved = image.withLargeFallback();
  final raw = [
    if (upgradeWeiboImageToLarge(resolved.fullUrl) case final upgraded?)
      upgraded,
    resolved.fullUrl,
    resolved.viewerUrl,
    resolved.thumbnailUrl,
  ];
  return {
    for (final url in raw)
      if (webUrl(url) case final valid?) valid,
  }.toList();
}

const posterLogicalWidth = 390.0;
const posterBasePixelRatio = 3.0;
const posterMaxPixelHeight = 10000;

/// Longest decoded bitmap edge for a poster image. Very tall strips (for
/// example 1080x20000) would otherwise decode into unbounded RGBA bitmaps.
const posterMaxDecodeHeight = 8192;
const posterMaxCroppedDecodeHeight = 4096;

/// How many poster images [PostSharePoster.preload] resolves at once.
const posterPreloadConcurrency = 4;

/// Formats a post timestamp as an exact wall-clock date/time (`YYYY-MM-DD HH:mm`)
/// for exported share posters, avoiding ephemeral relative labels like "5m ago".
String formatExactPosterTime(String raw, {DateTime? parsed, DateTime? now}) {
  final trimmed = raw.trim();
  var date = (parsed ?? parseWeiboTime(trimmed))?.toLocal();
  if (date == null && trimmed.isNotEmpty) {
    final reference = (now ?? DateTime.now()).toLocal();
    if (trimmed == '刚刚') {
      date = reference;
    } else {
      final relative =
          RegExp(r'^(\d+)\s*(分钟前|小时前|天前)$').firstMatch(trimmed);
      if (relative != null) {
        final amount = int.tryParse(relative[1]!);
        if (amount != null) {
          date = switch (relative[2]) {
            '分钟前' => reference.subtract(Duration(minutes: amount)),
            '小时前' => reference.subtract(Duration(hours: amount)),
            _ => reference.subtract(Duration(days: amount)),
          };
        }
      }
    }
  }
  if (date == null) return trimmed;
  String two(int value) => '$value'.padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)} ${two(date.hour)}:${two(date.minute)}';
}

double posterPixelRatioFor(double logicalHeight) {
  if (logicalHeight <= posterMaxPixelHeight / posterBasePixelRatio) {
    return posterBasePixelRatio;
  }
  const minimum = 1.2;
  final ratio = (posterMaxPixelHeight / logicalHeight)
      .clamp(minimum, posterBasePixelRatio);
  // The rasterizer rounds up. Avoid an extra row due to floating-point error.
  return ratio > minimum && logicalHeight * ratio > posterMaxPixelHeight
      ? ((posterMaxPixelHeight - 0.000001) / logicalHeight)
          .clamp(minimum, posterBasePixelRatio)
      : ratio;
}

enum PosterBackground {
  white(Color(0xffffffff)),
  paper(Color(0xfffbf7ee)),
  gray(Color(0xfff5f7fa)),
  dark(Color(0xff16181d));

  const PosterBackground(this.color);
  final Color color;

  String label(AppLocalizations strings) => switch (this) {
        white => strings.posterWhite,
        paper => strings.posterPaper,
        gray => strings.posterGray,
        dark => strings.posterDark,
      };
}

typedef PosterOptions = ({
  PosterBackground? background,
  bool stackImages,
  bool showImages,
  bool showCounts,
  bool showQr,
  bool includeHotComments,
});

const defaultPosterOptions = (
  background: null,
  stackImages: false,
  showImages: true,
  showCounts: true,
  showQr: false,
  includeHotComments: false,
);

class PostSharePoster extends StatelessWidget {
  const PostSharePoster({
    super.key,
    required this.post,
    this.options = defaultPosterOptions,
    this.hotComments = const [],
    this.exportPixelRatio = posterBasePixelRatio,
    this.store,
    this.isActive,
  });

  final WeiboPost post;
  final PosterOptions options;
  final List<DetailEntry> hotComments;
  final double exportPixelRatio;
  final ReadingStore? store;
  final bool Function()? isActive;

  // Await the actual image widgets in the canvas, including inline emoji.
  // This also works for the portion of the canvas outside the scroll viewport.
  static Future<void> preload(BuildContext canvas) async {
    final pending = <Future<void> Function()>[];
    void collect(Element element) {
      if (element is StatefulElement && element.state is _PosterImageState) {
        final state = element.state as _PosterImageState;
        pending.add(state.preload);
        return;
      }
      element.visitChildren(collect);
    }

    canvas.visitChildElements(collect);
    // Start at most [posterPreloadConcurrency] decodes at a time.
    var next = 0;
    Future<void> worker() async {
      while (next < pending.length) {
        await pending[next++]();
      }
    }

    await Future.wait([
      for (var i = 0; i < posterPreloadConcurrency && i < pending.length; i++)
        worker(),
    ]);
  }

  static const _inset = 16.0;
  static const _quoteInset = 12.0;
  static const _width = posterLogicalWidth - 2 * _inset;
  static const _gap = 4.0;
  static const _bodyStyle = TextStyle(fontSize: 15, height: 1.6);
  static const _bodyStrut =
      StrutStyle(fontSize: 15, height: 1.6, forceStrutHeight: true);

  @override
  Widget build(BuildContext context) {
    final background = options.background ??
        (Theme.of(context).brightness == Brightness.dark
            ? PosterBackground.dark
            : PosterBackground.white);
    final dark = background == PosterBackground.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xff41658f),
      brightness: dark ? Brightness.dark : Brightness.light,
      surface: background.color,
    );
    final style = _bodyStyle.copyWith(color: scheme.onSurface);
    return MediaQuery(
      data: MediaQueryData(
        size: const Size(posterLogicalWidth, 0),
        devicePixelRatio: exportPixelRatio,
        textScaler: TextScaler.noScaling,
      ),
      child: Theme(
        data: ThemeData(colorScheme: scheme),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: DefaultTextStyle(
            style: style,
            child: SizedBox(
              width: posterLogicalWidth,
              child: ColoredBox(
                key: const ValueKey('poster-canvas'),
                color: background.color,
                child: Padding(
                  padding: const EdgeInsets.all(_inset),
                  child: Builder(builder: _content),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    final link = 'm.weibo.cn/detail/${post.id}';
    final quoted = post.retweet;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context, post),
        _body(context, post, _width),
        if (quoted != null) ...[
          const SizedBox(height: 12),
          DecoratedBox(
            decoration: BoxDecoration(
                color: scheme.onSurface.withValues(alpha: .05),
                borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.all(_quoteInset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(context, quoted, compact: true),
                  _body(context, quoted, _width - 2 * _quoteInset),
                ],
              ),
            ),
          ),
        ],
        if (options.showCounts)
          Padding(
            key: const ValueKey('poster-counts'),
            padding: const EdgeInsets.only(top: 14),
            child: Wrap(spacing: 16, runSpacing: 4, children: [
              _count(context, Icons.repeat, strings.repost, post.reposts),
              _count(context, Icons.chat_bubble_outline, strings.comment,
                  post.comments),
              _count(context, Icons.favorite_border, strings.likes, post.likes),
            ]),
          ),
        if (options.includeHotComments && hotComments.isNotEmpty)
          _commentSection(context, strings),
        const SizedBox(height: 12),
        Divider(height: 1, color: scheme.outlineVariant),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (post.author.isNotEmpty)
                    Text('@${post.author.replaceFirst(RegExp(r"^@+"), "")}',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600)),
                  Text(link,
                      style: TextStyle(
                          fontSize: 11, color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
            if (options.showQr) ...[
              const SizedBox(width: 8),
              Column(
                children: [
                  CustomPaint(
                    key: const ValueKey('poster-qr'),
                    size: const Size.square(78),
                    painter: _PosterQr('https://$link'),
                  ),
                  Text(strings.posterScan,
                      style: TextStyle(
                          fontSize: 10, color: scheme.onSurfaceVariant)),
                ],
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _header(BuildContext context, WeiboPost value,
      {bool compact = false}) {
    final scheme = Theme.of(context).colorScheme;
    final exactTime =
        formatExactPosterTime(value.rawTime, parsed: value.createdAt);
    final metadata = [
      if (exactTime.isNotEmpty) exactTime,
      if (value.source.isNotEmpty) value.source,
    ].join(' · ');
    final size = compact ? 28.0 : 40.0;
    final fallback = ColoredBox(
      color: scheme.primaryContainer,
      child: Center(
        child: value.author.isEmpty
            ? Icon(Icons.person_outline,
                size: size * .5, color: scheme.onPrimaryContainer)
            : SafeEmojiText(value.author.characters.first,
                style: TextStyle(
                    color: scheme.onPrimaryContainer, fontSize: size * .4)),
      ),
    );
    final avatar = value.avatarUrl;
    return Row(
      children: [
        ClipOval(
          child: SizedBox.square(
            dimension: size,
            child: avatar == null
                ? fallback
                : _networkImage([avatar], size, fallback: fallback),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              UserName(
                name: value.author,
                identity: value.identity,
                includeMembership: false,
                style: TextStyle(
                  fontSize: compact ? 13 : 16,
                  fontWeight: FontWeight.w700,
                  height: 1.6,
                ),
              ),
              if (metadata.isNotEmpty)
                Text(metadata,
                    style: TextStyle(
                        fontSize: 11, color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _commentSection(BuildContext context, AppLocalizations strings) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      key: const ValueKey('poster-hot-comments'),
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(
              height: 1,
              thickness: appDividerThickness,
              color: scheme.outlineVariant),
          const SizedBox(height: 10),
          Text(strings.posterHotComments,
              style: const TextStyle(fontWeight: FontWeight.w700),
              strutStyle: _bodyStrut),
          for (final comment in hotComments.take(3))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: SafeEmojiText(
                          comment.author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600),
                          strutStyle: _bodyStrut,
                        ),
                      ),
                      if (comment.likeCount case final count?)
                        _count(context, Icons.favorite_border, strings.likes,
                            count),
                    ],
                  ),
                  _text(
                      comment.text, comment.emojiImages, comment.mentionLinks),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _text(String text, Map<String, String> observed,
          Map<String, String> mentions) =>
      EmojiText(
        text,
        observed: observed,
        mentions: mentions,
        reading: false,
        highlightReferences: true,
        style: _bodyStyle,
        strutStyle: _bodyStrut,
        emojiBuilder: (token, emoji, size) {
          final asset = emoji.asset;
          return _PosterImage(
            asset: asset,
            urls: asset == null ? [emoji.url] : const [],
            width: size,
            height: size,
            cacheWidth: (size * exportPixelRatio).ceil(),
            store: store,
            isActive: isActive,
            fit: BoxFit.contain,
            semanticLabel: token,
            fallback: Text(token, style: _bodyStyle),
          );
        },
      );

  Widget _body(BuildContext context, WeiboPost value, double width) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (value.text.isNotEmpty) ...[
          const SizedBox(height: 8),
          _text(value.text, value.emojiImages, value.mentionLinks),
        ],
        if (value.superTopicLinks.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final topic in value.superTopicLinks.keys)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: .09),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.forum_outlined,
                          size: 12, color: scheme.primary),
                      const SizedBox(width: 4),
                      Flexible(
                          child: SafeEmojiText(topic,
                              style: TextStyle(
                                  color: scheme.primary, fontSize: 12))),
                    ]),
                  ),
                ),
            ],
          ),
        ],
        if (options.showImages && value.mediaItems.isNotEmpty) ...[
          const SizedBox(height: 10),
          _media(value, width),
        ],
      ],
    );
  }

  Widget _media(WeiboPost value, double width) {
    final media = value.mediaItems;
    if (media.length == 1) {
      return switch (media.single) {
        PostMediaImage(:final image) => _picture(image, width),
        PostMediaVideo(:final video) => _video(video, width),
      };
    }
    if (options.stackImages && !media.any((item) => item is PostMediaVideo)) {
      final images = value.images;
      return Column(
        key: ValueKey('poster-stack-${value.id}'),
        children: [
          for (var index = 0; index < images.length; index++) ...[
            if (index > 0) const SizedBox(height: _gap),
            _picture(images[index], width, natural: true),
          ],
        ],
      );
    }
    final columns = media.length == 2 || media.length == 4 ? 2 : 3;
    final cell = (width - (columns - 1) * _gap) / columns;
    return Wrap(
      key: ValueKey('poster-grid-${value.id}'),
      spacing: _gap,
      runSpacing: _gap,
      children: [
        for (final item in media)
          switch (item) {
            PostMediaImage(:final image) => _picture(image, cell, square: true),
            PostMediaVideo(:final video) => _video(video, cell, square: true),
          },
      ],
    );
  }

  Widget _picture(PostImage image, double width,
      {bool square = false, bool natural = false}) {
    final sourceWidth = image.width ?? 0, sourceHeight = image.height ?? 0;
    final ratio =
        sourceWidth > 0 && sourceHeight > 0 ? sourceWidth / sourceHeight : null;
    final height = square || (!natural && ratio != null && ratio <= .5)
        ? width
        : ratio == null
            ? null
            : width / ratio;
    final media = _networkImage(
      posterImageCandidates(image),
      width,
      height: height,
      cacheWidth: square && ratio != null && ratio > 1.0
          ? (width * exportPixelRatio * ratio.clamp(1.0, 3.0)).ceil()
          : null,
      cacheHeight: square || (!natural && (ratio == null || ratio <= .5))
          ? posterMaxCroppedDecodeHeight
          : posterMaxDecodeHeight,
      alignment: Alignment.topCenter,
      cropLong: !natural && !square && ratio == null,
      fallback: _imagePlaceholder(width, height),
    );
    // A loose-height image determines the stack's size and the indicator paints
    // over that size without influencing the photo's original aspect ratio.
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Stack(
        children: [
          media,
          if (image.isLivePhoto || image.isGif)
            Positioned.fill(
                child: LivePhotoIndicator(
              image: image,
              showGif: true,
              child: const SizedBox.expand(),
            )),
        ],
      ),
    );
  }

  Widget _video(PostVideo video, double width, {bool square = false}) {
    final height = square ? width : width * 9 / 16;
    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: PostVideoCover(
          video: video,
          compact: square,
          cover: video.coverUrl == null
              ? null
              : _networkImage(
                  [
                    if (upgradeWeiboImageToLarge(video.coverUrl!)
                        case final upgraded?)
                      upgraded,
                    video.coverUrl!,
                  ],
                  width,
                  height: height,
                  fallback: _imagePlaceholder(width, height, icon: false)),
        ),
      ),
    );
  }

  Widget _imagePlaceholder(double width, double? height, {bool icon = true}) =>
      SizedBox(
        width: width,
        height: height ?? width * .75,
        child: ColoredBox(
          color: const Color(0x14787880),
          child: icon
              ? const Center(child: Icon(Icons.image_outlined, size: 22))
              : null,
        ),
      );

  Widget _networkImage(
    List<String> urls,
    double width, {
    double? height,
    int? cacheWidth,
    int cacheHeight = posterMaxDecodeHeight,
    Alignment alignment = Alignment.center,
    bool cropLong = false,
    required Widget fallback,
  }) =>
      _PosterImage(
        urls: urls,
        width: width,
        height: height,
        cacheWidth: cacheWidth ?? (width * exportPixelRatio).ceil(),
        cacheHeight: cacheHeight,
        alignment: alignment,
        cropLong: cropLong,
        store: store,
        isActive: isActive,
        fallback: fallback,
      );

  Widget _count(BuildContext context, IconData icon, String label, int count) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      label: '$label $count',
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: color, size: 15),
        const SizedBox(width: 4),
        Text('$count',
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontFeatures: const [FontFeature.tabularFigures()],
            )),
      ]),
    );
  }
}

class _PosterImage extends StatefulWidget {
  const _PosterImage({
    required this.urls,
    required this.width,
    required this.cacheWidth,
    this.cacheHeight = posterMaxDecodeHeight,
    required this.fallback,
    this.asset,
    this.height,
    this.store,
    this.isActive,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.cropLong = false,
    this.semanticLabel,
  });

  final List<String> urls;
  final String? asset, semanticLabel;
  final double width;
  final double? height;
  final int cacheWidth;
  final int cacheHeight;
  final Widget fallback;
  final ReadingStore? store;
  final bool Function()? isActive;
  final BoxFit fit;
  final Alignment alignment;
  final bool cropLong;

  @override
  State<_PosterImage> createState() => _PosterImageState();
}

class _PosterImageState extends State<_PosterImage> {
  ImageProvider? _image;
  String? _loadedUrl;
  double? _naturalHeight;
  Future<void> ready = Future.value();
  int _revision = 0;
  MediaFileLease? _lease;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_revision == 0) _load();
  }

  @override
  void didUpdateWidget(_PosterImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sourceChanged = oldWidget.asset != widget.asset ||
        !listEquals(oldWidget.urls, widget.urls) ||
        oldWidget.store != widget.store;
    if (sourceChanged) {
      _image = null;
      _loadedUrl = null;
      _naturalHeight = null;
      _releaseLease();
    }
    if (sourceChanged ||
        oldWidget.cacheWidth != widget.cacheWidth ||
        oldWidget.cacheHeight != widget.cacheHeight) {
      _load();
    }
  }

  void _releaseLease() {
    final lease = _lease;
    _lease = null;
    lease?.release();
  }

  @override
  void dispose() {
    _revision++;
    _releaseLease();
    super.dispose();
  }

  Future<void> preload() async {
    await ready;
    final provider = _image;
    if (mounted && provider != null && widget.isActive?.call() != false) {
      await precacheImage(provider, context, onError: (_, __) {});
    }
  }

  void _load() {
    final revision = ++_revision;
    final spec = widget;
    final config = createLocalImageConfiguration(context);
    bool active() =>
        mounted && _revision == revision && spec.isActive?.call() != false;

    // A returned `true` means [lease] was adopted by this state.
    Future<bool> use(ImageProvider source,
        {String? url, MediaFileLease? lease}) async {
      if (!active()) return false;
      final provider = ResizeImage(source,
          width: spec.cacheWidth,
          height: spec.cacheHeight,
          policy: ResizeImagePolicy.fit);
      final stream = provider.resolve(config);
      final loaded = Completer<double?>();
      final listener = ImageStreamListener((image, _) {
        if (!loaded.isCompleted) {
          loaded.complete(spec.width * image.image.height / image.image.width);
        }
        image.dispose();
      }, onError: (_, __) {
        if (!loaded.isCompleted) loaded.complete(null);
      });
      stream.addListener(listener);
      try {
        final height = await loaded.future
            .timeout(const Duration(seconds: 20), onTimeout: () => null);
        if (height == null || !active()) return false;
        final previous = _lease;
        _lease = lease;
        previous?.release();
        setState(() {
          _image = provider;
          if (url != _loadedUrl || _naturalHeight == null) {
            _naturalHeight = height;
            _loadedUrl = url;
          }
        });
        // Keep the first frame alive until Image subscribes during the rebuild.
        await WidgetsBinding.instance.endOfFrame;
        return true;
      } finally {
        stream.removeListener(listener);
      }
    }

    ready = Future<void>(() async {
      if (!active()) return;
      if (spec.asset case final asset?) {
        await use(AssetImage(asset));
        return;
      }
      final store = spec.store;
      final owner = store?.owner.value;
      final candidates =
          spec.urls.map(webUrl).whereType<String>().toSet().toList();
      if (candidates.isEmpty) return;

      Future<bool> tryCache(String url) async {
        final uri = Uri.parse(url);
        if (store != null && owner != null && MediaCache.allowed(uri)) {
          try {
            final lease = await store.media.cachedLease(owner, url);
            var adopted = false;
            try {
              if (lease != null &&
                  await use(FileImage(lease.file), url: url, lease: lease)) {
                adopted = true;
                return true;
              }
            } finally {
              if (!adopted) lease?.release();
            }
          } catch (_) {
            // A stale or missing cache entry can still have a network source.
          }
        }
        return false;
      }

      Future<bool> tryNetwork(String url) => use(
            NetworkImage(url, headers: cachedImageHeaders(url)),
            url: url,
          );

      // Fast path: if the highest-priority (original) URL is already cached, use it.
      if (await tryCache(candidates.first)) return;

      // Show a cached lower-resolution preview immediately if available, while
      // still downloading the higher-resolution original in the background.
      String? fallbackLoadedUrl;
      if (_image == null && candidates.length > 1) {
        for (final fallbackUrl in candidates.skip(1)) {
          if (!active()) return;
          if (await tryCache(fallbackUrl)) {
            fallbackLoadedUrl = fallbackUrl;
            break;
          }
        }
      }

      for (final url in candidates) {
        if (!active()) return;
        if (url == fallbackLoadedUrl) return;
        if (url != candidates.first && await tryCache(url)) return;
        if (!active()) return;
        if (await tryNetwork(url)) return;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = _image;
    final naturalHeight = _naturalHeight;
    final height = widget.cropLong &&
            naturalHeight != null &&
            naturalHeight >= widget.width * 2
        ? widget.width
        : naturalHeight;
    return provider == null
        ? widget.fallback
        : Image(
            image: provider,
            width: widget.width,
            height: widget.height ?? height,
            fit: widget.fit,
            alignment: widget.alignment,
            semanticLabel: widget.semanticLabel,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => widget.fallback,
          );
  }
}

class _PosterQr extends CustomPainter {
  _PosterQr(this.data);
  final String data;
  late final _image = QrImage(QrCode(payload: QrPayload.fromString(data)));

  @override
  void paint(Canvas canvas, Size size) {
    final image = _image;
    final count = image.moduleCount;
    const quiet = 4;
    final step = size.shortestSide / (count + 2 * quiet);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final path = Path();
    for (var row = 0; row < count; row++) {
      for (var column = 0; column < count; column++) {
        if (image.isDark(row, column)) {
          path.addRect(Rect.fromLTWH(
              (column + quiet) * step, (row + quiet) * step, step, step));
        }
      }
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = Colors.black
          ..isAntiAlias = false);
  }

  @override
  bool shouldRepaint(_PosterQr oldDelegate) => data != oldDelegate.data;
}
