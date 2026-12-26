import 'dart:async';

import '../../feed/feed_data.dart';
import '../../performance/fast_patterns.dart';
import '../message_sync.dart';
import 'message_context.dart';
import 'message_models.dart';

// Bounded in-memory set of posts confirmed deleted (e.g. by a detail open).
final Set<String> _knownDeletedPosts = <String>{};

final RegExp _deletedPostMessagePattern =
    RegExp(r'^(?:该|此)?微博(?:已|已经)(?:被)?删除[。！!]?$');

void recordDeletedMessagePost(String id) {
  if (_knownDeletedPosts.remove(id)) {
    _knownDeletedPosts.add(id);
    return;
  }
  if (_knownDeletedPosts.length >= 500) {
    _knownDeletedPosts.remove(_knownDeletedPosts.first);
  }
  _knownDeletedPosts.add(id);
}

Future<bool?> knownDeletedMessagePost(String id) async =>
    _knownDeletedPosts.contains(id) ? true : null;

Future<bool?> checkMessagePostDeleted(MessagesApiContext ctx, String id) async {
  if (!isPositiveNumericId(id)) return null;
  final identity = ctx.identity;
  try {
    final json = await ctx
        .getJson(Uri.https('m.weibo.cn', '/statuses/show', {'id': id}));
    if (identity != ctx.identity) return null;
    if (json['ok'] == true || json['ok'] == 1) {
      final data = readJsonMap(json['data']);
      if ('${data['idstr'] ?? data['id']}' != id) return null;
      return explicitlyDeleted(data);
    }
    final message = plainText('${json['msg'] ?? json['message'] ?? ''}').trim();
    return _deletedPostMessagePattern.hasMatch(message) ? true : null;
  } catch (_) {
    return null;
  }
}
