import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/profile/subscription_feed.dart';

WeiboPost post(int id, {bool pinned = false, bool dated = true}) => WeiboPost(
    id: '$id',
    author: 'A',
    text: '$id',
    pinned: pinned,
    createdAt:
        dated ? DateTime.utc(2026, 1, 1).add(Duration(minutes: id)) : null);
FeedPage page(List<WeiboPost> posts, [String? cursor]) => FeedPage(
    posts: posts, next: cursor == null ? null : FeedCursor({'page': cursor}));

void main() {
  test(
      'failed revalidation keeps subscribed previews only and retry replaces old content',
      () async {
    var offline = false;
    var body = 'old';
    final feed = SubscriptionFeedController(loadUser: (uid, _) async {
      if (offline) throw const FeedException('offline');
      return page(
          [WeiboPost(id: '88', authorUid: uid, author: 'A', text: body)]);
    }, loadSpecial: (_) async {
      if (offline) throw const FeedException('offline');
      return page([
        const WeiboPost(id: '99', authorUid: '2', author: 'B', text: 'special')
      ]);
    });
    feed.configure(['1'], includeSpecial: true);
    await feed.refresh();
    expect(feed.posts.length, 2);
    offline = true;
    await feed.refresh();
    expect(feed.posts.single.text, 'old');
    offline = false;
    body = 'edited';
    await feed.retry();
    expect(feed.posts.map((p) => p.text), ['special', 'edited']);
    feed.dispose();
  });
  test('refresh rotates a large list rather than polling all authors',
      () async {
    final fetched = <String>[];
    final feed = SubscriptionFeedController(
        loadUser: (uid, cursor) async {
          fetched.add(uid);
          return page([
            WeiboPost(id: uid, authorUid: uid, author: 'author', text: 'text')
          ]);
        },
        loadSpecial: (_) async => page([]));
    feed.configure([for (var i = 1; i <= 50; i++) '$i'], includeSpecial: false);
    for (var i = 1; i <= 13; i++) {
      await feed.refresh();
      expect(fetched.length, 4 * i);
    }
    expect(fetched.toSet().length, 50);
    expect(feed.posts.length, 50);
    feed.dispose();
  });
  test(
      'merges source pages without losing buffers or repeating overlapping posts',
      () async {
    final calls = <String>[];
    final controller = SubscriptionFeedController(
        pageSize: 2,
        loadUser: (uid, cursor) async {
          calls.add('$uid:${cursor?.parameters['page']}');
          return uid == '1'
              ? page([post(100), post(80), post(60)])
              : page([post(90), post(70), post(50)]);
        },
        loadSpecial: (_) async => page([post(100), post(85)]));
    controller.configure(['1', '2'], includeSpecial: true);
    await controller.refresh();
    expect(controller.posts.map((p) => p.id), ['100', '90']);
    await controller.loadMore();
    expect(controller.posts.map((p) => p.id), ['100', '90', '85', '80']);
    await controller.loadMore();
    await controller.loadMore();
    expect(controller.posts.map((p) => p.id),
        ['100', '90', '85', '80', '70', '60', '50']);
    expect(controller.hasMore, isFalse);
    expect(calls.length, 2);
    controller.dispose();
  });

  test('pinned old rows do not lower pagination watermark', () async {
    final controller = SubscriptionFeedController(
        pageSize: 3,
        loadUser: (_, cursor) async => cursor == null
            ? page([post(1, pinned: true), post(100), post(90)], '2')
            : page([post(80), post(70)]),
        loadSpecial: (_) async => page([]));
    controller.configure(['1'], includeSpecial: false);
    await controller.refresh();
    expect(controller.posts.map((p) => p.id), ['100', '90', '80']);
    await controller.loadMore();
    expect(controller.posts.map((p) => p.id), ['100', '90', '80', '70', '1']);
    controller.dispose();
  });

  test('failed source keeps cursor and buffered rows until explicit retry',
      () async {
    var fails = true;
    final cursors = <String?>[];
    final controller = SubscriptionFeedController(
        pageSize: 2,
        loadUser: (_, cursor) async {
          cursors.add(cursor?.parameters['page']);
          if (cursor == null) return page([post(100), post(90)], '2');
          if (fails) throw const FeedException('offline');
          return page([post(80)]);
        },
        loadSpecial: (_) async => page([post(85), post(75)]));
    controller.configure(['1'], includeSpecial: true);
    await controller.refresh();
    await controller.loadMore();
    expect(controller.posts.map((p) => p.id), ['100', '90']);
    expect(controller.error, isNotNull);
    expect(controller.hasMore, isTrue);
    await controller.loadMore();
    expect(cursors, [null, '2']);
    fails = false;
    await controller.retry();
    expect(cursors, [null, '2', '2']);
    expect(controller.posts.map((p) => p.id), ['100', '90', '85', '80']);
    controller.dispose();
  });

  test(
      'configuration invalidates in-flight results and excludes special source',
      () async {
    final pending = Completer<FeedPage>();
    var specialCalls = 0;
    final controller = SubscriptionFeedController(
        loadUser: (uid, _) =>
            uid == '1' ? pending.future : Future.value(page([post(2)])),
        loadSpecial: (_) async {
          specialCalls++;
          return page([]);
        });
    controller.configure(['1'], includeSpecial: false);
    final old = controller.refresh();
    controller.configure(['2'], includeSpecial: false);
    await controller.refresh();
    pending.complete(page([post(99)]));
    await old;
    expect(controller.posts.single.id, '2');
    expect(specialCalls, 0);
    controller.dispose();
  });

  test('repeated source cursor terminates while IDs order undated posts',
      () async {
    final controller = SubscriptionFeedController(
        pageSize: 5,
        loadUser: (_, cursor) async => cursor == null
            ? page([post(9, dated: false), post(100)], '2')
            : page([post(90)], '2'),
        loadSpecial: (_) async => page([]));
    controller.configure(['1'], includeSpecial: false);
    await controller.refresh();
    expect(controller.posts.map((p) => p.id), ['100', '90', '9']);
    expect(controller.hasMore, isFalse);
    controller.dispose();
  });

  test(
      'initial source failure exposes healthy rows and retries only the failed source',
      () async {
    var failing = true;
    var userCalls = 0;
    final controller = SubscriptionFeedController(
        pageSize: 2,
        loadUser: (_, __) async {
          userCalls++;
          return page([post(90), post(70)]);
        },
        loadSpecial: (_) async {
          if (failing) throw const FeedException('unavailable');
          return page([post(100), post(80)]);
        });
    controller.configure(['1'], includeSpecial: true);
    await controller.refresh();
    expect(controller.posts.map((p) => p.id), ['90', '70']);
    expect(controller.error, isNotNull);
    expect(controller.hasMore, isTrue);
    failing = false;
    await controller.retry();
    expect(controller.posts.map((p) => p.id), ['100', '90', '80', '70']);
    expect(userCalls, 1);
    expect(controller.error, isNull);
    expect(controller.hasMore, isFalse);
    controller.dispose();
  });

  test('source cursor cycles end without reloading an earlier page', () async {
    var calls = 0;
    final controller = SubscriptionFeedController(
        pageSize: 10,
        loadUser: (_, cursor) async {
          calls++;
          return switch (cursor?.parameters['page']) {
            null => page([post(100)], '2'),
            '2' => page([post(90)], '3'),
            _ => page([post(80)], '2'),
          };
        },
        loadSpecial: (_) async => page([]));
    controller.configure(['1'], includeSpecial: false);
    await controller.refresh();
    expect(controller.posts.map((p) => p.id), ['100', '90', '80']);
    expect(controller.hasMore, isFalse);
    expect(calls, 3);
    controller.dispose();
  });

  test('undated mobile rows merge immediately by status ID', () async {
    var calls = 0;
    final controller = SubscriptionFeedController(
        pageSize: 2,
        loadUser: (_, __) async => page([post(90), post(70)]),
        loadSpecial: (cursor) async {
          calls++;
          final next = int.parse(cursor?.parameters['page'] ?? '1');
          return page([post(110 - next * 10, dated: false)], '${next + 1}');
        });
    controller.configure(['1'], includeSpecial: true);
    await controller.refresh();
    expect(controller.posts.map((p) => p.id), ['100', '90']);
    expect(calls, 1);
    expect(controller.hasMore, isTrue);
    await controller.loadMore();
    expect(calls, 2);
    controller.dispose();
  });

  test('fanout limits concurrent source requests', () async {
    var active = 0, maximum = 0;
    final controller = SubscriptionFeedController(
        pageSize: 10,
        loadUser: (uid, _) async {
          active++;
          if (active > maximum) maximum = active;
          await Future<void>.delayed(Duration.zero);
          active--;
          return page([post(int.parse(uid))]);
        },
        loadSpecial: (_) async => page([]));
    controller.configure(['1', '2', '3', '4', '5', '6', '7', '8'],
        includeSpecial: false);
    await controller.refresh();
    expect(maximum, lessThanOrEqualTo(2));
    expect(controller.posts.length, SubscriptionFeedController.batchSize);
    await controller.loadMore();
    expect(controller.posts.length, 8);
    controller.dispose();
  });
  test('identical post page with changing cursor stops pagination', () async {
    var count = 0;
    final feed = SubscriptionFeedController(
        loadUser: (_, __) async => page([post(10)], '${++count}'),
        loadSpecial: (_) async => page([]));
    feed.configure(['2'], includeSpecial: false);
    await feed.refresh();
    expect(count, 2);
    expect(feed.hasMore, isFalse);
    feed.dispose();
  });
}
