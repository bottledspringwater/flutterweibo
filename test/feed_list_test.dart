import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';

FeedPage page(int id, {bool more = false}) => FeedPage.fromJson({
      'ok': 1,
      'data': {
        'statuses': [
          {
            'id': id,
            'text': '正文 $id',
            'user': {'screen_name': '作者 $id'}
          }
        ],
        'page': more ? 2 : 0,
      },
    });

void main() {
  testWidgets('a failed next page stays readable and can be retried in the UI',
      (tester) async {
    var shouldFail = true;
    final controller = FeedController(load: (cursor) async {
      if (cursor == null) return page(1, more: true);
      if (shouldFail) throw const FeedException('连接中断');
      return page(2);
    });
    addTearDown(controller.dispose);
    await controller.refresh();
    await controller.loadMore();
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
            body: FeedList(
          controller: controller,
          storageKey: 'test',
          hasSession: true,
          onOpenSession: () {},
        ))));
    expect(find.text('正文 1'), findsOneWidget);
    expect(find.text('连接中断'), findsOneWidget);
    shouldFail = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('正文 1'), findsOneWidget);
    expect(find.text('正文 2'), findsOneWidget);
  });

  testWidgets('home pull to refresh plays one light haptic', (tester) async {
    final haptics = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    var requests = 0;
    final controller = FeedController(load: (_) async => page(++requests));
    addTearDown(controller.dispose);
    await controller.refresh();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FeedList(
          controller: controller,
          storageKey: 'home',
          hasSession: true,
          refreshHaptics: true,
          onOpenSession: () {},
        ),
      ),
    ));

    await tester.drag(find.byType(Scrollable), const Offset(0, 350));
    await tester.pumpAndSettle();

    expect(requests, 2);
    expect(controller.posts.single.id, '2');
    expect(haptics, ['HapticFeedbackType.lightImpact']);
  });

  testWidgets('an empty session offers the separate session page',
      (tester) async {
    final controller = FeedController(load: (_) async => page(1));
    addTearDown(controller.dispose);
    var opened = false;
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
            body: FeedList(
          controller: controller,
          storageKey: 'test',
          hasSession: false,
          onOpenSession: () => opened = true,
        ))));
    await tester.tap(find.text('登录微博'));
    expect(opened, isTrue);
    expect(controller.posts, isEmpty);
  });

  testWidgets('retry after a failed refresh replaces an existing terminal page',
      (tester) async {
    var requests = 0;
    final cursors = <FeedCursor?>[];
    final controller = FeedController(load: (cursor) async {
      cursors.add(cursor);
      requests++;
      if (requests == 2) throw const FeedException('刷新中断');
      return page(requests);
    });
    addTearDown(controller.dispose);
    await controller.refresh();
    await controller.refresh();
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
            body: FeedList(
          controller: controller,
          storageKey: 'refresh-retry',
          hasSession: true,
          onOpenSession: () {},
        ))));
    expect(find.text('正文 1'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('正文 3'), findsOneWidget);
    expect(find.text('正文 1'), findsNothing);
    expect(cursors, [null, null, null]);
  });
}
