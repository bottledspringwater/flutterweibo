import 'supertopic_link.dart';
export 'supertopic_link.dart' show isSuperTopicContainer, superTopicContainerId;
import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import '../performance/fast_patterns.dart';

final _superTopicRootPattern = RegExp(r'^100808[A-Za-z0-9]+$');
final _oidPrefixPattern = RegExp(r'^1022:');
final _flowControlChars = RegExp(r'[\x00-\x1f\x7f]');
final _containerPattern = RegExp(r'^[A-Za-z0-9_=&%+.-]+$');

class SuperTopicSummary {
  const SuperTopicSummary(
      {required this.id,
      required this.name,
      this.avatar,
      this.description = '',
      this.stats = const [],
      this.followed,
      this.checkedIn});
  final String id, name, description;
  final String? avatar;
  final List<String> stats;
  final bool? followed, checkedIn;
}

class SuperTopicChannel {
  const SuperTopicChannel(
      {required this.name, required this.containerId, this.isDefault = false});
  final String name, containerId;
  final bool isDefault;
}

class SuperTopicPage {
  const SuperTopicPage(
      {required this.topic,
      required this.feed,
      this.channels = const [],
      this.filters = const [],
      this.notice,
      this.rules,
      this.rawPageInfo = const {},
      this.mediaImages = const []});
  final SuperTopicSummary topic;
  final FeedPage feed;
  final List<SuperTopicChannel> channels, filters;
  final String? notice, rules;
  final Map<String, dynamic> rawPageInfo;
  final List<PostImage> mediaImages;
}

class SuperTopicListPage {
  const SuperTopicListPage({required this.topics, this.next});
  final List<SuperTopicSummary> topics;
  final FeedCursor? next;
}

class SuperTopicApi {
  const SuperTopicApi({required this.getJson, this.expectedUid});
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final String? Function()? expectedUid;
  Future<SuperTopicPage> fetch(String containerId,
      {FeedCursor? cursor, bool fallbackOnEmptyFeed = false}) async {
    final desktopTarget = _decodeDesktopTarget(containerId);
    if (containerId.startsWith('desktop:') && desktopTarget == null) {
      throw _unavailable;
    }
    if (desktopTarget != null || cursor?.parameters['_source'] == 'desktop') {
      final root = desktopTarget?.$1 ?? containerId;
      final flow = desktopTarget?.$2 ?? containerId;
      if (cursor != null &&
          (cursor.parameters['_target'] != containerId ||
              cursor.parameters['_root'] != root ||
              cursor.parameters['_flow'] != flow)) {
        throw _malformed;
      }
      return _fetchDesktop(containerId, root: root, flow: flow, cursor: cursor);
    }
    final canFallback =
        cursor == null && _superTopicRootPattern.hasMatch(containerId);
    SuperTopicPage? mobile;
    try {
      mobile = await _fetchMobile(containerId, cursor: cursor);
    } catch (error) {
      if (!canFallback || stopsFetch(error)) rethrow;
    }
    if (mobile != null &&
        (!canFallback ||
            mobile.feed.posts.isNotEmpty ||
            (!fallbackOnEmptyFeed &&
                (mobile.topic.name.isNotEmpty ||
                    mobile.channels.isNotEmpty ||
                    mobile.filters.isNotEmpty ||
                    mobile.mediaImages.isNotEmpty)))) return mobile;
    return _fetchDesktop(containerId, root: containerId, flow: containerId);
  }

  Future<SuperTopicPage> _fetchMobile(String containerId,
      {FeedCursor? cursor}) async {
    // Tabs and filters may target another container family. Entry routing uses
    // isSuperTopicContainer; this method preserves a server supplied target.
    if (_container(containerId) == null) throw _unavailable;
    final parameters = <String, String>{'containerid': containerId};
    for (final key in ['page_type', 'since_id', 'page']) {
      final value = cursor?.parameters[key];
      if (value != null && value.isNotEmpty) parameters[key] = value;
    }
    final json = await getJson(
        Uri.https('m.weibo.cn', '/api/container/getIndex', parameters));
    return _parseMobile(json, containerId, cursor: cursor);
  }

