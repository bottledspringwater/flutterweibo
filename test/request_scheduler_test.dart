import 'dart:io';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/unread_counts.dart';
import 'package:flutterweibo/messages/unread_freshness.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/feed/post_videos.dart';
import 'package:flutterweibo/supertopics/supertopic_api.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/session/request_scheduler.dart';

void main() {
  test('WKWebView numeric delays preserve the full server pause', () {
    withClock(Clock.fixed(DateTime.utc(2026)), () {
      final gate = RequestScheduler();
      expect(
          gate.observeLoginResult(
              {'rateLimited': true, 'retryAfterSeconds': 300.0}),
          isTrue);
      expect(gate.remainingServerPause, const Duration(seconds: 300));
    });
  });

  final stopped = throwsA(
      isA<FeedException>().having((e) => e.rateLimited, 'limited', true));
  test('mobile and desktop pauses are independent across restarts', () async {
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    RequestScheduler gate(String prefix) => (RequestScope(() => 'same',
            scopePrefix: prefix, directory: () async => root)
          ..verified('1'))
        .current;
    final desktop = gate('desktop'), mobile = gate('mobile');
    desktop.noteRateLimit();
    expect(mobile.isRateLimited, isFalse);
    await desktop.persisted;
    await mobile.acquire(checkCurrent: () {});
    mobile.release();
    await expectLater(gate('desktop').acquire(checkCurrent: () {}), stopped);
    mobile.noteRateLimit();
    await mobile.persisted;
    desktop.noteRateLimit();
    await desktop.clearAuthRateLimit();
    expect(desktop.isRateLimited, isFalse);
    final fresh = gate('desktop');
    await fresh.acquire(checkCurrent: () {});
    fresh.release();
    await expectLater(gate('mobile').acquire(checkCurrent: () {}), stopped);
  });

  test('limiter stops media, interaction, search and inbox fallback', () async {
    var calls = 0;
    Future<Map<String, dynamic>> read(Uri uri) async {
      calls++;
      throw const FeedException('limited', rateLimited: true);
    }

    await expectLater(
        refreshPostVideo(read, '97', const PostVideo(title: 'test')), stopped);
    expect(calls, 1);
    final api = PostDetailApi(getJson: read);
    await expectLater(api.fetchLikeStatus('97'), stopped);
    await expectLater(api.fetchFavoriteStatus('97'), stopped);
    expect(calls, 3);
    await expectLater(
        SuperTopicApi(getJson: read).fetch('100808abc123'), stopped);
    expect(calls, 4);
    await expectLater(
        SearchApi(getJson: read).search('test', SearchKind.superTopics),
        stopped);
    expect(calls, 5);
    await expectLater(
        MessagesApi(getJson: read, getDesktopJson: read).clearUnreadCategories(
            const UnreadCounts(comments: 1, likes: 1, mentions: 1),
            getMobile: read,
            getDesktop: read),
        stopped);
    expect(calls, 6);
  });
  test(
      'automatic unread checks back off while quiet and invalidate on read or login change',
      () {
    final f = UnreadFreshness();
    const empty = UnreadCounts(comments: 0, likes: 0, mentions: 0, direct: 0);
    var now = DateTime.utc(2026);
    withClock(Clock(() => now), () {
      f.observe('a', 1, 1, empty);
      now = now.add(const Duration(seconds: 20));
      expect(f.handoff, const Duration(seconds: 40));
      expect(f.recent('a', 1, 1), empty);
      expect(f.recent('b', 1, 1), isNull);
      expect(f.recent('a', 2, 1), isNull);
      expect(f.recent('a', 1, 2), isNull);
      now = now.add(const Duration(seconds: 40));
      expect(f.recent('a', 1, 1), isNull);
      f.observe('a', 1, 1, empty);
      now = now.add(const Duration(seconds: 61));
      expect(f.recent('a', 1, 1, polling: true), empty);
      expect(f.recent('a', 1, 1), isNull);
      f.observe('a', 1, 1, const UnreadCounts(comments: 1));
      now = now.add(const Duration(seconds: 61));
      expect(f.recent('a', 1, 1, polling: true), isNull);
    });
  });
  test(
      'a verified account pause survives restart and cookie rotation, never crosses accounts',
      () async {
    final dir = await Directory.systemTemp.createTemp('request-test');
    addTearDown(() => dir.delete(recursive: true));
    RequestScheduler gate(String session, String uid) =>
        (RequestScope(() => session, directory: () async => dir)..verified(uid))
            .current;
    final first = gate('first-secret', '123456');
    first.noteRateLimit(const Duration(minutes: 10));
    await first.persisted;
    final other = gate('other', '456789');
    await other.acquire(checkCurrent: () {});
    other.release();
    final later = gate('new-secret', '123456');
    await expectLater(later.acquire(checkCurrent: () {}), stopped);
    expect(RequestStats.app.summary(), isNot(contains('123456')));
    expect((await dir.list(recursive: true).toList()).join(),
        isNot(contains('first-secret')));
    await withClock(Clock.fixed(clock.now().add(const Duration(minutes: 11))),
        () async {
      await later.acquire(checkCurrent: () {});
      later.release();
    });
  });
  test('foreground priority, cancellation on pause and no stale dispatch',
      () async {
    final gate = RequestScheduler();
    Future<void> take(RequestPriority p) =>
        gate.acquire(checkCurrent: () {}, priority: p);
    await take(RequestPriority.visible);
    await take(RequestPriority.visible);
    final waiting = expectLater(take(RequestPriority.unread), stopped);
    final write = take(RequestPriority.write);
    gate.release();
    await write;
    gate.noteRateLimit();
    await waiting;
    gate.release();
    gate.release();
    await expectLater(take(RequestPriority.write), stopped);
  });
  test('rechecks a queued generation and frees its slot', () async {
    final gate = RequestScheduler();
    await gate.acquire(checkCurrent: () {});
    await gate.acquire(checkCurrent: () {});
    var stale = false;
    final future = gate.acquire(checkCurrent: () {
      if (stale) throw StateError('changed');
    });
    stale = true;
    gate.release();
    await expectLater(future, throwsStateError);
    await gate.acquire(checkCurrent: () {});
    gate.release();
    gate.release();
  });
  test(
      'JSON restrictions apply across sites without mistaking ordinary text for a limit',
      () {
    expect(restrictedResponse({'ok': 0, 'msg': '请求过于频繁，请稍后再试'}), isTrue);
    expect(
        restrictedResponse({
          'ok': 0,
          'data': {'url': 'verify'}
        }),
        isTrue);
    expect(restrictedResponse({'ok': false, 'msg': '操作太频繁'}), isTrue);
    expect(restrictedResponse({'ok': 0, 'msg': '操作频繁'}), isTrue);
    expect(restrictedResponse({'error_code': 10001, 'error': '请求频繁'}), isTrue);
    expect(restrictedResponse({'ok': 1, 'msg': '操作频繁'}), isFalse);
    expect(restrictedResponse({'msg': '操作频繁'}), isFalse);
    expect(restrictedResponse({'error_code': 0, 'msg': '操作频繁'}), isFalse);
    expect(restrictedResponse({'error_code': 20003}, webIm: true), isFalse);
  });

  test('Retry-After supports seconds and GMT dates', () {
    final now = DateTime.utc(2026, 1, 1);
    withClock(Clock.fixed(now), () {
      expect(retryDelay('180'), const Duration(minutes: 3));
      expect(retryDelay(HttpDate.format(now.add(const Duration(hours: 2)))),
          const Duration(hours: 2));
      expect(retryDelay('999999999'), const Duration(hours: 2));
      expect(retryDelay(HttpDate.format(now.add(const Duration(days: 3)))),
          const Duration(hours: 2));
      expect(retryDelay('invalid'), isNull);
      expect(retryDelay('-10'), isNull);
    });
  });
}
