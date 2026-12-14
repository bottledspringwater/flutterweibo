import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../feed/feed_data.dart';

class EditHistoryEntry {
  const EditHistoryEntry({
    required this.text,
    this.rawTime = '',
    this.createdAt,
    this.source = '',
    this.region = '',
    this.emojiImages = const {},
    this.mentionLinks = const {},
    this.superTopicLinks = const {},
    this.shortLinks = const {},
    List<PostImage> images = const [],
    List<String> imageUrls = const [],
  })  : _images = images,
        _legacyImageUrls = imageUrls;

  final String text;
  final String rawTime;
  final DateTime? createdAt;
  final String source;
  final String region;
  final Map<String, String> emojiImages;
  final Map<String, String> mentionLinks;
  final Map<String, String> superTopicLinks;
  final Map<String, String> shortLinks;
  final List<PostImage> _images;
  final List<String> _legacyImageUrls;

  List<PostImage> get images {
    if (_images.isNotEmpty) return _images;
    if (_legacyImageUrls.isEmpty) return const [];
    return List<PostImage>.unmodifiable([
      for (final url in _legacyImageUrls)
        if (url.isNotEmpty)
          PostImage(thumbnailUrl: url, fullUrl: url).withLargeFallback(),
    ]);
  }

  List<String> get imageUrls {
    if (_images.isNotEmpty) {
      return List<String>.unmodifiable(
        _images.map((img) => img.thumbnailUrl).where((u) => u.isNotEmpty),
      );
    }
    return _legacyImageUrls;
  }

