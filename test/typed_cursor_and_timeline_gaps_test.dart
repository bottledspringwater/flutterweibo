import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/app/feed_probe_page.dart';
import 'package:flutterweibo/feed/desktop_feed_api.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/feed/latest_timeline.dart';
import 'package:flutterweibo/feed/weibo_api.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/session/account_session.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';

WeiboPost _post(int id) => WeiboPost(id: '$id', author: 'A', text: '$id');

const _params = {'max_id': '90'};
const _latest = FeedCursor(_params,
    site: WeiboSite.desktop, ownerUid: '123', scopeKey: 'desktop:latest');
const _mobile = FeedCursor(_params, site: WeiboSite.mobile);
const _foreign = FeedCursor(_params, ownerUid: '456');
const _board = FeedCursor(_params, scopeKey: 'board:original');

final _changed = throwsA(isA<FeedException>()
    .having((e) => e.kind, 'kind', FeedErrorKind.accountChanged)
    .having((e) => e.needsSession, 'needsSession', isTrue));
final _wrongFeed = throwsA(isA<FeedException>().having((e) => e.displayMessage,
    'message', Copy.unableToLoadYourFollowingFeedCheck));

class _Requests {
  final calls = <Uri>[];
  Future<Map<String, dynamic>> getJson(Uri uri) async {
    calls.add(uri);
    if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '123'};
    return {
      'ok': 1,
      'data': {
        'statuses': [
          {'idstr': '75', 'text': 'post'}
        ],
        'max_id': '70',
      },
    };
  }
}

class _Account extends Fake implements AccountSession {
  @override
  String get uid => '123';
  @override
  bool get isLoggedIn => true;
}

class _Host extends FeedProbePage {
  const _Host({required super.session, required super.desktopSession});
  @override
  State<FeedProbePage> createState() => _HostState();
}

class _HostState extends FeedProbePageState {
  final requests = _Requests();
  @override
  final accountSession = _Account();
  @override
  late final desktopApi = DesktopFeedApi(getJson: requests.getJson);
  @override
  late final weiboApi = WeiboApi(getJson: requests.getJson);

  @override
  Widget build(BuildContext context) => const SizedBox();

  @override
  void dispose() {
    for (final feed in allFeeds) {
      feed.dispose();
    }
    super.dispose();
  }
}

