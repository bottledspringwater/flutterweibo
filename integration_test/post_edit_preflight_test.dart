// Read-only. Run with --no-uninstall. Never edits/deletes/likes or clears login.
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('inspect own post edit preflight without writing',
      (tester) async {
    await tester.runAsync(() async {
      final mobile = WebSession();
      final desktop = WebSession(site: WeiboSite.desktop);
      final readMobile = WeiboTransport(mobile),
          readDesktop = WeiboTransport(desktop);
      try {
        await mobile.restore();
        await desktop.restore();
        final config =
            await readMobile.getJson(Uri.https('m.weibo.cn', '/api/config'));
        final data = asMap(config['data']);
        expect(weiboFlag(data['login']), true,
            reason: 'Saved mobile session required');
        final uid = '${data['uid']}';
        final identity = await readDesktop.getJson(
            Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
        expect('${identity['data']}', uid,
            reason: 'The App desktop session must match its mobile session');
        final profile = ProfileApi(getJson: readMobile.getJson);
        final user = await profile.fetch(uid);
        expect(user.containerId, isNotNull);
        final posts = await profile.posts(uid, user.containerId!, null);
        final post = posts.posts.where((p) => p.authorUid == uid).firstOrNull;
        expect(post, isNotNull,
            reason:
                'An existing own post is required; the probe will not create one');
        final json = await readDesktop.getJson(Uri.https(
            'weibo.com', '/ajax/statuses/checkCanEdit', {'mid': post!.id}));
        final status = asMap(json['status']);
        debugPrint('POST_EDIT_PREFLIGHT ${jsonEncode({
              'http': readDesktop.lastStatusCode,
              'ok': json['ok'] is num ? json['ok'] : null,
              'hasTip': '${json['tip_message'] ?? ''}'.isNotEmpty,
              'statusKeys': status.keys
                  .where((k) => RegExp(r'^[a-zA-Z_]+$').hasMatch(k))
                  .toList(),
              'matchesPost': '${status['idstr'] ?? status['id']}' == post.id,
              'hasRawText': status['text_raw'] is String,
              'textHasMarkup': status['text'] is String &&
                  (status['text'] as String).contains('<'),
              'hasVisible': asMap(status['visible'])['type'] != null,
              'picsType': status['pic_ids']?.runtimeType.toString(),
            })}');
        expect(json['ok'], 1);
        if ('${json['tip_message'] ?? ''}'.isEmpty) {
          final actions = PostActionsApi(
            getJson: readMobile.getJson,
            postForm: (_, __) async =>
                throw StateError('No social writes in this probe'),
            desktopGetJson: readDesktop.getJson,
            desktopPostForm: (_, __) async =>
                throw StateError('No social writes in this probe'),
            generation: () => mobile.generation,
            desktopGeneration: () => desktop.generation,
          );
          final draft = await actions.prepareEdit(post.id, expectedUid: uid);
          expect(draft.id, post.id);
          expect(draft.fields['visible'], isNotNull);
          debugPrint('POST_EDIT_PREPARED true');
        }
      } finally {
        readMobile.close();
        readDesktop.close();
        mobile.dispose();
        desktop.dispose();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 3)));
}
