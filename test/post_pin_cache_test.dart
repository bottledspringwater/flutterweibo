import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';

void main() {
  testWidgets('shared pin patches update cards and override stale fallback',
      (tester) async {
    final store = ReadingStore()..owner.value = '7';
    await tester.pumpWidget(ReadingScope(
        store: store,
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates
          ],
          home: const Scaffold(
              body: PostCard(
                  post: WeiboPost(id: '123', author: 'A', text: 'body'),
                  metadataFallback: WeiboPost(
                      id: '123', author: 'A', text: 'body', pinned: true),
                  showMetrics: false)),
        )));
    expect(find.text('置顶'), findsOneWidget);
    store.pins.value = {'123': (pinned: false, observedAt: 100)};
    await tester.pump();
    expect(find.text('置顶'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });
  test('fresh complete profile pins clear persisted pins after reopening',
      () async {
    final dir = await Directory.systemTemp.createTemp('pin-refresh-');
    final first = ReadingStore(directory: () async => dir)..owner.value = '7';
    await first.updatePost(
        '7',
        applyPostPin(
            const WeiboPost(
                id: '123', author: 'A', authorUid: '7', text: 'rich body'),
            (pinned: true, observedAt: 100)));
    first.dispose();
    await Future<void>.delayed(Duration.zero);
    final reopened = ReadingStore(directory: () async => dir)
      ..owner.value = '7';
    try {
      await reopened.updateProfilePins('7', {}, observedAt: 200);
      final cached =
          (await reopened.loadSharedSnapshot('7', 'post:123'))['posts'][0];
      expect(cached['pinned'], false);
      expect(cached['text'], 'rich body');
      expect(reopened.pins.value['123'], (pinned: false, observedAt: 200));
      await reopened.updateProfilePins('7', {'123'}, observedAt: 150);
      expect(
          (await reopened.loadSharedSnapshot('7', 'post:123'))['posts'][0]
              ['pinned'],
          false);
    } finally {
      reopened.dispose();
      await Future<void>.delayed(Duration.zero);
      await dir.delete(recursive: true);
    }
  });
  test(
      'verified pin roundtrips and copying preserves all other snapshot fields',
      () {
    final post = WeiboPost(
        id: '123',
        author: 'author',
        text: 'body',
        pinned: true,
        images: const [
          PostImage(
              thumbnailUrl: 'https://example.com/a',
              fullUrl: 'https://example.com/a',
              viewerUrl: 'https://example.com/a')
        ],
        retweet: const WeiboPost(id: '9', author: 'other', text: 'quote'));
    final updated = applyPostPin(post, (pinned: false, observedAt: 100));
    expect(updated.pinned, false);
    expect(updated.pinnedObservedAt, 100);
    final before = postToSnapshot(post), after = postToSnapshot(updated);
    before.remove('pinned');
    before.remove('pinnedObservedAt');
    after.remove('pinned');
    after.remove('pinnedObservedAt');
    expect(after, before);
    expect(postFromSnapshot(postToSnapshot(updated)).pin,
        (pinned: false, observedAt: 100));
    expect(postFromSnapshot(postToSnapshot(post)).pinnedObservedAt, isNull);
  });
  test(
      'verified patches override all cached placements without changing text or other owners',
      () async {
    final dir = await Directory.systemTemp.createTemp('pin-cache-');
    final store = ReadingStore(directory: () async => dir);
    addTearDown(() async {
      store.dispose();
      await Future<void>.delayed(Duration.zero);
      await dir.delete(recursive: true);
    });
    Map<String, dynamic> row(String text, bool? pin) => postToSnapshot(
        WeiboPost(id: '123', author: 'A', text: text, pinned: pin));
    store.owner.value = '1';
    await store.saveSharedSnapshot('1', 'profile', {
      'posts': [row('full text', true)]
    });
    await store.saveSharedSnapshot('1', 'history', {
      'posts': [row('short', null)]
    });
    await store.updatePins('1', {'123': false}, observedAt: 200);
    expect(store.pins.value['123'], (pinned: false, observedAt: 200));
    for (final key in ['profile', 'history']) {
      final cached = (await store.loadSharedSnapshot('1', key))['posts'][0];
      expect(cached['pinned'], false);
      expect(cached['text'], 'full text');
    }
    await store.saveSharedSnapshot('1', 'later', {
      'posts': [row('short', true)]
    });
    expect((await store.loadSharedSnapshot('1', 'later'))['posts'][0]['pinned'],
        false);
    await store.updatePins('1', {'123': true}, observedAt: 100);
    expect(
        (await store.loadSharedSnapshot('1', 'profile'))['posts'][0]['pinned'],
        false);
    store.owner.value = '2';
    expect(store.pins.value, isEmpty);
    await store.saveSharedSnapshot('2', 'profile', {
      'posts': [row('other account cache', true)]
    });
    await store.updatePins('1', {'123': false}, observedAt: 300);
    expect(
        (await store.loadSharedSnapshot('2', 'profile'))['posts'][0]['pinned'],
        true);
  });
}
