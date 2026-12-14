import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/keyword_filters.dart';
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
    await tester.ensureVisible(find.text('评论正文'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('评论正文'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('点赞').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('评论正文'));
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

    final replyRow = find.text('回复正文');
    final sheet = find.byType(BottomSheet);
    for (final label in ['点赞', '取消赞']) {
      await tester.tap(replyRow);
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
    await tester.ensureVisible(find.text('评论正文'));
    await tester.tap(find.text('评论正文'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('点赞').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('评论正文'));
    await tester.pumpAndSettle();
    expect(find.text('取消赞'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester
        .widget<RefreshIndicator>(find.bySubtype<RefreshIndicator>())
        .onRefresh();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('评论正文'));
    await tester.tap(find.text('评论正文'));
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

    await tester.ensureVisible(find.text('评论正文'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('评论正文'));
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

    await tester.tap(find.text('子评论完整正文'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(BottomSheet), matching: find.text('复制全文')));
    await tester.pumpAndSettle();
    expect(copied, ['子评论完整正文']);
  });

  testWidgets(
      'comment and inline sub-comment rows omit reply buttons and open comment action sheet on tap',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final filters = KeywordFilters();
    final writes = <(String, Map<String, String>)>[];
    final sheet = find.byType(BottomSheet);

    await tester.pumpWidget(PostActions(
      api: PostActionsApi(
        getJson: (_) async => {
          'ok': 1,
          'data': {'login': true, 'uid': '7', 'st': 'token'},
        },
        postForm: (uri, fields) async {
          writes.add((uri.path, fields));
          return {'ok': 1};
        },
      ),
      child: KeywordFilterScope(
        filters: filters,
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
                    'like_count': 2,
                    'user': {'idstr': '8', 'screen_name': '子回复作者'},
                  },
                ],
              },
            ),
            focusParent: const DetailEntry(
              id: '456',
              uid: '6',
              text: '主评论测试正文',
              author: '主评论作者',
              likeCount: 5,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Neither top-level comments nor sub-comments show a standalone 回复 TextButton.
    expect(find.widgetWithText(TextButton, '回复'), findsNothing);

    // Tapping top-level comment body opens quoted comment action sheet with organized actions.
    await tester.tap(find.text('主评论测试正文'));
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsNothing);
    expect(sheet, findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('主评论作者')),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('主评论测试正文')),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('回复')),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('点赞')),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('复制全文')),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('翻译')),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('查看主页')),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('屏蔽')),
        findsOneWidget);

    // Tapping 回复 from the sheet opens ActionComposer for that comment.
    await tester.tap(find.descendant(of: sheet, matching: find.text('回复')));
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);
    expect(find.widgetWithText(AppBar, '回复 主评论作者'), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(AppBar), matching: find.byIcon(Icons.close)));
    await tester.pumpAndSettle();

    // Tapping inline sub-comment body opens 评论操作 sheet and liking syncs inline ♡ count.
    await tester.tap(find.text('子评论测试正文'));
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsNothing);
    expect(sheet, findsOneWidget);
    await tester.tap(find.descendant(of: sheet, matching: find.text('点赞')));
    await tester.pumpAndSettle();
    expect(writes.single.$1, '/api/likes/update');
    expect(writes.single.$2['id'], '789');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('comment-like-789')),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
      'tapping repost row or menu button opens repost action sheet instead of detail page',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final filters = KeywordFilters();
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

    final writes = <(String, Map<String, String>)>[];
    final sheet = find.byType(BottomSheet);

    await tester.pumpWidget(PostActions(
      api: PostActionsApi(
        getJson: (_) async => {
          'ok': 1,
          'data': {'login': true, 'uid': '7', 'st': 'token'},
        },
        postForm: (uri, fields) async {
          writes.add((uri.path, fields));
          return {'ok': 1};
        },
      ),
      child: KeywordFilterScope(
        filters: filters,
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: PostDetailPage(
            initial: const WeiboPost(id: '123', author: '原帖作者', text: '原帖'),
            api: PostDetailApi(
              getJson: (uri) async {
                if (uri.path == '/statuses/show') {
                  return {
                    'ok': 1,
                    'data': {
                      'idstr': uri.queryParameters['id'],
                      'text': '详情正文',
                    },
                  };
                }
                if (uri.path == '/api/statuses/repostTimeline') {
                  return {
                    'ok': 1,
                    'data': {
                      'data': [
                        {
                          'idstr': '456',
                          'text': '转发测试正文',
                          'liked': false,
                          'user': {'idstr': '9', 'screen_name': '转发作者'},
                        },
                      ],
                      'max': 1,
                    },
                  };
                }
                return {
                  'ok': 1,
                  'data': {'data': [], 'max_id': 0},
                };
              },
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('转发 0'));
    await tester.pumpAndSettle();

    // Tapping repost body opens 转发操作 sheet, not a new PostDetailPage.
    await tester.tap(find.text('转发测试正文'));
    await tester.pumpAndSettle();
    expect(find.byType(PostDetailPage), findsOneWidget);
    expect(sheet, findsOneWidget);
    for (final label in [
      '转发操作',
      '查看微博详情',
      '转发',
      '评论',
      '点赞',
      '复制全文',
      '翻译',
      '分享',
      '查看主页',
      '屏蔽',
    ]) {
      expect(
          find.descendant(of: sheet, matching: find.text(label)), findsOneWidget);
    }

    await tester.tap(find.descendant(of: sheet, matching: find.text('复制全文')));
    await tester.pumpAndSettle();
    expect(copied, ['转发测试正文']);

    // Tapping the more_horiz menu button opens the same sheet and handles 点赞 / 转发 / 详情.
    await tester.tap(find.byKey(const ValueKey('repost-menu-456')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: sheet, matching: find.text('点赞')));
    await tester.pumpAndSettle();
    expect(writes.single.$1, '/api/attitudes/create');
    expect(writes.single.$2['id'], '456');

    await tester.tap(find.byKey(const ValueKey('repost-menu-456')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: sheet, matching: find.text('取消赞')));
    await tester.pumpAndSettle();
    expect(writes.last.$1, '/api/attitudes/destroy');

    await tester.tap(find.byKey(const ValueKey('repost-menu-456')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: sheet, matching: find.text('转发')));
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(AppBar), matching: find.byIcon(Icons.close)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('repost-menu-456')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.descendant(of: sheet, matching: find.text('查看微博详情')));
    await tester.pumpAndSettle();
    expect(tester.widget<PostDetailPage>(find.byType(PostDetailPage)).initial.id,
        '456');
    expect(find.byType(PostDetailPage, skipOffstage: false), findsNWidgets(2));
  });
}
