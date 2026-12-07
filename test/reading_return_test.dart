import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/reading_store.dart';

FeedPage batch(int head) => FeedPage(posts: [
      for (var id = head; id > 0; id--)
        WeiboPost(
            id: '$id',
            author: 'Author',
            text: 'Post $id\nOne\nTwo\nThree\nFour')
    ]);

void main() {
  testWidgets(
      'Latest returns to the same row and offset without discarding new posts',
      (tester) async {
    final directory = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('return-reading-')))!;
    final store = ReadingStore(directory: () async => directory)
      ..owner.value = '1';
    var head = 30;
    final controller =
        FeedController(readingStore: store, load: (_) async => batch(head));
    final scroll = ScrollController();
    await tester.runAsync(() async {
      await controller.restoreTimeline('1');
      await controller.refresh();
      controller.rememberPost('15');
    });
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: Scaffold(
          body: FeedList(
              controller: controller,
              storageKey: 'latest',
              hasSession: true,
              onOpenSession: () {},
              scrollController: scroll)),
    ));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -135));
    await tester.pumpAndSettle();
    final row =
        find.byWidgetPredicate((w) => w is PostCard && w.post.id == '14');
    expect(row, findsOneWidget);
    final before = tester.getTopLeft(row).dy;
    head = 40;
    await tester.runAsync(controller.refresh);
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsNothing);
    await tester.tap(find.text('查看新微博'));
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsOneWidget);
    await tester.tap(find.text('回到刚才'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(row).dy, closeTo(before, 1));
    expect(controller.posts.first.id, '40');
    expect(find.text('回到刚才'), findsNothing);
    // A session reset and restoration can be coalesced before the next frame.
    head = 50;
    await tester.runAsync(controller.refresh);
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看新微博'));
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsOneWidget);
    var resetReady = false;
    store.loadLatest('1').then((_) => resetReady = true);
    for (var i = 0; i < 500 && !resetReady; i++) {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(resetReady, isTrue);
    controller.reset();
    await tester.runAsync(() async {
      await controller.restoreTimeline('1');
      await controller.refresh();
    });
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    var flushed = false;
    store.loadLatest('1').then((_) => flushed = true);
    for (var i = 0; i < 40 && !flushed; i++) {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(flushed, isTrue);
    await tester.runAsync(() async {
      controller.dispose();
      store.dispose();
      await directory.delete(recursive: true);
    });
    scroll.dispose();
  });
}
