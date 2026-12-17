import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../ui/app_theme_data.dart';
import 'feed_data.dart';

/// Decorative only: taps and long presses pass through to the image.
class LivePhotoIndicator extends StatelessWidget {
  const LivePhotoIndicator({
    super.key,
    required this.image,
    required this.child,
    this.showHint = false,
    this.iconOnly = true,
    this.active = true,
    this.showGif = false,
    this.topInset = 8,
  });

  final PostImage image;
  final Widget child;
  final bool showHint, active, showGif;
  final bool iconOnly;
  final double topInset;

  @override
  Widget build(BuildContext context) {
    if (!active) return child;
    if (showGif && image.isGif) {
      return Stack(fit: StackFit.expand, children: [
        child,
        const PositionedDirectional(
          top: 5,
          start: 5,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.all(Radius.circular(appBadgeRadius)),
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                child: Text('GIF',
                    style: TextStyle(color: Colors.white, fontSize: 11)),
              ),
            ),
          ),
        ),
      ]);
    }
    if (!image.isLivePhoto) return child;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final label = showHint
        ? '${strings.livePhotoLabel} · ${strings.livePhotoPlaybackHint}'
        : strings.livePhotoLabel;
    return Stack(fit: StackFit.expand, children: [
      child,
      PositionedDirectional(
        top: topInset,
        start: 8,
        end: 8,
        child: Align(
          alignment: AlignmentDirectional.topStart,
          child: iconOnly
              ? IgnorePointer(
                  child: Semantics(
                      label: label,
                      excludeSemantics: true,
                      child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: LivePhotoSymbol(size: 20))))
              : LiveClipPill(loading: false, visible: true, showHint: showHint),
        ),
      ),
    ]);
  }
}

/// Concentric rings and a dotted outer ring, matching the Live Photo motif.
class LivePhotoSymbol extends StatelessWidget {
  const LivePhotoSymbol({super.key, this.size = 18});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: const _LivePhotoSymbolPainter(),
      );
}

class _LivePhotoSymbolPainter extends CustomPainter {
  const _LivePhotoSymbolPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 20;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    void drawSymbol(Paint paint) {
      paint.style = PaintingStyle.stroke;
      paint.strokeWidth = 1.2;
      canvas.drawCircle(Offset.zero, 5.7, paint);
      canvas.drawCircle(Offset.zero, 2.5, paint);
      paint.style = PaintingStyle.fill;
      for (var index = 0; index < 24; index++) {
        final angle = index * math.pi * 2 / 24;
        canvas.drawCircle(
            Offset(math.cos(angle) * 9, math.sin(angle) * 9), .65, paint);
      }
    }

    // A shadow keeps the white mark readable on light photos without a box.
    canvas.save();
    canvas.translate(0, .6);
    drawSymbol(Paint()
      ..color = const Color(0xCC000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2));
    canvas.restore();
    drawSymbol(Paint()..color = Colors.white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LivePhotoSymbolPainter oldDelegate) => false;
}

/// Shared Live Photo status for thumbnails and the viewer. Shows a spinner
/// while initializing, or the Live Photo icon and optional long-press hint once
/// ready. Never takes pointers, so it cannot block swipes, taps or long presses.
class LiveClipPill extends StatelessWidget {
  const LiveClipPill({
    super.key,
    required this.loading,
    required this.visible,
    this.showHint = false,
  });
  final bool loading, visible, showHint;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final baseLabel = strings?.livePhotoLabel ?? 'LIVE';
    final label = showHint && strings != null
        ? '$baseLabel · ${strings.livePhotoPlaybackHint}'
        : baseLabel;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: !visible ? 0 : (loading || showHint ? .9 : .72),
        duration: appReduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 250),
        child: Semantics(
          label: label,
          excludeSemantics: true,
          child: DecoratedBox(
            decoration: const BoxDecoration(
                color: Color(0x99000000),
                borderRadius:
                    BorderRadius.all(Radius.circular(appCapsuleRadius))),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (loading) ...[
                  const SizedBox.square(
                      dimension: 12,
                      child: CircularProgressIndicator(
                          key: ValueKey('live-clip-progress'),
                          strokeWidth: 1.5,
                          color: Colors.white70)),
                  const SizedBox(width: 6),
                ] else ...[
                  const LivePhotoSymbol(size: 16),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(label,
                      key: const ValueKey('live-clip-label'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          fontFeatures: [FontFeature.tabularFigures()])),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