  String get _fingerprint {
    final normalizedText = text
        .replaceAll(RegExp(r'[\u200B-\u200D\uFEFF]'), '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .trim();
    final imgs = images;
    String? lastPathSegment(String rawUrl) {
      final uri = Uri.tryParse(rawUrl);
      if (uri == null) return null;
      try {
        return uri.pathSegments.isNotEmpty ? uri.pathSegments.last : null;
      } on FormatException {
        return null;
      } on ArgumentError {
        return null;
      }
    }

    final imageKeys = imgs.isNotEmpty
        ? imgs.map((img) {
            if (img.picId != null && img.picId!.isNotEmpty) {
              return img.picId!;
            }
            return lastPathSegment(img.fullUrl) ?? img.fullUrl;
          })
        : imageUrls.map((url) => lastPathSegment(url) ?? url);
    return '$normalizedText\u0000${imageKeys.join('\u0001')}';
  }

  int get _richnessScore {
    var score = 0;
    if (source.isNotEmpty) score += 1;
    if (region.isNotEmpty) score += 1;
    score += emojiImages.length +
        mentionLinks.length +
        superTopicLinks.length +
        shortLinks.length;
    for (final img in _images) {
      score += 2;
      if (img.viewerUrl != img.thumbnailUrl || img.fullUrl != img.thumbnailUrl) {
        score += 1;
      }
      if (img.liveVideoUrl != null) score += 1;
      if (img.width != null && img.height != null) score += 1;
      if (img.picId != null) score += 1;
    }
    return score;
  }

  /// Reconstructs a full [WeiboPost] representing this historical revision,
  /// inheriting author identity and structural attachments from [base].
  WeiboPost toPost(WeiboPost base) {
    final effectiveRawTime = rawTime.isNotEmpty ? rawTime : base.rawTime;
    final effectiveCreatedAt = rawTime.isNotEmpty
        ? (createdAt ?? parseWeiboTime(rawTime))
        : (createdAt ?? base.createdAt);
    final mergedEmojis = <String, String>{
      ...base.emojiImages,
      ...emojiImages,
    };
    final mergedMentions = <String, String>{
      ...base.mentionLinks,
      ...mentionLinks,
    };
    final mergedTopics = <String, String>{
      ...base.superTopicLinks,
      ...superTopicLinks,
    };
    final mergedShortLinks = <String, String>{
      ...base.shortLinks,
      ...shortLinks,
    };
    return WeiboPost(
      id: base.id,
      author: base.author,
      identity: base.identity,
      text: text,
      emojiImages: Map<String, String>.unmodifiable(mergedEmojis),
      superTopicLinks: Map<String, String>.unmodifiable(mergedTopics),
      mentionLinks: Map<String, String>.unmodifiable(mergedMentions),
      shortLinks: Map<String, String>.unmodifiable(mergedShortLinks),
      avatarUrl: base.avatarUrl,
      authorUid: base.authorUid,
      rawTime: effectiveRawTime,
      createdAt: effectiveCreatedAt,
      source: source.isNotEmpty ? source : base.source,
      region: region.isNotEmpty ? region : base.region,
      images: images,
      article: base.article,
      poll: base.poll,
      retweet: base.retweet,
      editCount: 0,
    );
  }

  Map<String, dynamic> toJson() {
    final resolvedImages = images;
    final resolvedUrls = imageUrls;
    return {
      'text': text,
      'raw_time': rawTime,
      if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
      if (source.isNotEmpty) 'source': source,
      if (region.isNotEmpty) 'region': region,
      if (emojiImages.isNotEmpty) 'emoji': emojiImages,
      if (mentionLinks.isNotEmpty) 'mention_links': mentionLinks,
      if (superTopicLinks.isNotEmpty) 'super_topic_links': superTopicLinks,
      if (shortLinks.isNotEmpty) 'short_links': shortLinks,
      if (resolvedUrls.isNotEmpty) 'images': resolvedUrls,
      if (resolvedImages.isNotEmpty)
        'image_items': [
          for (final img in resolvedImages)
            {
              'thumbnail': img.thumbnailUrl,
              'full': img.fullUrl,
              if (img.viewerUrl != img.fullUrl) 'viewer': img.viewerUrl,
              if (img.liveVideoUrl != null) 'live_video': img.liveVideoUrl,
              if (img.mediaType != null) 'media_type': img.mediaType,
              if (img.width != null) 'width': img.width,
              if (img.height != null) 'height': img.height,
              if (img.picId != null) 'pid': img.picId,
            },
        ],
    };
  }

  static Map<String, String> _stringMap(Object? raw) {
    final map = asMap(raw);
    if (map.isEmpty) return const {};
    return Map<String, String>.unmodifiable({
      for (final entry in map.entries)
        if (entry.value is String && (entry.value as String).isNotEmpty)
          entry.key: entry.value as String,
    });
  }

  factory EditHistoryEntry.fromJson(Map<String, dynamic> json) {
    final rawImageItems = json['image_items'];
    final parsedImages = <PostImage>[];
    if (rawImageItems is List) {
      for (final item in rawImageItems.map(asMap)) {
        final thumb = item['thumbnail'] as String? ?? '';
        final full = item['full'] as String? ?? thumb;
        if (thumb.isEmpty && full.isEmpty) continue;
        parsedImages.add(
          PostImage(
            thumbnailUrl: thumb.isNotEmpty ? thumb : full,
            fullUrl: full.isNotEmpty ? full : thumb,
            viewerUrl: item['viewer'] as String?,
            liveVideoUrl: item['live_video'] as String?,
            mediaType: item['media_type'] as String?,
            width: item['width'] as int?,
            height: item['height'] as int?,
            picId: item['pid'] as String?,
          ).withLargeFallback(),
        );
      }
    }
    final rawImages = json['images'];
    return EditHistoryEntry(
      text: '${json['text'] ?? ''}',
      rawTime: '${json['raw_time'] ?? ''}',
      createdAt: json['created_at'] is String
          ? DateTime.tryParse(json['created_at'] as String)
          : null,
      source: '${json['source'] ?? ''}',
      region: '${json['region'] ?? ''}',
      emojiImages: _stringMap(json['emoji']),
      mentionLinks: _stringMap(json['mention_links']),
      superTopicLinks: _stringMap(json['super_topic_links']),
      shortLinks: _stringMap(json['short_links']),
      images: parsedImages.isEmpty
          ? const []
          : List<PostImage>.unmodifiable(parsedImages),
      imageUrls: rawImages is List
          ? List<String>.unmodifiable(rawImages.whereType<String>())
          : const [],
    );
  }

  factory EditHistoryEntry.fromPost(WeiboPost post) => EditHistoryEntry(
        text: post.text,
        rawTime: post.rawTime,
        createdAt: post.createdAt,
        source: post.source,
        region: post.region,
        emojiImages: Map<String, String>.unmodifiable(post.emojiImages),
        mentionLinks: Map<String, String>.unmodifiable(post.mentionLinks),
        superTopicLinks:
            Map<String, String>.unmodifiable(post.superTopicLinks),
        shortLinks: Map<String, String>.unmodifiable(post.shortLinks),
        images: List<PostImage>.unmodifiable(
          post.images.map((img) => img.withLargeFallback()),
        ),
      );
}

List<EditHistoryEntry> parseEditHistoryResponse(Map<String, dynamic> json) {
  final data = asMap(json['data']);
  final rawList = json['statuses'] ??
      data['statuses'] ??
      data['list'] ??
      (json['data'] is List ? json['data'] : null);
  if (rawList is! List) return const [];
  final result = <EditHistoryEntry>[];
  for (final item in rawList) {
    final map = asMap(item);
    if (map.isEmpty) continue;
    final hasCreatedAt =
        map['created_at'] is String && (map['created_at'] as String).isNotEmpty;
    final editAt = map['edit_at'];
    final normalized = !hasCreatedAt && editAt is String && editAt.isNotEmpty
        ? {...map, 'created_at': editAt}
        : map;
    final post = WeiboPost.fromJson(normalized, includeRetweet: false);
    if (post.text.isEmpty && post.images.isEmpty) continue;
    result.add(EditHistoryEntry.fromPost(post));
  }
  return List.unmodifiable(result);
}

/// Fetches server-side edit revisions from desktop `/ajax/statuses/editHistory`.
Future<List<EditHistoryEntry>> fetchWeiboEditHistory(
  Future<Map<String, dynamic>> Function(Uri) getJson,
  String postId, {
  int maxPages = 5,
}) async {
  if (postId.isEmpty) return const [];
  final collected = <EditHistoryEntry>[];
  for (var page = 1; page <= maxPages; page++) {
    final json = await getJson(
      Uri.https('weibo.com', '/ajax/statuses/editHistory', {
        'mid': postId,
        'page': '$page',
      }),
    );
    final batch = parseEditHistoryResponse(json);
    if (batch.isEmpty) break;
    collected.addAll(batch);
    final total =
        integer(json['total']) ?? integer(asMap(json['data'])['total']);
    if (total == null || collected.length >= total) break;
  }
  if (collected.isEmpty) return const [];
  return List<EditHistoryEntry>.unmodifiable(
    EditHistoryStore._mergeEntries(collected),
  );
}

/// Persistent local archive of Weibo post edit histories.
///
/// Automatically records revisions whenever a previously seen post becomes
/// edited (or an edited post is observed for the first time at a new
/// [WeiboPost.editCount]) so change logs remain available even if Weibo
/// removes the server-side `editHistory` endpoint later.
class EditHistoryStore extends ChangeNotifier {
  EditHistoryStore._();

