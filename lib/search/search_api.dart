import '../session/request_scheduler.dart';
import '../feed/feed_data.dart';
import '../identity/user_identity.dart';
import '../l10n/copy.dart';
import '../reading/reading_query.dart';
import '../supertopics/supertopic_api.dart';
import 'advanced_search.dart';

enum SearchKind {
  posts,
  realtime,
  users,
  images,
  videos,
  following,
  hot,
  topics,
  superTopics,
  profile,
  history;

  bool get supportsDesktopFilters => switch (this) {
        posts || realtime || images || videos || following || hot => true,
        _ => false,
      };

  bool get showsTopics => this == topics || this == superTopics;
}

class SearchUser {
  const SearchUser(
      {required this.uid,
      required this.name,
      required this.description,
      this.avatar,
      this.identity = const UserIdentity()});
  final String uid, name, description;
  final String? avatar;
  final UserIdentity identity;

  /// Keep the first result's presentation and apply newer identity evidence.
  SearchUser withIdentity(UserIdentity newer) => SearchUser(
        uid: uid,
        name: name,
        description: description,
        avatar: avatar,
        identity: newer.supplementFrom(identity),
      );
}

class SearchSuggestions {
  const SearchSuggestions({this.keywords = const [], this.users = const []});

  final List<String> keywords;
  final List<SearchUser> users;
  bool get isEmpty => keywords.isEmpty && users.isEmpty;

  factory SearchSuggestions.fromJson(Map<String, dynamic> json,
      {required bool desktop}) {
    requireSuccess(json);
    final data = asMap(json['data']);
    final words = data[desktop ? 'hotquery' : 'suggestion'];
    final keywords = <String>{};
    if (words is List) {
      for (final raw in words) {
        final value = asMap(raw)['suggestion'];
        if (value is! String) continue;
        final term = plainText(value).trim();
        if (term.isNotEmpty) keywords.add(term);
        if (desktop && keywords.length == 3) break;
      }
    }

    final users = <String, SearchUser>{};
    if (data['users'] case final List rows) {
      for (final raw in rows) {
        final row = asMap(raw);
        final uid = '${row['idstr'] ?? row['id'] ?? ''}';
        final rawName = row['screen_name'];
        if (!RegExp(r'^[1-9]\d*$').hasMatch(uid) || rawName is! String)
          continue;
        final name = plainText(rawName).trim();
        if (name.isEmpty) continue;
        final identity = UserIdentity.fromJson(row);
        users.update(uid, (previous) => previous.withIdentity(identity),
            ifAbsent: () => SearchUser(
                  uid: uid,
                  name: name,
                  description: plainText(
                    '${row['description'] ?? row['verified_reason'] ?? ''}',
                  ).trim(),
                  avatar: imageUrl(row['profile_image_url']) ??
                      imageUrl(row['avatar_hd']),
                  identity: identity,
                ));
      }
    }
    return SearchSuggestions(
        keywords: List.unmodifiable(keywords),
        users: List.unmodifiable(users.values));
  }
}

class SearchResult {
  const SearchResult(
      {this.posts = const [],
      this.users = const [],
      this.topics = const [],
      this.next,
      required this.hasMore});
  final List<WeiboPost> posts;
  final List<SearchUser> users;
  final List<SuperTopicSummary> topics;
  final FeedCursor? next;
  final bool hasMore;
}

class SearchApi {
  SearchApi(
      {required this.getJson,
      this.getSearchHtml,
      this.profileUid,
      this.readHistory});
  final String? profileUid;
  final Future<String> Function(Uri)? getSearchHtml;
  final Future<List<WeiboPost>> Function()? readHistory;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  Future<List<WeiboPost>>? _pendingHistory;

  Future<List<WeiboPost>> _readLocalHistory() async {
    final load = readHistory;
    if (load == null) return const [];
    final pending = _pendingHistory ??= Future.sync(load);
    try {
      return await pending;
    } finally {
      if (identical(_pendingHistory, pending)) _pendingHistory = null;
    }
  }

  Future<SearchSuggestions> suggest(String keyword,
      {bool Function()? isCurrent}) async {
    final query = keyword.trim();
    if (query.isEmpty) return const SearchSuggestions();
    for (final desktop in [true, false]) {
      if (isCurrent?.call() == false) break;
      final uri = desktop
          ? Uri.https('weibo.com', '/ajax/side/search', {'q': query})
          : Uri.https('m.weibo.cn', '/api/search/suggest', {'keyword': query});
      try {
        final json =
            await ReadDemand.whileCurrent(isCurrent, () => getJson(uri));
        if (isCurrent?.call() == false) break;
        final result = SearchSuggestions.fromJson(json, desktop: desktop);
        if (!result.isEmpty) return result;
      } on FeedException catch (error) {
        if (desktop &&
            (error.effectiveKind == FeedErrorKind.accountChanged ||
                error.displayMessage == Copy.yourAccountHasChanged)) break;
      } catch (_) {
        // An unavailable source should not interrupt editing or submission.
      }
    }
    return const SearchSuggestions();
  }

