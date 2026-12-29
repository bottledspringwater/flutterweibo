import 'dart:async';

import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../emoji/safe_emoji_text.dart';
import '../emoji/unicode_emoji_runs.dart' show needsEmojiFontIsolation;
import '../feed/feed_data.dart';
import '../feed/image_viewer.dart';
import '../feed/keyword_filters.dart';
import '../feed/media_viewer_surface.dart';
import '../feed/post_embed_scope.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../messages/chat_links.dart'
    show isWeiboShortenerUri, sharedWeiboPostId, sharedWeiboProfileId;
import '../reading/cached_image.dart';
import '../reading/reading_text_settings.dart';
import '../session/content_web_page.dart' show isWeiboContentUri;
import '../ui/app_ui.dart';
import 'article/article_parser.dart';

export '../feed/post_embed_scope.dart' show ArticleHtmlLoader;

class ArticleReaderPage extends StatefulWidget {
  const ArticleReaderPage({
    super.key,
    required this.article,
    this.loadArticle,
    this.onOpenWeb,
    this.openExternalLink,
    this.sessionGeneration,
    this.openedGeneration,
    this.sessionChanges,
  });

  final PostArticle article;
  final ArticleHtmlLoader? loadArticle;
  final ValueChanged<Uri>? onOpenWeb;

  /// Optional override for opening inline article links in the system browser
  /// (defaults to `launchUrl(uri, mode: LaunchMode.externalApplication)`).
  final Future<bool> Function(Uri)? openExternalLink;
  final int Function()? sessionGeneration;
  final int? openedGeneration;
  final Listenable? sessionChanges;

  @override
  State<ArticleReaderPage> createState() => _ArticleReaderPageState();
}

class _ArticleReaderPageState extends State<ArticleReaderPage> {
  late final int? _generation =
      widget.openedGeneration ?? widget.sessionGeneration?.call();
  bool get _current =>
      mounted && _generation == widget.sessionGeneration?.call();
  bool _loading = true;
  bool _pullRefreshing = false;
  ParsedArticle? _parsed;
  Route<void>? _imageRoute;

  @override
  void initState() {
    super.initState();
    _generation;
    widget.sessionChanges?.addListener(_sessionChanged);
    _load();
  }

  @override
  void dispose() {
    widget.sessionChanges?.removeListener(_sessionChanged);
    super.dispose();
  }