  static final EditHistoryStore instance = EditHistoryStore._();

  static const _maxArchivedPosts = 500;
  static const _maxLastSeenSnapshots = 250;
  static const _fileName = 'weibo_edit_history.json';

  final Map<String, List<EditHistoryEntry>> _archive = {};
  final Map<String, int> _recordedEditCount = {};
  final Map<String, EditHistoryEntry> _lastSeenSnapshot = {};
  final Set<String> _verified = {};
  final Set<String> _inFlight = {};

  static const _ownerKey = '__owner__';

  bool _loaded = false;
  Future<void>? _loading;
  bool _savePending = false;
  Future<void> _writeChain = Future<void>.value();
  String? _owner;
  int _ownerEpoch = 0;
  bool _clearedBeforeLoad = false;

  String? get currentOwner => _owner;
  int get ownerEpoch => _ownerEpoch;

  bool _matchesSession(String? expectedOwner, int expectedEpoch) =>
      _ownerEpoch == expectedEpoch &&
      (expectedOwner == null || _owner == expectedOwner);

  /// Scopes the archive to [owner]. Switching accounts drops everything the
  /// previous account archived so edit histories never leak across sessions.
  /// A null [owner] leaves the archive untouched.
  void resetForOwner(String? owner) {
    if (owner == null || owner == _owner) return;
    final previous = _owner;
    _owner = owner;
    _ownerEpoch++;
    // Legacy archives written before owners were tracked are adopted by the
    // first account that identifies itself.
    if (previous == null) {
      if (_loaded) _scheduleSave();
      return;
    }
    if (!_loaded) _clearedBeforeLoad = true;
    _archive.clear();
    _recordedEditCount.clear();
    _lastSeenSnapshot.clear();
    _verified.clear();
    _inFlight.clear();
    notifyListeners();
    if (_loaded) _scheduleSave();
  }

  Future<void> ensureLoaded() {
    if (_loaded) return Future.value();
    return _loading ??= _loadFromDisk();
  }

  Future<File?> _storageFile() async {
    try {
      final dir = await getApplicationSupportDirectory();
      return File('${dir.path}/$_fileName');
    } catch (_) {
      return null;
    }
  }

  static List<EditHistoryEntry> _mergeEntries(
      Iterable<EditHistoryEntry> items) {
    final merged = <EditHistoryEntry>[];
    final indexByFingerprint = <String, int>{};
    for (final item in items) {
      final fp = item._fingerprint;
      final existingIndex = indexByFingerprint[fp];
      if (existingIndex == null) {
        indexByFingerprint[fp] = merged.length;
        merged.add(item);
      } else if (item._richnessScore > merged[existingIndex]._richnessScore) {
        merged[existingIndex] = item;
      }
    }
    return merged;
  }

