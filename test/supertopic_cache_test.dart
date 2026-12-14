import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/supertopics/supertopic_api.dart';
import 'package:flutterweibo/supertopics/supertopic_cache.dart';
import 'package:flutterweibo/feed/feed_data.dart';

void main() {
  test(
      'topic cache survives recreation, isolates accounts and omits capabilities',
      () async {
    final dir = await Directory.systemTemp.createTemp('super-topic-cache-');
    try {
      final store = ReadingStore(directory: () async => dir)..owner.value = '7';
      await store.initializeStorage();
      final cache = SuperTopicCache(store);
      final page = SuperTopicPage(
          topic: const SuperTopicSummary(id: '100808abc', name: '主题'),
          feed: const FeedPage(
              posts: [WeiboPost(id: '123', author: '作者', text: '正文')]),
          rawPageInfo: {'st': 'must-not-persist'});
      await cache.save('7', '100808abc', page);
      final restored = await SuperTopicCache(store).load('7', '100808abc');
      expect(restored!.feed.posts.single.text, '正文');
      expect(restored.rawPageInfo, isEmpty);
      expect(await cache.load('8', '100808abc'), isNull);
      expect(store.usage.value.usedBytes, greaterThan(0));
      store.dispose();
    } finally {
      await dir.delete(recursive: true);
    }
  });
}
