// Read-only acceptance using the installed app session. Run with --no-uninstall.
// No login, session clearing, social write, or response bodies are recorded.
import 'package:flutter/foundation.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/supertopics/supertopic_actions.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';
import 'package:flutterweibo/session/account_session.dart';
import 'package:flutterweibo/supertopics/supertopic_api.dart';
import 'package:flutterweibo/supertopics/device_timezone.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'installed session reads supertopic metadata feed channels and followed list',
      (tester) async {
    final mobile = WebSession(), desktop = WebSession(site: WeiboSite.desktop);
    final mt = WeiboTransport(mobile), dt = WeiboTransport(desktop);
    final account = AccountSession(session: mobile, getJson: mt.getJson);
    try {
      await tester.runAsync(() async {
        await account.restore();
        expect(account.isLoggedIn, isTrue,
            reason:
                'Existing app login required; never re-login automatically');
        final api = SuperTopicApi(
            expectedUid: () => account.uid,
            getJson: (uri) async {
              final response =
                  await (uri.host == 'weibo.com' ? dt : mt).getJson(uri);
              debugPrint(
                  'SUPERTOPIC_READ path=${uri.path} keys=${response.keys.join(",")}');
              if (uri.path == '/ajax/stopic/list' &&
                  response['data'] is List &&
                  (response['data'] as List).isNotEmpty) {
                final row = (response['data'] as List).first as Map;
                final scheme = row['scheme'];
                final link = scheme is String ? Uri.tryParse(scheme) : null;
                debugPrint(
                    'SUPERTOPIC_SHAPE rowKeys=${row.keys.join(",")} titleType=${row['title'].runtimeType} schemeType=${scheme.runtimeType} host=${link?.host} path=${link?.path} queryKeys=${link?.queryParameters.keys.join(",")}');
              }
              return response;
            });
        final search = await api.search('LBS48');
        expect(search.topics, isNotEmpty);
        debugPrint('SUPERTOPIC_READ search=${search.topics.length}');
        final followed = await api.followed();
        debugPrint('SUPERTOPIC_READ followed=${followed.topics.length}');
        final discovery = await api.discovery();
        expect(discovery.topics, isNotEmpty);
        debugPrint('SUPERTOPIC_READ discovery=${discovery.topics.length}');
        final desktopOnly = SuperTopicApi(getJson: (uri) {
          if (uri.host != 'weibo.com')
            throw const FeedException('Simulated mobile unavailable');
          return dt.getJson(uri);
        });
        final desktopPage =
            await desktopOnly.fetch('100808c3366543ab47f5f29ea19cbe8bfc36f5');
        expect(desktopPage.topic.name, isNotEmpty);
        expect(desktopPage.feed.posts, isNotEmpty);
        debugPrint(
            'SUPERTOPIC_READ desktopFallback=${desktopPage.feed.posts.length} channels=${desktopPage.channels.length} filters=${desktopPage.filters.length}');
        if (desktopPage.feed.next != null) {
          final next = await desktopOnly.fetch(desktopPage.topic.id,
              cursor: desktopPage.feed.next);
          expect(next.feed.posts, isNotEmpty);
          debugPrint(
              'SUPERTOPIC_READ desktopContinuation=${next.feed.posts.length}');
        }
        if (desktopPage.channels.isNotEmpty) {
          final selected =
              await desktopOnly.fetch(desktopPage.channels.first.containerId);
          expect(selected.feed.posts, isNotEmpty);
          debugPrint(
              'SUPERTOPIC_READ desktopChannel=${selected.feed.posts.length}');
        }
        final zone = await deviceTimezone();
        expect(isValidDeviceTimezone(zone), isTrue);
        final actionReader = SuperTopicActionsApi(
            timezone: zone,
            platform: 'MacIntel',
            userAgent: WeiboSite.desktopUserAgent,
            postActions: PostActionsApi(
                getJson: mt.getJson,
                postForm: (_, __) async => throw StateError('No live writes'),
                desktopGetJson: dt.getJson,
                desktopPostForm: (_, __) async =>
                    throw StateError('No live writes'),
                generation: () => mobile.generation,
                desktopGeneration: () => desktop.generation));
        final action = await actionReader.readState(
            '100808c3366543ab47f5f29ea19cbe8bfc36f5',
            expectedUid: account.uid!);
        expect(action.canFollow, isTrue);
        debugPrint('SUPERTOPIC_READ actionState=true');
        final page = await api.fetch('100808c3366543ab47f5f29ea19cbe8bfc36f5');
        expect(page.topic.name, isNotEmpty);
        expect(page.feed.posts, isNotEmpty);
        debugPrint(
            'SUPERTOPIC_READ metadata=true posts=${page.feed.posts.length} channels=${page.channels.length} filters=${page.filters.length}');
        if (page.feed.next != null) {
          final next = await api.fetch(page.topic.id, cursor: page.feed.next);
          expect(next.feed.posts, isNotEmpty);
          debugPrint('SUPERTOPIC_READ continuation=${next.feed.posts.length}');
        }
        if (page.filters.isNotEmpty || page.channels.isNotEmpty) {
          final target = page.filters.isNotEmpty
              ? page.filters.first
              : page.channels.first;
          final selected = await api.fetch(target.containerId);
          expect(selected.feed.posts, isNotEmpty);
          debugPrint(
              'SUPERTOPIC_READ selectedPosts=${selected.feed.posts.length}');
        }
      });
    } finally {
      account.dispose();
      mt.close();
      dt.close();
      mobile.dispose();
      desktop.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
