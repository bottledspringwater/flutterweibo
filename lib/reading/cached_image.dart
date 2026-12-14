import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import '../session/weibo_site.dart';
import 'reading_history.dart';
import 'media_cache.dart';
import 'reading_store.dart';

class CachedAvatar extends StatelessWidget {
  const CachedAvatar(
      {super.key, this.url, this.radius, this.child, this.backgroundColor});
  final String? url;
  final double? radius;
  final Widget? child;
  final Color? backgroundColor;
  @override
  Widget build(BuildContext context) => CircleAvatar(
      radius: radius,
      backgroundColor: backgroundColor,
      child: url == null
          ? child ?? const Icon(Icons.person_outline)
          : ClipOval(
              child: CachedImage(url!,
                  width: 2 * (radius ?? 20),
                  height: 2 * (radius ?? 20),
                  cacheWidth: ((radius ?? 20) * 6).round().clamp(64, 240),
                  thumbnail: true,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) =>
                      child ?? const Icon(Icons.person_outline))));
}

Map<String, String>? cachedImageHeaders(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  if (MediaCache.allowed(uri) ||
      uri.host == 'sinaimg.com' ||
      uri.host.endsWith('.sinaimg.com')) {
    return const {
      'Referer': 'https://m.weibo.cn/',
      'User-Agent': WeiboSite.mobileUserAgent,
      'Accept-Language': WeiboSite.acceptLanguage,
    };
  }
  return null;
}

Future<ImageProvider> offlineImageProvider(
    BuildContext context, String url) async {
  final store = ReadingScope.of(context),
      owner = ReadingScope.of(context)?.owner.value;
  final uri = Uri.tryParse(url);
  if (store != null &&
      owner != null &&
      uri != null &&
      MediaCache.allowed(uri)) {
    try {
      final key = store.imageCacheKey;
      final file = await store.media.obtain(owner, url);
      if (file != null && identical(key, store.imageCacheKey)) {
        return ReadingFileImage(file, key, store);
      }
    } catch (_) {/* Retain the existing network rendering path. */}
  }
  return NetworkImage(url, headers: cachedImageHeaders(url));
}

class CachedImage extends StatefulWidget {
  const CachedImage(this.url,
      {super.key,
      this.fit,
      this.width,
      this.height,
      this.cacheWidth,
      this.cacheHeight,
      this.alignment = Alignment.center,
      this.placeholder,
      this.cacheStore,
      this.cacheOwner,
      this.thumbnail = false,
      this.retryGeneration = 0,
      this.cacheFailure,
      this.loadingBuilder,
      this.errorBuilder,
      this.semanticLabel,
      this.onDecoded,
      this.excludeFromSemantics = false});

  static ImageProvider _sizedProvider(
    ImageProvider provider, {
    int? cacheWidth,
    int? cacheHeight,
  }) {
    if (cacheWidth != null && cacheHeight != null) {
      return ResizeImage(
        provider,
        width: cacheWidth,
        height: cacheHeight,
        policy: ResizeImagePolicy.fit,
      );
    }
    return ResizeImage.resizeIfNeeded(cacheWidth, cacheHeight, provider);
  }

  static void _evictProviderKey(ImageCache cache, ImageProvider provider) {
    unawaited(
      provider.obtainKey(ImageConfiguration.empty).then((key) {
        cache.evict(key, includeLive: true);
      }),
    );
  }

  /// Evicts decoded/live image cache entries (and optionally unpinned disk cache)
  /// so the next render performs a fresh fetch instead of replaying a cached error.
  static void evict(
    String url, {
    int? cacheWidth,
    int? cacheHeight,
    ReadingStore? store,
    String? owner,
    bool evictDiskCache = false,
  }) {
    final cache = PaintingBinding.instance.imageCache;
    final network = NetworkImage(url, headers: cachedImageHeaders(url));
    cache.evict(network, includeLive: true);
    if (cacheWidth != null || cacheHeight != null) {
      _evictProviderKey(
        cache,
        _sizedProvider(
          network,
          cacheWidth: cacheWidth,
          cacheHeight: cacheHeight,
        ),
      );
    }
    if (store != null && owner != null) {
      final file = store.knownImageFile(owner, url);
      if (file != null) {
        final fileProvider = ReadingFileImage(file, store.imageCacheKey, store);
        cache.evict(fileProvider, includeLive: true);
        if (cacheWidth != null || cacheHeight != null) {
          _evictProviderKey(
            cache,
            _sizedProvider(
              fileProvider,
              cacheWidth: cacheWidth,
              cacheHeight: cacheHeight,
            ),
          );
        }
      }
      store.forgetImageUrl(url);
      if (evictDiskCache) {
        unawaited(store.evictCachedMedia(owner, url).catchError((Object _) {}));
      }
    }
  }

