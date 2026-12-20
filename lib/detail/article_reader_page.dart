import 'dart:async';

import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../emoji/safe_emoji_text.dart';
import '../emoji/unicode_emoji_runs.dart' show needsEmojiFontIsolation;
import '../feed/feed_data.dart';
import '../feed/image_viewer.dart';
import '../feed/keyword_filters.dart';
import '../feed/media_viewer_surface.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../reading/cached_image.dart';
import '../reading/reading_text_settings.dart';
import '../ui/app_theme_data.dart' show appInputRadius;
import '../ui/app_ui.dart';

typedef ArticleHtmlLoader = Future<String?> Function(Uri);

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
  _ParsedArticle? _parsed;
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
    final resolvedId =
        articleIdFromUrl(target) ?? _extractArticleId(article.id);
    return resolvedId == null
        ? null
        : Uri.https('weibo.com', '/ttarticle/p/show', {'id': resolvedId});
  }

  Future<void> _refresh() => _load(refresh: true);

  Future<void> _load({bool refresh = false}) async {
    if (refresh && (_loading || !_current)) return;
    final uri = _articleUri;
    final load = widget.loadArticle;
    _ParsedArticle? parsed;
    if (_current && uri != null && load != null) {
      if (refresh) {
        setState(() {
          _loading = true;
          _pullRefreshing = true;
        });
      }
      try {
        final source = await load(uri);
        if (_current && source != null) parsed = _parseArticle(source);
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
    List<_InlineSpan> spans, {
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
    final blocks = _parsed?.blocks ?? const <_ArticleBlock>[];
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
        if (block.kind == _Kind.image && block.imageUrl != null)
          PostImage(thumbnailUrl: block.imageUrl!, fullUrl: block.imageUrl!),
    ];
    var imageIndex = 0;
    final prose = theme.textTheme.bodyLarge?.copyWith(height: 1.65);
    Widget scrollContent = SingleChildScrollView(
      physics: canRetry ? const AlwaysScrollableScrollPhysics() : null,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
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
                      _splitBareUrls(summary),
                      scaler: scaler,
                      style: prose?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                for (final block in blocks)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: switch (block.kind) {
                      _Kind.image => _illustration(images, imageIndex++),
                      _Kind.heading => _buildRichText(
                          block.spans,
                          scaler: scaler,
                          style: theme.textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      _Kind.quote => DecoratedBox(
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
                      _Kind.paragraph => _buildRichText(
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
        onRefresh: _refresh,
        child: scrollContent,
      );
    }
    return Scaffold(
      appBar: AppBar(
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

  final List<_InlineSpan> spans;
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

enum _Kind { paragraph, heading, quote, image }

class _InlineSpan {
  const _InlineSpan(this.text, {this.url});

  final String text;
  final Uri? url;
}

class _ArticleBlock {
  const _ArticleBlock.image(String url)
      : kind = _Kind.image,
        imageUrl = url,
        spans = const [];

  const _ArticleBlock.text(this.kind, this.spans) : imageUrl = null;

  final _Kind kind;
  final String? imageUrl;
  final List<_InlineSpan> spans;
}

final _bareUrlPattern = RegExp(
  r'https?://[^\s<>"\u3000\u3002\uff0c\uff1b\uff1a\uff01\uff1f\u3001\u3010\u3011\uff08\uff09\u201c\u201d\u2018\u2019]+',
  caseSensitive: false,
);

Uri? _resolveExternalLink(String? raw) {
  final cleaned = webUrl(raw);
  if (cleaned == null) return null;
  final uri = Uri.tryParse(cleaned);
  if (uri == null || !uri.hasAuthority) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  return uri;
}

String _trimTrailingPunctuation(String candidate) {
  var value = candidate;
  while (value.isNotEmpty) {
    final last = value[value.length - 1];
    if (last == '.' ||
        last == ',' ||
        last == ';' ||
        last == ':' ||
        last == '!' ||
        last == '?' ||
        last == "'" ||
        last == '"') {
      value = value.substring(0, value.length - 1);
    } else if (last == ')' &&
        '('.allMatches(value).length < ')'.allMatches(value).length) {
      value = value.substring(0, value.length - 1);
    } else if (last == ']' &&
        '['.allMatches(value).length < ']'.allMatches(value).length) {
      value = value.substring(0, value.length - 1);
    } else {
      break;
    }
  }
  return value;
}

List<_InlineSpan> _splitBareUrls(String text) {
  if (text.isEmpty) return const [];
  final result = <_InlineSpan>[];
  var cursor = 0;
  for (final match in _bareUrlPattern.allMatches(text)) {
    final raw = match.group(0)!;
    final trimmed = _trimTrailingPunctuation(raw);
    final uri = _resolveExternalLink(trimmed);
    if (uri == null) continue;
    if (match.start > cursor) {
      result.add(_InlineSpan(text.substring(cursor, match.start)));
    }
    result.add(_InlineSpan(trimmed, url: uri));
    cursor = match.start + trimmed.length;
  }
  if (cursor < text.length) {
    result.add(_InlineSpan(text.substring(cursor)));
  }
  return result;
}

List<_InlineSpan> _trimBlockSpans(List<_InlineSpan> raw) {
  if (raw.isEmpty) return const [];
  final merged = <_InlineSpan>[];
  for (final span in raw) {
    if (span.text.isEmpty) continue;
    if (merged.isNotEmpty && merged.last.url == span.url) {
      merged[merged.length - 1] =
          _InlineSpan(merged.last.text + span.text, url: span.url);
    } else {
      merged.add(span);
    }
  }
  while (merged.isNotEmpty) {
    final first = merged.first;
    final trimmed = first.text.trimLeft();
    if (trimmed.isEmpty) {
      merged.removeAt(0);
    } else {
      merged[0] = _InlineSpan(trimmed, url: first.url);
      break;
    }
  }
  while (merged.isNotEmpty) {
    final last = merged.last;
    final trimmed = last.text.trimRight();
    if (trimmed.isEmpty) {
      merged.removeLast();
    } else {
      merged[merged.length - 1] = _InlineSpan(trimmed, url: last.url);
      break;
    }
  }
  return List<_InlineSpan>.unmodifiable(merged);
}

String? _extractArticleId(String? value) =>
    RegExp(r'^(?:1022:)?([0-9]{10,32})$').firstMatch(value ?? '')?[1];

class _ParsedArticle {
  const _ParsedArticle({
    this.blocks = const [],
    this.title,
    this.author,
    this.coverUrl,
    this.publishedAt,
    this.region,
    this.locked = false,
    this.lockNotice,
  });

  final List<_ArticleBlock> blocks;
  final String? title, author, coverUrl, publishedAt, region, lockNotice;
  final bool locked;
}

String? _articleText(Object? value) {
  final text = value is String ? value.trim() : '';
  return text.isEmpty ? null : text;
}

String? _payNoticeFromMap(Map<String, dynamic> payInfo) =>
    _articleText(payInfo['pay_text']) ??
    _articleText(asMap(payInfo['body_btn'])['desc']);

_ParsedArticle _parseArticle(String source) {
  if (source.trimLeft().startsWith('{')) {
    final data = articleDetailData(source);
    if (data == null) return const _ParsedArticle();
    final cover = asMap(data['cover_img']);
    final content = data['content'];
    final locked = articleDetailIsLocked(data);
    final payInfo = asMap(data['pay_info']);
    final blocks = content is String
        ? _articleBlocks(dom.Element.tag('div')..innerHtml = content)
        : const <_ArticleBlock>[];
    return _ParsedArticle(
      blocks: blocks,
      title: _articleText(data['title']),
      author: _articleText(asMap(data['userinfo'])['screen_name']),
      coverUrl: imageUrl(asMap(cover['full_image'])['url']) ??
          imageUrl(asMap(cover['image'])['url']),
      publishedAt: _articleText(data['create_at']?.toString()),
      region: _articleText(
          normalizeRegion(asMap(data['region_info'])['region_show'])),
      locked: locked,
      lockNotice: locked ? _payNoticeFromMap(payInfo) : null,
    );
  }
  final document = html.parse(source);
  final paywallEl = document.querySelector(
      '.paywall, .article-paywall, .artical_pay, .article_pay, .vip_article_pay, [data-paywall="true"]');
  final hasVplus = document.querySelector('#vplus_payread') != null;
  final vplusData =
      hasVplus ? vplusPayreadData(document) : const <String, dynamic>{};
  final vplusLocked = hasVplus && weiboFlag(vplusData['pay_status']) != true;
  final locked = paywallEl != null || vplusLocked;
  final root = document
          .querySelector('.WB_editor_iframe, .WB_editor_iframe_new') ??
      document.querySelector(
          '#article_content, .article-content, .article_content, .articalContent');
  final authorInfo = document.querySelector('.authorinfo');
  final time = authorInfo?.querySelector('.time')?.text;
  final authorRegion =
      RegExp(r'发布于\s*([^\s·|]+)').firstMatch(authorInfo?.text ?? '');
  final cover = document.querySelector('.main_toppic img');
  return _ParsedArticle(
    blocks: root != null ? _articleBlocks(root) : const [],
    title: _articleText(
        document.querySelector('[node-type="articleTitle"]')?.text),
    author: _articleText(authorInfo?.querySelector('.author1')?.text),
    coverUrl: cover == null ? null : _articleImageUrl(cover),
    publishedAt: _articleText(time?.split('发布于').first),
    region: authorRegion?[1] ??
        _editorRegion(document.querySelector('.main_editor')),
    locked: locked,
    lockNotice:
        locked && vplusData.isNotEmpty ? _payNoticeFromMap(vplusData) : null,
  );
}

String? _editorRegion(dom.Element? editor) {
  if (editor == null) return null;
  final metadata = editor.clone(true);
  for (final body in metadata.querySelectorAll(
      '.WB_editor_iframe, .WB_editor_iframe_new, #article_content, .article-content, .article_content, .articalContent')) {
    body.remove();
  }
  final label = RegExp(r'^发布于\s*([^\s·|]{1,32})$');
  for (final node in metadata.nodes) {
    final match = label.firstMatch(node.text?.trim() ?? '');
    if (match != null) return match[1];
  }
  return null;
}

String? _articleImageUrl(dom.Element image) {
  for (final name in ['data-src', 'data-original', 'src']) {
    final url = imageUrl(image.attributes[name]);
    if (url != null) return url;
  }
  String? largest;
  var largestWidth = 0;
  for (final entry in (image.attributes['srcset'] ?? '').split(',')) {
    final match = RegExp(r'^(\S+)\s+(\d+)w$').firstMatch(entry.trim());
    if (match == null) continue;
    final width = int.tryParse(match[2]!);
    final url = imageUrl(match[1]);
    if (url != null && width != null && width > largestWidth) {
      largestWidth = width;
      largest = url;
    }
  }
  return largest;
}

List<_ArticleBlock> _articleBlocks(dom.Element root) {
  for (final element in root.querySelectorAll(
      'script, style, iframe, noscript, button, [hidden], .artical_add_box, .DCI_v2')) {
    element.remove();
  }

  final blocks = <_ArticleBlock>[];
  const headings = {'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};
  const containers = {
    'p',
    'div',
    'li',
    'ul',
    'ol',
    'section',
    'figure',
    'figcaption',
    'article',
    'pre',
    'table',
    'tr',
  };
  void visit(dom.Node parent, _Kind kind, {Uri? inheritedLink}) {
    final spans = <_InlineSpan>[];
    void flush() {
      final trimmed = _trimBlockSpans(spans);
      if (trimmed.isNotEmpty) blocks.add(_ArticleBlock.text(kind, trimmed));
      spans.clear();
    }

    void inline(dom.Node node, {Uri? activeLink}) {
      if (node is dom.Text) {
        final normalized = node.data
            .replaceAll(RegExp(r'[\u200B-\u200D\uFEFF]'), '')
            .replaceAll(RegExp(r'\s+'), ' ');
        if (normalized.isEmpty) return;
        if (activeLink != null) {
          spans.add(_InlineSpan(normalized, url: activeLink));
        } else {
          spans.addAll(_splitBareUrls(normalized));
        }
        return;
      }
      if (node is! dom.Element) return;
      final tag = node.localName;
      if (tag == 'br') {
        spans.add(const _InlineSpan('\n'));
      } else if (tag == 'img') {
        final url = _articleImageUrl(node);
        if (url != null) {
          flush();
          blocks.add(_ArticleBlock.image(url));
        }
      } else if (tag == 'a') {
        final link =
            _resolveExternalLink(node.attributes['href']) ?? activeLink;
        for (final child in node.nodes) {
          inline(child, activeLink: link);
        }
      } else if (tag == 'blockquote' ||
          headings.contains(tag) ||
          containers.contains(tag)) {
        flush();
        visit(
          node,
          tag == 'blockquote'
              ? _Kind.quote
              : headings.contains(tag)
                  ? _Kind.heading
                  : kind,
          inheritedLink: activeLink,
        );
      } else {
        if ((tag == 'td' || tag == 'th') && spans.isNotEmpty) {
          spans.add(const _InlineSpan(' '));
        }
        for (final child in node.nodes) {
          inline(child, activeLink: activeLink);
        }
      }
    }

    for (final child in parent.nodes) {
      inline(child, activeLink: inheritedLink);
    }
    flush();
  }

  visit(root, _Kind.paragraph);
  return blocks;
}