  Future<SearchResult> scopedSearch(String query, SearchKind kind,
      {required int page,
      FeedCursor? cursor,
      Map<String, String> profileFilters = const {},
      AdvancedSearchFilter advancedFilter = const AdvancedSearchFilter(),
      DateTime? now}) async {
    if (kind == SearchKind.history) {
      final history = await _readLocalHistory();
      final readingQuery = ReadingQuery(query);
      final reference = now ?? DateTime.now();
      return SearchResult(
        hasMore: false,
        posts: history
            .where((post) =>
                readingQuery.matches(post) &&
                advancedFilter.matchesLocal(post, now: reference))
            .toList(),
      );
    }
    if (kind != SearchKind.profile &&
        (kind != SearchKind.following || advancedFilter.isActive)) {
      return search(query, kind,
          page: page, advancedFilter: advancedFilter, now: now);
    }
    final profile = kind == SearchKind.profile;
    final uid = profileUid;
    if (profile && (uid == null || !RegExp(r'^\d+$').hasMatch(uid))) {
      throw const FeedException(Copy.searchFailedCheckYourConnectionAndTry);
    }
    final response = await getJson(Uri.https(
        'weibo.com',
        profile
            ? (profileFilters.isEmpty
                ? '/ajax/profile/searchblog'
                : '/ajax/statuses/searchProfile')
            : '/ajax/statuses/search',
        {
          'q': query,
          'page': '$page',
          if (profile) ...{
            'uid': uid!,
            if (profileFilters.isEmpty) 'feature': '0',
            ...profileFilters,
            'since_id': cursor?.parameters['since_id'] ?? ''
          } else ...{
            'atten': '1',
            'count': '10'
          },
        }));
    if (profile || response.containsKey('ok') || response.containsKey('url')) {
      requireSuccess(response);
    }
    final data = profile ? asMap(response['data']) : response;
    final rows = data[profile ? 'list' : 'statuses'];
    if (rows is! List)
      throw const FeedException(Copy.unableToReadSearchResultsTryAgain);
    final posts = FeedPage.fromJson({
      'ok': 1,
      'data': {'statuses': rows}
    }).posts;
    if (rows.isNotEmpty && posts.isEmpty) {
      throw const FeedException(Copy.unableToReadSearchResultsTryAgain);
    }
    final since = '${data['since_id'] ?? ''}';
    final total = integer(data[profile ? 'total' : 'total_number']);
    final hasMore = posts.isNotEmpty &&
        (profile
            ? weiboFlag(data['bottom_tips_visible']) != true &&
                since != '-1' &&
                since != '0' &&
                (since.isNotEmpty
                    ? since != cursor?.parameters['since_id']
                    : total != null &&
                        rows.isNotEmpty &&
                        page * rows.length < total)
            : total == null || (page - 1) * 10 + rows.length < total);
    return SearchResult(
        posts: posts,
        hasMore: hasMore,
        next: hasMore
            ? FeedCursor(
                {'page': '${page + 1}', if (profile) 'since_id': since})
            : null);
  }

  Future<SearchResult> search(String keyword, SearchKind kind,
      {int page = 1,
      AdvancedSearchFilter advancedFilter = const AdvancedSearchFilter(),
      DateTime? now}) async {
    final query = keyword.trim();
    if (kind == SearchKind.history || kind == SearchKind.profile) {
      return scopedSearch(query, kind,
          page: page, advancedFilter: advancedFilter, now: now);
    }
    if (query.isEmpty) throw const FeedException(Copy.enterASearchTerm);
    if (advancedFilter.isActive && kind.supportsDesktopFilters) {
      final read = getSearchHtml;
      if (read == null) {
        throw const FeedException(Copy.searchFailedCheckYourConnectionAndTry);
      }
      final uri = Uri.https(
          's.weibo.com',
          '/weibo',
          advancedFilter.toQueryParameters(query,
              page: page, now: now, kind: kind));
      return parseDesktopSearchHtml(await read(uri));
    }
    if (kind == SearchKind.following) {
      return scopedSearch(query, kind, page: page);
    }
    try {
      return await _mobileSearch(query, kind, page);
    } on FeedException catch (error) {
      if (kind != SearchKind.superTopics || stopsFetch(error)) rethrow;
      final result = await SuperTopicApi(getJson: getJson)
          .search(query, cursor: FeedCursor({'page': '$page'}));
      return SearchResult(
          topics: result.topics,
          next: result.next,
          hasMore: result.next != null);
    }
  }

