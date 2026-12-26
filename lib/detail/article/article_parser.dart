import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import '../../feed/feed_data.dart';

final _articleIdPattern = RegExp(r'^(?:1022:)?([0-9]{10,32})$');
final _authorRegionPattern = RegExp(r'发布于\s*([^\s·|]+)');
final _editorRegionPattern = RegExp(r'^发布于\s*([^\s·|]{1,32})$');
final _srcsetWidthPattern = RegExp(r'^(\S+)\s+(\d+)w$');
final _zeroWidthPattern = RegExp(r'[\u200B-\u200D\uFEFF]');
final _whitespacePattern = RegExp(r'\s+');

enum ArticleBlockKind { paragraph, heading, quote, image }

class ArticleInlineSpan {
  const ArticleInlineSpan(this.text, {this.url});

  final String text;
  final Uri? url;
}

class ArticleBlock {
  const ArticleBlock.image(String url)
      : kind = ArticleBlockKind.image,
        imageUrl = url,
        spans = const [];

  const ArticleBlock.text(this.kind, this.spans) : imageUrl = null;

  final ArticleBlockKind kind;
  final String? imageUrl;
  final List<ArticleInlineSpan> spans;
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

List<ArticleInlineSpan> splitArticleUrls(String text) {
  if (text.isEmpty) return const [];
  final result = <ArticleInlineSpan>[];
  var cursor = 0;
  for (final match in _bareUrlPattern.allMatches(text)) {
    final raw = match.group(0)!;
    final trimmed = _trimTrailingPunctuation(raw);
    final uri = _resolveExternalLink(trimmed);
    if (uri == null) continue;
    if (match.start > cursor) {
      result.add(ArticleInlineSpan(text.substring(cursor, match.start)));
    }
    result.add(ArticleInlineSpan(trimmed, url: uri));
    cursor = match.start + trimmed.length;
  }
  if (cursor < text.length) {
    result.add(ArticleInlineSpan(text.substring(cursor)));
  }
  return result;
}

List<ArticleInlineSpan> _trimBlockSpans(List<ArticleInlineSpan> raw) {
  if (raw.isEmpty) return const [];
  final merged = <ArticleInlineSpan>[];
  for (final span in raw) {
    if (span.text.isEmpty) continue;
    if (merged.isNotEmpty && merged.last.url == span.url) {
      merged[merged.length - 1] =
          ArticleInlineSpan(merged.last.text + span.text, url: span.url);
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
      merged[0] = ArticleInlineSpan(trimmed, url: first.url);
      break;
    }
  }
  while (merged.isNotEmpty) {
    final last = merged.last;
    final trimmed = last.text.trimRight();
    if (trimmed.isEmpty) {
      merged.removeLast();
    } else {
      merged[merged.length - 1] = ArticleInlineSpan(trimmed, url: last.url);
      break;
    }
  }
  return List<ArticleInlineSpan>.unmodifiable(merged);
}

String? extractArticleId(String? value) =>
    _articleIdPattern.firstMatch(value ?? '')?[1];

class ParsedArticle {
  const ParsedArticle({
    this.blocks = const [],
    this.title,
    this.author,
    this.coverUrl,
    this.publishedAt,
    this.region,
    this.locked = false,
    this.lockNotice,
  });

  final List<ArticleBlock> blocks;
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

ParsedArticle parseArticle(String source) {
  if (source.trimLeft().startsWith('{')) {
    final data = articleDetailData(source);
    if (data == null) return const ParsedArticle();
    final cover = asMap(data['cover_img']);
    final content = data['content'];
    final locked = articleDetailIsLocked(data);
    final payInfo = asMap(data['pay_info']);
    final blocks = content is String
        ? _articleBlocks(dom.Element.tag('div')..innerHtml = content)
        : const <ArticleBlock>[];
    return ParsedArticle(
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
      _authorRegionPattern.firstMatch(authorInfo?.text ?? '');
  final cover = document.querySelector('.main_toppic img');
  return ParsedArticle(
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
  for (final node in metadata.nodes) {
    final match = _editorRegionPattern.firstMatch(node.text?.trim() ?? '');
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
    final match = _srcsetWidthPattern.firstMatch(entry.trim());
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

List<ArticleBlock> _articleBlocks(dom.Element root) {
  for (final element in root.querySelectorAll(
      'script, style, iframe, noscript, button, [hidden], .artical_add_box, .DCI_v2')) {
    element.remove();
  }

  final blocks = <ArticleBlock>[];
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
  void visit(dom.Node parent, ArticleBlockKind kind, {Uri? inheritedLink}) {
    final spans = <ArticleInlineSpan>[];
    void flush() {
      final trimmed = _trimBlockSpans(spans);
      if (trimmed.isNotEmpty) blocks.add(ArticleBlock.text(kind, trimmed));
      spans.clear();
    }

    void inline(dom.Node node, {Uri? activeLink}) {
      if (node is dom.Text) {
        final normalized = node.data
            .replaceAll(_zeroWidthPattern, '')
            .replaceAll(_whitespacePattern, ' ');
        if (normalized.isEmpty) return;
        if (activeLink != null) {
          spans.add(ArticleInlineSpan(normalized, url: activeLink));
        } else {
          spans.addAll(splitArticleUrls(normalized));
        }
        return;
      }
      if (node is! dom.Element) return;
      final tag = node.localName;
      if (tag == 'br') {
        spans.add(const ArticleInlineSpan('\n'));
      } else if (tag == 'img') {
        final url = _articleImageUrl(node);
        if (url != null) {
          flush();
          blocks.add(ArticleBlock.image(url));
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
              ? ArticleBlockKind.quote
              : headings.contains(tag)
                  ? ArticleBlockKind.heading
                  : kind,
          inheritedLink: activeLink,
        );
      } else {
        if ((tag == 'td' || tag == 'th') && spans.isNotEmpty) {
          spans.add(const ArticleInlineSpan(' '));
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

  visit(root, ArticleBlockKind.paragraph);
  return blocks;
}
