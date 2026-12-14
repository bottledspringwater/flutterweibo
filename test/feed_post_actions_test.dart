import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutterweibo/feed/feed_actions_settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_action_button.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/ui/system_long_press.dart';

void main() {
  testWidgets('feed cards show action buttons by default and react to settings',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await FeedActionsSettings.load();
    addTearDown(() async {
      FlutterSecureStorage.setMockInitialValues({});
      await FeedActionsSettings.load();
    });

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: PostCard(post: WeiboPost(id: '1', author: '作者', text: '微博正文')),
      ),
    ));

    void expectActions(Matcher matcher) {
      for (final action in ['repost', 'comment', 'like']) {
        expect(find.byKey(ValueKey('action-$action')), matcher);
      }
    }

    expectActions(findsOneWidget);
    await FeedActionsSettings.setEnabled(false);
    await tester.pump();
    expectActions(findsNothing);

    await FeedActionsSettings.load();
    expect(FeedActionsSettings.enabled.value, isFalse);
    await FeedActionsSettings.setEnabled(true);
    await tester.pump();
    expectActions(findsOneWidget);
  });

  testWidgets('post lists disable text selection but details keep it',
      (tester) async {
    const repost = WeiboPost(id: '2', author: '原作者', text: '转发正文');
    const post =
        WeiboPost(id: '1', author: '作者', text: '微博正文', retweet: repost);
    var opened = 0;
    final openedReposts = <WeiboPost>[];

    Future<void> showCard({required bool detailLayout}) => tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PostCard(
                post: post,
                onOpen: () => opened++,
                onOpenRetweet: openedReposts.add,
                detailLayout: detailLayout,
                showMetrics: false,
              ),
            ),
          ),
        );

    await showCard(detailLayout: false);
    final body = find.text('微博正文');
    final quote = find.text('转发正文');
    for (final text in [body, quote]) {
      await tester.longPress(text);
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(BottomSheet))).pop();
      await tester.pumpAndSettle();
    }
    expect(find.byType(SelectionArea), findsNothing);
    expect(opened, 0);
    expect(openedReposts, isEmpty);

    await tester.tap(body);
    await tester.tap(quote);
    expect(opened, 1);
    expect(openedReposts, [repost]);

    await showCard(detailLayout: true);
    expect(find.byType(SelectionArea), findsNWidgets(2));
  });

  testWidgets('like icon updates immediately when motion is reduced',
      (tester) async {
    final liked = ValueNotifier(false);
    addTearDown(liked.dispose);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: liked,
            builder: (_, value, __) => PostActionButton(
              action: PostAction.like,
              liked: value,
              onPressed: () => liked.value = !value,
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.byKey(const ValueKey('action-like')));
    await tester.pump();

    expect(find.byIcon(Icons.favorite_border_rounded), findsNothing);
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('feed like requires a long press when enabled and vibrates once',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await FeedActionsSettings.load();
    addTearDown(() async {
      FlutterSecureStorage.setMockInitialValues({});
      await FeedActionsSettings.load();
    });

    final writes = <String>[];
    final haptics = <Object?>[];
    var opened = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    final actions = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': true, 'st': 'test-token'},
      },
      postForm: (uri, _) async {
        writes.add(uri.path);
        return {'ok': 1};
      },
    );
    await FeedActionsSettings.setLongPressActions(true);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: PostActions(
        api: actions,
        child: Scaffold(
          body: PostCard(
            post: const WeiboPost(
                id: '1', author: '作者', text: '正文', liked: false),
            onOpen: () => opened++,
            showMetrics: true,
          ),
        ),
      ),
    ));

    final like = find.byKey(const Key('action-like'));
    final size = tester.getSize(like);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(34));
    await tester.tap(like);
    await tester.pump();
    expect(find.text('请长按转发、评论或点赞'), findsOneWidget);
    expect(writes, isEmpty);
    expect(opened, 0);

    await tester.longPress(like);
    await tester.pumpAndSettle();
    expect(writes, ['/api/attitudes/create']);
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    expect(haptics, ['HapticFeedbackType.lightImpact']);

    await FeedActionsSettings.setLongPressActions(false);
    await tester.pumpAndSettle();
    await tester.tap(like);
    await tester.pumpAndSettle();
    expect(writes.last, '/api/attitudes/destroy');
    expect(haptics, [
      'HapticFeedbackType.lightImpact',
      'HapticFeedbackType.lightImpact',
    ]);
  });

  testWidgets(
      'feed repost, comment, and like require a long press when enabled',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await FeedActionsSettings.load();
    addTearDown(() async {
      FlutterSecureStorage.setMockInitialValues({});
      await FeedActionsSettings.load();
    });

    await FeedActionsSettings.setLongPressActions(true);
    await FeedActionsSettings.load();
    expect(FeedActionsSettings.longPressActions.value, isTrue);

    final writes = <String>[];
    var opened = 0;
    final actions = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': true, 'st': 'test-token'},
      },
      postForm: (uri, _) async {
        writes.add(uri.path);
        return {'ok': 1};
      },
    );
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: PostActions(
        api: actions,
        child: Scaffold(
          body: PostCard(
            post: const WeiboPost(
                id: '1', author: '作者', text: '正文', liked: false),
            onOpen: () => opened++,
            showMetrics: true,
          ),
        ),
      ),
    ));

    final repost = find.byKey(const ValueKey('action-repost'));
    final comment = find.byKey(const ValueKey('action-comment'));
    final like = find.byKey(const ValueKey('action-like'));

    await tester.tap(repost);
    await tester.pump();
    expect(find.byType(ActionComposer), findsNothing);
    expect(find.text('请长按转发、评论或点赞'), findsOneWidget);
    expect(opened, 0);

    await tester.tap(comment);
    await tester.pump();
    expect(find.byType(ActionComposer), findsNothing);
    expect(opened, 0);

    await tester.tap(like);
    await tester.pump();
    expect(writes, isEmpty);
    expect(find.text('请长按转发、评论或点赞'), findsOneWidget);
    expect(opened, 0);

    await tester.longPress(repost);
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);
    Navigator.of(tester.element(find.byType(ActionComposer))).pop();
    await tester.pumpAndSettle();

    await tester.longPress(comment);
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);
    Navigator.of(tester.element(find.byType(ActionComposer))).pop();
    await tester.pumpAndSettle();

    await tester.longPress(like);
    await tester.pumpAndSettle();
    expect(writes, ['/api/attitudes/create']);

    await FeedActionsSettings.setLongPressActions(false);
    await tester.pumpAndSettle();
    await tester.tap(repost);
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);
  });

  testWidgets(
      'quick empty exit from feed repost/comment offers to enable persisted guard',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await FeedActionsSettings.load();
    addTearDown(() async {
      FlutterSecureStorage.setMockInitialValues({});
      await FeedActionsSettings.load();
    });

    final actions = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': true, 'st': 'test-token'},
      },
      postForm: (_, __) async => {'ok': 1},
    );
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: PostActions(
        api: actions,
        child: const Scaffold(
          body: PostCard(
            post: WeiboPost(id: '1', author: '作者', text: '正文'),
            showMetrics: true,
          ),
        ),
      ),
    ));

    const hint = '误点了转发或评论？可开启“长按才触发转评赞”';
    final comment = find.byKey(const ValueKey('action-comment'));

    await tester.tap(comment);
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(AppBar), matching: find.byIcon(Icons.close)));
    await tester.pumpAndSettle();

    expect(find.text(hint), findsOneWidget);
    await tester.tap(find.text('开启'));
    await tester.pumpAndSettle();
    expect(find.text('已开启'), findsOneWidget);
    expect(FeedActionsSettings.longPressActions.value, isTrue);

    await FeedActionsSettings.load();
    expect(FeedActionsSettings.longPressActions.value, isTrue);

    await tester.tap(comment);
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsNothing);

    await tester.longPress(comment);
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(AppBar), matching: find.byIcon(Icons.close)));
    await tester.pumpAndSettle();
    expect(find.text(hint), findsNothing);
  });

  testWidgets(
      'slow, nonempty, and repeated exits stay quiet for repost/comment guard',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await FeedActionsSettings.load();
    addTearDown(() async {
      FlutterSecureStorage.setMockInitialValues({});
      await FeedActionsSettings.load();
    });

    final actions = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': true, 'st': 'test-token'},
      },
      postForm: (_, __) async => {'ok': 1},
    );
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: PostActions(
        api: actions,
        child: const Scaffold(
          body: PostCard(
            post: WeiboPost(
                id: '1', author: '作者', text: '正文', canRepost: true),
            showMetrics: true,
          ),
        ),
      ),
    ));

    const hint = '误点了转发或评论？可开启“长按才触发转评赞”';
    final repost = find.byKey(const ValueKey('action-repost'));
    final comment = find.byKey(const ValueKey('action-comment'));

    // Slow exit (> 3s) stays quiet.
    await tester.tap(repost);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.descendant(
        of: find.byType(AppBar), matching: find.byIcon(Icons.close)));
    await tester.pumpAndSettle();
    expect(find.text(hint), findsNothing);

    // Nonempty exit stays quiet.
    await tester.tap(comment);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'draft');
    await tester.tap(find.descendant(
        of: find.byType(AppBar), matching: find.byIcon(Icons.close)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃'));
    await tester.pumpAndSettle();
    expect(find.text(hint), findsNothing);

    // Quick empty exit shows the hint once per session.
    await tester.tap(comment);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(AppBar), matching: find.byIcon(Icons.close)));
    await tester.pumpAndSettle();
    expect(find.text(hint), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text(hint), findsNothing);

    await tester.tap(comment);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(AppBar), matching: find.byIcon(Icons.close)));
    await tester.pumpAndSettle();
    expect(find.text(hint), findsNothing);
  });

  testWidgets(
      'quick like undo within 3 seconds offers unified long-press guard while slow undo stays quiet',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await FeedActionsSettings.load();
    addTearDown(() async {
      FlutterSecureStorage.setMockInitialValues({});
      await FeedActionsSettings.load();
    });

    final actions = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': true, 'st': 'test-token'},
      },
      postForm: (_, __) async => {'ok': 1},
    );

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: PostActions(
        api: actions,
        child: const Scaffold(
          body: PostCard(
            post: WeiboPost(
              id: '2',
              author: '作者',
              text: '点赞误触测试',
              likes: 10,
              liked: false,
            ),
            showMetrics: true,
          ),
        ),
      ),
    ));

    const hint = '误点赞了吗？可开启“长按才触发转评赞”';
    final like = find.byKey(const ValueKey('action-like'));

    // Slow undo (> 3s) does not prompt.
    await tester.tap(like);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    await tester.tap(like);
    await tester.pumpAndSettle();
    expect(find.text(hint), findsNothing);

    // Quick undo (<= 3s) offers to enable unified long-press guard.
    await tester.tap(like);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(like);
    await tester.pumpAndSettle();
    expect(find.text(hint), findsOneWidget);

    await tester.tap(find.text('开启'));
    await tester.pumpAndSettle();
    expect(FeedActionsSettings.longPressActions.value, isTrue);
    await FeedActionsSettings.load();
    expect(FeedActionsSettings.longPressActions.value, isTrue);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  test(
      'FeedActionsSettings inherits legacy long_press_feed_like and clears it when turned off',
      () async {
    FlutterSecureStorage.setMockInitialValues({
      'weibo.appearance.long_press_feed_like': 'true',
    });
    await FeedActionsSettings.load();
    expect(FeedActionsSettings.longPressActions.value, isTrue);

    await FeedActionsSettings.setLongPressActions(false);
    expect(FeedActionsSettings.longPressActions.value, isFalse);

    await FeedActionsSettings.load();
    expect(FeedActionsSettings.longPressActions.value, isFalse);
  });

  testWidgets(
      'PostActionButton in longPress mode reads SystemLongPressTimeout and falls back to kLongPressTimeout',
      (tester) async {
    const channel = MethodChannel('weibo/device_info');
    int? mockedMs = 380;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        if (call.method == 'longPressTimeoutMs') return mockedMs;
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      SystemLongPressTimeout.resetForTest();
    });

    await SystemLongPressTimeout.load();
    expect(SystemLongPressTimeout.current, const Duration(milliseconds: 380));

    var activated = 0;
    var shortTapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: Center(
            child: PostActionButton(
              action: PostAction.like,
              iconOnly: true,
              longPress: true,
              onShortTap: () => shortTapped++,
              onPressed: () => activated++,
            ),
          ),
        ),
      ),
    );
    final center = tester.getCenter(find.byKey(const ValueKey('action-like')));

    // 200ms press and release does not activate; triggers short-tap hint only.
    final quick = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 200));
    expect(activated, 0);
    await quick.up();
    await tester.pumpAndSettle();
    expect(activated, 0);
    expect(shortTapped, 1);

    // 390ms hold activates under mocked 380ms system timeout.
    final hold = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 390));
    expect(activated, 1);
    await hold.up();
    await tester.pumpAndSettle();
    expect(shortTapped, 1);

    // Falls back to kLongPressTimeout (500ms) when channel returns null/unavailable.
    SystemLongPressTimeout.resetForTest();
    mockedMs = null;
    expect(await SystemLongPressTimeout.load(), kLongPressTimeout);
    await tester.pump();

    final holdShort = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 420));
    expect(activated, 1);
    await holdShort.up();
    await tester.pumpAndSettle();
    expect(shortTapped, 2);
  });
}
