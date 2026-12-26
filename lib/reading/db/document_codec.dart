import 'dart:async';
import 'dart:convert';

import '../../performance/background_work.dart';

/// Count UTF-8 without allocating a byte buffer. Unpaired surrogates become
/// U+FFFD in UTF-8 and six-character escapes inside a JSON string.
int utf8ByteLength(String text, {bool jsonString = false}) {
  var bytes = jsonString ? 2 : 0;
  for (var i = 0; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (jsonString && (c == 34 || c == 92 || c < 32)) {
      bytes += (c == 34 ||
              c == 92 ||
              c == 8 ||
              c == 9 ||
              c == 10 ||
              c == 12 ||
              c == 13)
          ? 2
          : 6;
    } else if (c < 0x80) {
      bytes++;
    } else if (c < 0x800) {
      bytes += 2;
    } else if (c < 0xd800 || c > 0xdfff) {
      bytes += 3;
    } else if (c <= 0xdbff &&
        i + 1 < text.length &&
        text.codeUnitAt(i + 1) & 0xfc00 == 0xdc00) {
      bytes += 4;
      i++;
    } else {
      bytes += jsonString ? 6 : 3;
    }
  }
  return bytes;
}

typedef ExtractedPost = ({
  String id,
  Map<String, dynamic> row,
  Object? pin,
  Object? pinObservedAt,
  Map<String, Object?> incomingAudience,
});

typedef PreparedDocument = ({
  String body,
  int bytes,
  Set<String> refs,
  List<ExtractedPost> posts,
});

bool _large(Object? node) {
  if (node is String) return node.length >= largeJsonThreshold;
  if (node is List) return node.length >= 8 || node.any(_large);
  if (node is Map) return node.length >= 64 || node.values.any(_large);
  return false;
}

FutureOr<PreparedDocument?> prepareDocument(Map<String, dynamic> value,
        {int? maxBytes}) =>
    decodeInBackground((value, maxBytes), _prepare, large: _large(value));

// Keep a multi-document write to one isolate transfer, even when it
// contains hundreds of post snapshots.
FutureOr<Map<String, PreparedDocument?>> prepareBatch(
        Map<String, Map<String, dynamic>?> documents) =>
    decodeInBackground(documents, _prepareBatch, large: _large(documents));

Map<String, PreparedDocument?> _prepareBatch(
        Map<String, Map<String, dynamic>?> documents) =>
    {
      for (final entry in documents.entries)
        entry.key: entry.value == null ? null : _prepare((entry.value!, null))
    };

PreparedDocument? _prepare((Map<String, dynamic>, int?) input) {
  final (value, limit) = input;
  final extracted = extractDocumentPosts(value, measure: limit != null);
  // The legacy limit applies to the entire incoming snapshot, including
  // embedded posts, even though the persisted document only contains refs.
  final body = jsonEncode(extracted.body);
  final bytes = utf8ByteLength(body);
  if (limit != null && bytes + extracted.postDelta > limit) return null;
  return (
    body: body,
    bytes: bytes,
    refs: references(extracted.body),
    posts: extracted.posts
  );
}

FutureOr<Map<String, Map<String, dynamic>?>> decodeRows(
        Map<String, String> bodies) =>
    decodeInBackground(bodies, _decodeRows,
        large: bodies.values.fold<int>(0, (sum, s) => sum + s.length) >=
            largeJsonThreshold);

Map<String, Map<String, dynamic>?> _decodeRows(Map<String, String> bodies) =>
    {for (final e in bodies.entries) e.key: decodeRow(e.value)};

Map<String, dynamic>? decodeRow(Object? body) {
  if (body is! String) return null;
  try {
    final decoded = jsonDecode(body);
    return decoded is Map<String, dynamic> ? decoded : null;
  } on FormatException {
    return null;
  }
}

FutureOr<Map<String, dynamic>?> decodeRowInBackground(Object? body) {
  if (body is! String) return null;
  return decodeInBackground(
    body,
    decodeRow,
    large: body.length >= largeJsonThreshold,
  );
}