  Future<SearchResult> _mobileSearch(
      String query, SearchKind kind, int page) async {
    final type = switch (kind) {
      SearchKind.posts => 1,
      SearchKind.realtime => 61,
      SearchKind.users => 3,
      SearchKind.images => 63,
      SearchKind.videos => 64,
      SearchKind.hot => 60,
      SearchKind.topics => 38,
      SearchKind.superTopics => 98,
      _ => throw StateError('Unsupported mobile search scope'),
    };
    final json =
        await getJson(Uri.https('m.weibo.cn', '/api/container/getIndex', {
      'containerid': '100103type=$type&q=$query',
      'page_type': 'searchall',
      'page': '$page',
    }));
    final data = asMap(json['data']);
    final cards = data['cards'];
    // Only this known terminal response is accepted as an empty success.
    if (json['ok'] == 0 &&
        json['url'] == null &&
        json['msg'] == '这里还没有内容' &&
        cards is List &&
        cards.isEmpty) {
      return const SearchResult(hasMore: false);
    }
    requireSuccess(json);
    if (cards is! List)
      throw const FeedException(Copy.unableToReadSearchResultsTryAgain);
    final posts = kind == SearchKind.users || kind == SearchKind.superTopics
        ? const <WeiboPost>[]
        : FeedPage.fromJson(json).posts;
    final topics = kind.showsTopics
        ? _collectTopics(cards, superTopics: kind == SearchKind.superTopics)
        : const <SuperTopicSummary>[];
    if (kind == SearchKind.superTopics && cards.isNotEmpty && topics.isEmpty) {
      throw const FeedException(Copy.unableToReadSearchResultsTryAgain);
    }
    final users = switch (kind) {
      SearchKind.users => _collectUsers(cards),
      SearchKind.posts => _collectUsers(
          cards.where((card) => integer(asMap(card)['card_type']) == 11)),
      _ => const <SearchUser>[],
    };
    return SearchResult(
      posts: posts,
      users: users,
      topics: topics,
      hasMore: posts.isNotEmpty ||
          topics.isNotEmpty ||
          (kind == SearchKind.users && users.isNotEmpty),
    );
  }

  List<SearchUser> _collectUsers(Iterable<Object?> cards) {
    final users = <String, SearchUser>{};
    void collect(Object? value) {
      if (value is List) {
        for (final item in value) {
          collect(item);
        }
      } else if (value is Map) {
        final item = asMap(value);
        final user = asMap(item['user']);
        final uid = '${user['idstr'] ?? user['id'] ?? ''}';
        if (RegExp(r'^\d+$').hasMatch(uid) && user['screen_name'] is String) {
          final identity = UserIdentity.fromJson(user);
          users.update(uid, (previous) => previous.withIdentity(identity),
              ifAbsent: () => SearchUser(
                  uid: uid,
                  name: plainText(user['screen_name'] as String),
                  description: plainText('${user['description'] ?? ''}'),
                  avatar: imageUrl(user['profile_image_url']) ??
                      imageUrl(user['avatar_hd']),
                  identity: identity));
        }
        collect(item['card_group']);
      }
    }

    cards.forEach(collect);
    return List.unmodifiable(users.values);
  }

  List<SuperTopicSummary> _collectTopics(List cards,
      {required bool superTopics}) {
    final topics = <String, SuperTopicSummary>{};
    void collect(List group) {
      for (final value in group) {
        final card = asMap(value);
        if (card['card_group'] case final List nested) collect(nested);
        if (integer(card['card_type']) != 8) continue;
        final name = plainText('${card['title_sub'] ?? card['title'] ?? ''}');
        final scheme = card['scheme'];
        final container = '${card['containerid'] ?? card['page_id'] ?? ''}';
        final superId = superTopicContainerId(scheme) ??
            (isSuperTopicContainer(container) ? container : null);
        final id = superTopics ? superId : name;
        if (id == null || name.isEmpty) continue;
        topics.putIfAbsent(
            id,
            () => SuperTopicSummary(
                  id: id,
                  name: name,
                  description: plainText(
                      '${card['desc1'] ?? card['description'] ?? card['desc2'] ?? ''}'),
                  avatar: imageUrl(card['pic']) ?? imageUrl(card['image']),
                ));
      }
    }

    collect(cards);
    return List.unmodifiable(topics.values);
  }
}