void main() {
  test('scope matching tolerates missing fields but identity is strict', () {
    const legacy = FeedCursor(_params);
    expect(
        legacy.matchesScope(
            expectedSite: WeiboSite.mobile,
            expectedUid: '456',
            expectedScope: 'board:circle'),
        isTrue);
    expect(_latest.matchesScope(), isTrue);
    expect(
        _latest.matchesScope(
            expectedSite: WeiboSite.desktop,
            expectedUid: '123',
            expectedScope: 'desktop:latest'),
        isTrue);
    expect(_latest.matchesScope(expectedSite: WeiboSite.mobile), isFalse);
    expect(_latest.matchesScope(expectedUid: '456'), isFalse);
    expect(_latest.matchesScope(expectedScope: 'desktop:following'), isFalse);
    for (final cursor in [
      _mobile,
      _foreign,
      _board,
      const FeedCursor({'max_id': '91'})
    ]) {
      expect(legacy.sameAs(cursor), isFalse);
      expect(cursor.sameAs(legacy), isFalse);
    }
    expect(legacy.sameAs(null), isFalse);
    expect(legacy.sameAs(FeedCursor(Map.of(_params))), isTrue);
  });

  test('JSON snapshots keep parameters flat and metadata separate', () {
    final timeline = LatestTimeline()
      ..posts = [_post(80), _post(50), _post(40)]
      ..older = _latest
      ..gaps
          .addAll({'80': _mobile, '50': const FeedCursor(_params), '40': null});
    final data = timeline.snapshot();
    expect(data['older'], _params);
    expect(data['gaps'], {'80': _params, '50': _params, '40': null});
    expect(data['olderMeta'],
        {'site': 'desktop', 'ownerUid': '123', 'scopeKey': 'desktop:latest'});
    expect(data['gapMeta'], {
      '80': {'site': 'mobile'}
    });
    final restored = LatestTimeline()..restore(jsonDecode(jsonEncode(data)));
    expect(restored.older?.sameAs(_latest), isTrue);
    expect(restored.gaps['80']?.sameAs(_mobile), isTrue);
    expect(restored.gaps['50']?.sameAs(const FeedCursor(_params)), isTrue);
    expect(restored.gaps.containsKey('40'), isTrue);
    expect(restored.gaps['40'], isNull);
  });

  test('legacy flat cursors restore without fabricating metadata', () {
    final timeline = LatestTimeline()
      ..restore({
        'older': _params,
        'gaps': {'80': _params},
      }, decodedPosts: [
        _post(80)
      ]);
    expect(timeline.older?.sameAs(const FeedCursor(_params)), isTrue);
    expect(timeline.gaps['80']?.sameAs(const FeedCursor(_params)), isTrue);
    expect(timeline.snapshot().keys, isNot(contains('olderMeta')));
    expect(timeline.snapshot().keys, isNot(contains('gapMeta')));
  });

  test('envelopes restore both inline and nested cursor metadata', () {
    final timeline = LatestTimeline()
      ..restore({
        'older': {
          'parameters': _params,
          'site': 'desktop',
          'ownerUid': '123',
          'scopeKey': 'desktop:latest'
        },
        'gaps': {
          '80': {
            'parameters': _params,
            'meta': {'site': 'mobile'}
          }
        },
      }, decodedPosts: [
        _post(80)
      ]);
    expect(timeline.older?.sameAs(_latest), isTrue);
    expect(timeline.gaps['80']?.sameAs(_mobile), isTrue);
  });

  test('invalid provenance cannot downgrade a cursor to a legacy cursor', () {
    final timeline = LatestTimeline()
      ..restore({
        'older': _params,
        'olderMeta': {'site': 'invalid'},
        'gaps': {'80': _params, '50': _params},
        'gapMeta': {
          '80': {'ownerUid': 123},
          '50': 'invalid'
        },
      }, decodedPosts: [
        _post(80),
        _post(50)
      ]);
    expect(timeline.older, isNull);
    expect(timeline.gaps, {'80': null, '50': null});
  });

  for (final latest in [true, false]) {
    test('desktop validates provenance before requests (latest: $latest)',
        () async {
      final requests = _Requests();
      final api = DesktopFeedApi(getJson: requests.getJson);
      Future<FeedPage> load(FeedCursor cursor) =>
          api.fetchFeed(latest: latest, cursor: cursor, uid: '123');
      await expectLater(load(_mobile), _wrongFeed);
      await expectLater(load(_foreign), _changed);
      await expectLater(load(_board), _wrongFeed);
      expect(requests.calls, isEmpty);
      final page =
          await api.fetchFeed(latest: latest, uid: latest ? '123' : null);
      final cursor = page.next!;
      expect(cursor.site, WeiboSite.desktop);
      expect(cursor.ownerUid, '123');
      expect(cursor.scopeKey, latest ? 'desktop:latest' : 'desktop:following');
      await expectLater(
          api.fetchFeed(latest: !latest, cursor: cursor, uid: '123'),
          _wrongFeed);
    });
  }

  test('boards reject owner and scope mismatches before resolving groups',
      () async {
    final requests = _Requests();
    final api = HomeBoardsApi(requests.getJson);
    for (final id in [4, 8, superTopicHomeBoardId]) {
      final board = homeBoards[id]!;
      await expectLater(api.fetch(board, _foreign, uid: '123'), _changed);
      await expectLater(
          api.fetch(board, _board, uid: '123'), throwsA(isA<FeedException>()));
      await expectLater(
          api.fetchMobileFallback(board, _foreign, uid: '123'), _changed);
      await expectLater(api.fetchMobileFallback(board, _board, uid: '123'),
          throwsA(isA<FeedException>()));
    }
    await expectLater(
        api.fetch(
            homeBoards[5]!, const FeedCursor(_params, site: WeiboSite.desktop),
            uid: '123'),
        throwsA(isA<FeedException>()));
    expect(requests.calls, isEmpty);
  });

  test('board continuations keep their site, owner and board on fallback',
      () async {
    final requests = _Requests();
    final api = HomeBoardsApi(requests.getJson);
    final board = homeBoards[7]!;
    final desktop = (await api.fetch(board, null, uid: '123')).next!;
    expect(desktop.site, WeiboSite.desktop);
    expect(desktop.scopeKey, 'board:original');
    expect(desktop.ownerUid, '123');
    await expectLater(api.fetchMobileFallback(board, desktop, uid: '123'),
        throwsA(isA<FeedException>()));
    final mobile =
        (await api.fetchMobileFallback(board, null, uid: '123')).next!;
    expect(mobile.site, WeiboSite.mobile);
    expect(mobile.scopeKey, 'board:original');
    expect(mobile.ownerUid, '123');
    expect((await api.fetch(board, mobile, uid: '123')).next, isNull);
    expect(requests.calls.last.path, '/feed/group');
    await api.fetch(
        board, const FeedCursor({'gid': '123'}, site: WeiboSite.desktop),
        uid: '123');
    expect(requests.calls.last.host, 'weibo.com');
    await api.fetch(
        board,
        const FeedCursor({'gid': '123', 'list_id': '123'},
            site: WeiboSite.mobile),
        uid: '123');
    expect(requests.calls.last.path, '/feed/group');
    final legacy = FeedCursor(mobile.parameters);
    expect((await api.fetch(board, legacy, uid: '123')).next, isNull);
    expect(requests.calls.last.path, '/feed/group');
  });

  testWidgets(
      'home rejects foreign cursors and uses site before legacy parameters',
      (tester) async {
    final mobile = WebSession();
    final desktop = WebSession(site: WeiboSite.desktop);
    addTearDown(mobile.dispose);
    addTearDown(desktop.dispose);
    await tester.pumpWidget(_Host(session: mobile, desktopSession: desktop));
    final state = tester.state<_HostState>(find.byType(_Host));
    state.verifiedTimelineSession =
        ('123', mobile.generation, desktop.generation);
    final following = state.feeds[2].load;
    final latest = state.feeds[3].load;
    await expectLater(latest(_mobile), _wrongFeed);
    await expectLater(latest(_foreign), _changed);
    await expectLater(following(_foreign), _changed);
    await expectLater(following(_board), _wrongFeed);
    await expectLater(following(_latest), _wrongFeed);
    expect(state.requests.calls, isEmpty);
    await following(const FeedCursor(_params, site: WeiboSite.desktop));
    expect(state.requests.calls.last.path, '/ajax/feed/unreadfriendstimeline');
    final page = await following(const FeedCursor(
        {'list_id': '10001123', 'max_id': '90'},
        site: WeiboSite.mobile));
    expect(state.requests.calls.last.path, '/feed/friends');
    expect(page.next?.site, WeiboSite.mobile);
    expect(page.next?.ownerUid, '123');
    expect(page.next?.scopeKey, 'mobile:following');
    await expectLater(latest(page.next), _wrongFeed);
    await following(const FeedCursor(_params));
    expect(state.requests.calls.last.path, '/feed/friends');
    await latest(const FeedCursor(_params));
    expect(state.requests.calls.last.path, '/ajax/feed/friendstimeline');
    await tester.pumpWidget(const SizedBox());
  });

  const upper = FeedCursor({'max_id': '90'});
  const lower = FeedCursor({'max_id': '60'});
  const end = FeedCursor({'max_id': '30'});

  test('consecutive middle and head deletions keep the upper boundary', () {
    final timeline = LatestTimeline()
      ..posts = [_post(100), _post(80), _post(50), _post(40)]
      ..gaps.addAll({'80': upper, '50': lower, '40': null})
      ..anchor = '80';
    expect(timeline.remove('80'), isTrue);
    expect(timeline.anchor, isNull);
    expect(timeline.gaps, {'50': upper, '40': null});
    timeline.remove('50');
    expect(timeline.gaps, {'40': upper});
    timeline.gaps['100'] = const FeedCursor({'max_id': '120'});
    timeline.remove('100');
    expect(timeline.gaps['40']?.parameters, {'max_id': '120'});
  });

  test('null gaps move only when there is no lower boundary', () {
    final timeline = LatestTimeline()
      ..posts = [_post(100), _post(80), _post(50)]
      ..gaps.addAll({'100': null, '50': lower});
    timeline.remove('100');
    expect(timeline.gaps, {'80': null, '50': lower});
    timeline.remove('80');
    expect(timeline.gaps, {'50': lower});
  });

  test('deleting a tail promotes its gap over the old continuation', () {
    final timeline = LatestTimeline()
      ..posts = [_post(100), _post(80), _post(50)]
      ..gaps.addAll({'80': upper, '50': lower})
      ..older = end;
    timeline.remove('50');
    expect(timeline.older, lower);
    timeline.remove('80');
    expect(timeline.older, upper);
    expect(timeline.gaps, isEmpty);
  });

  test('contiguous overflow clears the continuation beyond the cut', () {
    final timeline = LatestTimeline()
      ..refresh(FeedPage(
        posts:
            List.generate(LatestTimeline.maxPosts + 1, (i) => _post(1000 - i)),
        next: end,
      ));
    expect(timeline.posts, hasLength(LatestTimeline.maxPosts));
    expect(timeline.older, isNull);
  });

  test('oversized snapshots retain provenance at the same trim boundary', () {
    final posts =
        List.generate(LatestTimeline.maxPosts + 1, (i) => _post(1000 - i));
    final timeline = LatestTimeline()
      ..restore({
        'older': end.parameters,
        'gaps': {posts.last.id: _params},
        'gapMeta': {
          posts.last.id: {'site': 'mobile'}
        },
        'anchor': posts.last.id,
      }, decodedPosts: posts);
    expect(timeline.posts, hasLength(LatestTimeline.maxPosts));
    expect(timeline.older?.sameAs(_mobile), isTrue);
    expect(timeline.gaps, isEmpty);
    expect(timeline.anchor, isNull);
  });

  for (final cut in [upper, null]) {
    test(
        'trim promotes only a gap at the first dropped post (gap: ${cut != null})',
        () {
      final timeline = LatestTimeline()
        ..refresh(FeedPage(posts: [_post(80), _post(50)], next: end))
        ..gaps['50'] = lower
        ..anchor = '80'
        ..refresh(FeedPage(
          posts: List.generate(LatestTimeline.maxPosts, (i) => _post(1000 - i)),
          next: cut,
        ));
      expect(timeline.posts, hasLength(LatestTimeline.maxPosts));
      expect(timeline.older, cut);
      expect(timeline.gaps, isEmpty);
      expect(timeline.anchor, isNull);
    });
  }

  test(
      'FeedController.removePost synchronizes promoted tail gap into nextCursor',
      () async {
    final store = _MemoryReadingStore();
    addTearDown(store.dispose);
    final loadedWith = <FeedCursor?>[];
    var phase = 0;
    final controller = FeedController(
      readingStore: store,
      load: (cursor) async {
        loadedWith.add(cursor);
        return switch (phase) {
          0 => FeedPage(posts: [_post(50)], next: end),
          1 => FeedPage(posts: [_post(100)], next: lower),
          _ => FeedPage(posts: [_post(59)]),
        };
      },
    );
    addTearDown(controller.dispose);
    await controller.restoreTimeline('123');
    await controller.refresh();
    phase = 1;
    await controller.refresh();
    expect(controller.hasGapBefore('50'), isTrue);
    expect(controller.nextCursor, end);

    expect(controller.removePost('50'), isTrue);
    expect(controller.hasGapBefore('50'), isFalse);
    expect(controller.nextCursor, lower);

    phase = 2;
    await controller.loadMore();
    expect(loadedWith.last, lower);
    expect(controller.posts.map((p) => p.id), ['100', '59']);
  });
}

class _MemoryReadingStore extends ReadingStore {
  Map<String, dynamic> _snapshot = {};
  @override
  Future<Map<String, dynamic>> loadTimeline(String uid, String key) async =>
      _snapshot;
  @override
  Future<void> saveTimeline(
      String uid, String key, Map<String, dynamic> snapshot) async {
    _snapshot = snapshot;
  }

  @override
  Future<void> saveTimelineAnchor(String uid, String key, String id) async {
    _snapshot['anchor'] = id;
  }
}
