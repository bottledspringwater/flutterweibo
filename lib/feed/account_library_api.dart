import '../performance/fast_patterns.dart';
import '../l10n/app_localizations.dart';
import '../l10n/copy.dart';
import 'feed_data.dart';
import 'post_snapshot.dart';

export 'feed_data.dart' show FavoriteTag;

final RegExp _tagNamePattern = RegExp(r'^[一-龥\w:]+$');
final RegExp _tagSeparatorPattern = RegExp(r'[,\r\n]');
final RegExp _tagIdPattern = RegExp(r'^(?:0|-1|[1-9]\d*)$');

enum AccountLibraryError implements CopyMessage {
  unableToLoadBookmarks,
  unableToReadBookmarks,
  unableToLoadLikedPosts,
  unableToReadLikedPosts;

  @override
  Copy get key => Copy.unableToLoad;

  @override
  List<Object?> get args => const [];

  @override
  String resolve(AppLocalizations strings) => switch (this) {
        AccountLibraryError.unableToLoadBookmarks =>
          strings.unableToLoadBookmarks,
        AccountLibraryError.unableToReadBookmarks =>
          strings.unableToReadBookmarks,
        AccountLibraryError.unableToLoadLikedPosts =>
          strings.unableToLoadLikedPosts,
        AccountLibraryError.unableToReadLikedPosts =>
          strings.unableToReadLikedPosts,
      };
}

typedef LibraryPostForm = Future<Map<String, dynamic>> Function(
    Uri uri, Map<String, String> fields,
    {void Function()? beforeSend});

enum FavoriteTagNameError { empty, tooLong, characters }

FavoriteTagNameError? favoriteTagNameError(String name) {
  if (name.isEmpty) return FavoriteTagNameError.empty;
  final length =
      name.codeUnits.fold(0, (total, unit) => total + (unit > 255 ? 2 : 1));
  if (length > 24) return FavoriteTagNameError.tooLong;
  if (!_tagNamePattern.hasMatch(name)) {
    return FavoriteTagNameError.characters;
  }
  return null;
}

enum AccountLibraryTab {
  favorites(
    Copy.bookmark,
    '/ajax/favorites/all_fav',
    'status',
    AccountLibraryError.unableToLoadBookmarks,
    AccountLibraryError.unableToReadBookmarks,
  ),
  likes(
    Copy.myLikes,
    '/ajax/statuses/likelist',
    'list',
    AccountLibraryError.unableToLoadLikedPosts,
    AccountLibraryError.unableToReadLikedPosts,
  );

  const AccountLibraryTab(
    this.label,
    this.path,
    this.listKey,
    this.loadError,
    this.readError,
  );
  final Copy label;
  final String path, listKey;
  final AccountLibraryError loadError, readError;
}

class FavoriteTagPage {
  const FavoriteTagPage(
      {required this.tags, this.next, this.favoritesCount, this.untaggedCount});
  final List<FavoriteTag> tags;
  final FeedCursor? next;
  final int? favoritesCount, untaggedCount;
}

class AccountLibraryApi {
  const AccountLibraryApi(
      {required this.getJson, this.postForm, this.generation});
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final LibraryPostForm? postForm;
  final int Function()? generation;

