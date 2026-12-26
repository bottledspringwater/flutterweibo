import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/feed/keyword_filters.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/ui/app_theme_data.dart';
import 'package:material_ui/material_ui.dart';

const body = '第一行微博正文\n第二行微博正文';
final post = WeiboPost.fromJson({
  'id': '123',
  'text_raw': body,
  'favorited': true,
  'user': {'id': '42', 'screen_name': '作者'},
});

Future<void> pumpCard(
  WidgetTester tester, {
  bool dark = false,
  bool amoled = false,
  PostActionsApi? api,
  KeywordFilters? filters,
  ValueNotifier<bool>? visible,
  Future<void> Function()? onNotInterested,
}) async {
  final card = PostCard(
    post: post,
    showMetrics: false,
    onNotInterested: onNotInterested,
  );
  Widget app = MaterialApp(
    locale: const Locale('zh'),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    theme: buildAppTheme(dark ? Brightness.dark : Brightness.light,
        pureBlack: amoled),
    home: Scaffold(
      body: visible == null
          ? card
          : ValueListenableBuilder<bool>(
              valueListenable: visible,
              builder: (_, show, __) => show ? card : const SizedBox.shrink(),
            ),
    ),
  );
  if (api != null) app = PostActions(api: api, child: app);
  if (filters != null) app = KeywordFilterScope(filters: filters, child: app);
  await tester.pumpWidget(app);
}

Future<void> openCardMenu(WidgetTester tester) async {
  await tester.longPress(find.text(body));
  await tester.pumpAndSettle();
}

