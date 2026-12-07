// Read-only investigation. Run with --no-uninstall to retain the App session.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'inbox_identity_diagnostic_test.dart' as probe;

void record(String event, Map<String, Object?> facts) =>
    debugPrint('COMPLETENESS ${jsonEncode({'event': event, ...facts})}');

List<Map> rows(Map<String, dynamic>? json, String key) {
  final data = json?['data'];
  final value = data is List
      ? data
      : data is Map
          ? data[key]
          : null;
  return value is List ? value.whereType<Map>().toList() : [];
}

String rowKey(Map row, bool likes) {
  final id = '${row['idstr'] ?? row['id'] ?? row['mid'] ?? ''}';
  final user = row['user'];
  return likes && user is Map ? '$id:${user['idstr'] ?? user['id']}' : id;
}

bool present(Map row, String path) {
  Object? value = row;
  for (final key in path.split('.')) {
    value = value is Map ? value[key] : null;
  }
  return value != null && value != '' && value != false;
}

Map<String, Object?> fields(List<Map> items) => {
      for (final path in [
        'text',
        'created_at',
        'user.screen_name',
        'user.profile_image_url',
        'status.id',
        'status.text',
        'comment.id',
        'reply_comment.id',
        'rootid',
        'rootidstr',
        'pic',
        'pics',
        'retweeted_status.id',
      ])
        path: items.where((row) => present(row, path)).length,
    };

Future<List<Map>> readPages(WebSession session, String label, String path,
    String key, bool desktop) async {
  final all = <Map>[];
  String? cursor;
  for (var page = 1; page <= (desktop ? 2 : 4); page++) {
    final json = await probe.read(session, path,
        query: desktop
            ? {if (cursor != null) 'max_id': cursor}
            : {'page': '$page'});
    final items = rows(json, key);
    final data = json?['data'];
    final next = data is Map
        ? '${data['next_cursor_str'] ?? data['next_cursor'] ?? ''}'
        : '';
    record('page', {
      'category': label,
      'source': desktop ? 'desktop' : 'mobile',
      'page': page,
      'http': json == null ? null : json['http'] ?? 200,
      'ok': json?['ok'] is num || json?['ok'] is bool ? json!['ok'] : null,
      'payload': data is List
          ? 'list'
          : data is Map
              ? 'map'
              : data == false
                  ? 'false'
                  : 'other',
      'rows': items.length,
      'fields': fields(items),
      'nextCursor': next.isNotEmpty && next != '0',
    });
    all.addAll(items);
    if (items.isEmpty) break;
    if (desktop && (next.isEmpty || next == '0' || next == cursor)) break;
    cursor = next;
  }
  return all;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('compare paired endpoints using existing same-account sessions',
      (tester) async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    await tester.runAsync(() async {
      final mobile = WebSession();
      final desktop = WebSession(site: WeiboSite.desktop);
      try {
        await mobile.restore();
        await desktop.restore();
        final config = await probe.read(mobile, '/api/config');
        final data = config?['data'];
        final uid = data is Map && [true, 1, '1'].contains(data['login'])
            ? '${data['uid'] ?? ''}'
            : '';
        final identity = await probe
            .read(desktop, '/ajax/statuses/config', query: {'type': 'uid'});
        final same = RegExp(r'^[1-9]\d*$').hasMatch(uid) &&
            identity?['data'].toString() == uid;
        record('identity', {
          'sameAccount': same,
          'mobileCookies': mobile.hasCookies,
          'desktopCookies': desktop.hasCookies
        });
        expect(same, isTrue,
            reason:
                'Paired comparison requires existing same-account sessions.');
        for (final (label, mobilePath, desktopPath, desktopKey) in [
          ('receivedComments', '/message/cmt', '/ajax/message/cmt', 'comments'),
          ('sentComments', '/message/myCmt', '/ajax/message/myCmt', 'comments'),
          (
            'mentionedPosts',
            '/message/mentionsAt',
            '/ajax/statuses/mentions',
            'statuses'
          ),
          (
            'mentionedComments',
            '/message/mentionsCmt',
            '/ajax/comments/mentions',
            'comments'
          ),
          (
            'likes',
            '/message/attitude',
            '/ajax/message/attitudes',
            'attitudes'
          ),
        ]) {
          final m = await readPages(mobile, label, mobilePath, 'data', false);
          final d =
              await readPages(desktop, label, desktopPath, desktopKey, true);
          final mKeys = m
              .map((r) => rowKey(r, label == 'likes'))
              .where((k) => k.isNotEmpty)
              .toSet();
          final dKeys = d
              .map((r) => rowKey(r, label == 'likes'))
              .where((k) => k.isNotEmpty)
              .toSet();
          final mById = {
            for (final row in m) rowKey(row, label == 'likes'): row
          };
          final dById = {
            for (final row in d) rowKey(row, label == 'likes'): row
          };
          final common = mKeys.intersection(dKeys);
          record('sharedFields', {
            'category': label,
            'matched': common.length,
            'fields': {
              for (final path in [
                'text',
                'status.text',
                'reply_comment.id',
                'comment.id',
                'pic',
                'pics',
                'pic_ids',
                'url_objects'
              ])
                path: {
                  'mobile':
                      common.where((id) => present(mById[id]!, path)).length,
                  'desktop':
                      common.where((id) => present(dById[id]!, path)).length,
                }
            },
            'mobileLongerText': common
                .where((id) =>
                    '${mById[id]!['text'] ?? ''}'.length >
                    '${dById[id]!['text'] ?? ''}'.length)
                .length,
            'desktopLongerText': common
                .where((id) =>
                    '${dById[id]!['text'] ?? ''}'.length >
                    '${mById[id]!['text'] ?? ''}'.length)
                .length,
          });
          record('comparison', {
            'category': label,
            'mobileUnique': mKeys.length,
            'desktopUnique': dKeys.length,
            'overlap': mKeys.intersection(dKeys).length,
            'mobileOnlyInSample': mKeys.difference(dKeys).length,
            'desktopOnlyInSample': dKeys.difference(mKeys).length,
          });
        }
        final mobileProfile = await probe.read(
            mobile, '/api/container/getIndex',
            query: {'type': 'uid', 'value': uid});
        final desktopProfile = await probe
            .read(desktop, '/ajax/profile/info', query: {'uid': uid});
        final mUser = mobileProfile?['data'] is Map
            ? mobileProfile!['data']['userInfo']
            : null;
        final dUser = desktopProfile?['data'] is Map
            ? desktopProfile!['data']['user']
            : null;
        for (final (source, user) in [('mobile', mUser), ('desktop', dUser)]) {
          record('profile', {
            'source': source,
            'available': user is Map,
            'fields': user is Map
                ? {
                    for (final path in [
                      'screen_name',
                      'followers_count',
                      'follow_count',
                      'friends_count',
                      'statuses_count',
                      'status_total_counter.total_cnt',
                      'cover_image_phone',
                      'cover_image'
                    ])
                      path: present(user, path)
                  }
                : null
          });
        }
        final endMobile = await probe.read(mobile, '/api/config');
        final endDesktop = await probe
            .read(desktop, '/ajax/statuses/config', query: {'type': 'uid'});
        final endData = endMobile?['data'];
        final stable = endData is Map &&
            '${endData['uid']}' == uid &&
            '${endDesktop?['data']}' == uid;
        record('finalIdentity', {'stable': stable});
        expect(stable, isTrue);
      } finally {
        mobile.dispose();
        desktop.dispose();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 8)));
}
