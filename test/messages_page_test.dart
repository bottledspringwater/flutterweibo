import 'dart:io';

import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/text/mention_links.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/messages/messages_controller.dart';
import 'package:flutterweibo/messages/message_cache.dart';

void main() {
  for (final (needsSession, allowed) in [
    (false, true),
    (true, false),
    (true, true)
  ]) {
    testWidgets(
        'notification login action requires a session error and permission ($needsSession, $allowed)',
        (tester) async {
      var logins = 0;
      var attempts = 0;
      await tester.pumpWidget(MaterialApp(
          home: MessagesPage(
        kind: MessageKind.comments,
        api: MessagesApi(
          getJson: (_) async => throw StateError('unused'),
          getDesktopJson: (_) async => throw StateError('unused'),
        ),
        onLogin: () async {
          logins++;
        },
        sessionGeneration: () => 0,
        allowRelogin: allowed,
        verifyIdentity: () async {
          attempts++;
          throw FeedException('Read failed', needsSession: needsSession);
        },
      )));
      await tester.pumpAndSettle();
      final login = find.text('Sign in to Weibo');
      expect(login, needsSession && allowed ? findsOneWidget : findsNothing);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(logins, 0);
    });
  }

  for (final kind in MessageKind.values) {
    testWidgets('${kind.name} loads the next page on scroll', (tester) async {
      final pages = <String>[];
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: MessagesPage(
          kind: kind,
          onLogin: () async {},
          sessionGeneration: () => 0,
          api: MessagesApi(
            getDesktopJson: (_) async => throw StateError('unused'),
            getJson: (uri) async {
              final page = uri.queryParameters['page']!;
              pages.add(page);
              return {
                'ok': 1,
                'data': {
                  'maxPage': 2,
                  'data': [
                    for (var i = 0; i < (page == '1' ? 14 : 1); i++)
                      {
                        'id': '$page$i',
                        'text': '消息 $page-$i',
                        'created_at': 'Sat Jan 20 12:00:00 +0000 2024',
                        'user': {'id': '5', 'screen_name': '读者'},
                      },
                  ],
                },
              };
            },
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(pages, ['1']);
      final firstAvatar = tester.getRect(find.byType(CircleAvatar).first);
      final firstAuthor = tester.getRect(find.text('读者').first);
      expect(firstAvatar.top, lessThanOrEqualTo(firstAuthor.top));
      expect(firstAvatar.bottom, greaterThan(firstAuthor.center.dy));
      expect(find.text('Sat Jan 20 12:00:00 +0000 2024'), findsNothing);
      expect(find.textContaining(RegExp(r'^2024-01-\d{2} \d{2}:\d{2}$')),
          findsWidgets);
      await tester.drag(find.byType(ListView), const Offset(0, -4000));
      await tester.pumpAndSettle();
      expect(pages, ['1', '2']);
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text('消息 2-0'), findsOneWidget);
      expect(pages, ['1', '2']);
    });
  }

  testWidgets('embedded notifications use the host banner and render the feed',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        appBar: AppBar(title: const Text('消息')),
        body: MessagesPage(
          kind: MessageKind.comments,
          embedded: true,
          onLogin: () async {},
          sessionGeneration: () => 0,
          api: MessagesApi(
            getDesktopJson: (_) async => throw StateError('unused'),
            getJson: (_) async => {
              'ok': 1,
              'data': [
                {
                  'id': '1',
                  'text': '测试评论',
                  'user': {'id': '5', 'screen_name': '读者'},
                },
              ],
            },
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byTooltip('收到的评论'), findsOneWidget);
    expect(find.text('测试评论'), findsOneWidget);
  });

  testWidgets('received interaction renders and retry uses the failed page',
      (tester) async {
    final pages = <String>[];
    var fail = true;
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: MessagesPage(
            kind: MessageKind.comments,
            onLogin: () async {},
            sessionGeneration: () => 0,
            api: MessagesApi(
                getJson: (_) async => throw StateError('unused'),
                getDesktopJson: (uri) async {
                  if (uri.path == '/ajax/statuses/config')
                    return {'ok': 1, 'data': '123'};
                  final page =
                      uri.queryParameters['max_id'] == null ? '1' : '2';
                  pages.add(page);
                  if (page == '2' && fail) throw Exception('offline');
                  return {
                    'ok': 1,
                    'data': {
                      'next_cursor': page == '1' ? 'next' : 0,
                      'comments': [
                        {
                          'id': page,
                          'text': '收到的评论${page}',
                          'user': {'id': '5', 'screen_name': '读者'},
                        }
                      ]
                    }
                  };
                }))));
    await tester.pumpAndSettle();
    expect(find.text('收到的评论1'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -160));
    await tester.pumpAndSettle();
    expect(find.text('收到的评论1'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -160));
    await tester.pumpAndSettle();
    expect(pages, ['1', '2']);
    fail = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('收到的评论2'), findsOneWidget);
    expect(pages, ['1', '2', '2']);
  });
  test('reset rejects late response from previous session', () async {
    final pending = Completer<MessagePage>();
    final controller = MessagesController(load: (_, __) => pending.future);
    final request = controller.refresh();
    controller.reset();
    pending.complete(const MessagePage(
        [MessageEntry(id: '1', author: 'old', text: 'private')],
        sourceIds: ['1'], hasMore: false));
    await request;
    expect(controller.items, isEmpty);
    expect(controller.loading, false);
    controller.dispose();
  });
  test('old request cannot clear the new session response', () async {
    final old = Completer<MessagePage>();
    var calls = 0;
    final controller = MessagesController(load: (_, __) {
      if (calls++ == 0) return old.future;
      return Future.value(const MessagePage(
          [MessageEntry(id: 'new', author: 'new', text: 'new')],
          sourceIds: ['new'], hasMore: false));
    });
    final first = controller.refresh();
    controller.reset();
    await controller.refresh();
    old.completeError(StateError('session changed'));
    await first;
    expect(controller.items.single.id, 'new');
    expect(controller.error, isNull);
    controller.dispose();
  });

  test('likes without a disk snapshot survive an empty refresh', () async {
    var calls = 0;
    final controller = MessagesController(
      retainOnRefresh: true,
      load: (_, __) async => calls++ == 0
          ? const MessagePage(
              [MessageEntry(id: '1', author: '读者', text: '赞了你的微博')],
              sourceIds: ['1'], hasMore: false)
          : const MessagePage([], sourceIds: [], hasMore: false),
    );
    await controller.open();
    await controller.refresh();
    expect(controller.items.single.id, '1');
    controller.reset();
    expect(controller.items, isEmpty);
    controller.dispose();
  });

  test('repeated source pages stop without confusing filtered empty pages',
      () async {
    final controller = MessagesController(
        load: (_, __) async =>
            const MessagePage([], sourceIds: ['mention'], hasMore: true));
    await controller.refresh();
    expect(controller.hasMore, true);
    await controller.more();
    expect(controller.hasMore, false);
    controller.dispose();
  });

  group('visibleNotificationBody', () {
    test('strips matching 回复@<replyAuthor>: prefix and returns trimOffset', () {
      const entry = MessageEntry(
        id: '1:1',
        author: '断网的土豆君',
        text: '回复@仛仛-YUMEHANABI:没事哒 @小王 https://example.org',
        reply: '能在这个暖冬有豆陪伴真开心',
        replyAuthor: '仛仛-YUMEHANABI',
      );
      final trimmed = visibleNotificationBody(entry);
      expect(trimmed.text, '没事哒 @小王 https://example.org');
      expect(trimmed.trimOffset, '回复@仛仛-YUMEHANABI:'.length);

      const fullWidthColon = MessageEntry(
        id: '2:1',
        author: '绿恶魔魔魔midorii',
        text: '回复 @酒井喵酱 ： 喵酱[兔兔]',
        reply: '老婆',
        replyAuthor: '酒井喵酱',
      );
      final trimmedFull = visibleNotificationBody(fullWidthColon);
      expect(trimmedFull.text, '喵酱[兔兔]');
      expect(trimmedFull.trimOffset, '回复 @酒井喵酱 ： '.length);
    });

    test('keeps prefix when reply is empty, author mismatches, or text-only',
        () {
      const noReply = MessageEntry(
        id: '3:1',
        author: 'A',
        text: '回复@B:你好',
        replyAuthor: 'B',
      );
      expect(
          visibleNotificationBody(noReply), (text: '回复@B:你好', trimOffset: 0));

      const mismatch = MessageEntry(
        id: '4:1',
        author: 'A',
        text: '回复@Other:你好',
        reply: '原评论',
        replyAuthor: 'B',
      );
      expect(visibleNotificationBody(mismatch),
          (text: '回复@Other:你好', trimOffset: 0));

      const textOnlyPrefix = MessageEntry(
        id: '5:1',
        author: 'A',
        text: '回复@B:',
        reply: '原评论',
        replyAuthor: 'B',
      );
      expect(visibleNotificationBody(textOnlyPrefix),
          (text: '回复@B:', trimOffset: 0));
    });

    test('strips pure prefix when reply carries images', () {
      const imageReply = MessageEntry(
        id: '6:1',
        author: 'A',
        text: '回复@B:',
        reply: '原评论',
        replyAuthor: 'B',
        images: [
          PostImage(
            thumbnailUrl: 'https://wx1.sinaimg.cn/thumb/a.jpg',
            fullUrl: 'https://wx1.sinaimg.cn/large/a.jpg',
          ),
        ],
      );
      expect(visibleNotificationBody(imageReply), (text: '', trimOffset: 5));
    });
  });

  testWidgets(
      'comment reply moves parent comment into gray context card and removes redundant prefixes',
      (tester) async {
    final openedMentions = <String>[];
    final openedUrls = <Uri>[];
    final parentComment = List.filled(20, '能在这个暖冬有豆陪伴真开心').join(' ');
    const originalPost = '首先祝我们最可爱的仛栗鼠三周年快乐呀，上周也是难得的两天都见面了。';
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (_, child) => MentionLinkScope(
        onOpen: (target) => openedMentions.add('${target.name}:${target.uid}'),
        child: PostEmbedScope(
          onOpenWeb: (_, uri) => openedUrls.add(uri),
          child: child!,
        ),
      ),
      home: MessagesPage(
        kind: MessageKind.comments,
        embedded: true,
        onLogin: () async {},
        sessionGeneration: () => 0,
        api: MessagesApi(
          getDesktopJson: (_) async => throw StateError('unused'),
          getJson: (_) async => {
            'ok': 1,
            'data': {
              'maxPage': 1,
              'data': [
                {
                  'idstr': '1001',
                  'text':
                      '回复@仛仛-YUMEHANABI:没事哒 <a href="/u/555">@朋友</a> https://example.org/docs',
                  'created_at': 'Sat Jan 20 12:00:00 +0000 2024',
                  'user': {'idstr': '10', 'screen_name': '断网的土豆君'},
                  'reply_comment': {
                    'idstr': '999',
                    'text': parentComment,
                    'user': {'idstr': '20', 'screen_name': '仛仛-YUMEHANABI'},
                  },
                  'status': {
                    'idstr': '888',
                    'text': originalPost,
                    'user': {'idstr': '10', 'screen_name': '断网的土豆君'},
                  },
                },
              ],
            },
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('回复@仛仛-YUMEHANABI:'), findsNothing);
    expect(find.textContaining('回复：'), findsNothing);

    final contextCard =
        find.byKey(const ValueKey('notification-context-card-1001:10'));
    expect(contextCard, findsOneWidget);

    final quotedEmoji = tester.widget<EmojiText>(
      find.descendant(
        of: contextCard,
        matching: find.byWidgetPredicate(
            (w) => w is EmojiText && w.text.startsWith('仛仛-YUMEHANABI：')),
      ),
    );
    expect(quotedEmoji.maxLines, 3);

    expect(find.textContaining(originalPost), findsNothing);

    final bodyEmoji = tester.widget<EmojiText>(
      find.byWidgetPredicate(
          (w) => w is EmojiText && w.text.startsWith('没事哒 ')),
    );
    expect(bodyEmoji.mentionOffset, -'回复@仛仛-YUMEHANABI:'.length);
    expect(bodyEmoji.linkOffset, -'回复@仛仛-YUMEHANABI:'.length);
  });

  testWidgets(
      'liked comment renders inside gray context card without 回复 prefix and handles reply without post',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: MessagesPage(
        kind: MessageKind.likes,
        onLogin: () async {},
        sessionGeneration: () => 0,
        api: MessagesApi(
          getDesktopJson: (_) async => throw StateError('unused'),
          getJson: (_) async => {
            'ok': 1,
            'data': {
              'maxPage': 1,
              'data': [
                {
                  'idstr': '2001',
                  'user': {'idstr': '11', 'screen_name': '点赞者'},
                  'comment': {
                    'idstr': '3001',
                    'text': '被赞的评论正文',
                    'status': {
                      'idstr': '4001',
                      'text': '原博内容',
                      'user': {'idstr': '12', 'screen_name': '博主'},
                    },
                  },
                },
              ],
            },
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final likeCard =
        find.byKey(const ValueKey('notification-context-card-2001:11'));
    expect(likeCard, findsOneWidget);
    expect(
      find.descendant(of: likeCard, matching: find.text('被赞的评论正文')),
      findsOneWidget,
    );
    expect(find.textContaining('回复：'), findsNothing);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: MessagesPage(
        kind: MessageKind.comments,
        onLogin: () async {},
        sessionGeneration: () => 0,
        api: MessagesApi(
          getDesktopJson: (_) async => throw StateError('unused'),
          getJson: (_) async => {
            'ok': 1,
            'data': {
              'maxPage': 1,
              'data': [
                {
                  'idstr': '5001',
                  'text': '回复@原主:新评论内容',
                  'user': {'idstr': '15', 'screen_name': '路人'},
                  'reply_comment': {
                    'idstr': '5000',
                    'text': '原主评论内容',
                    'user': {'idstr': '16', 'screen_name': '原主'},
                  },
                },
              ],
            },
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final replyOnlyCard =
        find.byKey(const ValueKey('notification-context-card-5001:15'));
    expect(replyOnlyCard, findsOneWidget);
    expect(
      find.descendant(of: replyOnlyCard, matching: find.text('原主：原主评论内容')),
      findsOneWidget,
    );
    expect(find.text('新评论内容'), findsOneWidget);
    expect(find.textContaining('回复@原主:'), findsNothing);
  });

  testWidgets(
      'top-level comment on main post renders original post inside gray context card',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: MessagesPage(
        kind: MessageKind.comments,
        embedded: true,
        onLogin: () async {},
        sessionGeneration: () => 0,
        api: MessagesApi(
          getDesktopJson: (_) async => throw StateError('unused'),
          getJson: (_) async => {
            'ok': 1,
            'data': {
              'maxPage': 1,
              'data': [
                {
                  'idstr': '6001',
                  'text': '直接评论主帖的内容',
                  'user': {'idstr': '21', 'screen_name': '路人甲'},
                  'status': {
                    'idstr': '6002',
                    'text': '主帖正文内容',
                    'user': {'idstr': '22', 'screen_name': '作者'},
                  },
                },
              ],
            },
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final postCard =
        find.byKey(const ValueKey('notification-context-card-6001:21'));
    expect(postCard, findsOneWidget);
    final postEmoji = tester.widget<EmojiText>(
      find.descendant(
        of: postCard,
        matching: find
            .byWidgetPredicate((w) => w is EmojiText && w.text == '作者：主帖正文内容'),
      ),
    );
    expect(postEmoji.maxLines, 3);
    expect(find.text('直接评论主帖的内容'), findsOneWidget);
  });

  testWidgets(
      'MessagesPage auto-refreshes when revisited after staleness window or unread increase',
      (tester) async {
    var fetchCount = 0;
    var items = [
      {
        'idstr': '1',
        'text': '初始通知',
        'user': {'idstr': '11', 'screen_name': '发件人'},
      },
    ];
    final api = MessagesApi(
      getDesktopJson: (_) async => throw StateError('unused'),
      getJson: (_) async {
        fetchCount++;
        return {
          'ok': 1,
          'data': {'maxPage': 1, 'data': items},
        };
      },
    );

    Widget buildHost({required bool visible, int unreadCount = 0}) =>
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: TickerMode(
            enabled: visible,
            child: MessagesPage(
              kind: MessageKind.comments,
              embedded: true,
              unreadCount: unreadCount,
              onLogin: () async {},
              sessionGeneration: () => 0,
              api: api,
            ),
          ),
        );

    await tester.pumpWidget(buildHost(visible: true));
    await tester.pumpAndSettle();
    expect(fetchCount, 1);
    expect(find.text('初始通知'), findsOneWidget);

    // Returning within 90s does not duplicate-fetch.
    await tester.pumpWidget(buildHost(visible: false));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpWidget(buildHost(visible: true));
    await tester.pumpAndSettle();
    expect(fetchCount, 1);

    // Returning after >= 5min triggers silent background sync.
    await tester.pumpWidget(buildHost(visible: false));
    await tester.pump(const Duration(seconds: 305));
    items = [
      {
        'idstr': '2',
        'text': '重回页面新通知',
        'user': {'idstr': '12', 'screen_name': '新发件人'},
      },
      ...items,
    ];
    await tester.pumpWidget(buildHost(visible: true));
    await tester.pumpAndSettle();
    expect(fetchCount, 2);
    expect(find.text('重回页面新通知'), findsOneWidget);

    // Unread count increase while visible syncs immediately even < 90s later.
    await tester.pump(const Duration(seconds: 5));
    items = [
      {
        'idstr': '3',
        'text': '未读角标新通知',
        'user': {'idstr': '13', 'screen_name': '第三人'},
      },
      ...items,
    ];
    await tester.pumpWidget(buildHost(visible: true, unreadCount: 1));
    await tester.pumpAndSettle();
    expect(fetchCount, 3);
    expect(find.text('未读角标新通知'), findsOneWidget);

    // Clearing unread resets baseline so a later 0 -> 1 triggers again.
    await tester.pumpWidget(buildHost(visible: true, unreadCount: 0));
    await tester.pump();
    expect(fetchCount, 3);
    await tester.pumpWidget(buildHost(visible: true, unreadCount: 1));
    await tester.pumpAndSettle();
    expect(fetchCount, 4);
  });

  testWidgets(
      'MessagesPage retries on revisit after failed silent initial sync',
      (tester) async {
    await tester.runAsync(() async {
      final tempDir = await Directory.systemTemp.createTemp('msg-retry-cache-');
      addTearDown(() => tempDir.delete(recursive: true));
      final cache = MessageCache(directory: () async => tempDir);
      await cache
          .notifications('1', MessageKind.reposts, MentionCategory.posts)
          .write([
        const MessageEntry(id: 'c1', author: '缓存作者', text: '缓存转发通知'),
      ]);

      var failNext = true;
      var fetchCount = 0;
      final api = MessagesApi(
        getDesktopJson: (_) async => throw StateError('unused'),
        getJson: (_) async {
          fetchCount++;
          if (failNext) throw FeedException('Network glitch');
          return {
            'ok': 1,
            'data': {
              'maxPage': 1,
              'data': [
                {
                  'idstr': 'm2',
                  'text': '恢复后最新转发',
                  'user': {'idstr': '20', 'screen_name': '在线作者'},
                },
              ],
            },
          };
        },
      );

      Widget buildHost({required bool visible}) => MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: const [Locale('zh'), Locale('en')],
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: TickerMode(
              enabled: visible,
              child: MessagesPage(
                kind: MessageKind.reposts,
                mentionsOnly: true,
                embedded: true,
                cache: cache,
                cacheUid: '1',
                onLogin: () async {},
                sessionGeneration: () => 0,
                api: api,
              ),
            ),
          );

      Future<void> pumpUntil(bool Function() done) async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (!done() && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(buildHost(visible: true));
      await pumpUntil(() =>
          fetchCount >= 1 &&
          find.text('缓存转发通知').evaluate().isNotEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty);
      final fetchesBeforeRevisit = fetchCount;
      expect(fetchesBeforeRevisit, greaterThanOrEqualTo(1));
      expect(find.text('缓存转发通知'), findsOneWidget);
      expect(find.text('恢复后最新转发'), findsNothing);

      failNext = false;
      await tester.pumpWidget(buildHost(visible: false));
      await tester.pump();
      await tester.pumpWidget(buildHost(visible: true));
      await pumpUntil(() =>
          fetchCount > fetchesBeforeRevisit &&
          find.text('恢复后最新转发').evaluate().isNotEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty);
      expect(fetchCount, greaterThan(fetchesBeforeRevisit));
      expect(find.text('恢复后最新转发'), findsOneWidget);
    });
  });
}