  SuperTopicPage _parseMobile(Map<String, dynamic> json, String containerId,
      {FeedCursor? cursor}) {
    requireSuccess(json);
    final data = asMap(json['data']);
    if (data['cards'] is! List) throw _malformed;
    final info = asMap(data['pageInfo'] ?? data['cardlistInfo']);
    final channels = <String, SuperTopicChannel>{};
    final filters = <String, SuperTopicChannel>{};
    void addChannels(Object? rows, Map<String, SuperTopicChannel> output) {
      if (rows is! List) return;
      for (final row in rows) {
        final entry = asMap(row);
        final id = _container(entry['containerid']);
        final name = _text(entry['name'] ?? entry['title']);
        if (id == null || name.isEmpty) continue;
        output.putIfAbsent(
            id,
            () => SuperTopicChannel(
                name: name,
                containerId: id,
                isDefault: weiboFlag(entry['isDefault']) == true ||
                    weiboFlag(entry['default_add']) == true));
      }
    }

    final heads = info['cardlist_head_cards'];
    if (heads is List) {
      for (final head in heads) {
        addChannels(asMap(head)['channel_list'], channels);
      }
    }
    final mediaImages = <String, PostImage>{};
    final notices = <String>{};
    final rules = <String>{};
    void collect(Object? raw) {
      if (raw is List) {
        for (final value in raw) {
          collect(value);
        }
      }
      if (raw is! Map) return;
      final card = asMap(raw);
      addChannels(card['filter_group'], filters);
      // Official chaohua information card41 separates its label and body.
      // A label determines meaning; neither arbitrary post text nor guessed
      // pageInfo.notice/rules keys are treated as community information.
      if (integer(card['card_type']) == 41) {
        final title = card['title'];
        final label = _text(
            card['item_name'] ?? (title is Map ? asMap(title)['text'] : title));
        final content = _text(card['item_content']);
        if (content.isNotEmpty) {
          if (label.contains('公告')) notices.add(content);
          if (label.contains('规则') || label.contains('公约')) rules.add(content);
        }
      }
      // Official mobile card47 supplies the thumbnail and the original.
      if (integer(card['card_type']) == 47 && card['pics'] is List) {
        for (final rawPic in card['pics'] as List) {
          final pic = asMap(rawPic);
          final postPic = asMap(
              asMap(asMap(pic['mblog'])['pic_infos'])['${pic['pic_id']}']);
          final large = asMap(postPic['large']);
          final full = imageUrl(large['url']) ?? imageUrl(pic['pic_big']);
          final thumb = imageUrl(pic['pic_middle']) ??
              imageUrl(asMap(postPic['thumbnail'])['url']);
          if (full != null && thumb != null) {
            mediaImages.putIfAbsent(
                full,
                () => PostImage(
                    thumbnailUrl: thumb,
                    fullUrl: full,
                    width: integer(large['width']),
                    height: integer(large['height'])));
          }
        }
      }
      collect(card['card_group']);
      collect(card['groups']);
      collect(card['items']);
      // Desktop grouped information cards wrap each card in items[].data.
      if (card['data'] is Map) collect(card['data']);
    }

    collect(data['cards']);
    collect(data['groups']);
    final feed = FeedPage.fromJson(json);
    FeedCursor? next;
    if (feed.posts.isNotEmpty || mediaImages.isNotEmpty) {
      final since = '${info['since_id'] ?? ''}';
      final page = integer(info['page']);
      final pageType =
          cursor?.parameters['page_type'] ?? _text(info['page_type']);
      if ((since.isNotEmpty && since != '0') || (page != null && page > 0)) {
        final parameters = <String, String>{
          if (pageType.isNotEmpty) 'page_type': pageType,
          if (page != null && page > 0) 'page': '$page',
          if (since.isNotEmpty && since != '0') 'since_id': since,
        };
        final candidate = FeedCursor(Map.unmodifiable(parameters));
        if (!candidate.sameAs(cursor)) next = candidate;
      }
    }
    return SuperTopicPage(
        topic: SuperTopicSummary(
            id: containerId,
            name: _text(info['page_title'] ??
                info['cardlist_title'] ??
                info['title_top']),
            avatar: imageUrl(info['portrait']),
            description: _text(info['desc']),
            stats: _textList(info['desc_more'])),
        feed: FeedPage(posts: feed.posts, next: next),
        channels: List.unmodifiable(channels.values),
        filters: List.unmodifiable(filters.values),
        notice: notices.isEmpty ? null : notices.join('\n\n'),
        rules: rules.isEmpty ? null : rules.join('\n\n'),
        rawPageInfo: Map.unmodifiable(info),
        mediaImages: List.unmodifiable(mediaImages.values));
  }