Map<String, dynamic>? expandDocument(
    (String, List<Map<String, Object?>>) input) {
  final (body, posts) = input;
  final storedPosts = {
    for (final row in posts) row['id'] as String: row['body']
  };
  final decoded = <String, Map<String, dynamic>?>{};
  Object? expand(Object? value, int depth) {
    if (depth > 24) throw const FormatException('Invalid offline reference');
    if (value is List) {
      return [for (final item in value) expand(item, depth + 1)];
    }
    if (value is! Map) return value;
    if (value['__postRef'] case final String id) {
      final stored = decoded.putIfAbsent(id, () => decodeRow(storedPosts[id]));
      if (stored == null) return null;
      final Map<String, dynamic> post;
      try {
        post = expand(stored, depth + 1) as Map<String, dynamic>;
      } on FormatException {
        return null;
      }
      final observed = post.remove('verifiedPinObservedAt');
      final verified = post.remove('verifiedPinned');
      final pinnedAt = value['pinnedObservedAt'];
      if (observed is int &&
          verified is bool &&
          observed >= (pinnedAt is int ? pinnedAt : 0)) {
        post['pinned'] = verified;
        post['pinnedObservedAt'] = observed;
      } else {
        post['pinned'] = value['pinned'];
        post['pinnedObservedAt'] = pinnedAt;
      }
      return post;
    }
    return <String, dynamic>{
      for (final entry in value.entries)
        entry.key as String: expand(entry.value, depth + 1),
    };
  }

  try {
    return expand(decodeRow(body), 0) as Map<String, dynamic>?;
  } on FormatException {
    return null;
  }
}

Set<String> references(Object? value) {
  final ids = <String>{};
  void walk(Object? node) {
    if (node is List) {
      for (final child in node) walk(child);
    }
    if (node is! Map) return;
    if (node['__postRef'] case final String id) {
      ids.add(id);
    } else {
      for (final child in node.values) walk(child);
    }
  }

  walk(value);
  return ids;
}

// Only count the parts replaced by references. Descendants have already
// been replaced when their parent is visited, so each delta is added once.
int _jsonBytes(Object? node) {
  if (node is List) {
    var bytes = node.isEmpty ? 2 : node.length + 1;
    for (final value in node) {
      bytes += _jsonBytes(value);
    }
    return bytes;
  }
  if (node is Map) {
    var bytes = node.isEmpty ? 2 : 2 * node.length + 1;
    for (final e in node.entries) {
      bytes += utf8ByteLength(e.key as String, jsonString: true) +
          _jsonBytes(e.value);
    }
    return bytes;
  }
  return switch (node) {
    String s => utf8ByteLength(s, jsonString: true),
    num n => n.toString().length,
    bool b => b ? 4 : 5,
    null => 4,
    _ => utf8ByteLength(jsonEncode(node)),
  };
}

({Object? body, List<ExtractedPost> posts, int postDelta}) extractDocumentPosts(
    Object? value,
    {bool measure = false}) {
  final extracted = <ExtractedPost>[];
  var postDelta = 0;
  const audienceFields = [
    'visibilityType',
    'visibilityLabel',
    'canRepost',
    'visibilityObservedAt',
  ];
  Object? walk(Object? node) {
    if (node is List) {
      return [for (final item in node) walk(item)];
    }
    if (node is! Map) return node;
    final row = <String, dynamic>{};
    for (final e in node.entries) {
      row[e.key as String] = walk(e.value);
    }
    if (row['id'] is! String ||
        row['author'] is! String ||
        row['text'] is! String ||
        row['images'] is! List ||
        row['videos'] is! List) {
      return row;
    }
    final id = row['id'] as String;
    final ref = <String, dynamic>{
      '__postRef': id,
      'pinned': row['pinned'],
      'pinnedObservedAt': row['pinnedObservedAt'],
    };
    if (measure) postDelta += _jsonBytes(row) - _jsonBytes(ref);
    final pin = row.remove('pinned');
    final pinObservedAt = row.remove('pinnedObservedAt');
    final incomingAudience = {
      for (final key in audienceFields) key: row[key],
    };
    extracted.add((
      id: id,
      row: row,
      pin: pin,
      pinObservedAt: pinObservedAt,
      incomingAudience: incomingAudience,
    ));
    return ref;
  }

  final body = walk(value);
  return (body: body, posts: extracted, postDelta: postDelta);
}