  Future<void> _loadFromDisk() async {
    var dirty = false;
    try {
      final file = await _storageFile();
      if (file != null && await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          final rawOwner = decoded[_ownerKey];
          final diskOwner =
              rawOwner is String && rawOwner.isNotEmpty ? rawOwner : null;
          final ignoreDisk = _clearedBeforeLoad ||
              (_owner != null &&
                  (_owner == 'signed-out' ||
                      (diskOwner != null && diskOwner != _owner)));
          if (ignoreDisk) {
            dirty = true;
          } else {
            if (diskOwner != null) _owner ??= diskOwner;
            if (_owner != null && diskOwner == null) dirty = true;
            for (final entry in decoded.entries) {
              final id = '${entry.key}';
              final value = entry.value;
              if (id == _ownerKey) continue;
              if (value is Map) {
                final rawEntries = value['entries'];
                final count = value['edit_count'];
                final verified = value['verified'] == true;
                if (rawEntries is List) {
                  final parsed = rawEntries
                      .whereType<Map>()
                      .map((m) => EditHistoryEntry.fromJson(
                          Map<String, dynamic>.from(m)))
                      .toList();
                  final deduped = _mergeEntries(parsed);
                  if (deduped.length < 2) {
                    dirty = true;
                    continue;
                  }
                  if (deduped.isNotEmpty) {
                    if (deduped.length != parsed.length) dirty = true;
                    _archive[id] = deduped;
                    if (verified) _verified.add(id);
                    if (count is int) _recordedEditCount[id] = count;
                  }
                }
              }
            }
          }
        }
      }
    } catch (_) {
      // Ignore corrupt/missing archive file; start fresh cleanly.
    } finally {
      _loaded = true;
      if (dirty) _scheduleSave();
      notifyListeners();
    }
  }

  /// Coalesces every change made in the same event-loop turn into one write.
  /// A microtask (rather than a delayed Timer) leaves no timer behind when a
  /// widget tree that observed posts is disposed.
  void _scheduleSave() {
    if (_savePending) return;
    _savePending = true;
    scheduleMicrotask(() {
      _savePending = false;
      unawaited(_persistToDisk());
    });
  }

  /// Writes run one at a time; each snapshots the latest state and replaces
  /// the archive atomically (`.tmp` + rename) so a crash never truncates it.
  Future<void> _persistToDisk() {
    final write = _writeChain.then((_) => _writeSnapshot());
    _writeChain = write;
    return write;
  }

  Future<void> _writeSnapshot() async {
    try {
      final file = await _storageFile();
      if (file == null) return;
      final payload = <String, dynamic>{};
      if (_owner != null) payload[_ownerKey] = _owner;
      for (final entry in _archive.entries) {
        payload[entry.key] = {
          'edit_count': _recordedEditCount[entry.key] ?? 0,
          'verified': _verified.contains(entry.key),
          'entries': [for (final item in entry.value) item.toJson()],
        };
      }
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(jsonEncode(payload), flush: true);
      await temporary.rename(file.path);
    } catch (_) {
      // Best-effort local persistence.
    }
  }

  List<EditHistoryEntry> entriesFor(String postId) =>
      List.unmodifiable(_archive[postId] ?? const []);

  bool hasLocalHistory(String postId) =>
      _verified.contains(postId) && (_archive[postId]?.length ?? 0) >= 2;

  @visibleForTesting
  void clearForTest() {
    _archive.clear();
    _recordedEditCount.clear();
    _lastSeenSnapshot.clear();
    _verified.clear();
    _inFlight.clear();
    _loaded = true;
    _loading = null;
    _savePending = false;
    _owner = null;
    _ownerEpoch++;
    _clearedBeforeLoad = false;
  }

  void recordSnapshots(
    String postId,
    List<EditHistoryEntry> incoming, {
    int? editCount,
    bool verified = false,
    String? owner,
  }) {
    if (postId.isEmpty || incoming.isEmpty) return;
    if (!_loaded) {
      // Never mutate (or persist) before the on-disk archive has been read.
      final capturedOwner = _owner;
      final capturedEpoch = _ownerEpoch;
      unawaited(ensureLoaded().then((_) {
        if (!_matchesSession(capturedOwner, capturedEpoch)) return;
        recordSnapshots(postId, incoming,
            editCount: editCount, verified: verified, owner: owner);
      }));
      return;
    }
    resetForOwner(owner);
    final merged = _mergeEntries([...incoming, ...?_archive[postId]]);
    _archive.remove(postId);
    _archive[postId] = merged;
    if (verified || (editCount != null && editCount > 0)) {
      _verified.add(postId);
    }
    if (editCount != null && editCount > (_recordedEditCount[postId] ?? 0)) {
      _recordedEditCount[postId] = editCount;
    }
    while (_archive.length > _maxArchivedPosts) {
      final oldestKey = _archive.keys.first;
      _archive.remove(oldestKey);
      _recordedEditCount.remove(oldestKey);
      _verified.remove(oldestKey);
    }
    notifyListeners();
    _scheduleSave();
  }