  void _current(int? before) {
    if (generation?.call() != before)
      throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck);
  }

  int _page(String uid, String scope, FeedCursor? cursor) {
    if (!isPositiveNumericId(uid))
      throw const FeedException(Copy.invalidUserId);
    if (cursor == null) return 1;
    final page = integer(cursor.parameters['page']);
    if (page == null ||
        page < 1 ||
        cursor.parameters['uid'] != uid ||
        cursor.parameters['scope'] != scope)
      throw const FeedException(Copy.unableToLoadCheckYourConnectionAnd);
    return page;
  }

  Future<void> _identity(String uid, int? before) async {
    _current(before);
    final identity = await getJson(Uri.https('weibo.com',
        '/ajax/statuses/config', {'type': 'uid', 'loginUid': uid}));
    _current(before);
    requireSuccess(identity);
    if ('${identity['data']}' != uid)
      throw const FeedException(Copy.unableToVerifyTheDesktopLoginFor,
          needsSession: true);
  }

  Future<Map<String, dynamic>> _writeTag(String uid, String operation,
      String id, Map<String, String> fields) async {
    final post = postForm;
    if (post == null ||
        !isPositiveNumericId(uid) ||
        !isPositiveNumericId(id)) {
      throw const FeedException(Copy.favoriteTagsUnavailable);
    }
    final before = generation?.call();
    await _identity(uid, before);
    _current(before);
    final json = await post(
      Uri.https('weibo.com', '/ajax/favorites/tags/$operation'),
      {'id': id, ...fields},
      beforeSend: () => _current(before),
    );
    _current(before);
    final result = json['ok'];
    if (weiboFlag(result) == true) return json;
    if (result == null && json['url'] == null) {
      throw const FeedException(Copy.unableToConfirmTheResultRefreshBefore);
    }
    requireSuccess({...json, 'ok': integer(result) ?? result});
    return json;
  }

  Future<String> renameTag(String uid, String id, String name) async {
    if (favoriteTagNameError(name) != null) {
      throw const FeedException(Copy.favoriteTagsUnavailable);
    }
    final result = await _writeTag(uid, 'update_batch', id, {'tag': name});
    final newId = '${asMap(result['data'])['id'] ?? ''}';
    if (!isPositiveNumericId(newId)) {
      throw const FeedException(Copy.unableToConfirmTheResultRefreshBefore);
    }
    return newId;
  }

  Future<void> deleteTag(String uid, String id) async {
    await _writeTag(uid, 'destroy_batch', id, const {});
  }

  /// New names create tags as part of the same assignment. An empty selection
  /// omits the tags field, matching the desktop client's request interceptor.
  Future<List<FavoriteTag>> updatePostTags(
      String uid, String postId, List<String> names) async {
    if (names.length > 2 ||
        names.toSet().length != names.length ||
        names
            .any((name) => name.isEmpty || name.contains(_tagSeparatorPattern))) {
      throw const FeedException(Copy.favoriteTagsUnavailable);
    }
    final result = await _writeTag(uid, 'update', postId, {
      if (names.isNotEmpty) 'tags': names.join(','),
    });
    final tags = parseFavoriteTagRows(asMap(result['data'])['tags']);
    if (tags == null ||
        tags.length != names.length ||
        !names.every((name) => tags.any((tag) => tag.name == name))) {
      throw const FeedException(Copy.unableToConfirmTheResultRefreshBefore);
    }
    return tags;
  }

  Future<FavoriteTagPage> fetchTags(String uid, FeedCursor? cursor) async {
    final page = _page(uid, 'favorite-tags', cursor);
    final loaded = cursor == null ? 0 : integer(cursor.parameters['loaded']);
    if (loaded == null || loaded < 0 || page > 1 && loaded == 0)
      throw const FeedException(Copy.favoriteTagsUnavailable);
    final before = generation?.call();
    await _identity(uid, before);
    final json = await getJson(Uri.https('weibo.com', '/ajax/favorites/tags',
        {'page': '$page', 'is_show_total': '1'}));
    _current(before);
    requireSuccess(json);
    final rows = json['tags'], total = integer(json['total_number']);
    if (rows is! List ||
        total == null ||
        total < 0 ||
        rows.isEmpty && total > loaded)
      throw const FeedException(Copy.favoriteTagsUnavailable);
    int? count(String key) {
      if (json[key] == null) return null;
      final n = integer(json[key]);
      if (n == null || n < 0)
        throw const FeedException(Copy.favoriteTagsUnavailable);
      return n;
    }

    final tags = parseFavoriteTagRows(rows);
    if (tags == null) throw const FeedException(Copy.favoriteTagsUnavailable);
    final received = loaded + rows.length;
    return FavoriteTagPage(
        tags: tags,
        favoritesCount: count('fav_total_num'),
        untaggedCount: count('unclassified_num'),
        next: rows.isNotEmpty && received < total
            ? FeedCursor({
                'uid': uid,
                'scope': 'favorite-tags',
                'page': '${page + 1}',
                'loaded': '$received'
              })
            : null);
  }

  Future<FeedPage> fetch(AccountLibraryTab tab, String uid, FeedCursor? cursor,
      {String tagId = '0'}) async {
    if (!_tagIdPattern.hasMatch(tagId) ||
        tab == AccountLibraryTab.likes && tagId != '0')
      throw const FeedException(Copy.favoriteTagsUnavailable);
    final scope = '${tab.name}:$tagId';
    var page = _page(uid, scope, cursor);
    final before = generation?.call();
    final favorites = tab == AccountLibraryTab.favorites;
    final pageLimit = favorites ? 2 : 5;
    for (var skipped = 0; skipped < pageLimit; skipped++, page++) {
      await _identity(uid, before);
      final observedAt = DateTime.now().microsecondsSinceEpoch;
      final json = await getJson(Uri.https('weibo.com', tab.path, {
        'page': '$page',
        'with_total': 'true',
        if (tab == AccountLibraryTab.likes) 'uid': uid,
        if (tab == AccountLibraryTab.favorites && tagId != '0') 'tid': tagId,
      }));
      _current(before);
      requireSuccess(json);
      final data = asMap(json['data']);
      final rows = data[tab.listKey];
      if (rows is! List) {
        throw FeedException(tab.loadError);
      }
      for (final row in rows) {
        final raw = asMap(row);
        if (integer(raw['deleted']) == 1) continue;
        if (!isPositiveNumericId('${raw['idstr'] ?? raw['id'] ?? ''}') ||
            (raw['text_raw'] is! String && raw['text'] is! String)) {
          throw FeedException(tab.readError);
        }
      }
      final parsed = FeedPage.fromJson({
        'ok': 1,
        'data': {
          'statuses': favorites
              ? [
                  for (final row in rows) {...asMap(row), 'favorited': true}
                ]
              : rows,
        },
      }).posts;
      final posts = favorites
          ? List<WeiboPost>.unmodifiable([
              for (final post in parsed)
                applyPostFavorite(
                    post, (favorited: true, observedAt: observedAt)),
            ])
          : parsed;
      if (posts.isEmpty &&
          rows.any((row) => integer(asMap(row)['deleted']) != 1)) {
        throw FeedException(tab.readError);
      }
      final count = integer(json['count']);
      final total = integer(data['total_number']);
      final lastPage = integer(json['total_page']) ??
          (count != null && count > 0 && total != null
              ? (total / count).ceil()
              : null);
      final hasNext = lastPage == null
          ? rows.isNotEmpty
          : page < lastPage && (favorites || rows.isNotEmpty);
      final next = hasNext
          ? FeedCursor({'uid': uid, 'scope': scope, 'page': '${page + 1}'})
          : null;
      // Keep the cursor at the favorites limit for explicit continuation.
      if (posts.isEmpty &&
          next != null &&
          (!favorites || skipped + 1 < pageLimit)) {
        continue;
      }
      return FeedPage(posts: posts, next: next);
    }
    // Bound scans of deleted-only responses with no trustworthy end marker.
    throw FeedException(tab.readError);
  }
}
