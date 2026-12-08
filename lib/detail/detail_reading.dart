import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../feed/feed_data.dart';
import '../feed/post_snapshot.dart';
import '../identity/user_identity.dart';
import '../reading/reading_position.dart';
import '../reading/reading_store.dart';
import 'post_detail_api.dart';

class DetailReadingEntry {
  const DetailReadingEntry({
    required this.scope,
    required this.tab,
    required this.order,
    required this.position,
    required this.entries,
    required this.page,
    required this.hasMore,
    this.cursor,
  });

  static const maxEntries = 300;
  static const maxScopes = 4;

  final String scope;
  final DetailTab tab;
  final DetailOrder? order;
  final ReadingPosition position;
  final List<DetailEntry> entries;
  final int page;
  final bool hasMore;
  final FeedCursor? cursor;

  static String scopeFor(DetailTab tab, [DetailOrder order = DetailOrder.hot]) =>
      tab == DetailTab.comments ? 'comments:${order.name}' : tab.name;

  factory DetailReadingEntry.bounded({
    required String scope,
    required DetailTab tab,
    required DetailOrder? order,
    required ReadingPosition position,
    required List<DetailEntry> entries,
    required int page,
    required bool hasMore,
    FeedCursor? cursor,
  }) {
    if (entries.length <= maxEntries) {
      return DetailReadingEntry(
        scope: scope,
        tab: tab,
        order: order,
        position: position,
        entries: List<DetailEntry>.unmodifiable(entries),
        page: page,
        hasMore: hasMore,
        cursor: cursor,
      );
    }
    final idx = entries.indexWhere(
      (e) => '${tab.name}:${e.id}' == position.id || e.id == position.id,
    );
    if (idx < 0 || idx >= entries.length - maxEntries) {
      return DetailReadingEntry(
        scope: scope,
        tab: tab,
        order: order,
        position: position,
        entries: List<DetailEntry>.unmodifiable(
          entries.sublist(entries.length - maxEntries),
        ),
        page: page,
        hasMore: hasMore,
        cursor: cursor,
      );
    }
    final start = math.max(0, idx - 40);
    final end = math.min(entries.length, start + maxEntries);
    return DetailReadingEntry(
      scope: scope,
      tab: tab,
      order: order,
      position: position,
      entries: List<DetailEntry>.unmodifiable(entries.sublist(start, end)),
      page: page,
      hasMore: false,
      cursor: null,
    );
  }

  Map<String, dynamic> toJson() => {
        'scope': scope,
        'tab': tab.name,
        if (order != null) 'order': order!.name,
        'position': position.toJson(),
        'entries': [for (final entry in entries) encodeEntry(entry)],
        'page': page,
        'hasMore': hasMore,
        if (cursor != null) 'cursor': cursor!.parameters,
      };