  final String url;
  final BoxFit? fit;
  final double? width, height;
  final int? cacheWidth, cacheHeight;
  final AlignmentGeometry alignment;
  final Widget? placeholder, cacheFailure;
  final ReadingStore? cacheStore;
  final String? cacheOwner;
  final bool thumbnail;
  final int retryGeneration;
  final ImageLoadingBuilder? loadingBuilder;
  final ImageErrorWidgetBuilder? errorBuilder;
  final bool excludeFromSemantics;
  final String? semanticLabel;
  final ValueChanged<DecodedImageDetails?>? onDecoded;
  @override
  State<CachedImage> createState() => _CachedImageState();
}

/// Scope decoded files as well as synchronous file lookups to the cache revision.
class ReadingFileImage extends FileImage {
  const ReadingFileImage(super.file, this.cacheKey, [this.store]);

  final Object cacheKey;
  final ReadingStore? store;

  @override
  ImageStreamCompleter loadImage(FileImage key, ImageDecoderCallback decode) {
    final source = store;
    if (source == null) return super.loadImage(key, decode);
    return MultiFrameImageStreamCompleter(
      codec: _load(source, key, decode),
      scale: scale,
      debugLabel: file.path,
    );
  }

  Future<ui.Codec> _load(
      ReadingStore source, FileImage key, ImageDecoderCallback decode) async {
    final lease = source.leaseImageFile(file, cacheKey);
    try {
      if (lease == null)
        throw const FileSystemException('Cached image unavailable');
      return await decode(await ui.ImmutableBuffer.fromFilePath(file.path));
    } catch (_) {
      PaintingBinding.instance.imageCache.evict(key);
      rethrow;
    } finally {
      lease?.release();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ReadingFileImage &&
      other.file.path == file.path &&
      identical(other.cacheKey, cacheKey);

  @override
  int get hashCode => Object.hash(file.path, cacheKey);
}

class _CachedImageState extends State<CachedImage> {
  (ReadingStore, String, int)? _scope;
  ((ReadingStore, String, int), String, int)? _request;
  File? _lastFile;
  bool _failed = false, _fallbackNetwork = false, _checkingScroll = false;
  int _imageAttempt = 0;
  ValueNotifier<bool>? _scrolling;
  String? _boundOwner;

  ImageProvider _sized(ImageProvider provider) => CachedImage._sizedProvider(
        provider,
        cacheWidth: widget.cacheWidth,
        cacheHeight: widget.cacheHeight,
      );

  bool _isDecoded(ImageProvider provider, BuildContext context) {
    var decoded = false;
    // NetworkImage and ResizeImage have synchronous keys. Inspecting them
    // does not resolve a stream or start a cold decode.
    provider.obtainKey(createLocalImageConfiguration(context)).then((key) {
      final status = PaintingBinding.instance.imageCache.statusForKey(key);
      // Errored streams stay `live: true` while errorBuilder is mounted, so
      // only `keepAlive` entries are guaranteed to hold a decoded frame.
      decoded = !status.pending && status.keepAlive;
    });
    return decoded;
  }

  void _evictProvider(ImageProvider provider) {
    provider.obtainKey(createLocalImageConfiguration(context)).then((key) {
      PaintingBinding.instance.imageCache.evict(key, includeLive: true);
    });
  }

  @override
  void didUpdateWidget(covariant CachedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _request = null;
      _lastFile = null;
      _failed = false;
      _fallbackNetwork = false;
    }
    if (oldWidget.retryGeneration != widget.retryGeneration) {
      final store = widget.cacheStore ?? ReadingScope.of(context);
      CachedImage.evict(
        widget.url,
        cacheWidth: widget.cacheWidth,
        cacheHeight: widget.cacheHeight,
        store: store,
        owner: store?.owner.value,
        evictDiskCache: true,
      );
      _request = null;
      _lastFile = null;
      _failed = false;
      _fallbackNetwork = false;
      _imageAttempt++;
    }
  }

  bool _defer() {
    bool fast() => Scrollable.recommendDeferredLoadingForContext(context,
        axis: Axis.vertical);
    if (!fast()) return false;
    if (!_checkingScroll) {
      _checkingScroll = true;
      _scrolling = Scrollable.maybeOf(context, axis: Axis.vertical)
          ?.position
          .isScrollingNotifier;
      _scrolling?.addListener(_onScrollActivity);
      void check(Duration _) {
        if (!mounted) return;
        if (fast()) {
          SchedulerBinding.instance.addPostFrameCallback(check);
        } else {
          _scrolling?.removeListener(_onScrollActivity);
          _scrolling = null;
          setState(() => _checkingScroll = false);
        }
      }

      SchedulerBinding.instance.addPostFrameCallback(check);
    }
    return true;
  }

  void _onScrollActivity() {
    if (_scrolling?.value == false) {
      // A gesture can stop a ballistic activity between frames.
      SchedulerBinding.instance.ensureVisualUpdate();
    }
  }

  @override
  void dispose() {
    _scrolling?.removeListener(_onScrollActivity);
    super.dispose();
  }

  static bool _isRemoteMediaError(Object error) =>
      error is HttpException ||
      error is SocketException ||
      error is TimeoutException ||
      error is HandshakeException ||
      error is FormatException;

  void _load(ReadingStore store, String owner, int revision) {
    final url = widget.url;
    final scope = (store, owner, revision);
    final request = (scope, url, _imageAttempt);
    _request = request;
    _failed = false;
    _fallbackNetwork = false;
    bool active() => mounted && _request == request && widget.url == url;

    unawaited(store.media
        .obtain(owner, url, thumbnail: widget.thumbnail, isActive: active)
        .then((file) {
      if (!active()) return;
      _lastFile = file;
      _failed = file == null;
      _fallbackNetwork = false;
      if (_defer()) return;
      setState(() {});
    }, onError: (Object error) {
      if (error is MediaCacheCancelled) {
        if (mounted && _request == request) {
          _request = null;
          _failed = false;
          _fallbackNetwork = false;
          if (!_defer()) setState(() {});
        }
        return;
      }
      if (!active()) return;
      _lastFile = null;
      if (_isRemoteMediaError(error)) {
        _failed = true;
        _fallbackNetwork = false;
      } else {
        _failed = false;
        _fallbackNetwork = true;
      }
      if (_defer()) return;
      setState(() {});
    }));
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.cacheStore ?? ReadingScope.of(context);
    final network = _sized(
      NetworkImage(widget.url, headers: cachedImageHeaders(widget.url)),
    );
    final placeholder = widget.placeholder ??
        SizedBox(width: widget.width, height: widget.height);

    Widget image(ImageProvider provider, {bool fromNetwork = false}) {
      final renderedImage = Image(
          key: _imageAttempt == 0 ? null : ValueKey(_imageAttempt),
          image: provider,
          gaplessPlayback: true,
          fit: widget.fit,
          width: widget.width,
          height: widget.height,
          alignment: widget.alignment,
          loadingBuilder: fromNetwork ? widget.loadingBuilder : null,
          errorBuilder: fromNetwork
              ? (context, error, stack) {
                  // Evict the failed live stream immediately so a retry in the
                  // same frame cannot rebind to the stale error completer.
                  _evictProvider(provider);
                  return widget.errorBuilder?.call(context, error, stack) ??
                      placeholder;
                }
              : (_, __, ___) {
                  _evictProvider(provider);
                  final owner = store?.owner.value;
                  if (store != null && owner != null) {
                    unawaited(store
                        .evictCachedMedia(owner, widget.url)
                        .catchError((Object _) {}));
                  }
                  return widget.cacheFailure ??
                      image(network, fromNetwork: true);
                },
          excludeFromSemantics: widget.excludeFromSemantics,
          semanticLabel: widget.semanticLabel);
      final onDecoded = widget.onDecoded;
      return onDecoded == null
          ? renderedImage
          : _DecodedImageObserver(
              image: renderedImage, cached: !fromNetwork, onDecoded: onDecoded);
    }

    Widget showNetwork(BuildContext context) =>
        _isDecoded(network, context) || !_defer()
            ? image(network, fromNetwork: true)
            : placeholder;
    if (store == null ||
        !MediaCache.allowed(Uri.tryParse(widget.url) ?? Uri())) {
      return showNetwork(context);
    }
    return ValueListenableBuilder<int>(
      valueListenable: store.cacheRevision,
      builder: (context, revision, _) {
        final owner = store.owner.value;
        if (widget.cacheOwner != null && widget.cacheOwner != owner) {
          return placeholder;
        }
        if (owner == null) {
          return _boundOwner == null ? showNetwork(context) : placeholder;
        }
        _boundOwner ??= owner;
        if (_boundOwner != owner) return placeholder;
        final scope = (store, owner, revision);
        if (_scope != scope) {
          _scope = scope;
          _request = null;
          _lastFile = null;
          _failed = false;
          _fallbackNetwork = false;
        }
        final known = store.knownImageFile(owner, widget.url);
        if (known != null) {
          _lastFile = known;
          return image(
              _sized(ReadingFileImage(known, store.imageCacheKey, store)));
        }
        if (_isDecoded(network, context))
          return image(network, fromNetwork: true);
        final request = (scope, widget.url, _imageAttempt);
        if (_request == request && _fallbackNetwork) {
          return showNetwork(context);
        }
        if (_request == request && _failed) {
          return widget.cacheFailure ??
              widget.errorBuilder?.call(
                  context, const HttpException('Media unavailable'), null) ??
              placeholder;
        }
        if (_request != request && !_defer()) {
          _load(store, owner, revision);
        }
        final previous = _lastFile;
        if (previous == null) return placeholder;
        return image(
            _sized(ReadingFileImage(previous, store.imageCacheKey, store)));
      },
    );
  }
}

typedef DecodedImageDetails = ({int width, int height, bool cached});

/// Observe the same stream as Image so inspecting pixels shares its decode.
class _DecodedImageObserver extends StatefulWidget {
  const _DecodedImageObserver({
    required this.image,
    required this.cached,
    required this.onDecoded,
  });

