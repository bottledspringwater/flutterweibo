import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/edit_history.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
      'PostCard only rebuilds the card whose favorite, pin, audience, or edit history changed',
      (tester) async {
    EditHistoryStore.instance.clearForTest();
    addTearDown(EditHistoryStore.instance.clearForTest);
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    final dir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('postcard-selective-rebuild-'));
    addTearDown(() async {
      if (dir != null) {
        await tester.runAsync(() => dir.delete(recursive: true));
      }
    });

    final store = ReadingStore(directory: () async => dir!)..owner.value = '1';
    addTearDown(store.dispose);

    const post1 = WeiboPost(id: '101', author: 'Alpha', text: 'First post');
    const post2 = WeiboPost(id: '202', author: 'Beta', text: 'Second post');
    const retweetOf101 = WeiboPost(
      id: '303',
      author: 'Gamma',
      text: 'Quote post1',
      retweet: post1,
    );

    final rebuildsById = <String, int>{};
    await tester.pumpWidget(
      ReadingScope(
        store: store,
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: ListView(
              children: const [
                PostCard(key: ValueKey('watched-101'), post: post1),
                PostCard(key: ValueKey('watched-202'), post: post2),
                PostCard(key: ValueKey('watched-303'), post: retweetOf101),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    debugOnRebuildDirtyWidget = (element, _) {
      final widget = element.widget;
      if (widget is PostCard) {
        rebuildsById.update(widget.post.id, (n) => n + 1, ifAbsent: () => 1);
      }
    };

    // 1. Toggle favorite on post1 -> post 101 & retweet 303 rebuild; sibling 202 has 0 rebuilds.
    store.recordFavorite('1', '101', true);
    expect(store.favorites.value['101']?.favorited, isTrue);
    await tester.pump();
    expect(find.byKey(const ValueKey('post-bookmarked-101')), findsOneWidget);
    expect(rebuildsById['101'], 1, reason: 'rebuilds=$rebuildsById');
    expect(rebuildsById['303'], 1, reason: 'rebuilds=$rebuildsById');
    expect(rebuildsById['202'], isNull, reason: 'rebuilds=$rebuildsById');

    // 2. Toggle pin on post1 -> ONLY post 101 rebuilds.
    await tester
        .runAsync(() => store.updatePins('1', {'101': true}, observedAt: 999));
    await tester.pump();
    expect(rebuildsById['101'], 2);
    expect(rebuildsById['303'], 1);
    expect(rebuildsById['202'], isNull);

    // 3. Record audience on post1 -> ONLY post 101 rebuilds.
    await tester.runAsync(() => store.updatePost(
          '1',
          const WeiboPost(
            id: '101',
            author: 'Alpha',
            text: 'First post',
            visibilityType: 1,
            visibilityLabel: '仅自己可见',
            canRepost: false,
            visibilityObservedAt: 999,
          ),
        ));
    await tester.pump();
    expect(rebuildsById['101'], 3);
    expect(rebuildsById['303'], 1);
    expect(rebuildsById['202'], isNull);

    // 4. Record edit history on post1 -> post 101 & retweet 303 rebuild; sibling 202 still has 0 rebuilds.
    EditHistoryStore.instance.recordSnapshots(
      '101',
      const [
        EditHistoryEntry(text: 'Rev 1'),
        EditHistoryEntry(text: 'Rev 2'),
      ],
      editCount: 1,
      verified: true,
    );
    await tester.pump();
    expect(rebuildsById['101'], 4);
    expect(rebuildsById['303'], 2);
    expect(rebuildsById['202'], isNull);

    debugOnRebuildDirtyWidget = null;
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
