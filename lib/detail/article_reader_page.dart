import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:material_ui/material_ui.dart';

import '../feed/feed_data.dart';
import '../feed/image_viewer.dart';
import '../feed/keyword_filters.dart';
import '../l10n/app_localizations.dart';
import '../reading/cached_image.dart';
import '../reading/reading_text_settings.dart';
import '../ui/app_ui.dart';

typedef ArticleHtmlLoader = Future<String?> Function(Uri);

class ArticleReaderPage extends StatefulWidget {
  const ArticleReaderPage({
    super.key,
    required this.article,
    this.loadArticle,
    this.onOpenWeb,
    this.sessionGeneration,
    this.openedGeneration,
    this.sessionChanges,
  });

  final PostArticle article;
  final ArticleHtmlLoader? loadArticle;
  final ValueChanged<Uri>? onOpenWeb;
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
  List<_Block> _body = const [];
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

  Future<void> _load() async {
    final article = widget.article;
    final target = Uri.tryParse(article.url ?? '');
    final uri = articleIdFromUrl(target) != null
        ? target
        : article.id == null
            ? null
            : Uri.https('weibo.com', '/ttarticle/p/show', {'id': article.id!});
    var blocks = const <_Block>[];
    if (_current &&
        !article.webOnly &&
        uri != null &&
        widget.loadArticle != null) {
      try {
        final source = await widget.loadArticle!(uri);
        if (_current && source != null) blocks = _parseBody(source);
      } catch (_) {
        // Keep the article preview and its web entry if the body is unavailable.
      }
    }
    if (_current) {
      setState(() {
        _loading = false;
        _body = blocks;
      });
    } else if (mounted) {
      _sessionChanged();
    }
  }

  void _openImages(int index, List<PostImage> images) {
    if (!_current) return;
    final route = MaterialPageRoute<void>(
      builder: (_) => ImageViewer(images: images, initialIndex: index),
    );
    _imageRoute = route;
    Navigator.of(context).push(route).whenComplete(() {
      if (identical(_imageRoute, route)) _imageRoute = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    if (!_current) return const Scaffold();
    final article = widget.article;
    final theme = Theme.of(context);
    final scaler = ReadingTextScope.of(context)?.value.scaler ??
        MediaQuery.textScalerOf(context);
    final target = Uri.tryParse(webUrl(article.url) ?? '');
    final canOpen = target?.hasAuthority == true && widget.onOpenWeb != null;
    void openWeb() {
      if (_current && canOpen) widget.onOpenWeb!(target!);
    }

    final images = [
      for (final block in _body)
        if (block.$1 == _Kind.image)
          PostImage(thumbnailUrl: block.$2, fullUrl: block.$2),
    ];
    var imageIndex = 0;
    final prose = theme.textTheme.bodyLarge?.copyWith(height: 1.65);
    return Scaffold(
      appBar: AppBar(
        title: Text(strings.articleCardLabel),
        actions: [
          if (canOpen)
            IconButton(
              tooltip: strings.articleOpenWeb,
              icon: const Icon(Icons.open_in_new_rounded),
              onPressed: openWeb,
            ),
        ],
        bottom: _loading
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: FilterableSelection(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(article.title,
                        textScaler: scaler,
                        style: theme.textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    if (article.author case final author?)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(author,
                            textScaler: scaler,
                            style: theme.textTheme.labelLarge?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant)),
                      ),
                    if (article.coverUrl case final cover?)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: ClipRRect(
                          borderRadius:
                              const BorderRadius.all(Radius.circular(12)),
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
                        child: Text(summary,
                            textScaler: scaler,
                            style: prose?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant)),
                      ),
                    for (final (kind, value) in _body)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: switch (kind) {
                          _Kind.image => _illustration(images, imageIndex++),
                          _Kind.heading => Text(value,
                              textScaler: scaler,
                              style: theme.textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w700)),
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
                                child: Text(value,
                                    textScaler: scaler, style: prose),
                              ),
                            ),
                          _Kind.paragraph =>
                            Text(value, textScaler: scaler, style: prose),
                        },
                      ),
                    if (!_loading && _body.isEmpty && canOpen)
                      Padding(
                        padding: const EdgeInsets.only(top: 20),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: AppPillButton(
                            icon: Icons.open_in_new_rounded,
                            label: Text(strings.articleReadOnWeb),
                            onPressed: openWeb,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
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

enum _Kind { paragraph, heading, quote, image }

typedef _Block = (_Kind, String);

List<_Block> _parseBody(String source) {
  final document = html.parse(source);
  if (document.querySelector(
          '.paywall, .article-paywall, .artical_pay, .article_pay, .vip_article_pay, [data-paywall="true"]') !=
      null) return const [];
  final root = document
          .querySelector('.WB_editor_iframe, .WB_editor_iframe_new') ??
      document.querySelector(
          '#article_content, .article-content, .article_content, .articalContent');
  if (root == null) return const [];
  for (final element in root.querySelectorAll(
      'script, style, iframe, noscript, button, [hidden], .artical_add_box')) {
    element.remove();
  }

  final blocks = <_Block>[];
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
    'article'
  };
  void visit(dom.Node parent, _Kind kind) {
    final buffer = StringBuffer();
    void flush() {
      final value = buffer.toString().trim();
      if (value.isNotEmpty) blocks.add((kind, value));
      buffer.clear();
    }

    void inline(dom.Node node) {
      if (node is dom.Text) {
        buffer.write(node.data.replaceAll(RegExp(r'\s+'), ' '));
        return;
      }
      if (node is! dom.Element) return;
      final tag = node.localName;
      if (tag == 'br') {
        buffer.writeln();
      } else if (tag == 'img') {
        final url = imageUrl(node.attributes['data-src']) ??
            imageUrl(node.attributes['data-original']) ??
            imageUrl(node.attributes['src']);
        if (url != null) {
          flush();
          blocks.add((_Kind.image, url));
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
                    : kind);
      } else {
        node.nodes.forEach(inline);
      }
    }

    parent.nodes.forEach(inline);
    flush();
  }

  visit(root, _Kind.paragraph);
  return blocks;
}
