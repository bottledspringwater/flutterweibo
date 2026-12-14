import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/edit_history.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/sharing/post_share_poster.dart';

Future<Map<String, dynamic>> _mobileConfig(Uri _) async => {
      'ok': 1,
      'data': {'login': true, 'st': 'test-token', 'uid': '42'},
    };

PostActionsApi _favoriteApi({
  required List<String> desktopWrites,
  Map<String, dynamic> Function(Uri)? desktopConfig,
  Map<String, dynamic> mobileResult = const {'ok': 0, 'msg': '操作失败'},
}) =>
    PostActionsApi(
      getJson: _mobileConfig,
      postForm: (uri, form) async => mobileResult,
      desktopGetJson: desktopConfig == null
          ? null
          : (uri) async {
              expect(uri.path, '/ajax/statuses/config');
              return desktopConfig(uri);
            },
      desktopPostJson: (uri, json) async {
        desktopWrites.add(uri.path);
        return {'ok': 1};
      },
    );

void main() {
  group('favorite desktop fallback', () {
    test('requires the desktop login to match the mobile account', () async {
      final writes = <String>[];
      final api = _favoriteApi(
        desktopWrites: writes,
        desktopConfig: (_) => {'ok': 1, 'data': '99'},
      );
      await expectLater(
        api.setFavorited('123', true, expectedUid: '42'),
        throwsA(isA<FeedException>()),
      );
      expect(writes, isEmpty);
    });

    test('does not fall back without a desktop identity probe', () async {
      final writes = <String>[];
      final api = _favoriteApi(desktopWrites: writes);
      await expectLater(
        api.setFavorited('123', true, expectedUid: '42'),
        throwsA(isA<FeedException>()),
      );
      expect(writes, isEmpty);
    });

    test('does not fall back when the mobile session is gone', () async {
      final writes = <String>[];
      final api = _favoriteApi(
        desktopWrites: writes,
        desktopConfig: (_) => {'ok': 1, 'data': '42'},
        mobileResult: const {'ok': -100, 'msg': '请先登录'},
      );
      await expectLater(
        api.setFavorited('123', true, expectedUid: '42'),
        throwsA(isA<FeedException>()
            .having((error) => error.needsSession, 'needsSession', isTrue)),
      );
      expect(writes, isEmpty);
    });

    test('writes through desktop once both logins match', () async {
      final writes = <String>[];
      final api = _favoriteApi(
        desktopWrites: writes,
        desktopConfig: (_) => {'ok': 1, 'data': '42'},
      );
      await api.setFavorited('123', true, expectedUid: '42');
      expect(writes, ['/ajax/statuses/createFavorites']);
    });
  });

  group('detail probes', () {
    test('hot comments rethrow session and WAF errors from desktop', () async {
      for (final error in const [
        FeedException('login', needsSession: true),
        FeedException('slow down', rateLimited: true),
        FeedException('challenge', kind: FeedErrorKind.wafChallenge),
      ]) {
        final api = PostDetailApi(getJson: (uri) async {
          if (uri.host == 'weibo.com') throw error;
          throw StateError('mobile fallback must not run');
        });
        await expectLater(
          api.fetchEntries('123', DetailTab.comments,
              order: DetailOrder.hot, authorUid: '1'),
          throwsA(same(error)),
        );
      }
    });

    test('replies rethrow WAF challenges instead of falling back', () async {
      const error = FeedException('challenge', kind: FeedErrorKind.wafChallenge);
      final api = PostDetailApi(
        canReadDesktopMedia: () => true,
        getJson: (uri) async {
          if (uri.host == 'weibo.com') throw error;
          throw StateError('mobile fallback must not run');
        },
      );
      await expectLater(
        api.fetchReplies('9', authorUid: '1'),
        throwsA(same(error)),
      );
    });
  });

  group('edit history archive', () {
    setUp(() => EditHistoryStore.instance.clearForTest());
    tearDown(() => EditHistoryStore.instance.clearForTest());

    const first = EditHistoryEntry(text: '旧', rawTime: 'a');
    const second = EditHistoryEntry(text: '新', rawTime: 'b');

    test('non-public posts are never fetched or archived', () async {
      final store = EditHistoryStore.instance;
      var fetches = 0;
      store.observePost(
        const WeiboPost(
          id: '8001',
          author: '作者',
          text: '仅自己可见',
          editCount: 1,
          visibilityType: 1,
          visibilityObservedAt: 1,
        ),
        fetcher: (_) async {
          fetches++;
          return const [first, second];
        },
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fetches, 0);
      expect(store.entriesFor('8001'), isEmpty);
    });

    test('switching owners drops the previous account archive', () {
      final store = EditHistoryStore.instance;
      store.recordSnapshots('1', const [first, second],
          verified: true, owner: 'alice');
      expect(store.entriesFor('1'), hasLength(2));
      store.recordSnapshots('2', const [first, second],
          verified: true, owner: 'bob');
      expect(store.entriesFor('1'), isEmpty);
      expect(store.entriesFor('2'), hasLength(2));
    });
  });

  group('poster limits', () {
    test('decode and preload bounds stay within safe limits', () {
      expect(posterMaxDecodeHeight, lessThanOrEqualTo(8192));
      expect(posterMaxCroppedDecodeHeight, lessThanOrEqualTo(posterMaxDecodeHeight));
      expect(posterPreloadConcurrency, inInclusiveRange(1, 4));
    });
  });
}
