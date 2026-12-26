import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart' hide TargetPlatform;
import 'package:qr/qr.dart';

import '../../feed/feed_data.dart';
import '../../reading/cached_image.dart';
import '../../reading/media_cache.dart';
import '../../reading/reading_store.dart';
import 'poster_options.dart';

class PosterImage extends StatefulWidget {
  const PosterImage({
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
  State<PosterImage> createState() => PosterImageState();
}

class PosterImageState extends State<PosterImage> {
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
  void didUpdateWidget(PosterImage oldWidget) {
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

class PosterQr extends CustomPainter {
  PosterQr(this.data);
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
  bool shouldRepaint(PosterQr oldDelegate) => data != oldDelegate.data;
}
