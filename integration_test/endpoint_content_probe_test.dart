// Read-only content comparison, retaining the installed account.
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'inbox_identity_diagnostic_test.dart' as probe;
import 'endpoint_completeness_probe_test.dart' as summary;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('compare identical post content across official sites',
      (tester) async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    await tester.runAsync(() async {
      final mobile = WebSession();
      final desktop = WebSession(site: WeiboSite.desktop);
      try {
        await mobile.restore();
        await desktop.restore();
        final identity = await probe.read(mobile, '/api/config');
        final config = identity?['data'];
        final uid = config is Map ? '${config['uid'] ?? ''}' : '';
        final other = await probe
            .read(desktop, '/ajax/statuses/config', query: {'type': 'uid'});
        expect(
            RegExp(r'^[1-9]\d*$').hasMatch(uid) && '${other?['data']}' == uid,
            isTrue);
        final feed = await probe.read(desktop, '/ajax/feed/friendstimeline',
            query: {'count': '5', 'max_id': '0'});
        final data = feed?['data'] is Map ? feed!['data'] : feed;
        final statuses = data is Map ? data['statuses'] : null;
        expect(statuses, isA<List>());
        final samples = (statuses as List)
            .whereType<Map>()
            .where((row) => row['user'] is Map && row['id'] != null)
            .take(2);
        var count = 0;
        for (final sample in samples) {
          count++;
          final id = '${sample['idstr'] ?? sample['id']}';
          final author = sample['user'] as Map;
          final authorUid = '${author['idstr'] ?? author['id']}';
          final m =
              await probe.read(mobile, '/statuses/show', query: {'id': id});
          final d = await probe.read(desktop, '/ajax/statuses/show',
              query: {'id': id, 'locale': 'zh-CN', 'isGetLongText': 'true'});
          final mobilePost = m?['data'];
          final desktopPost = d?['data'] is Map ? d!['data'] : d;
          for (final (source, json, post) in [
            ('mobile', m, mobilePost),
            ('desktop', d, desktopPost)
          ]) {
            summary.record('post', {
              'sample': count,
              'source': source,
              'http': json == null ? null : json['http'] ?? 200,
              'samePost': post is Map && '${post['idstr'] ?? post['id']}' == id,
              'textLength': post is Map ? '${post['text'] ?? ''}'.length : null,
              'fields': post is Map
                  ? {
                      for (final path in [
                        'text',
                        'text_raw',
                        'longText.longTextContent',
                        'pics',
                        'pic_ids',
                        'pic_infos',
                        'page_info',
                        'retweeted_status',
                        'visible.type',
                        'reposts_count',
                        'comments_count',
                        'attitudes_count'
                      ])
                        path: summary.present(post, path)
                    }
                  : null
            });
          }
          final mComments = await probe.read(mobile, '/comments/hotflow',
              query: {'id': id, 'mid': id, 'max_id_type': '0'});
          final dComments =
              await probe.read(desktop, '/ajax/statuses/buildComments', query: {
            'id': id,
            'uid': authorUid,
            'is_mix': '0',
            'fetch_level': '0',
            'is_reload': '1',
            'is_show_bulletin': '2',
            'count': '20',
            'locale': 'zh-CN'
          });
          final mc = summary.rows(mComments, 'data');
          final dc = dComments?['data'] is List
              ? (dComments!['data'] as List).whereType<Map>().toList()
              : <Map>[];
          for (final (source, json, entries) in [
            ('mobile', mComments, mc),
            ('desktop', dComments, dc)
          ]) {
            summary.record('postComments', {
              'sample': count,
              'source': source,
              'http': json == null ? null : json['http'] ?? 200,
              'rows': entries.length,
              'withReplyCount': entries
                  .where((row) => summary.present(row, 'total_number'))
                  .length,
              'withEmbeddedReplies': entries
                  .where((row) =>
                      row['comments'] is List &&
                      (row['comments'] as List).isNotEmpty)
                  .length,
              'withPic': entries
                  .where((row) =>
                      summary.present(row, 'pic') ||
                      summary.present(row, 'pics'))
                  .length
            });
          }
        }
        expect(count, greaterThan(0));
      } finally {
        mobile.dispose();
        desktop.dispose();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 5)));
}
