import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../feed/models/post_image_media.dart';
import '../../feed/models/post_video_model.dart';
import '../../feed/post_snapshot.dart';
import 'document_codec.dart';

Future<bool> mergeAndStagePosts(
  DatabaseExecutor tx,
  String owner,
  List<ExtractedPost> extractedPosts, {
  required bool authoritative,
  required Batch batch,
}) async {
  if (extractedPosts.isEmpty) return false;
  final uniqueIds = {for (final post in extractedPosts) post.id}.toList();
  final raw = <String, String>{};
  final initialEdges = <String, Set<String>>{};
  const chunkLimit = 400;
  for (var offset = 0; offset < uniqueIds.length; offset += chunkLimit) {
    final chunk = uniqueIds.skip(offset).take(chunkLimit).toList();
    final placeholders = List.filled(chunk.length, '?').join(',');
    final reads = tx.batch();
    reads.query('posts',
        columns: const ['id', 'body'],
        where: 'owner=? AND id IN ($placeholders)',
        whereArgs: [owner, ...chunk]);
    reads.query('post_edges',
        columns: const ['parent', 'child'],
        where: 'owner=? AND parent IN ($placeholders)',
        whereArgs: [owner, ...chunk]);
    final results = await reads.commit();
    for (final row in results.first as List) {
      raw[row['id'] as String] = row['body'] as String;
    }
    for (final row in results.last as List) {
      (initialEdges[row['parent'] as String] ??= <String>{})
          .add(row['child'] as String);
    }
  }
  final currentById = await decodeRows(raw);
  currentById.removeWhere((_, value) => value?['text'] is! String);
  const audienceFields = [
    'visibilityType',
    'visibilityLabel',
    'canRepost',
    'visibilityObservedAt',
  ];
  const mediaFields = [
    'images',
    'videos',
    'mediaOrder',
    'structuredMedia',
    'picNum',
  ];
  final finalRows = <String, Map<String, dynamic>>{};
  for (final entry in extractedPosts) {
    final id = entry.id;
    final row = entry.row;
    final pin = entry.pin;
    final pinObservedAt = entry.pinObservedAt;
    final incomingAudience = entry.incomingAudience;
    final previous = currentById[id];
    if (previous != null && !authoritative) {
      if ((row['text'] as String).length <
          (previous['text'] as String).length) {
        for (final field in const [
          'text',
          'emoji',
          'mentionLinks',
          'superTopicLinks',
          'isLongText',
        ]) {
          if (previous.containsKey(field)) row[field] = previous[field];
        }
        row['shortLinks'] = previous['shortLinks'] ?? <String, String>{};
      } else if (row['text'] == previous['text'] &&
          (row['shortLinks'] is! Map || (row['shortLinks'] as Map).isEmpty) &&
          previous['shortLinks'] is Map &&
          (previous['shortLinks'] as Map).isNotEmpty) {
        row['shortLinks'] = previous['shortLinks'];
      }
      final keepOrder = row['picNum'] != null ||
          previous['picNum'] != null ||
          row['mediaOrder'] != null ||
          previous['mediaOrder'] != null ||
          row['structuredMedia'] == true ||
          previous['structuredMedia'] == true;
      if (keepOrder) {
        final media = reconcilePostMediaSnapshots(
            row, Map<String, dynamic>.from(previous));
        for (final field in mediaFields) {
          // Updating in place preserves the serialized order on overlap.
          if (!media.containsKey(field)) row.remove(field);
        }
        row.addAll(media);
      } else {
        for (final field in const ['images', 'videos']) {
          row[field] = _mergeMedia(
              previous[field] is List ? previous[field] as List : [],
              row[field] as List? ?? [],
              field == 'images');
        }
      }
      for (final e in previous.entries) {
        if (e.key == 'shortLinks' || (keepOrder && mediaFields.contains(e.key)))
          continue;
        if (row[e.key] == null ||
            row[e.key] == '' ||
            (row[e.key] is List && (row[e.key] as List).isEmpty)) {
          row[e.key] = e.value;
        }
      }
    }
    if (previous != null) {
      if (row['feedContext'] == null && previous['feedContext'] != null) {
        row['feedContext'] = previous['feedContext'];
      }
      if (row['negativeFeedback'] == null &&
          previous['negativeFeedback'] != null) {
        row['negativeFeedback'] = previous['negativeFeedback'];
      }
      final before = previous['visibilityObservedAt'],
          after = incomingAudience['visibilityObservedAt'];
      if (before is int && (after is! int || after < before)) {
        for (final key in audienceFields) {
          row[key] = previous[key];
        }
      } else if (incomingAudience['visibilityType'] is int) {
        for (final key in audienceFields) {
          row[key] = incomingAudience[key];
        }
      }
    }
    // Ordinary placement flags remain document-local. Only a verified
    // profile observation can override them across cached placements.
    final previousPinAt = previous?['verifiedPinObservedAt'];
    if (pin is bool &&
        pinObservedAt is int &&
        pinObservedAt >= (previousPinAt is int ? previousPinAt : 0)) {
      row['verifiedPinned'] = pin;
      row['verifiedPinObservedAt'] = pinObservedAt;
    } else if (previousPinAt is int && previous?['verifiedPinned'] is bool) {
      row['verifiedPinned'] = previous!['verifiedPinned'];
      row['verifiedPinObservedAt'] = previousPinAt;
    }
    currentById[id] = row;
    finalRows[id] = row;
  }

  var deletedEdges = false;
  for (final entry in finalRows.entries) {
    final id = entry.key;
    final row = entry.value;

    final newEdges = references(row);
    final oldEdges = initialEdges[id] ?? const <String>{};
    final body = jsonEncode(row);
    if (raw[id] != body) {
      batch.insert(
          'posts',
          {
            'owner': owner,
            'id': id,
            'body': body,
            'bytes': utf8ByteLength(body)
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    for (final child in oldEdges.difference(newEdges)) {
      deletedEdges = true;
      batch.delete('post_edges',
          where: 'owner=? AND parent=? AND child=?',
          whereArgs: [owner, id, child]);
    }
    for (final child in newEdges.difference(oldEdges)) {
      batch
          .insert('post_edges', {'owner': owner, 'parent': id, 'child': child});
    }
  }
  return deletedEdges;
}

List<Object?> _mergeMedia(List previous, List incoming, bool images) {
  // A partial update can enrich a gallery without listing every saved item.
  if (images) {
    final gallery = deduplicatePostMedia([
      for (final rows in [previous, incoming])
        for (final row in rows.whereType<Map<String, dynamic>>())
          PostMediaImage(imageFromSnapshot(row)),
    ]);
    return [
      for (final item in gallery.whereType<PostMediaImage>())
        imageToSnapshot(item.image),
    ];
  }

  final result = _uniqueVideos(previous);
  final videos = _uniqueVideos(incoming);
  for (final video in videos) {
    var index = result.indexWhere(video.matches);
    if (index < 0 &&
        video.title.isNotEmpty &&
        videos.where((v) => v.title == video.title).length == 1) {
      final same = result.where((v) => v.title == video.title);
      if (same.length == 1 &&
          (video.objectId == null || same.single.objectId == null)) {
        index = result.indexOf(same.single);
      }
    }
    if (index < 0) {
      result.add(video);
    } else {
      result[index] = video.withFallback(result[index]);
    }
  }
  return result.map(videoToSnapshot).toList();
}

List<PostVideo> _uniqueVideos(List rows) {
  final items = deduplicatePostMedia([
    for (final row in rows.whereType<Map<String, dynamic>>())
      PostMediaVideo(videoFromSnapshot(row)),
  ]);
  return [for (final item in items.whereType<PostMediaVideo>()) item.video];
}