  Future<SuperTopicPage> _fetchDesktop(String target,
      {required String root, required String flow, FeedCursor? cursor}) async {
    if (!_superTopicRootPattern.hasMatch(root) || flow.isEmpty) {
      throw _unavailable;
    }
    const internalKeys = {'_source', '_target', '_root', '_flow'};
    final parameters = <String, String>{
      'lcardid': '',
      'flowId': flow,
      for (final entry
          in cursor?.parameters.entries ?? <MapEntry<String, String>>[])
        if (!internalKeys.contains(entry.key)) entry.key: entry.value,
    };
    final json = await getJson(
        Uri.https('weibo.com', '/ajax_proxy/chaohua/page', parameters));
    if (json['ok'] == 0 || json['ok'] == -100 || json['url'] != null)
      requireSuccess(json);
    final header = asMap(json['header']);
    if (header['type'] == 'sgPageUnavailable') throw _unavailable;
    final info = asMap(header['data']);
    final oid = '${info['oid'] ?? ''}'.replaceFirst(_oidPrefixPattern, '');
    if (oid.isNotEmpty && oid != root) throw _malformed;
    final items = json['items'];
    if (items is! List && info.isEmpty) throw _malformed;
    final channelInfo = asMap(json['channelInfo']);
    final selectedFlow =
        asMap(asMap(channelInfo['channelConfig'])['selectInfo'])['flowId'];
    final channels = <SuperTopicChannel>[];
    final rawChannels = channelInfo['channels'];
    if (rawChannels is List) {
      for (final raw in rawChannels) {
        final row = asMap(raw);
        final id = row['flowId'];
        final name = _text(row['title']);
        if (id is String && id.isNotEmpty && name.isNotEmpty) {
          channels.add(SuperTopicChannel(
              name: name,
              containerId: _desktopTarget(root, id),
              isDefault: id == selectedFlow));
        }
      }
    }
    final cards = <Map<String, dynamic>>[];
    final filters = <String, SuperTopicChannel>{};
    String description = '';
    void collect(Object? value) {
      if (value is! List) return;
      for (final raw in value) {
        final item = asMap(raw);
        if (item['category'] == 'group') collect(item['items']);
        final data = asMap(item['data']);
        if (item['category'] == 'feed' && data.isNotEmpty) {
          cards.add({'mblog': data});
        } else if ((item['category'] == 'card' || data['card_type'] != null) &&
            data.isNotEmpty) {
          final card = Map<String, dynamic>.from(data)..remove('filter_group');
          cards.add(card);
          if (integer(data['card_type']) == 41 &&
              _text(data['item_name']).contains('简介')) {
            description = _text(data['item_content']);
          }
          final rows = data['filter_group'];
          if (rows is List) {
            for (final rawFilter in rows) {
              final row = asMap(rawFilter);
              final id = row['containerid'];
              final name = _text(row['name']);
              if (id is String && id.isNotEmpty && name.isNotEmpty) {
                final key = _desktopTarget(root, id);
                filters.putIfAbsent(
                    key,
                    () => SuperTopicChannel(
                        name: name, containerId: key, isDefault: id == flow));
              }
            }
          }
        }
      }
    }

    collect(items);
    final parsed = _parseMobile({
      'ok': 1,
      'data': {
        'cards': cards,
        'pageInfo': {
          'page_title': info['nick'],
          'portrait': info['portrait'],
          'desc_more': info['desc_more'],
          'desc': description,
        }
      }
    }, target);
    FeedCursor? next;
    final more = asMap(json['moreInfo'])['params'];
    if (more is Map &&
        more.isNotEmpty &&
        (parsed.feed.posts.isNotEmpty || parsed.mediaImages.isNotEmpty)) {
      final params = <String, String>{
        '_source': 'desktop',
        '_target': target,
        '_root': root,
        '_flow': flow
      };
      for (final entry in more.entries) {
        if (entry.key is! String ||
            internalKeys.contains(entry.key) ||
            (entry.value is! String &&
                entry.value is! num &&
                entry.value is! bool)) {
          throw _malformed;
        }
        params[entry.key as String] = '${entry.value}';
      }
      final candidate = FeedCursor(Map.unmodifiable(params));
      if (!candidate.sameAs(cursor)) next = candidate;
    }
    return SuperTopicPage(
        topic: parsed.topic,
        feed: FeedPage(posts: parsed.feed.posts, next: next),
        channels: List.unmodifiable(channels),
        filters: List.unmodifiable(filters.values),
        notice: parsed.notice,
        rules: parsed.rules,
        mediaImages: parsed.mediaImages,
        rawPageInfo: Map.unmodifiable(info));
  }