  /// Observe a loaded post; if it has been edited and we have not yet archived
  /// this [WeiboPost.editCount] (or its content changed since we last saw it),
  /// re-fetch its edit history in the background and archive it locally.
  void observePost(
    WeiboPost post, {
    required Future<List<EditHistoryEntry>> Function(String postId) fetcher,
    String? owner,
  }) {
    if (post.id.isEmpty) return;
    if (!_loaded) {
      final capturedOwner = _owner;
      final capturedEpoch = _ownerEpoch;
      unawaited(ensureLoaded().then((_) {
        if (!_matchesSession(capturedOwner, capturedEpoch)) return;
        observePost(post, fetcher: fetcher, owner: owner);
      }));
      return;
    }
    resetForOwner(owner);
    final capturedOwner = _owner;
    final capturedEpoch = _ownerEpoch;
    // Only publicly visible posts are archived; restricted ones must not be
    // kept in a long-lived local archive.
    final visibility = post.visibilityType;
    if (visibility != null && visibility != 0) {
      _lastSeenSnapshot.remove(post.id);
      if (_archive.remove(post.id) != null) {
        _recordedEditCount.remove(post.id);
        _verified.remove(post.id);
        _scheduleSave();
        scheduleMicrotask(notifyListeners);
      }
      return;
    }
    final previous = _lastSeenSnapshot[post.id];
    if (post.editCount <= 0) {
      if (_archive.containsKey(post.id) &&
          (!_verified.contains(post.id) ||
              (_archive[post.id]?.length ?? 0) < 2)) {
        _archive.remove(post.id);
        _recordedEditCount.remove(post.id);
        _verified.remove(post.id);
        _scheduleSave();
        scheduleMicrotask(notifyListeners);
      }
      if (previous != null &&
          previous.text == post.text &&
          previous.images.length == post.images.length) {
        _lastSeenSnapshot.remove(post.id);
        _lastSeenSnapshot[post.id] = previous;
        return;
      }
    }
    final current = EditHistoryEntry.fromPost(post);
    _lastSeenSnapshot.remove(post.id);
    _lastSeenSnapshot[post.id] = current;
    while (_lastSeenSnapshot.length > _maxLastSeenSnapshots) {
      _lastSeenSnapshot.remove(_lastSeenSnapshot.keys.first);
    }

    if (post.editCount <= 0) {
      return;
    }

    final contentChanged =
        previous != null && previous._fingerprint != current._fingerprint;
    if (contentChanged) {
      scheduleMicrotask(() {
        if (!_matchesSession(capturedOwner, capturedEpoch)) return;
        recordSnapshots(
          post.id,
          [current, previous],
          editCount: post.editCount,
          verified: true,
          owner: capturedOwner,
        );
      });
    }

    unawaited(_syncEditedPost(
        post, current, fetcher, capturedOwner, capturedEpoch));
  }

  Future<void> _syncEditedPost(
    WeiboPost post,
    EditHistoryEntry current,
    Future<List<EditHistoryEntry>> Function(String postId) fetcher,
    String? capturedOwner,
    int capturedEpoch,
  ) async {
    await ensureLoaded();
    if (!_matchesSession(capturedOwner, capturedEpoch)) return;
    final recorded = _recordedEditCount[post.id] ?? 0;
    final key = '${post.id}:${post.editCount}';
    if (recorded >= post.editCount || !_inFlight.add(key)) return;
    try {
      final remote = await fetcher(post.id);
      if (remote.isEmpty || !_matchesSession(capturedOwner, capturedEpoch)) {
        return;
      }
      final merged = _mergeEntries([...remote, ...?_archive[post.id]]);
      if (remote.length >= 2 || merged.length >= 2) {
        recordSnapshots(
          post.id,
          remote,
          editCount: post.editCount,
          verified: true,
          owner: capturedOwner,
        );
      }
    } catch (_) {
      // Do not poison local archives with a lone snapshot when remote history fails.
    } finally {
      if (_matchesSession(capturedOwner, capturedEpoch)) {
        _inFlight.remove(key);
      }
    }
  }
}