  static DetailReadingEntry? fromJson(Object? raw) {
    try {
      final p = asMap(raw);
      final tabName = p['tab'];
      final tab = switch (tabName) {
        'reposts' => DetailTab.reposts,
        'comments' => DetailTab.comments,
        _ => null,
      };
      if (tab == null || p['scope'] is! String) return null;
      final position = ReadingPosition.fromJson(p['position']);
      if (position == null) return null;
      final rawOrder = p['order'];
      final order = switch (rawOrder) {
        'hot' => DetailOrder.hot,
        'time' => DetailOrder.time,
        _ => tab == DetailTab.comments ? DetailOrder.hot : null,
      };
      final rawEntries = p['entries'];
      if (rawEntries is! List) return null;
      final decoded = <DetailEntry>[];
      for (final item in rawEntries) {
        final entry = decodeEntry(asMap(item));
        if (entry != null) decoded.add(entry);
      }
      if (decoded.isEmpty) return null;
      final rawCursor = p['cursor'];
      final cursor = rawCursor is Map
          ? FeedCursor({
              for (final e in rawCursor.entries) '${e.key}': '${e.value}',
            })
          : null;
      final page = p['page'] is int && (p['page'] as int) >= 1
          ? p['page'] as int
          : 1;
      return DetailReadingEntry.bounded(
        scope: p['scope'] as String,
        tab: tab,
        order: order,
        position: position,
        entries: decoded,
        page: page,
        hasMore: p['hasMore'] == true,
        cursor: cursor,
      );
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> encodeEntry(DetailEntry entry,
      {int depth = 0}) => {
        'id': entry.id,
        'author': entry.author,
        if (entry.identity.known || !entry.identity.isEmpty)
          'identity': entry.identity.toSnapshot(),
        'text': entry.text,
        if (entry.avatar != null) 'avatar': entry.avatar,
        if (entry.uid != null) 'uid': entry.uid,
        if (entry.time.isNotEmpty) 'time': entry.time,
        if (entry.region.isNotEmpty) 'region': entry.region,
        if (entry.replyCount != null) 'replyCount': entry.replyCount,
        if (entry.liked != null) 'liked': entry.liked,
        if (entry.likeCount != null) 'likeCount': entry.likeCount,
        if (entry.emojiImages.isNotEmpty) 'emoji': entry.emojiImages,
        if (entry.mentionLinks.isNotEmpty) 'mentionLinks': entry.mentionLinks,
        if (entry.images.isNotEmpty)
          'images': [
            for (final image in entry.images)
              {
                'thumbnail': image.thumbnailUrl,
                'full': image.fullUrl,
                'viewer': image.viewerUrl,
                if (image.liveVideoUrl != null) 'liveVideo': image.liveVideoUrl,
                if (image.mediaType != null) 'mediaType': image.mediaType,
                if (image.width != null) 'width': image.width,
                if (image.height != null) 'height': image.height,
                if (image.picId != null) 'pid': image.picId,
                if (image.originPostId != null) 'mid': image.originPostId,
              }
          ],
        if (depth < 2 && entry.replies.isNotEmpty)
          'replies': [
            for (final reply in entry.replies)
              encodeEntry(reply, depth: depth + 1),
          ],
        if (entry.post != null) 'post': postToSnapshot(entry.post!),
      };

  static DetailEntry? decodeEntry(Map<String, dynamic> row, {int depth = 0}) {
    final id = row['id'];
    final author = row['author'];
    final text = row['text'];
    if (id is! String || id.isEmpty || author is! String || text is! String) {
      return null;
    }
    WeiboPost? post;
    if (row['post'] != null) {
      try {
        post = postFromSnapshot(asMap(row['post']));
      } catch (_) {
        post = null;
      }
    }
    final images = <PostImage>[
      for (final raw in (row['images'] as List? ?? []).map(asMap))
        if (raw['thumbnail'] is String && raw['full'] is String)
          PostImage(
            thumbnailUrl: raw['thumbnail'] as String,
            fullUrl: raw['full'] as String,
            viewerUrl: raw['viewer'] as String?,
            liveVideoUrl: mediaUrl(raw['liveVideo']),
            mediaType: normalizePostMediaType(raw['mediaType']),
            width: raw['width'] as int?,
            height: raw['height'] as int?,
            picId: raw['pid'] as String?,
            originPostId: raw['mid'] as String?,
          ),
    ];
    final replies = depth >= 2
        ? const <DetailEntry>[]
        : <DetailEntry>[
            for (final raw in (row['replies'] as List? ?? []).map(asMap))
              if (decodeEntry(raw, depth: depth + 1) case final reply?) reply,
          ];
    return DetailEntry(
      id: id,
      author: author,
      identity: UserIdentity.fromSnapshot(row['identity']),
      text: text,
      avatar: row['avatar'] as String?,
      uid: row['uid'] as String?,
      time: row['time'] as String? ?? '',
      region: row['region'] as String? ?? '',
      replyCount: row['replyCount'] as int?,
      liked: row['liked'] as bool?,
      likeCount: row['likeCount'] as int?,
      emojiImages: Map<String, String>.from(asMap(row['emoji'])),
      mentionLinks: Map<String, String>.from(asMap(row['mentionLinks'])),
      images: images,
      replies: replies,
      post: post,
    );
  }
}

/// Persists resumable reading windows for post detail repost and comment lists.
class DetailReading extends ChangeNotifier {
  DetailReading(this.store, this.owner, this.postId)
      : _generation = store.generation;

  final ReadingStore store;
  final String owner;
  final String postId;
  final int _generation;

  bool loaded = false;
  bool _disposed = false;
  Future<void>? _loading;
  final entries = <String, DetailReadingEntry>{};

  String get _key => 'detail:$postId:reading-positions';
  bool get isCurrent => !_disposed && store.isCurrent(owner, _generation);

  Future<void> load() => _loading ??= _doLoad();

  Future<void> _doLoad() async {
    try {
      final saved = await store.loadSharedSnapshot(owner, _key);
      if (!store.isCurrent(owner, _generation)) return;
      for (final raw in (saved['entries'] as List? ?? [])) {
        final entry = DetailReadingEntry.fromJson(raw);
        if (entry != null && entries.length < DetailReadingEntry.maxScopes) {
          entries.putIfAbsent(entry.scope, () => entry);
        }
      }
    } catch (_) {/* Missing or old snapshots keep safe defaults. */}
    if (!store.isCurrent(owner, _generation)) return;
    loaded = true;
    if (!_disposed) notifyListeners();
  }

  Future<void> remember(DetailReadingEntry entry) async {
    if (!isCurrent) return;
    if (!loaded) {
      await load();
      if (!store.isCurrent(owner, _generation)) return;
    }
    entries.remove(entry.scope);
    entries[entry.scope] = entry;
    while (entries.length > DetailReadingEntry.maxScopes) {
      entries.remove(entries.keys.first);
    }
    await store.saveSharedSnapshot(
      owner,
      _key,
      {'entries': entries.values.map((e) => e.toJson()).toList()},
      expectedGeneration: _generation,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