  Future<SuperTopicListPage> search(String query, {FeedCursor? cursor}) async {
    final term = query.trim();
    if (term.isEmpty) throw const FeedException(Copy.enterASearchTerm);
    return _desktopList(sortId: '0', keyword: term, cursor: cursor);
  }

  Future<SuperTopicListPage> discovery({FeedCursor? cursor}) =>
      _category(cursor: cursor);

  Future<SuperTopicListPage> followed({FeedCursor? cursor}) async {
    final owner = expectedUid?.call();
    void checkOwner() {
      if (expectedUid != null &&
          (owner == null || owner.isEmpty || expectedUid!() != owner)) {
        throw const FeedException(Copy.unableToVerifyTheDesktopLoginFor,
            needsSession: true);
      }
    }

    checkOwner();
    if (expectedUid != null) {
      final identity = await getJson(Uri.https('weibo.com',
          '/ajax/statuses/config', {'type': 'uid', 'loginUid': owner!}));
      requireSuccess(identity);
      checkOwner();
      if ('${identity['data']}' != owner) {
        throw const FeedException(Copy.unableToVerifyTheDesktopLoginFor,
            needsSession: true);
      }
    }
    final page = integer(cursor?.parameters['page']) ?? 1;
    if (page < 1) throw _malformed;
    final json = await getJson(Uri.https(
        'weibo.com',
        '/ajax/profile/topicContent',
        {'tabid': '231093_-_chaohua', 'page': '$page'}));
    checkOwner();
    requireSuccess(json);
    final data = asMap(json['data']);
    final rows = data['list'];
    if (rows is! List) throw _malformed;
    final topics = <String, SuperTopicSummary>{};
    void addRows(List values) {
      for (final raw in values) {
        final row = asMap(raw);
        final oid = '${row['oid'] ?? ''}';
        final id = superTopicContainerId(row['link']) ??
            (isSuperTopicContainer(oid) ? oid : null);
        final name = _text(row['title']);
        if (id == null || name.isEmpty) continue;
        topics.putIfAbsent(
            id,
            () => SuperTopicSummary(
                id: id,
                name: name,
                avatar: imageUrl(row['pic']),
                description: _text(row['content1']),
                stats: [_text(row['content2'])]
                    .where((text) => text.isNotEmpty)
                    .toList(),
                followed: weiboFlag(row['following']),
                checkedIn: weiboFlag(row['checkedIn'] ??
                    row['checked_in'] ??
                    row['is_checkin'] ??
                    row['is_signed'])));
      }
    }

    final fixed = data['fixedData'];
    if (page == 1 && fixed is List) {
      for (final block in fixed) {
        final values = asMap(block)['list'];
        if (values is List) addRows(values);
      }
    }
    addRows(rows);
    if (rows.isNotEmpty && topics.isEmpty) throw _malformed;
    final lastPage = integer(data['max_page']);
    final nextCursor = '${data['next_cursor'] ?? ''}';
    final more = lastPage != null
        ? page < lastPage
        : rows.isNotEmpty && nextCursor.isNotEmpty && nextCursor != '0';
    return SuperTopicListPage(
        topics: List.unmodifiable(topics.values),
        next: more ? FeedCursor({'page': '${page + 1}'}) : null);
  }

