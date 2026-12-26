import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import '../performance/fast_patterns.dart';
import 'search_api.dart';

final _loginTitlePattern = RegExp(r'^登录\s*[-–—]\s*微博$');
final _authorUidPathPattern = RegExp(r'^/(?:u/)?(\d+)/?$');
final _absoluteTimePattern =
    RegExp(r'^\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}(?::\d{2})?$');
final _todayTimePattern = RegExp(r'^(今天|昨天)\s*(\d{1,2}):(\d{2})$');
final _olderTimePattern =
    RegExp(r'^(\d{1,2})月(\d{1,2})日\s*(?:(\d{1,2}):(\d{2}))?$');
final _minutesAgoPattern = RegExp(r'^(\d+)分钟前$');
final _actionCountPattern = RegExp(r'(\d+(?:\.\d+)?)([万亿]?)');

enum AdvancedSearchType {
  all,
  hot,
  original,
  following,
  verified,
  media,
  viewpoint
}

enum AdvancedSearchMedia { all, image, video, music, link }

enum AdvancedSearchTimePreset { any, hour1, hour24, day7, day30, custom }

class AdvancedSearchFilter {
  const AdvancedSearchFilter({
    this.type = AdvancedSearchType.all,
    this.media = AdvancedSearchMedia.all,
    this.timePreset = AdvancedSearchTimePreset.any,
    this.customStart,
    this.customEnd,
  });

  final AdvancedSearchType type;
  final AdvancedSearchMedia media;
  final AdvancedSearchTimePreset timePreset;
  final DateTime? customStart;
  final DateTime? customEnd;

  bool get isActive => activeCount > 0;

  int get activeCount =>
      (type == AdvancedSearchType.all ? 0 : 1) +
      (media == AdvancedSearchMedia.all ? 0 : 1) +
      (timePreset == AdvancedSearchTimePreset.any ? 0 : 1);

  AdvancedSearchFilter copyWith({
    AdvancedSearchType? type,
    AdvancedSearchMedia? media,
    AdvancedSearchTimePreset? timePreset,
  }) =>
      AdvancedSearchFilter(
        type: type ?? this.type,
        media: media ?? this.media,
        timePreset: timePreset ?? this.timePreset,
        customStart: customStart,
        customEnd: customEnd,
      );

  ({DateTime start, DateTime end})? _range(DateTime end) {
    if (timePreset == AdvancedSearchTimePreset.custom) {
      final start = customStart, end = customEnd;
      if (start == null || end == null || end.isBefore(start)) return null;
      return (start: start, end: end);
    }
    final duration = switch (timePreset) {
      AdvancedSearchTimePreset.hour1 => const Duration(hours: 1),
      AdvancedSearchTimePreset.hour24 => const Duration(hours: 24),
      AdvancedSearchTimePreset.day7 => const Duration(days: 7),
      AdvancedSearchTimePreset.day30 => const Duration(days: 30),
      _ => null,
    };
    return duration == null ? null : (start: end.subtract(duration), end: end);
  }

  /// Builds desktop search parameters. [kind] supplies the tab's implied
  /// axis (hot / following / realtime ordering, image / video media) whenever
  /// this filter leaves that axis at its default, so applying an unrelated
  /// filter (e.g. a time range) never silently widens the selected tab.
  Map<String, String> toQueryParameters(String query,
      {int page = 1, DateTime? now, SearchKind kind = SearchKind.posts}) {
    final impliedType = switch (kind) {
      SearchKind.hot => ('xsort', 'hot'),
      SearchKind.following => ('atten', '1'),
      SearchKind.realtime => ('xsort', 'time'),
      _ => null,
    };
    final impliedMedia = switch (kind) {
      SearchKind.images => 'haspic',
      SearchKind.videos => 'hasvideo',
      _ => null,
    };
    final (typeKey, typeValue) = switch (type) {
      AdvancedSearchType.all => impliedType ?? ('typeall', '1'),
      AdvancedSearchType.hot => ('xsort', 'hot'),
      AdvancedSearchType.original => ('scope', 'ori'),
      AdvancedSearchType.following => ('atten', '1'),
      AdvancedSearchType.verified => ('vip', '1'),
      AdvancedSearchType.media => ('category', '4'),
      AdvancedSearchType.viewpoint => ('viewpoint', '1'),
    };
    final mediaKey = switch (media) {
      AdvancedSearchMedia.all => impliedMedia ?? 'suball',
      AdvancedSearchMedia.image => 'haspic',
      AdvancedSearchMedia.video => 'hasvideo',
      AdvancedSearchMedia.music => 'hasmusic',
      AdvancedSearchMedia.link => 'haslink',
    };
    final range = _range(now ?? DateTime.now());
    return {
      'q': query,
      'Refer': 'g',
      if (page > 1) 'page': '$page',
      typeKey: typeValue,
      mediaKey: '1',
      if (range != null)
        'timescope': 'custom:${_hour(range.start)}:${_hour(range.end)}',
    };
  }

