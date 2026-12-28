import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:material_ui/material_ui.dart' hide TargetPlatform;

import '../detail/post_detail_api.dart';
import '../emoji/emoji_text.dart';
import '../emoji/safe_emoji_text.dart';
import '../feed/feed_data.dart';
import '../feed/live_photo_indicator.dart';
import '../feed/post_videos.dart';
import '../identity/user_name.dart';
import '../l10n/app_localizations.dart';
import '../reading/reading_store.dart';
import '../ui/app_theme_data.dart'
    show appDividerThickness, appFontFamilyFallback;

import 'poster/poster_image.dart';
import 'poster/poster_options.dart';

export 'poster/poster_options.dart';
export 'poster/poster_options_settings.dart';

final _leadingAt = RegExp(r'^@+');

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
      if (element is StatefulElement && element.state is PosterImageState) {
        final state = element.state as PosterImageState;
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
    final outerPlatform = Theme.of(context).platform;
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
        data: ThemeData(
            platform: outerPlatform,
            colorScheme: scheme,
            fontFamilyFallback: outerPlatform == TargetPlatform.android
                ? appFontFamilyFallback
                : null),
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
                borderRadius: const BorderRadius.all(Radius.circular(12))),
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
                    SafeEmojiText(
                        '@${post.author.replaceFirst(_leadingAt, "")}',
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
                    painter: PosterQr('https://$link'),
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
                SafeEmojiText(metadata,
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
          return PosterImage(
            asset: asset,
            urls: asset == null ? [emoji.url] : const [],
            width: size,
            height: size,
            cacheWidth: (size * exportPixelRatio).ceil(),
            store: store,
            isActive: isActive,
            fit: BoxFit.contain,
            semanticLabel: token,
            fallback: SafeEmojiText(token, style: _bodyStyle),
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
                    borderRadius: const BorderRadius.all(Radius.circular(24)),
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
      borderRadius: const BorderRadius.all(Radius.circular(8)),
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
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        child: PostVideoCover(
          video: video,
          compact: square,
          cover: video.coverUrl == null
              ? null
              : _networkImage([
                  if (upgradeWeiboImageToLarge(video.coverUrl!)
                      case final upgraded?)
                    upgraded,
                  video.coverUrl!,
                ], width,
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
      PosterImage(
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