  Future<SuperTopicListPage> _category({FeedCursor? cursor}) async {
    final json = await getJson(Uri.https('weibo.com', '/ajax/stopic/cates'));
    _desktopSuccess(json);
    final categories = json['data'];
    if (categories is! List) throw _malformed;
    final candidates = categories.map(asMap);
    if (candidates.isEmpty) throw _unavailable;
    final id = '${candidates.first['id'] ?? ''}';
    if (!isAsciiDigits(id)) throw _malformed;
    return _desktopList(sortId: id, keyword: '', cursor: cursor);
  }

  Future<SuperTopicListPage> _desktopList(
      {required String sortId,
      required String keyword,
      FeedCursor? cursor}) async {
    final page = integer(cursor?.parameters['page']) ?? 1;
    if (page < 1) throw _malformed;
    final json = await getJson(Uri.https('weibo.com', '/ajax/stopic/list', {
      'sort_id': sortId,
      'keyword': keyword,
      'page': '$page',
    }));
    _desktopSuccess(json);
    final rows = json['data'];
    if (rows is! List) throw _malformed;
    final topics = <String, SuperTopicSummary>{};
    for (final raw in rows) {
      final row = asMap(raw);
      final pageId = '${row['page_id'] ?? ''}';
      final id = isSuperTopicContainer(pageId)
          ? pageId
          : superTopicContainerId(row['scheme']) ??
              superTopicContainerId(row['st_url']) ??
              superTopicContainerId(row['st_scheme']);
      final name = _text(row['title']);
      if (id == null || name.isEmpty) continue;
      topics.putIfAbsent(
          id,
          () => SuperTopicSummary(
              id: id,
              name: name,
              avatar: imageUrl(row['image']),
              description: _text(row['description'])));
    }
    if (rows.isNotEmpty && topics.isEmpty) throw _malformed;
    final count = integer(json['count']);
    return SuperTopicListPage(
        topics: List.unmodifiable(topics.values),
        next: topics.isNotEmpty && count != null && page < count
            ? FeedCursor({'page': '${page + 1}'})
            : null);
  }
}

const _unavailable = FeedException(Copy.thisChannelIsCurrentlyUnavailable);
const _malformed = FeedException(Copy.unableToFindPostsInTheResponse);

String _desktopTarget(String root, String flow) =>
    'desktop:$root:${Uri.encodeComponent(flow)}';
(String, String)? _decodeDesktopTarget(String target) {
  if (!target.startsWith('desktop:')) return null;
  final delimiter = target.indexOf(':', 8);
  if (delimiter < 0) return null;
  final root = target.substring(8, delimiter);
  if (!_superTopicRootPattern.hasMatch(root)) return null;
  try {
    final flow = Uri.decodeComponent(target.substring(delimiter + 1));
    if (flow.isEmpty || _flowControlChars.hasMatch(flow)) return null;
    return (root, flow);
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

void _desktopSuccess(Map<String, dynamic> json) {
  if (json['url'] != null || json['ok'] == -100) {
    requireSuccess(json);
  }
  if (json['ok'] == 0 ||
      json['ok'] == false ||
      (json['errno'] != null && '${json['errno']}' != '0')) throw _unavailable;
}

String _text(Object? value) => value is String ? plainText(value) : '';
List<String> _textList(Object? value) => value is List
    ? List.unmodifiable(value.map((entry) {
        if (entry is! Map) return _text(entry);
        final stat = asMap(entry);
        final number = stat['desc_num'];
        return [
          if (number is String || number is num) _text('$number'),
          _text(stat['desc'])
        ].where((part) => part.isNotEmpty).join(' ');
      }).where((text) => text.isNotEmpty))
    : const [];
String? _container(Object? value) {
  if (value is! String || !_containerPattern.hasMatch(value)) return null;
  return value;
}
