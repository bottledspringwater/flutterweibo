import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/desktop_feed_api.dart';
import 'package:flutterweibo/reading/reading_store.dart';

class Mem extends ReadingStore {
  @override
  Future<Map<String, dynamic>> loadTimeline(String uid, String key) async => {};
  @override
  Future<void> saveTimeline(
    String uid,
    String key,
    Map<String, dynamic> snapshot,
  ) async {}
}

void main() {
  for (final mode in [
    'normal',
    'ad-middle',
    'ad-head',
    'all-ads-beyond-page-limit',
    'empty-cache-ad-head',
    'repeated-cursor-all-ads'
  ]) {
    test('latest refresh $mode', () async {
      final store = Mem();
      addTearDown(store.dispose);
      final empty = mode == 'empty-cache-ad-head';
      final repeat = mode == 'repeated-cursor-all-ads';
      final allAds = repeat || mode == 'all-ads-beyond-page-limit';
      var cold = !empty;
      final calls = <String>[];
      final api = DesktopFeedApi(
        getJson: (uri) async {
          final cursor = uri.queryParameters['max_id']!;
          calls.add(cursor);
          final (id, next, ad) = cold
              ? ('7', 6, false)
              : switch (cursor) {
                  '0' => ('12', 11, mode == 'ad-head' || empty || allAds),
                  '11' => (
                      '10',
                      repeat ? 11 : 9,
                      mode == 'ad-middle' || allAds
                    ),
                  '9' => ('7', allAds ? 8 : 6, allAds),
                  '8' => ('7', 6, false),
                  _ => throw StateError('unexpected cursor $cursor'),
                };
          return {
            'ok': 1,
            'data': {
              'max_id': next,
              'statuses': [
                {
                  'id': id,
                  'text_raw': 'fixture',
                  'user': {'id': '15', 'screen_name': 'user'},
                  'isAd': ad,
                },
              ],
            },
          };
        },
      );
      final ctrl = FeedController(
        readingStore: store,
        load: (c) => api.fetchFeed(latest: true, cursor: c),
      )..timelineRefreshPageLimit = 3;
      addTearDown(ctrl.dispose);
      await ctrl.restoreTimeline('1');
      if (cold) {
        await ctrl.refresh();
        expect(ctrl.posts.single.id, '7');
      }
      cold = false;
      calls.clear();
      await ctrl.refresh();
      expect(ctrl.error, isNull);
      expect(calls, ['0', '11', if (!empty && !repeat) '9']);
      expect(ctrl.posts.map((p) => p.id), [
        if (!allAds && !empty && mode != 'ad-head') '12',
        if (!allAds && mode != 'ad-middle') '10',
        if (!empty) '7',
      ]);
      expect(ctrl.nextCursor?.parameters['max_id'], empty ? '9' : '6');
      expect(ctrl.canFillGap('7'), allAds && !repeat);
      if (allAds && !repeat) {
        await ctrl.fillGap('7');
        expect(calls.last, '8');
        expect(ctrl.canFillGap('7'), isFalse);
        expect(ctrl.error, isNull);
      }
    });
  }
}