  final Image image;
  final bool cached;
  final ValueChanged<DecodedImageDetails?> onDecoded;

  @override
  State<_DecodedImageObserver> createState() => _DecodedImageObserverState();
}

class _DecodedImageObserverState extends State<_DecodedImageObserver> {
  ImageStream? _stream;
  DecodedImageDetails? _details;
  int _reportVersion = 0;
  late final _listener = ImageStreamListener(
    (info, _) {
      final details = (
        width: info.image.width,
        height: info.image.height,
        cached: widget.cached,
      );
      info.dispose();
      if (_details != details) _report(details);
    },
    onError: (error, _) => _report(null),
  );

  void _report(DecodedImageDetails? details) {
    _details = details;
    final version = ++_reportVersion;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && version == _reportVersion) widget.onDecoded(details);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _DecodedImageObserver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.image.image != oldWidget.image.image ||
        widget.image.width != oldWidget.image.width ||
        widget.image.height != oldWidget.image.height) {
      _resolve();
    }
  }

  void _resolve() {
    final image = widget.image;
    final width = image.width;
    final height = image.height;
    final stream = image.image.resolve(createLocalImageConfiguration(
      context,
      size: width == null || height == null ? null : Size(width, height),
    ));
    if (_stream?.key == stream.key) return;
    _stream?.removeListener(_listener);
    _stream = stream;
    _report(null);
    stream.addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.image;
}
