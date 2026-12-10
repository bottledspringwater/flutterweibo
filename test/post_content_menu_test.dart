import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_actions_settings.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/feed/feed_data.dart';

void main() {
  Future<void> mount(WidgetTester tester, List<String> writes,
      {String owner = '7',
      int visibility = 0,
      bool pinned = false,
      bool initialPinned = false,
      bool rejectPin = false,
      String? detailText,
      Future<void> Function()? beforeConfig,
      String language = 'zh'}) async {
    final status = <String, dynamic>{
      'idstr': '123',
      'user': {'idstr': '7', 'screen_name': '作者'},
      'text_raw': '原文',
      'visible': {'type': visibility},
      if (pinned) 'isTop': true,
      'pic_ids': []
    };
    late final PostActionsApi actions;
    actions = PostActionsApi(
      guardedDesktopPost: (uri, fields, check) {
        check();
        return actions.desktopPostForm!(uri, fields);
      },
      getJson: (uri) async {
        if (uri.path == '/api/config') {
          await beforeConfig?.call();
          return {
            'ok': 1,
            'data': {'uid': owner, 'login': true, 'st': 'synthetic'}
          };
        }
        return {'ok': 1, 'data': status};
      },
      postForm: (uri, fields) async {
        writes.add(uri.path);
        return {'ok': 1};
      },
      desktopGetJson: (uri) async => uri.path == '/ajax/statuses/config'
          ? {'ok': 1, 'data': owner}
          : uri.path == '/ajax/statuses/mymblog'
              ? {
                  'ok': 1,
                  'data': {
                    'list': [
                      {...status, 'isTop': status['isTop'] ?? initialPinned}
                    ]
                  }
                }
              : uri.path == '/ajax/statuses/show'
                  ? status
                  : {'ok': 1, 'status': status},
      desktopPostForm: (uri, fields) async {
        writes.add(uri.path);
        if (uri.path.endsWith('/setTopStatus') ||
            uri.path.endsWith('/cancelTopStatus')) {
          if (rejectPin) return {'ok': 0, 'msg': '权限不足'};
          status['isTop'] = uri.path.endsWith('/setTopStatus');
          return {'ok': 1, 'result': 1};
        } else if (uri.path == '/ajax/statuses/modifyVisible') {
          final code = int.parse(fields['visible']!);
          status['visible'] = {'type': code == 2 ? 6 : code};
        } else {
          status['text_raw'] = fields['content'];
        }
        return {'ok': 1};
      },
    );
    final api = PostDetailApi(
        getJson: (uri) async => uri.path == '/statuses/show'
            ? {
                'ok': 1,
                'data': {
                  ...status,
                  if (detailText != null) 'text_raw': detailText
                }
              }
            : {
                'ok': 1,
                'data': {
                  'data': [
                    {
                      'id': '456',
                      'user': {'id': '8', 'screen_name': '评论者'},
                      'text': '评论正文',
                      'liked': false,
                      'like_count': 2
                    }
                  ],
                  'max_id': 0
                }
              });
    await tester.pumpWidget(PostActions(
        api: actions,
        child: MaterialApp(
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale(language),
          home: Builder(
              builder: (context) => Scaffold(
                  body: TextButton(
                      onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                              builder: (_) => PostDetailPage(
                                  initial: WeiboPost.fromJson({
                                    ...status,
                                    if (initialPinned) 'isTop': true
                                  }),
                                  api: api))),
                      child: const Text('打开')))),
        )));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'own public post can pin and unpin from overflow with verified label',
      (tester) async {
    final writes = <String>[];
    await mount(tester, writes);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('置顶'), findsOneWidget);
    await tester.tap(find.text('置顶'));
    await tester.pumpAndSettle();
    expect(writes, ['/ajax/statuses/setTopStatus']);
    expect(find.text('已置顶'), findsOneWidget);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('取消置顶'), findsOneWidget);
    expect(find.text('可见范围'), findsNothing);
    await tester.tap(find.text('取消置顶'));
    await tester.pumpAndSettle();
    expect(writes,
        ['/ajax/statuses/setTopStatus', '/ajax/statuses/cancelTopStatus']);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('可见范围'), findsOneWidget);
  });
  for (final action in ['置顶', '编辑微博', '可见范围', '删除微博']) {
    testWidgets('$action shows progress while the remote preflight is pending',
        (tester) async {
      final writes = <String>[];
      final pending = Completer<void>();
      var configs = 0;
      await mount(tester, writes, beforeConfig: () async {
        if (++configs > 1) {
          await pending.future;
          throw const FeedException('稍后再试');
        }
      });
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      final menu = find.byType(BottomSheet);
      expect(menu, findsOneWidget);
      final deleteLabel =
          find.descendant(of: menu, matching: find.text('删除微博'));
      expect(tester.widget<Text>(deleteLabel).style?.color,
          Theme.of(tester.element(deleteLabel)).colorScheme.error);
      await tester.tap(find.text(action));
      if (action == '删除微博') {
        await tester.pumpAndSettle();
        expect(find.text('删除后无法恢复。'), findsOneWidget);
        final confirm = find.widgetWithText(FilledButton, '删除微博');
        final button = tester.widget<FilledButton>(confirm);
        expect(button.style!.backgroundColor!.resolve({}),
            Theme.of(tester.element(confirm)).colorScheme.error);
        await tester.tap(confirm);
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final progress = find.descendant(
        of: find.byType(AppBar),
        matching: find.bySemanticsLabel('处理中…'),
      );
      expect(progress, findsOneWidget);
      expect(writes, isEmpty);
      pending.complete();
      await tester.pumpAndSettle();
      expect(progress, findsNothing);
      expect(find.text('稍后再试'), findsOneWidget);
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      expect(find.text(action), findsOneWidget);
    });
  }

  testWidgets('pin rejected by server does not flip menu state',
      (tester) async {
    final writes = <String>[];
    await mount(tester, writes, rejectPin: true);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('置顶'));
    await tester.pumpAndSettle();
    expect(find.text('权限不足'), findsOneWidget);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('取消置顶'), findsNothing);
    expect(find.text('置顶'), findsOneWidget);
  });

  testWidgets('pin only changes metadata and preserves an expanded detail body',
      (tester) async {
    final writes = <String>[];
    const full = '完整正文，比置顶接口返回的摘要更长';
    await mount(tester, writes, detailText: full);
    expect(find.text(full), findsOneWidget);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('置顶'));
    await tester.pumpAndSettle();
    expect(find.text(full), findsOneWidget);
    expect(writes, ['/ajax/statuses/setTopStatus']);
  });
  testWidgets('pin menu respects ownership, scope, fallback and English',
      (tester) async {
    final writes = <String>[];
    await mount(tester, writes, owner: '8');
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('置顶'), findsNothing);
    expect(find.text('取消置顶'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await mount(tester, writes, visibility: 1);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('置顶'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await mount(tester, writes, initialPinned: true, language: 'en');
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    expect(find.text('Unpin'), findsOneWidget);
  });

  testWidgets(
      'own post overflow supports edit and confirmed delete, not other posts',
      (tester) async {
    final writes = <String>[];
    await mount(tester, writes, owner: '8');
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('编辑微博'), findsNothing);
    expect(find.text('删除微博'), findsNothing);
    expect(find.text('可见范围'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await mount(tester, writes);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除微博'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除微博'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除微博').last);
    await tester.pumpAndSettle();
    expect(writes, ['/profile/delMyblog']);
    expect(find.text('打开'), findsOneWidget);
  });
  testWidgets('edit opens prefilled composer and saves via modify',
      (tester) async {
    final writes = <String>[];
    await mount(tester, writes);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑微博'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '原文'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '修改后');
    await tester.pump();
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pumpAndSettle();
    expect(writes, ['/ajax/statuses/modify']);
    expect(find.text('修改后'), findsOneWidget);
  });
  testWidgets(
      'audience change requires confirmation and updates its actual label',
      (tester) async {
    final writes = <String>[];
    await mount(tester, writes);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('可见范围'));
    await tester.pumpAndSettle();
    final picker = find.byType(BottomSheet);
    expect(picker, findsOneWidget);
    final current = find.descendant(of: picker, matching: find.text('公开'));
    final selection = find.ancestor(
        of: current,
        matching: find.byWidgetPredicate((widget) =>
            widget is Semantics && widget.properties.selected == true));
    expect(selection, findsOneWidget);
    await tester.tap(current);
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    await tester.tap(find.text('好友圈'));
    await tester.pumpAndSettle();
    expect(find.text('改为好友圈？'), findsOneWidget);
    expect(writes, isEmpty);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('可见范围'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('好友圈'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('修改'));
    await tester.pumpAndSettle();
    expect(writes, ['/ajax/statuses/modifyVisible']);
    expect(find.text('仅好友圈可见'), findsOneWidget);
    expect(find.text('原文'), findsOneWidget);
  });
  testWidgets(
      'making a restricted post public warns about existing interactions',
      (tester) async {
    final writes = <String>[];
    await mount(tester, writes, visibility: 10);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('可见范围'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('公开'));
    await tester.pumpAndSettle();
    expect(find.text('微博及其评论、点赞等互动将公开。'), findsOneWidget);
    expect(writes, isEmpty);
  });
  testWidgets('restricted pinned posts do not offer a misleading change picker',
      (tester) async {
    final writes = <String>[];
    await mount(tester, writes, pinned: true);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('可见范围'), findsNothing);
    expect(find.text('改为好友圈？'), findsNothing);
    expect(writes, isEmpty);
  });
  testWidgets(
      'missing detail pin metadata still respects the pinned profile row',
      (tester) async {
    final writes = <String>[];
    await mount(tester, writes, initialPinned: true);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('可见范围'), findsNothing);
    expect(writes, isEmpty);
  });
  testWidgets(
      'comment menu likes the comment rather than the post and toggles unlike',
      (tester) async {
    final writes = <String>[];
    await mount(tester, writes);
    await tester.ensureVisible(find.byTooltip('评论操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('评论操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('点赞').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('评论操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消赞'));
    await tester.pumpAndSettle();
    expect(writes, ['/api/likes/update', '/api/likes/destroy']);
  });
  testWidgets('thread sheet likes only the selected reply and can undo it',
      (tester) async {
    final writes = <(String, String?, String?)>[];
    await tester.pumpWidget(PostActions(
      api: PostActionsApi(
        getJson: (_) async => {
          'ok': 1,
          'data': {'login': true, 'uid': '7', 'st': 'token'}
        },
        postForm: (uri, fields) async {
          writes.add((uri.path, fields['id'], fields['type']));
          return {'ok': 1};
        },
      ),
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: PostDetailPage(
          initial: const WeiboPost(id: '123', author: '原帖作者', text: '原帖'),
          focusParentCommentId: '456',
          focusCommentId: '789',
          api: PostDetailApi(
              getJson: (_) async => {
                    'ok': 1,
                    'data': [
                      {
                        'idstr': '789',
                        'text': '回复正文',
                        'liked': false,
                        'user': {'idstr': '8', 'screen_name': '回复者'},
                      },
                    ],
                  }),
          focusParent:
              const DetailEntry(id: '456', text: '主评论正文', author: '作者'),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final replyMenu = find.byKey(const ValueKey('comment-menu-789'));
    final sheet = find.byType(BottomSheet);
    for (final label in ['点赞', '取消赞']) {
      await tester.tap(replyMenu);
      await tester.pumpAndSettle();
      expect(sheet, findsOneWidget);
      await tester.tap(find.descendant(of: sheet, matching: find.text(label)));
      await tester.pumpAndSettle();
    }
    expect(writes, [
      ('/api/likes/update', '789', 'comment'),
      ('/api/likes/destroy', '789', 'comment'),
    ]);
  });

  testWidgets(
      'refresh replaces a successful local comment like with server state',
      (tester) async {
    final writes = <String>[];
    await mount(tester, writes);
    await tester.ensureVisible(find.byTooltip('评论操作'));
    await tester.tap(find.byTooltip('评论操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('点赞').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('评论操作'));
    await tester.pumpAndSettle();
    expect(find.text('取消赞'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester
        .widget<RefreshIndicator>(find.bySubtype<RefreshIndicator>())
        .onRefresh();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('评论操作'));
    await tester.tap(find.byTooltip('评论操作'));
    await tester.pumpAndSettle();
    expect(find.text('取消赞'), findsNothing);
    expect(find.text('点赞').last, findsOneWidget);
  });

  testWidgets('post detail and comment menus copy full text to clipboard',
      (tester) async {
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    const fullPostText = '这是一段需要复制的完整微博正文\n包含第二行内容';
    final writes = <String>[];
    await mount(tester, writes, detailText: fullPostText);

    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制全文'));
    await tester.pumpAndSettle();
    expect(copied, [fullPostText]);
    expect(find.text('已复制'), findsOneWidget);

    await tester.ensureVisible(find.byTooltip('评论操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('评论操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制全文'));
    await tester.pumpAndSettle();
    expect(copied, [fullPostText, '评论正文']);
  });

  testWidgets('sub-comment menu copies full text to clipboard', (tester) async {
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.pumpWidget(PostActions(
      api: PostActionsApi(
        getJson: (_) async => {
          'ok': 1,
          'data': {'login': true, 'uid': '7', 'st': 'token'}
        },
        postForm: (_, __) async => {'ok': 1},
      ),
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: PostDetailPage(
          initial: const WeiboPost(id: '123', author: '原帖作者', text: '原帖'),
          focusParentCommentId: '456',
          focusCommentId: '789',
          api: PostDetailApi(
              getJson: (_) async => {
                    'ok': 1,
                    'data': [
                      {
                        'idstr': '789',
                        'text': '子评论完整正文',
                        'liked': false,
                        'user': {'idstr': '8', 'screen_name': '回复者'},
                      },
                    ],
                  }),
          focusParent:
              const DetailEntry(id: '456', text: '主评论正文', author: '作者'),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('comment-menu-789')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(BottomSheet), matching: find.text('复制全文')));
    await tester.pumpAndSettle();
    expect(copied, ['子评论完整正文']);
  });

  testWidgets(
      'comment row accidental tap prompt enables reply-button-only mode and hides body tap reply',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await FeedActionsSettings.load();
    addTearDown(() async {
      FlutterSecureStorage.setMockInitialValues({});
      await FeedActionsSettings.load();
    });

    await tester.pumpWidget(PostActions(
      api: PostActionsApi(
        getJson: (_) async => {
          'ok': 1,
          'data': {'login': true, 'uid': '7', 'st': 'token'},
        },
        postForm: (_, __) async => {'ok': 1},
      ),
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: PostDetailPage(
          initial: const WeiboPost(id: '123', author: '原帖作者', text: '原帖'),
          focusParentCommentId: '456',
          focusCommentId: '789',
          api: PostDetailApi(
            getJson: (_) async => {
              'ok': 1,
              'data': [
                {
                  'idstr': '789',
                  'text': '子评论测试正文',
                  'liked': false,
                  'user': {'idstr': '8', 'screen_name': '回复者'},
                },
              ],
            },
          ),
          focusParent:
              const DetailEntry(id: '456', text: '主评论测试正文', author: '作者'),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Tapping main comment body opens composer and quick empty exit offers prompt.
    await tester.tap(find.text('主评论测试正文'));
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(AppBar), matching: find.byIcon(Icons.close)));
    await tester.pumpAndSettle();
    const prompt = '只是浏览评论吗？可开启“仅点回复按钮才回复评论”';
    expect(find.text(prompt), findsOneWidget);

    await tester.tap(find.text('开启'));
    await tester.pumpAndSettle();
    expect(FeedActionsSettings.commentReplyButtonOnly.value, isTrue);

    // Body taps no longer open composer for either main comment or sub-comment.
    await tester.tap(find.text('主评论测试正文'));
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsNothing);
    await tester.tap(find.text('子评论测试正文'));
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsNothing);

    // Explicit 回复 buttons still open composer.
    final replyButtons = find.widgetWithText(TextButton, '回复');
    expect(replyButtons, findsNWidgets(2));
    await tester.tap(replyButtons.first);
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(AppBar), matching: find.byIcon(Icons.close)));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