void main() {
  for (final (name, dark, amoled) in [
    ('light', false, false),
    ('neutral dark', true, false),
    ('AMOLED', true, true),
  ]) {
    testWidgets('feed menu lists only supported actions in order in $name',
        (tester) async {
      await pumpCard(tester, dark: dark, amoled: amoled);
      await openCardMenu(tester);
      expect(find.text('不感兴趣'), findsNothing);
      expect(find.text('复制正文'), findsNothing);
      expect(find.text('复制链接'), findsNothing);
      final labels = ['取消收藏', '分享', '屏蔽'].map(find.text).toList();
      for (final label in labels) {
        expect(label, findsOneWidget);
      }
      expect(tester.getCenter(labels[0]).dy,
          lessThan(tester.getCenter(labels[1]).dy));
      expect(tester.getCenter(labels[1]).dy,
          lessThan(tester.getCenter(labels[2]).dy));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('supported negative feedback is first and calls the feed action',
      (tester) async {
    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    var submissions = 0;
    await pumpCard(
      tester,
      visible: visible,
      onNotInterested: () async {
        submissions++;
        visible.value = false;
      },
    );
    await openCardMenu(tester);
    final feedback = find.text('不感兴趣');
    expect(feedback, findsOneWidget);
    expect(tester.getCenter(feedback).dy,
        lessThan(tester.getCenter(find.text('取消收藏')).dy));
    await tester.tap(feedback);
    await tester.pumpAndSettle();
    expect(submissions, 1);
    expect(find.text(body), findsNothing);
    expect(find.text('已反馈'), findsOneWidget);
  });

  testWidgets('bookmark and removal use authenticated Weibo actions',
      (tester) async {
    final writes = <String>[];
    final api = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': true, 'st': 'test-token'},
      },
      postForm: (uri, form) async {
        expect(form['id'], '123');
        expect(form['st'], 'test-token');
        writes.add(uri.path);
        return {'ok': 1};
      },
    );
    await pumpCard(tester, api: api);
    await openCardMenu(tester);
    await tester.tap(find.text('取消收藏'));
    await tester.pumpAndSettle();
    await openCardMenu(tester);
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    expect(writes, ['/api/statuses/destroyfav', '/api/statuses/createfav']);
  });

  testWidgets('share submenu copies the complete post body only',
      (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    Object? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await pumpCard(tester);
    await openCardMenu(tester);
    await tester.tap(find.text('分享'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制正文'));
    await tester.pumpAndSettle();
    expect(copied, body);
  });

  testWidgets('block menu can add a local keyword', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final filters = KeywordFilters();
    addTearDown(filters.dispose);
    await filters.initialize();
    await pumpCard(tester, filters: filters);
    await openCardMenu(tester);
    await tester.tap(find.text('屏蔽'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加关键词'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '第二行微博');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(filters.match(post), (reason: FilterReason.keyword, value: '第二行微博'));
  });

  testWidgets('block menu can mute the post author with the local filter',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final filters = KeywordFilters();
    addTearDown(filters.dispose);
    await filters.initialize();
    await pumpCard(tester, filters: filters);
    await openCardMenu(tester);
    await tester.tap(find.text('屏蔽'));
    await tester.pumpAndSettle();
    expect(find.text('添加关键词'), findsOneWidget);
    await tester.tap(find.text('屏蔽此账号'));
    await tester.pumpAndSettle();
    expect(filters.match(post), (reason: FilterReason.account, value: '作者'));
  });

  test(
      'parses official Weibo negative feedback menus and round-trips through snapshots',
      () {
    final followingPost = WeiboPost.fromJson({
      'idstr': '5001',
      'text_raw': '全部关注里的推荐内容',
      'user': {'id': '77', 'screen_name': '博主A'},
      'mblog_menus_new': [
        {
          'type': 'mblog_menus_no_interst',
          'name': '对此条不感兴趣',
          'actionlog': {
            'act_code': 4778,
            'ext': 'unLike_type:not_interest|mid:5001',
          },
        },
      ],
    });
    expect(followingPost.negativeFeedback, isNotNull);
    expect(followingPost.negativeFeedback!.kind,
        PostNegativeFeedbackKind.throwBatch);
    expect(followingPost.negativeFeedback!.label, '对此条不感兴趣');

    final restored = postFromSnapshot(postToSnapshot(followingPost));
    expect(restored.negativeFeedback, isNotNull);
    expect(
        restored.negativeFeedback!.kind, PostNegativeFeedbackKind.throwBatch);
    expect(
      (restored.negativeFeedback!.actionlog as Map)['act_code'],
      4778,
    );

    final adPost = WeiboPost.fromJson({
      'idstr': '5002',
      'text_raw': '推广内容',
      'user': {'id': '78', 'screen_name': '广告主'},
      'mblog_menus_new': [
        {
          'type': 'mblog_menus_hide_status',
          'name': '不感兴趣',
          'actionlog': 'act_code:1234',
        },
      ],
    });
    expect(adPost.negativeFeedback?.kind, PostNegativeFeedbackKind.menuBack);
    expect(adPost.negativeFeedback?.menuKey, '1');

    final negPost = WeiboPost.fromJson({
      'idstr': '5003',
      'text_raw': '今日推荐',
      'user': {'id': '79', 'screen_name': '博主C'},
      'menus': [
        {
          'name': '今日不再出现此类内容',
          'actionlog': 'neg_log_1',
        },
      ],
    });
    expect(negPost.negativeFeedback?.kind,
        PostNegativeFeedbackKind.negativesUpdate);
  });

  testWidgets(
      'FeedList submits official not-interested feedback and removes post from timeline',
      (tester) async {
    final submitted = <(Uri, Map<String, dynamic>)>[];
    final targetPost = WeiboPost.fromJson({
      'idstr': '99001',
      'text_raw': '这条微博将要被标记为不感兴趣',
      'user': {'id': '100', 'screen_name': '关注博主'},
      'mblog_menus_new': [
        {
          'type': 'mblog_menus_no_interst',
          'name': '对此条不感兴趣',
          'actionlog': {'act_code': 4778, 'mid': '99001'},
        },
      ],
    });
    final keptPost = WeiboPost.fromJson({
      'idstr': '99002',
      'text_raw': '这条微博保留在列表里',
      'user': {'id': '101', 'screen_name': '另一个博主'},
    });

    final controller = FeedController(
      load: (_) async => FeedPage(posts: [targetPost, keptPost]),
    );
    addTearDown(controller.dispose);
    await controller.refresh();

    final api = PostActionsApi(
      getJson: (_) async => const {},
      postForm: (_, __) async => const {'ok': 1},
      desktopPostJson: (uri, json) async {
        submitted.add((uri, json));
        return const {'ok': 1};
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: PostActions(
          api: api,
          child: Scaffold(
            body: FeedList(
              controller: controller,
              storageKey: 'following',
              hasSession: true,
              onOpenSession: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('这条微博将要被标记为不感兴趣'), findsOneWidget);
    expect(find.text('这条微博保留在列表里'), findsOneWidget);

    await tester.longPress(find.text('这条微博将要被标记为不感兴趣'));
    await tester.pumpAndSettle();

    expect(find.text('不感兴趣'), findsOneWidget);
    await tester.tap(find.text('不感兴趣'));
    await tester.pumpAndSettle();

    expect(submitted, hasLength(1));
    expect(submitted.single.$1.path, '/ajax/feed/throwbatch');
    expect(
      (submitted.single.$2['actionlog'] as Map)['mid'],
      '99001',
    );
    expect(find.text('这条微博将要被标记为不感兴趣'), findsNothing);
    expect(find.text('这条微博保留在列表里'), findsOneWidget);
    expect(find.text('已反馈'), findsOneWidget);
  });

  testWidgets(
      'desktop following feed parses mblog_feed_back_menus_format 对此条不感兴趣 and handles session rejection',
      (tester) async {
    final multiOptionPost = WeiboPost.fromJson({
      'idstr': '99101',
      'text_raw': '桌面全部关注微博内容',
      'user': {'id': '102', 'screen_name': '关注博主'},
      'mblog_feed_back_menus_format': [
        {
          'type': 'mblog_menus_favorite',
          'name': '收藏',
        },
        {
          'type': 'mblog_menus_no_interst',
          'name': '今日不看此类推荐',
          'actionlog': {'act_code': 4778, 'ext': 'unLike_type:today_not_see'},
        },
        {
          'type': 'mblog_menus_no_interst',
          'name': '对此条不感兴趣',
          'actionlog': {'act_code': 4778, 'ext': 'unLike_type:not_interest|mid:99101'},
        },
      ],
    });
    expect(multiOptionPost.negativeFeedback, isNotNull);
    expect(multiOptionPost.negativeFeedback!.kind,
        PostNegativeFeedbackKind.throwBatch);
    expect(multiOptionPost.negativeFeedback!.label, '对此条不感兴趣');
    expect(
      (multiOptionPost.negativeFeedback!.actionlog as Map)['ext'],
      'unLike_type:not_interest|mid:99101',
    );

    final restored = postFromSnapshot(postToSnapshot(multiOptionPost));
    expect(restored.negativeFeedback?.label, '对此条不感兴趣');
    expect(restored.negativeFeedback?.kind, PostNegativeFeedbackKind.throwBatch);

    var failAuth = true;
    final submitted = <(Uri, Map<String, dynamic>)>[];
    final controller = FeedController(
      load: (_) async => FeedPage(posts: [restored]),
    );
    addTearDown(controller.dispose);
    await controller.refresh();

    final api = PostActionsApi(
      getJson: (_) async => const {},
      postForm: (_, __) async => const {'ok': 1},
      desktopPostJson: (uri, json) async {
        submitted.add((uri, json));
        return failAuth ? const {'ok': -100} : const {'ok': 1};
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: PostActions(
          api: api,
          child: Scaffold(
            body: FeedList(
              controller: controller,
              storageKey: 'following',
              hasSession: true,
              onOpenSession: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.longPress(find.text('桌面全部关注微博内容'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('不感兴趣'));
    await tester.pumpAndSettle();

    expect(submitted, hasLength(1));
    expect(submitted.single.$1.path, '/ajax/feed/throwbatch');
    expect(controller.posts, hasLength(1));
    expect(find.text('桌面全部关注微博内容'), findsOneWidget);

    failAuth = false;
    await tester.longPress(find.text('桌面全部关注微博内容'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('不感兴趣'));
    await tester.pumpAndSettle();

    expect(submitted, hasLength(2));
    expect(controller.posts, isEmpty);
    expect(find.text('已反馈'), findsOneWidget);
  });
}
