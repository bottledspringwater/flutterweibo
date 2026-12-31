import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart' hide TargetPlatform;

import '../../feed/feed_data.dart';
import '../../l10n/app_localizations.dart';

export '../../feed/feed_data.dart' show upgradeWeiboImageToLarge;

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

final _relativeTime = RegExp(r'^(\d+)\s*(分钟前|小时前|天前)$');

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
      final relative = _relativeTime.firstMatch(trimmed);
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

PosterBackground resolvePosterBackground(
        PosterOptions options, Brightness brightness) =>
    options.background ??
    (brightness == Brightness.dark
        ? PosterBackground.dark
        : PosterBackground.white);

/// Fill the fractional edge pixels left by rounding the capture size up.
Future<ui.Image> renderOpaquePosterImage(
  RenderRepaintBoundary boundary, {
  required double pixelRatio,
  required Color backgroundColor,
}) async {
  final raw = await boundary.toImage(pixelRatio: pixelRatio);
  try {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, raw.width.toDouble(), raw.height.toDouble()),
      Paint()
        ..color = backgroundColor
        ..blendMode = ui.BlendMode.src
        ..isAntiAlias = false,
    );
    canvas.drawImage(
        raw, Offset.zero, Paint()..filterQuality = ui.FilterQuality.none);
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(raw.width, raw.height);
    } finally {
      picture.dispose();
    }
  } finally {
    raw.dispose();
  }
}