  static String _hour(DateTime time) {
    final year = time.year.toString().padLeft(4, '0');
    final month = time.month.toString().padLeft(2, '0');
    final day = time.day.toString().padLeft(2, '0');
    return '$year-$month-$day-${time.hour}';
  }

  bool matchesLocal(WeiboPost post, {DateTime? now}) {
    if (type == AdvancedSearchType.original && post.retweet != null) {
      return false;
    }
    final matchesMedia = switch (media) {
      AdvancedSearchMedia.image =>
        post.images.isNotEmpty || (post.retweet?.images.isNotEmpty ?? false),
      AdvancedSearchMedia.video =>
        post.videos.isNotEmpty || (post.retweet?.videos.isNotEmpty ?? false),
      AdvancedSearchMedia.link =>
        post.text.contains('http') || post.shortLinks.isNotEmpty,
      _ => true,
    };
    if (!matchesMedia) return false;
    if (timePreset == AdvancedSearchTimePreset.any) return true;
    final range = _range(now ?? DateTime.now());
    final time = post.createdAt ?? parseWeiboTime(post.rawTime);
    return range != null &&
        time != null &&
        !time.isBefore(range.start) &&
        !time.isAfter(range.end);
  }

  @override
  bool operator ==(Object other) =>
      other is AdvancedSearchFilter &&
      type == other.type &&
      media == other.media &&
      timePreset == other.timePreset &&
      (timePreset != AdvancedSearchTimePreset.custom ||
          (customStart == other.customStart && customEnd == other.customEnd));

  @override
  int get hashCode => Object.hash(
        type,
        media,
        timePreset,
        timePreset == AdvancedSearchTimePreset.custom ? customStart : null,
        timePreset == AdvancedSearchTimePreset.custom ? customEnd : null,
      );
}

SearchResult parseDesktopSearchHtml(String markup) {
  final document = html.parse(markup);
  final cards =
      document.querySelectorAll('[action-type="feed_list_item"][mid]');
  late final lowerMarkup = markup.toLowerCase();
  if (cards.isEmpty &&
      (lowerMarkup.contains('passport.weibo.com') ||
          lowerMarkup.contains('sina visitor system') ||
          _loginTitlePattern
              .hasMatch(document.querySelector('title')?.text.trim() ?? ''))) {
    throw const FeedException(Copy.logInToContinue, needsSession: true);
  }
  final posts = <String, WeiboPost>{};
  final now = DateTime.now();
  for (final card in cards) {
    final id = card.attributes['mid']!;
    if (!isAsciiDigits(id) || posts.containsKey(id)) continue;
    final post = _parseCard(card, id, now);
    if (post != null) posts[id] = post;
  }
  final next = document
      .querySelectorAll('a.next, .next a[href], ul.page-list a[href]')
      .where(_isNextPage)
      .firstOrNull;
  final page = _pageParameter(next?.attributes['href']);
  return SearchResult(
    posts: List.unmodifiable(posts.values),
    hasMore: next != null,
    next: page != null && page > 0 ? FeedCursor({'page': '$page'}) : null,
  );
}

WeiboPost? _parseCard(Element card, String id, DateTime now) {
  Element? main(String selector) => card
      .querySelectorAll(selector)
      .where((element) => !_hasAncestor(
          element, (node) => node.classes.contains('card-comment')))
      .firstOrNull;

  final author = main('.name') ?? main('[nick-name]');
  final full = main('[node-type="feed_list_content_full"]');
  final content = full ?? main('[node-type="feed_list_content"]');
  if (content == null) return null;
  final name = author?.attributes['nick-name'] ??
      content.attributes['nick-name'] ??
      author?.text.trim();
  final details = main('.from')?.querySelectorAll('a') ?? const <Element>[];
  final time = details.firstOrNull;
  final rawTime = time?.text.trim() ?? '';
  final avatar = main('.avator img, .avatar img');
  final images = <String>{
    for (final image in card.querySelectorAll('.media-piclist img'))
      if (_imageSource(image) case final url?) url,
  };
  final counts = _counts(main('.card-act'));
  const toggles = '[action-type="fl_unfold"], [action-type="fl_fold"], '
      '[action-type="feed_list_unfold"], [action-type="feed_list_fold"]';
  final textNode =
      content.querySelector(toggles) == null ? content : content.clone(true);
  if (!identical(textNode, content)) {
    for (final toggle in textNode.querySelectorAll(toggles)) {
      toggle.remove();
    }
  }
  final emoji = <String, String>{};
  final text = plainText(textNode.innerHtml, emojiImages: emoji);
  return WeiboPost(
    id: id,
    author: name == null || name.isEmpty ? '微博用户' : name,
    authorUid: _authorUid(author),
    avatarUrl: avatar == null ? null : _imageSource(avatar),
    text: text,
    emojiImages: Map.unmodifiable(emoji),
    rawTime: rawTime,
    createdAt: _desktopTime(time?.attributes['title'] ?? '', now) ??
        _desktopTime(rawTime, now),
    source: details.length > 1 ? details[1].text.trim() : '',
    images: [
      for (final url in images)
        PostImage(thumbnailUrl: url, fullUrl: url).withLargeFallback()
    ],
    reposts: counts.reposts,
    comments: counts.comments,
    likes: counts.likes,
    isLongText: full != null,
  );
}

