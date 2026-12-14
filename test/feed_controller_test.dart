import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';

FeedPage page(List<int> ids, {String? next}) => FeedPage.fromJson({
      'ok': 1,
      'data': {
        'statuses': ids.map((id) => {'id': id, 'text': '微博 $id'}).toList(),
        'cardlistInfo': {'since_id': next ?? ''},
      },
    });

void main() {
  test('deduplicates overlapping pages and stops a repeated cursor', () async {
    var calls = 0;
    final controller = FeedController(load: (cursor) async {
      calls++;
      if (cursor == null) return page([1, 2], next: 'a');
      return page([2, 3], next: 'a');
    });
    addTearDown(controller.dispose);
    await controller.refresh();
    await controller.loadMore();
    await controller.loadMore();
    expect(controller.posts.map((post) => post.id), ['1', '2', '3']);
    expect(controller.hasMore, isFalse);
    expect(calls, 2);
  });

  test('failed pagination preserves posts and retries the same cursor',
      () async {
    var shouldFail = true;
    final requested = <String?>[];
    final controller = FeedController(load: (cursor) async {
      requested.add(cursor?.parameters['since_id']);
      if (cursor == null) return page([1], next: 'a');
      if (shouldFail) throw const FeedException('网络错误');
      return page([2]);
    });
    addTearDown(controller.dispose);
    await controller.refresh();
    await controller.loadMore();
    expect(controller.posts.single.id, '1');
    expect(controller.error, isNotNull);
    shouldFail = false;
    await controller.loadMore();
    expect(controller.posts.map((post) => post.id), ['1', '2']);
    expect(requested, [null, 'a', 'a']);
  });

  test('a page with no new posts stops even if its cursor changes', () async {
    var calls = 0;
    final controller = FeedController(load: (cursor) async {
      calls++;
      return page([1, 2], next: cursor == null ? 'a' : 'b');
    });
    addTearDown(controller.dispose);
    await controller.refresh();
    await controller.loadMore();
    await controller.loadMore();
    expect(controller.posts.map((post) => post.id), ['1', '2']);
    expect(controller.hasMore, isFalse);
    expect(calls, 2);
  });

  test('failed refresh keeps the previous readable feed', () async {
    var shouldFail = false;
    final controller = FeedController(load: (_) async {
      if (shouldFail) throw const FeedException('网络错误');
      return page([1]);
    });
    addTearDown(controller.dispose);
    await controller.refresh();
    shouldFail = true;
    await controller.refresh();
    expect(controller.posts.single.id, '1');
    expect(controller.error, isNotNull);
  });

  test('clearing the session prevents an older request repopulating the feed',
      () async {
    final pending = Completer<FeedPage>();
    final controller = FeedController(load: (_) => pending.future);
    addTearDown(controller.dispose);
    final loading = controller.refresh();
    controller.reset();
    pending.complete(page([9], next: 'old'));
    await loading;
    expect(controller.posts, isEmpty);
    expect(controller.hasMore, isFalse);
    expect(controller.loading, isFalse);
  });
}