  void _sessionChanged() {
    if (_current || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _current) return;
      final readerRoute = ModalRoute.of(context);
      final images = _imageRoute;
      if (images != null && images.isActive)
        images.navigator?.removeRoute(images);
      if (readerRoute != null && readerRoute.isActive) {
        readerRoute.navigator?.removeRoute(readerRoute);
      }
    });
    setState(() {});
  }

  Uri? get _articleUri {
    final article = widget.article;
    final target = Uri.tryParse(article.url ?? '');
    final resolvedId = articleIdFromUrl(target) ?? extractArticleId(article.id);
    return resolvedId == null
        ? null
        : Uri.https('weibo.com', '/ttarticle/p/show', {'id': resolvedId});
  }

  Future<void> _refresh() => _load(refresh: true);

  Future<void> _load({bool refresh = false}) async {
    if (refresh && (_loading || !_current)) return;
    final uri = _articleUri;
    final load = widget.loadArticle;
    ParsedArticle? parsed;
    if (_current && uri != null && load != null) {
      if (refresh) {
        setState(() {
          _loading = true;
          _pullRefreshing = true;
        });
      }
      try {
        final source = await load(uri);
        if (_current && source != null) parsed = parseArticle(source);
      } catch (_) {
        // Keep the article preview and its web entry if the body is unavailable.
      }
    }
    if (_current) {
      setState(() {
        _loading = false;
        _pullRefreshing = false;
        if (_parsed == null ||
            parsed?.blocks.isNotEmpty == true ||
            parsed?.locked == true) {
          _parsed = parsed;
        }
      });
    } else if (mounted) {
      _sessionChanged();
    }
  }

  Future<void> _openInDefaultBrowser(Uri uri) async {
    if (!_current) return;
    if (widget.openExternalLink == null) {
      final scope = PostEmbedScope.of(context);
      if (scope != null &&
          (isWeiboShortenerUri(uri) ||
              sharedWeiboPostId(uri.toString()) != null ||
              sharedWeiboProfileId(uri.toString()) != null ||
              isWeiboContentUri(uri))) {
        scope.onOpenWeb(context, uri);
        return;
      }
    }
    final launcher = widget.openExternalLink ??
        (Uri target) => launchUrl(target, mode: LaunchMode.externalApplication);
    try {
      if (await launcher(uri)) return;
    } catch (_) {
      // Fall through to user-visible error toast.
    }
    if (mounted) {
      showAppToast(
        context,
        ui(context, Copy.unableToOpenTheWeiboWebsite),
        tone: AppToastTone.error,
      );
    }
  }

  void _openImages(int index, List<PostImage> images) {
    if (!_current) return;
    final route = MediaViewerRoute<void>(
      builder: (_) => ImageViewer(images: images, initialIndex: index),
    );
    _imageRoute = route;
    Navigator.of(context).push(route).whenComplete(() {
      if (identical(_imageRoute, route)) _imageRoute = null;
    });
  }

  Widget _buildRichText(
    List<ArticleInlineSpan> spans, {
    required TextScaler scaler,
    TextStyle? style,
  }) {
    final hasLinks = spans.any((s) => s.url != null);
    if (!hasLinks) {
      return SafeEmojiText(
        spans.map((s) => s.text).join(),
        textScaler: scaler,
        style: style,
      );
    }
    return _ArticleLinkText(
      spans: spans,
      scaler: scaler,
      style: style,
      onOpenLink: (uri) => unawaited(_openInDefaultBrowser(uri)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    if (!_current) return const Scaffold();
    final topInset = MediaQuery.paddingOf(context).top +
        TopBarMetrics.of(context).outerToolbarHeight;
    final article = widget.article;
    final displayTitle = article.title.trim().isNotEmpty &&
            article.title.trim() != strings.articleCardLabel
        ? article.title
        : _parsed?.title ?? article.title;
    final displayAuthor = article.author ?? _parsed?.author;
    final displayCover = article.coverUrl ?? _parsed?.coverUrl;
    final metadata = [displayAuthor, _parsed?.publishedAt, _parsed?.region]
        .whereType<String>()
        .where((value) => value.isNotEmpty)
        .join(' · ');
    final blocks = _parsed?.blocks ?? const <ArticleBlock>[];
    final locked = _parsed?.locked == true;
    final theme = Theme.of(context);
    final scaler = ReadingTextScope.of(context)?.value.scaler ??
        MediaQuery.textScalerOf(context);
    final target = Uri.tryParse(webUrl(article.url) ?? '');
    final canRetry = _articleUri != null && widget.loadArticle != null;
    final canOpen = target?.hasAuthority == true && widget.onOpenWeb != null;
    void openWeb() {
      if (_current && canOpen) widget.onOpenWeb!(target!);
    }

    final images = [
      for (final block in blocks)
        if (block.kind == ArticleBlockKind.image && block.imageUrl != null)
          PostImage(thumbnailUrl: block.imageUrl!, fullUrl: block.imageUrl!),
    ];
    var imageIndex = 0;
    final prose = theme.textTheme.bodyLarge?.copyWith(height: 1.65);
    Widget scrollContent = SingleChildScrollView(
      physics: canRetry ? const AlwaysScrollableScrollPhysics() : null,
      padding: EdgeInsets.fromLTRB(20, 18 + topInset, 20, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: FilterableSelection(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SafeEmojiText(displayTitle,
                    textScaler: scaler,
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
                if (metadata.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SafeEmojiText(metadata,
                        textScaler: scaler,
                        style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant)),
                  ),
                if (displayCover case final cover?)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: ClipRRect(
                      borderRadius: const BorderRadius.all(
                          Radius.circular(appInputRadius)),
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: CachedImage(cover,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const SizedBox.shrink()),
                      ),
                    ),
                  ),
                if (article.summary case final summary?)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: _buildRichText(
                      splitArticleUrls(summary),
                      scaler: scaler,
                      style: prose?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                for (final block in blocks)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: switch (block.kind) {
                      ArticleBlockKind.image =>
                        _illustration(images, imageIndex++),
                      ArticleBlockKind.heading => _buildRichText(
                          block.spans,
                          scaler: scaler,
                          style: theme.textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ArticleBlockKind.quote => DecoratedBox(
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerLow,
                            border: BorderDirectional(
                              start: BorderSide(
                                  color: theme.colorScheme.outlineVariant,
                                  width: 2),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: _buildRichText(
                              block.spans,
                              scaler: scaler,
                              style: prose,
                            ),
                          ),
                        ),
                      ArticleBlockKind.paragraph => _buildRichText(
                          block.spans,
                          scaler: scaler,
                          style: prose,
                        ),
                    },
                  ),
                if (!_loading &&
                    (locked || blocks.isEmpty) &&
                    (canRetry || canOpen))
                  Padding(
                    padding: const EdgeInsets.only(top: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(appInputRadius),
                            border: Border.all(
                              color: theme.colorScheme.outlineVariant
                                  .withValues(alpha: .55),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            child: Text(
                              locked
                                  ? (_parsed?.lockNotice ??
                                      strings.articleLockedNotice)
                                  : strings.articleBodyUnavailable,
                              textScaler: scaler,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            if (canRetry)
                              AppPillButton(
                                icon: Icons.refresh_rounded,
                                label: Text(strings.articleRetryLoad),
                                onPressed: _refresh,
                              ),
                            if (canOpen)
                              AppPillButton(
                                icon: Icons.open_in_new_rounded,
                                label: Text(strings.articleReadOnWeb),
                                onPressed: openWeb,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (canRetry) {
      scrollContent = AppRefreshIndicator(
        edgeOffset: topInset,
        onRefresh: _refresh,
        child: scrollContent,
      );
    }
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppPageBar(
        allowGlass: true,
        title: Text(strings.articleCardLabel),
        actions: [
          if (canOpen)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 10),
              child: Center(
                child: GlassCircleButton(
                  tooltip: strings.articleOpenWeb,
                  icon: const Icon(Icons.open_in_new_rounded, size: 20),
                  onPressed: openWeb,
                ),
              ),
            ),
        ],
        bottom: _loading && !_pullRefreshing
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: SafeArea(
        top: false,
        child: scrollContent,
      ),
    );
  }

  Widget _illustration(List<PostImage> images, int index) => AppPressable(
        onPressed: () => _openImages(index, images),
        child: CachedImage(
          images[index].fullUrl,
          fit: BoxFit.contain,
          loadingBuilder: (_, child, progress) =>
              progress == null ? child : const SizedBox(height: 72),
          errorBuilder: (_, __, ___) =>
              const SizedBox(height: 72, child: Icon(Icons.image_outlined)),
        ),
      );
}

class _ArticleLinkText extends StatefulWidget {
  const _ArticleLinkText({
    required this.spans,
    required this.scaler,
    required this.onOpenLink,
    this.style,
  });

  final List<ArticleInlineSpan> spans;
  final TextScaler scaler;
  final TextStyle? style;
  final ValueChanged<Uri> onOpenLink;

  @override
  State<_ArticleLinkText> createState() => _ArticleLinkTextState();
}

class _ArticleLinkTextState extends State<_ArticleLinkText> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void initState() {
    super.initState();
    _rebuildRecognizers();
  }

  @override
  void didUpdateWidget(covariant _ArticleLinkText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spans != widget.spans) {
      _disposeRecognizers();
      _rebuildRecognizers();
    }
  }

  void _rebuildRecognizers() {
    for (final span in widget.spans) {
      final uri = span.url;
      if (uri != null) {
        _recognizers.add(
          TapGestureRecognizer()..onTap = () => widget.onOpenLink(uri),
        );
      }
    }
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final linkColor = Theme.of(context).colorScheme.primary;
    final linkStyle = (widget.style ?? const TextStyle()).copyWith(
      color: linkColor,
      decoration: TextDecoration.underline,
      decorationColor: linkColor.withValues(alpha: .55),
    );
    var recognizerIndex = 0;
    final fullText = widget.spans.map((s) => s.text).join();
    if (needsEmojiFontIsolation(fullText)) {
      final fontStyles = resolveEmojiSafeFontStyles(
        context,
        textStyle: widget.style,
      );
      return Text.rich(
        TextSpan(
          style: widget.style,
          children: [
            for (final span in widget.spans)
              ...buildEmojiSafeInlineSpans(
                context,
                span.text,
                styles: fontStyles,
                rootStyle: widget.style,
                textScaler: widget.scaler,
                style: span.url == null ? null : linkStyle,
                recognizer:
                    span.url == null ? null : _recognizers[recognizerIndex++],
              ),
          ],
        ),
        textScaler: widget.scaler,
      );
    }
    return Text.rich(
      TextSpan(
        style: widget.style,
        children: [
          for (final span in widget.spans)
            span.url == null
                ? TextSpan(text: span.text)
                : TextSpan(
                    text: span.text,
                    style: linkStyle,
                    recognizer: _recognizers[recognizerIndex++],
                  ),
        ],
      ),
      textScaler: widget.scaler,
    );
  }
}