String? _imageSource(Element image) =>
    imageUrl(image.attributes['data-src']) ?? imageUrl(image.attributes['src']);

String? _authorUid(Element? author) {
  final href = author?.attributes['href'];
  if (href == null) return null;
  final uri = Uri.https('weibo.com').resolveUri(Uri.tryParse(href) ?? Uri());
  if (!const {'weibo.com', 'www.weibo.com'}.contains(uri.host)) return null;
  return _authorUidPathPattern.firstMatch(uri.path)?.group(1);
}

DateTime? _desktopTime(String value, DateTime now) {
  if (_absoluteTimePattern.hasMatch(value)) {
    return DateTime.tryParse('$value+08:00');
  }
  late final china = now.toUtc().add(const Duration(hours: 8));
  final today = _todayTimePattern.firstMatch(value);
  if (today != null) {
    return DateTime.utc(
        china.year,
        china.month,
        china.day - (today[1] == '昨天' ? 1 : 0),
        int.parse(today[2]!) - 8,
        int.parse(today[3]!));
  }
  final older = _olderTimePattern.firstMatch(value);
  if (older != null) {
    return DateTime.utc(
        china.year,
        int.parse(older[1]!),
        int.parse(older[2]!),
        (int.tryParse(older[3] ?? '') ?? 0) - 8,
        int.tryParse(older[4] ?? '') ?? 0);
  }
  final minutes = _minutesAgoPattern.firstMatch(value);
  if (minutes != null) {
    return now.subtract(Duration(minutes: int.parse(minutes[1]!)));
  }
  return value == '刚刚' ? now : parseWeiboTime(value);
}

({int reposts, int comments, int likes}) _counts(Element? card) {
  var reposts = 0, comments = 0, likes = 0;
  for (final action
      in card?.querySelectorAll('a, button') ?? const <Element>[]) {
    final kind = action.attributes['action-type'] ?? '';
    final label = action.text.trim();
    final match = _actionCountPattern.firstMatch(label.replaceAll(',', ''));
    final number = double.tryParse(match?[1] ?? '') ?? 0;
    final count = (number *
            switch (match?[2]) {
              '万' => 10000,
              '亿' => 100000000,
              _ => 1,
            })
        .round();
    if (kind.contains('forward') ||
        kind.contains('repost') ||
        label.startsWith('转发')) {
      reposts = count;
    } else if (kind.contains('comment') || label.startsWith('评论')) {
      comments = count;
    } else if (kind.contains('like') ||
        label.startsWith('赞') ||
        action.querySelector('.woo-like-count, [node-type="like_status"]') !=
            null) {
      likes = count;
    }
  }
  return (reposts: reposts, comments: comments, likes: likes);
}

bool _isNextPage(Element link) {
  if (_hasAncestor(
      link,
      (node) =>
          node.classes.contains('disabled') ||
          node.attributes['aria-disabled'] == 'true')) return false;
  const labels = {'下一页', '下页', 'next', 'next page'};
  return _hasAncestor(link, (node) => node.classes.contains('next')) ||
      (link.attributes['rel'] ?? '').split(' ').contains('next') ||
      [link.text, link.attributes['aria-label'], link.attributes['title']]
          .any((label) => labels.contains(label?.trim().toLowerCase()));
}

int? _pageParameter(String? href) {
  if (href == null) return null;
  try {
    return integer(Uri.tryParse(href)?.queryParameters['page']);
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

bool _hasAncestor(Element element, bool Function(Element) matches) {
  for (Element? node = element; node != null; node = node.parent) {
    if (matches(node)) return true;
  }
  return false;
}
