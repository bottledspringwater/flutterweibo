import 'dart:io';
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/emoji/emoji_catalog_store.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/messages/chat_remote_api.dart';
import 'package:flutterweibo/messages/message_cache.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/copy.dart';

void main() {
  for (final (silent, manual) in [
    (true, false),
    (false, true),
    (false, false)
  ]) {
    testWidgets(
        'WebIM restores DM details with silent renewal $silent and manual success $manual',
        (tester) async {
      var reads = 0, renewals = 0, verified = false;
      final renewal = Completer<bool>();
      final reverify = Completer<void>();
      var attempts = 0;
      final api = ChatApi(
          uid: '1',
          sendText: (_, __) async {},
          getJson: (uri) async => {
                'ok': 1,
                'data': {
                  'msgs': uri.queryParameters.containsKey('max_id')
                      ? []
                      : [
                          {'id': '501', 'sender_id': '2', 'text': 'Hello'}
                        ]
                }
              });
      final remote = ChatRemoteApi(
          uid: '1',
          post: (_, __) async => {},
          get: (_, __) async {
            reads++;
            if (!verified)
              throw const FeedException('expired', needsSession: true);
            return {'direct_messages': []};
          });
      await tester.pumpWidget(MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates
          ],
          home: ChatThread(
              api: api,
              remote: remote,
              chat: const (
                id: '2',
                group: false,
                request: false,
                title: 'Alice',
                preview: '',
                unread: 0,
                avatar: null,
                ext: null
              ),
              onRenewWebIm: () {
                renewals++;
                return renewal.future;
              },
              onOpenSession: () async => fail('mobile login must stay intact'),
              onReverifyWebIm: () async {
                attempts++;
                await reverify.future;
                verified = manual;
              })));
      await tester.pumpAndSettle();
      final banner = find.byKey(const Key('chat-webim-session-banner'));
      expect(banner, findsNothing);
      expect(renewals, 1);
      verified = silent;
      renewal.complete(silent);
      await tester.pumpAndSettle();
      if (!silent) {
        expect(banner, findsOneWidget);
        final button = find.byKey(const Key('chat-webim-reverify'));
        await tester.tap(button);
        await tester.pump();
        expect(tester.widget<TextButton>(button).onPressed, isNull);
        await tester.tap(button);
        expect(attempts, 1);
        reverify.complete();
        await tester.pumpAndSettle();
      }
      expect(banner, silent || manual ? findsNothing : findsOneWidget);
      expect(verified, silent || manual);
      expect(reads, 2);
      expect(renewals, 1);
    });
  }

  testWidgets('first top pull refreshes alongside an already visible search',
      (tester) async {
    var reads = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async {
          reads++;
          return {
            'ok': 1,
            'data': {
              'maxPage': 1,
              'data': [
                {'scheme': '/message/chat?uid=2', 'title': 'Alice'},
                {'scheme': '/message/chat?gid=9', 'title': 'Flutter group'},
              ]
            }
          };
        });
    final remote = ChatRemoteApi(
        uid: '1',
        get: (_, __) async => throw StateError('No online search'),
        post: (_, __) async => throw StateError('No group creation'));
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ChatInbox(api: api, remote: remote))));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byIcon(Icons.group_add_outlined), findsNothing);
    expect(reads, 1);
    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isFalse);
    expect(reads, 2, reason: 'The first pull refreshes immediately');
    expect(find.byIcon(Icons.group_add_outlined), findsNothing);
    await tester.enterText(find.byType(TextField), 'flutter');
    await tester.pump();
    expect(find.text('Alice'), findsNothing);
    expect(find.text('Flutter group'), findsOneWidget);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(reads, 3, reason: 'Later pulls refresh normally');
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'flutter');
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('Flutter group'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(reads, 4);
  },
      variant:
          TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS}));

  testWidgets('inbox search scrolls with the list and retains its query',
      (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'maxPage': 1,
                'data': [
                  for (var i = 2; i < 42; i++)
                    {'scheme': '/message/chat?uid=$i', 'title': 'Friend $i'}
                ]
              }
            });
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ChatInbox(api: api, scroll: scroll))));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Friend');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    scroll.jumpTo(900);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing,
        reason: 'Search scrolls away with the list');
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Friend');
  });

  testWidgets('send target picker keeps search immediately usable',
      (tester) async {
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async => {'ok': 1, 'data': []});
    await tester.pumpWidget(MaterialApp(
        home:
            Scaffold(body: ChatInbox(api: api, onSelected: (_, __) async {}))));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets(
      'received file captions remain visible while placeholders stay hidden',
      (tester) async {
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'msgs': [
                  {
                    'id': '3',
                    'text': '这是文件的配文',
                    'attachment': {
                      'url':
                          'https://attachment.api.weibo.com/2/mss/msget?fid=1',
                      'filename': 'notes.pdf',
                      'extension': 'pdf'
                    }
                  },
                  {
                    'id': '4',
                    'text': '附件信息',
                    'attachment': {
                      'url':
                          'https://attachment.api.weibo.com/2/mss/msget?fid=2',
                      'filename': 'report.pdf',
                      'extension': 'pdf'
                    }
                  },
                ]
              }
            });
    await tester.pumpWidget(MaterialApp(
        home: ChatThread(api: api, chat: (
      id: '2',
      group: false,
      request: false,
      title: 'Chat',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null
    ))));
    await tester.pumpAndSettle();
    expect(find.text('这是文件的配文'), findsOneWidget);
    expect(find.text('附件信息'), findsNothing);
    expect(find.text('notes.pdf'), findsOneWidget);
  });
  testWidgets('group system notices are centered without sender or bubble',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'msgs': [
                  {
                    'id': '3',
                    'sender_id': '9',
                    'sender_screen_name': '粉丝群',
                    'type': 322,
                    'text': '恭喜藕儿2今日获得“百灵”标识'
                  },
                  {
                    'id': '4',
                    'sender_id': '8',
                    'sender_screen_name': '粉丝群',
                    'type': 321,
                    'sub_type': 0,
                    'text': '普通用户消息'
                  },
                  {'id': '5', 'type': 322, 'text': '快来第一个发言，\n争夺今日的“早鸟”标识'}
                ]
              }
            });
    await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
            data: const MediaQueryData(
                size: Size(320, 640), textScaler: TextScaler.linear(2)),
            child: SizedBox(
                width: 320,
                child: ChatThread(api: api, chat: (
                  id: '2',
                  group: true,
                  request: false,
                  title: '群聊',
                  preview: '',
                  unread: 0,
                  avatar: null,
                  ext: null
                ))))));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(ChatThread)).width, 320);
    final notice = find.text('恭喜藕儿2今日获得“百灵”标识');
    expect(
        find.ancestor(of: notice, matching: find.byType(Card)), findsNothing);
    final text = tester.widget<Text>(notice);
    expect(text.textAlign, TextAlign.center);
    expect(text.maxLines, 4);
    expect(text.softWrap, isTrue);
    expect(text.overflow, TextOverflow.ellipsis);
    expect(find.text('快来第一个发言， 争夺今日的“早鸟”标识'), findsOneWidget);
    expect(find.text('粉丝群'), findsOneWidget);
    expect(find.ancestor(of: find.text('普通用户消息'), matching: find.byType(Card)),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final previewState in ['rejected', 'error', 'loading']) {
    testWidgets('shared post opens natively while preview is $previewState',
        (tester) async {
      final pendingPreview = Completer<Map<String, dynamic>>();
      const chat = (
        id: '2',
        group: true,
        request: false,
        title: '群聊',
        preview: '',
        unread: 0,
        avatar: null,
        ext: null
      );
      var reads = 0;
      final api = ChatApi(
          uid: '1',
          sendText: (_, __) async {},
          getJson: (uri) async {
            if (uri.path == '/statuses/show') {
              reads++;
              if (reads == 1) {
                if (previewState == 'loading') return pendingPreview.future;
                if (previewState == 'error')
                  throw const FeedException('Preview unavailable');
                return {'ok': 0, 'msg': 'Preview unavailable'};
              }
              return {
                'ok': 1,
                'data': {
                  'idstr': '5369543569444693',
                  'user': {'idstr': '7', 'screen_name': 'YUZU_lite'},
                  'text_raw': '应用内微博正文'
                }
              };
            }
            if (uri.path == '/api/groupchat/list')
              return {
                'ok': 1,
                'data': {
                  'msgs': [
                    {
                      'id': '3',
                      'text':
                          '<a href="https://m.weibo.cn/detail/5369543569444693">分享@YUZU_lite的一条微博</a>'
                    }
                  ]
                }
              };
            return {
              'ok': 1,
              'data': {'data': [], 'max_id': 0}
            };
          });
      await tester.pumpWidget(MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: ChatThread(api: api, chat: chat)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('分享@YUZU_lite的一条微博'));
      await tester.pumpAndSettle();
      expect(find.byType(PostDetailPage), findsOneWidget);
      expect(find.text('应用内微博正文'), findsOneWidget);
      if (!pendingPreview.isCompleted) pendingPreview.complete({'ok': 0});
      await tester.pumpAndSettle();
    });
  }
  testWidgets(
      'chat image bubbles open the shared viewer and deleted images stay hidden',
      (tester) async {
    const chat = (
      id: '2',
      group: true,
      request: false,
      title: '群聊',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null
    );
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'msgs': [
                  {
                    'id': '3',
                    'sender_id': '2',
                    'text': '附件信息',
                    'attachment': {
                      'original_image': {
                        'url': 'https://example.com/visible.png'
                      }
                    }
                  },
                  {
                    'id': '4',
                    'sender_id': '2',
                    'deleted': true,
                    'attachment': {
                      'original_image': {
                        'url': 'https://example.com/deleted.png'
                      }
                    }
                  }
                ]
              }
            });
    await tester
        .pumpWidget(MaterialApp(home: ChatThread(api: api, chat: chat)));
    await tester.pumpAndSettle();
    expect(find.text('附件信息'), findsNothing);
    expect(
        find.byKey(
            const ValueKey('chat-image-https://example.com/visible.png')),
        findsOneWidget);
    expect(
        find.byKey(
            const ValueKey('chat-image-https://example.com/deleted.png')),
        findsNothing);
    await tester.tap(find
        .byKey(const ValueKey('chat-image-https://example.com/visible.png')));
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsOneWidget);
  });

  testWidgets('shared Weibo links load one preview for duplicate posts',
      (tester) async {
    const chat = (
      id: '2',
      group: false,
      request: false,
      title: '私信',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null
    );
    var reads = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (uri) async {
          if (uri.path == '/statuses/show') {
            reads++;
            expect(uri.queryParameters['id'], '720000001');
            return {
              'ok': 1,
              'data': {
                'idstr': '720000001',
                'text': 'Shared post preview',
                'user': {'screen_name': 'Post author'}
              }
            };
          }
          return {
            'ok': 1,
            'data': {
              'msgs': [
                {'id': '3', 'text': 'http://weibo.com/12/1a0001'},
                {'id': '4', 'text': 'https://m.weibo.cn/detail/720000001'},
              ]
            }
          };
        });
    await tester
        .pumpWidget(MaterialApp(home: ChatThread(api: api, chat: chat)));
    await tester.pumpAndSettle();
    expect(find.text('Shared post preview'), findsNWidgets(2));
    expect(find.text('Post author'), findsNWidgets(2));
    expect(reads, 1);
    expect(
        tester
            .widget<TextButton>(
                find.widgetWithText(TextButton, 'Shared post preview').first)
            .onPressed,
        isNotNull);
  });

  testWidgets('private chat displays a tappable web link with its address',
      (tester) async {
    const ChatConversation chat = (
      id: '2',
      group: false,
      request: false,
      title: '私信',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null,
    );
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (_) async => {
        'ok': 1,
        'data': {
          'msgs': [
            {'id': '3', 'text': '<a href="https://t.cn/example">分享文章</a>'},
          ],
        },
      },
    );
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ChatThread(api: api, chat: chat)));
    await tester.pumpAndSettle();
    final link = find.widgetWithText(TextButton, '分享文章');
    expect(tester.widget<TextButton>(link).onPressed, isNotNull);
    expect(
        find.descendant(of: link, matching: find.text('https://t.cn/example')),
        findsOneWidget);
  });

  testWidgets('chat inserts and sends a recently used Weibo emoji',
      (tester) async {
    final store = EmojiCatalogStore(
        supportDirectory: () async => throw const FileSystemException());
    addTearDown(store.dispose);
    await tester.runAsync(() => store.recordUse('[微笑]'));
    final sent = <String>[];
    final api = ChatApi(
      uid: '1',
      getJson: (_) async => {
        'ok': 1,
        'data': {'msgs': []}
      },
      sendText: (_, text) async => sent.add(text),
    );
    const ChatConversation chat = (
      id: '2',
      group: false,
      request: false,
      title: '私信',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null,
    );
    await tester.pumpWidget(EmojiScope(
      store: store,
      child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: ChatThread(api: api, chat: chat)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('微博表情'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('[微笑]'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('发送消息'));
    await tester.pumpAndSettle();
    expect(sent, ['[微笑]']);
  });

  testWidgets('group thread puts member avatars beside received bubbles only',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (_) async => {
        'ok': 1,
        'data': {
          'msgs': [
            {
              'id': '3',
              'sender_id': '2',
              'sender_screen_name': '小林',
              'text': List.filled(35, '这是一条群聊消息').join()
            },
            {'id': '4', 'sender_id': '1', 'text': '我的消息'},
            {'id': '5', 'sender_id': '5', 'type': 322, 'text': '群通知'},
          ],
        },
      },
    );
    const chat = (
      id: '9',
      group: true,
      request: false,
      title: '群聊',
      preview: '',
      unread: 0,
      avatar: null as String?,
      ext: null as String?,
    );
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ChatThread(api: api, chat: chat)));
    await tester.pumpAndSettle();
    final avatar = find.byType(CircleAvatar);
    expect(avatar, findsOneWidget);
    expect(
        find.descendant(
            of: avatar, matching: find.byIcon(Icons.person_outline)),
        findsOneWidget);
    expect(tester.getRect(avatar).right,
        lessThan(tester.getRect(find.text('小林')).left));
    expect(tester.takeException(), isNull);
  });

  for (final scenario in [
    (
      name: 'drops disconnected history',
      first: 101,
      last: 120,
      legacy: false,
      latest: 181,
      oldest: 181
    ),
    (
      name: 'repairs a legacy gap',
      first: 181,
      last: 200,
      legacy: true,
      latest: 186,
      oldest: 186
    ),
    (
      name: 'keeps overlapping history',
      first: 141,
      last: 200,
      legacy: false,
      latest: 182,
      oldest: 141
    ),
  ]) {
    testWidgets('opening a group chat ${scenario.name}', (tester) async {
      const ChatConversation chat = (
        id: '9',
        group: true,
        request: false,
        title: 'Group',
        preview: '',
        unread: 0,
        avatar: null,
        ext: null,
      );
      List<String> ids(int first, int last) =>
          [for (var i = last; i >= first; i--) '$i'];
      final requests = <String?>[];
      final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (uri) async {
          expect(uri.path, '/api/groupchat/list');
          final boundary = uri.queryParameters['max_mid'];
          requests.add(boundary);
          final start =
              boundary == null ? scenario.latest : scenario.oldest - 20;
          return {
            'ok': 1,
            'data': {
              'msgs': [
                if (boundary == null || boundary == '${scenario.oldest}')
                  for (var i = start; i < start + 20; i++)
                    {'id': '$i', 'sender_id': '2', 'text': 'Message $i'},
              ]
            }
          };
        },
      );
      await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('chat-continuity-');
        addTearDown(() {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        });
        final cache = MessageCache(directory: () async => dir);
        final snapshot = cache.thread('1', chat);
        await snapshot.write([
          for (final id in [
            ...ids(scenario.first, scenario.last),
            if (scenario.legacy) ...ids(101, 120),
          ])
            chatMessageFromCache({
              'id': id,
              'text': 'Message $id',
              'sender': 'A',
              'mine': false,
              'showAvatar': true,
            }),
        ], contiguous: !scenario.legacy);
        final seeded = await snapshot.readState();
        expect(seeded.contiguous, !scenario.legacy);
        expect(seeded.items.map((item) => item.id), [
          ...ids(scenario.first, scenario.last),
          if (scenario.legacy) ...ids(101, 120),
        ]);

        await tester.pumpWidget(
            MaterialApp(home: ChatThread(api: api, chat: chat, cache: cache)));

        Future<void> checkWindow(int oldest) async {
          final newest = scenario.latest + 19;
          for (var attempt = 0; attempt < 50; attempt++) {
            await Future<void>.delayed(const Duration(milliseconds: 15));
            await tester.pump();
            final state = await snapshot.readState();
            if (state.items.firstOrNull?.id == '$newest' &&
                state.items.lastOrNull?.id == '$oldest') {
              expect(state.contiguous, isTrue);
              expect(state.items.map((item) => item.id), ids(oldest, newest));
              await tester.pump();
              return;
            }
          }
          fail('Expected cached window $oldest..$newest, requests $requests');
        }

        await checkWindow(scenario.oldest);
        expect(requests, [null]);
        if (scenario.oldest == scenario.latest) {
          final list = find.byKey(const PageStorageKey('chat-thread-messages'));
          for (var i = 0; i < 10 && requests.length == 1; i++) {
            await tester.drag(list, const Offset(0, 450));
            await tester.pump();
            await Future<void>.delayed(const Duration(milliseconds: 15));
          }
          await checkWindow(scenario.oldest - 20);
          expect(requests[1], '${scenario.oldest}');
        }
        await tester.pumpWidget(const SizedBox());
      });
    });
  }

  testWidgets('thread searches message text and can load earlier matches',
      (tester) async {
    final requests = <String?>[];
    const chat = (
      id: '9',
      group: true,
      request: false,
      title: '项目群',
      preview: '',
      unread: 0,
      avatar: null as String?,
      ext: null as String?,
    );
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (uri) async {
        final boundary = uri.queryParameters['max_mid'];
        requests.add(boundary);
        return {
          'ok': 1,
          'data': {
            'msgs': [
              if (boundary == null) ...[
                {'id': '20', 'text': 'Flutter 讨论'},
                {'id': '21', 'text': '另一条消息'},
              ] else
                {'id': '19', 'text': '早一点的 Flutter 记录'},
            ]
          },
        };
      },
    );
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: ChatThread(api: api, chat: chat),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '未发送草稿');
    await tester.tap(find.byTooltip('搜索聊天记录'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'flutter');
    await tester.pumpAndSettle();
    expect(find.text('Flutter 讨论'), findsOneWidget);
    expect(find.text('另一条消息'), findsNothing);
    expect(find.text('早一点的 Flutter 记录'), findsOneWidget);
    expect(requests, [null, '20', '19']);
    await tester.tap(find.byTooltip('关闭搜索'));
    await tester.pumpAndSettle();
    expect(find.text('另一条消息'), findsOneWidget);
    expect(find.text('未发送草稿'), findsOneWidget);
  });

  testWidgets('search stays finite and clearing it restores inbox pagination',
      (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final pages = <String?>[];
    var searches = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (uri) async {
          final page = uri.queryParameters['page'];
          pages.add(page);
          return {
            'ok': 1,
            'data': {
              'maxPage': 2,
              'data': [
                if (page == '1')
                  for (var i = 0; i < 30; i++)
                    {
                      'scheme': '/message/chat?uid=${i + 2}',
                      'title': 'Alpha $i'
                    }
                else
                  {'scheme': '/message/chat?uid=99', 'title': 'Later chat'},
              ],
            },
          };
        });
    final remote = ChatRemoteApi(
        uid: '1',
        get: (path, params) async {
          expect(path, '/webim/2/direct_messages/messageboxsearch.json');
          expect(params['key'], 'alpha');
          searches++;
          return {
            'contacts': {
              'contact_result_list': [
                for (var i = 0; i < 20; i++)
                  {'uid': '${100 + i}', 'nickname': 'Alpha online $i'},
              ]
            },
            'groups': {'group_result_list': [], 'group_member_result_list': []}
          };
        },
        post: (_, __) async => throw StateError('No writes'));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ChatInbox(
                api: api,
                remote: remote,
                scroll: scroll,
                onSelected: (_, __) async {}))));
    await tester.pumpAndSettle();
    expect(pages, ['1']);
    await tester.enterText(find.byType(TextField), 'alpha');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.drag(find.byType(ListView), const Offset(0, -6000));
    await tester.pumpAndSettle();
    expect(find.text('Alpha online 19'), findsOneWidget);
    expect(searches, 1);
    expect(pages, ['1'],
        reason: 'Scrolling search results must not fetch more chats');
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -6000));
    await tester.pumpAndSettle();
    expect(pages, ['1', '2']);
    expect(find.text('Later chat'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('failed inbox search waits for retry without loading chat pages',
      (tester) async {
    var pages = 0;
    var searches = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async {
          pages++;
          return {
            'ok': 1,
            'data': {
              'maxPage': 1,
              'data': [],
            },
          };
        });
    final remote = ChatRemoteApi(
        uid: '1',
        get: (_, params) async {
          expect(params['key'], 'alpha');
          searches++;
          if (searches == 1) throw StateError('Search unavailable');
          return {
            'contacts': {
              'contact_result_list': [
                {'uid': '2', 'nickname': 'Alpha recovered'},
              ]
            },
            'groups': {'group_result_list': [], 'group_member_result_list': []}
          };
        },
        post: (_, __) async => throw StateError('No writes'));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ChatInbox(
                api: api, remote: remote, onSelected: (_, __) async {}))));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'alpha');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    expect(find.byIcon(Icons.refresh), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(searches, 1);
    expect(pages, 1);
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(searches, 2);
    expect(pages, 1);
    expect(find.text('Alpha recovered'), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('inbox search finds older groups and opens the matching chat',
      (tester) async {
    final history = <Uri>[];
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (uri) async {
        if (uri.path == '/api/groupchat/list') {
          history.add(uri);
          return {
            'ok': 1,
            'data': {'msgs': []}
          };
        }
        final page = uri.queryParameters['page'];
        return {
          'ok': 1,
          'data': {
            'maxPage': 2,
            'data': [
              if (page == '1')
                {'scheme': '/message/chat?uid=2', 'title': '小林'}
              else
                {'scheme': '/message/chat?gid=9', 'title': 'Flutter 项目群'},
            ],
          },
        };
      },
    );
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(body: ChatInbox(api: api)),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    final search = find.byType(TextField);
    await tester.enterText(search, 'flutter');
    await tester.pumpAndSettle();
    expect(find.text('小林'), findsNothing);
    expect(find.text('Flutter 项目群'), findsOneWidget);
    await tester.tap(find.text('Flutter 项目群'));
    await tester.pumpAndSettle();
    expect(history.single.queryParameters['gid'], '9');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    expect(find.text('小林'), findsOneWidget);
  });

  testWidgets('inbox mixes chats and opens stranger messages separately',
      (tester) async {
    final paths = <String>[];
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (uri) async {
        paths.add(uri.path);
        return {
          'ok': 1,
          'data': uri.path == '/message/msglist'
              ? [
                  {'scheme': '/message/chat?gid=2', 'title': '项目群'},
                  {'scheme': '/message/chat?uid=2', 'title': '小林'},
                  {
                    'scheme': '/message/chat?uid=3&unfollowing=1',
                    'title': '陌生账号'
                  },
                ]
              : [
                  {'scheme': '/message/chat?uid=3', 'title': '陌生账号'},
                ],
        };
      },
    );
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(body: ChatInbox(api: api))));
    await tester.pumpAndSettle();

    final entry = find.text('陌生人私信');
    expect(find.byType(SegmentedButton<ChatFolder>), findsNothing);
    expect(tester.getTopLeft(find.text('项目群')).dy,
        lessThan(tester.getTopLeft(entry).dy));
    expect(find.text('小林'), findsOneWidget);
    expect(find.text('陌生账号'), findsNothing);
    expect(paths, ['/message/msglist', '/message/msglist']);

    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('陌生账号'), findsOneWidget);
    expect(paths, [
      '/message/msglist',
      '/message/msglist',
      '/message/notelist',
      '/message/notelist'
    ]);
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '不存在');
    await tester.pumpAndSettle();
    expect(find.text('陌生账号'), findsNothing);
    await tester.enterText(find.byType(TextField), '陌生');
    await tester.pumpAndSettle();
    expect(find.text('陌生账号'), findsOneWidget);
    expect(paths, [
      '/message/msglist',
      '/message/msglist',
      '/message/notelist',
      '/message/notelist'
    ]);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('项目群'), findsOneWidget);
  });

  for (final direct in [true, false]) {
    testWidgets(
        'deduplicates cached group previews with ${direct ? "a direct post" : "two short links"}',
        (tester) async {
      await tester.runAsync(() async {
        const ChatConversation chat = (
          id: '90',
          group: true,
          request: false,
          title: '分享群',
          preview: '',
          unread: 0,
          avatar: null,
          ext: null,
        );

        final dir = await Directory.systemTemp.createTemp('chat-links-');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });
        final cache = MessageCache(directory: () async => dir);
        final urls = direct
            ? ['https://t.cn/A6dup1', 'https://weibo.com/12/5101234567890123']
            : ['https://t.cn/A6dupA', 'https://t.cn/A6dupB'];
        await cache.thread('1', chat).write([
          chatMessageFromCache({
            'id': '11',
            'sender': '群友甲',
            'text': '分享',
            'mine': false,
            'showAvatar': true,
            'links': [
              for (final url in urls) {'url': url, 'title': '网页链接'}
            ],
          }),
        ], contiguous: true);
        final api = ChatApi(
            uid: '1',
            sendText: (_, __) async {},
            getJson: (uri) async {
              if (uri.path == '/statuses/show' ||
                  uri.path == '/statuses/show.json') {
                return {
                  'ok': 1,
                  'data': {
                    'idstr': '5101234567890123',
                    'user': {'idstr': '12', 'screen_name': '原博主'},
                    'text': '展开后的正文'
                  }
                };
              }
              return {
                'ok': 1,
                'data': {'msgs': []}
              };
            });
        await tester.pumpWidget(MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: const [Locale('zh'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: PostEmbedScope(
              onOpenWeb: (_, __) {},
              resolveShortLink: (_) async =>
                  Uri.parse('https://m.weibo.cn/detail/5101234567890123'),
              child: ChatThread(api: api, chat: chat, cache: cache),
            )));
        for (var attempt = 0;
            attempt < 50 &&
                (find.text('原博主').evaluate().isEmpty ||
                    find
                        .byType(CircularProgressIndicator)
                        .evaluate()
                        .isNotEmpty);
            attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 15));
          await tester.pump();
        }
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump();
        expect(find.text('原博主'), findsOneWidget);
        expect(find.text('展开后的正文'), findsOneWidget);
        expect(find.byIcon(Icons.link), findsNothing);
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
      });
    });
  }

  for (final lazy in [false, true]) {
    testWidgets(
        lazy
            ? 'expands fx lazily into one group post card'
            : 'merges personal page text and status into one group post card',
        (tester) async {
      const page = 'http://weibo.com/p/1000001616779081_Ryb7NhquO';
      const fx =
          'https://mapp.api.weibo.cn/fx/ba242b24e86a65e16f1e16033b041ce1.html';
      const chat = (
        id: '90',
        group: true,
        request: false,
        title: '分享群',
        preview: '',
        unread: 0,
        avatar: null,
        ext: null
      );
      final status = {
        'idstr': '5381459194153430',
        'user': {'idstr': '1616779081', 'screen_name': 'LD__DL'},
        'text': '微博正文',
      };
      final expanded = <Uri>[];
      final api = ChatApi(
          uid: '1',
          sendText: (_, __) async {},
          getJson: (uri) async {
            if (uri.path == '/api/groupchat/list') {
              return {
                'ok': 1,
                'data': {
                  'msgs': [
                    {
                      'id': '11',
                      'sender_id': '2',
                      'sender_screen_name': '群友甲',
                      'text': lazy ? fx : '分享微博 $page',
                      if (!lazy)
                        'url_objects': [
                          {'url_long': page, 'title': '网页链接', 'status': status}
                        ],
                    }
                  ]
                }
              };
            }
            if (uri.path.startsWith('/statuses/show'))
              return {'ok': 1, 'data': status};
            return {'ok': 1, 'data': <String, dynamic>{}};
          });
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: PostEmbedScope(
            onOpenWeb: (_, __) {},
            resolveShortLink: (uri) async {
              expanded.add(uri);
              return Uri.parse('https://m.weibo.cn/status/5381459194153430');
            },
            child: ChatThread(api: api, chat: chat)),
      ));
      await tester.pumpAndSettle();
      expect(expanded, [if (lazy) Uri.parse(fx)]);
      expect(find.text('LD__DL'), findsOneWidget);
      expect(find.text('微博正文'), findsOneWidget);
      expect(find.textContaining('网页链接'), findsNothing);
      expect(find.textContaining(page), findsNothing);
      expect(find.byIcon(Icons.link), findsNothing);
    });
  }

  testWidgets(
      'expands t.cn links lazily via PostEmbedScope into native post cards and routes web links via onOpenWeb',
      (tester) async {
    const ChatConversation chat = (
      id: '90',
      group: true,
      request: false,
      title: '分享群',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null,
    );
    final opened = <Uri>[];
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (uri) async {
        if (uri.path == '/api/groupchat/list') {
          return {
            'ok': 1,
            'data': {
              'msgs': [
                {
                  'id': '11',
                  'sender_id': '2',
                  'sender_screen_name': '群友甲',
                  'text': 'https://t.cn/post1',
                },
                {
                  'id': '12',
                  'sender_id': '3',
                  'sender_screen_name': '群友乙',
                  'text': '网页链接 https://example.org/group-note',
                },
              ],
            },
          };
        }
        if (uri.path == '/statuses/show' || uri.path == '/statuses/show.json') {
          return {
            'ok': 1,
            'data': {
              'idstr': '5101234567890123',
              'user': {'idstr': '12', 'screen_name': '原博主'},
              'text': '展开后的正文',
            },
          };
        }
        return {'ok': 1, 'data': <String, dynamic>{}};
      },
    );

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: PostEmbedScope(
        onOpenWeb: (_, uri) => opened.add(uri),
        resolveShortLink: (uri) async => uri.path == '/post1'
            ? Uri.parse('https://weibo.com/12/5101234567890123')
            : null,
        child: ChatThread(api: api, chat: chat),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('原博主'), findsOneWidget);
    expect(find.text('展开后的正文'), findsOneWidget);

    await tester.tap(find.text('https://example.org/group-note'));
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse('https://example.org/group-note')]);
  });

  testWidgets(
      'enriches stripped group card messages from WebIM message details',
      (tester) async {
    const ChatConversation groupChat = (
      id: '90',
      group: true,
      request: false,
      title: '分享群',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null,
    );
    final opened = <Uri>[];
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (_) async => {
        'ok': 1,
        'data': {
          'msgs': [
            {
              'id': '501',
              'type': 11,
              'sender_id': '2',
              'sender_screen_name': '群友',
              'text': '此消息类型暂不支持显示',
            },
          ],
        },
      },
    );
    final remote = ChatRemoteApi(
      uid: '1',
      get: (path, args) async {
        if (path == '/webim/groupchat/query_message.json') {
          return {
            'messages': [
              {
                'mid': '501',
                'content': '分享内容',
                'url_objects': [
                  {
                    'info': {
                      'url_long': 'https://example.org/from-webim',
                      'title': '群内分享卡片',
                    },
                  },
                ],
              },
            ],
          };
        }
        return {};
      },
      post: (_, __) async => {'result': true},
    );

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: PostEmbedScope(
        onOpenWeb: (_, uri) => opened.add(uri),
        child: ChatThread(api: api, chat: groupChat, remote: remote),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('群内分享卡片'), findsOneWidget);
    expect(find.text('https://example.org/from-webim'), findsOneWidget);
    expect(find.text('此消息类型暂不支持显示'), findsNothing);

    await tester.tap(find.text('群内分享卡片'));
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse('https://example.org/from-webim')]);
  });

  testWidgets(
      'ChatInbox immediately clears visible unread badges on markReadRevision and persists zeroed counts',
      (tester) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('chat-mark-read-');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final cache = MessageCache(directory: () async => dir);
      final snapshot = cache.conversations('1', false);
      var msgReads = 0;
      final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async {
          msgReads++;
          return {
            'ok': 1,
            'data': {
              'maxPage': 1,
              'data': [
                {
                  'scheme': '/message/chat?uid=2',
                  'title': 'Alice',
                  'text': 'hi',
                  'unread': 4,
                },
                {
                  'scheme': '/message/chat?gid=9',
                  'title': 'Group',
                  'text': 'yo',
                  'unread': 2,
                },
              ],
            },
          };
        },
      );

      Widget host(int markRev, int syncRev) => MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: const [Locale('zh'), Locale('en')],
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: Scaffold(
              body: ChatInbox(
                api: api,
                cache: cache,
                markReadRevision: markRev,
                syncRevision: syncRev,
              ),
            ),
          );

      await tester.pumpWidget(host(0, 0));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await tester.pump();
      expect(find.byType(Badge), findsNWidgets(2));
      expect(find.text('4'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);

      await tester.pumpWidget(host(1, 0));
      await tester.pump();
      expect(find.byType(Badge), findsNothing);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final saved = await snapshot.read();
      expect(saved.every((chat) => chat.unread == 0), isTrue);

      final beforeSyncReads = msgReads;
      await tester.pumpWidget(host(1, 1));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await tester.pump();
      expect(msgReads, greaterThan(beforeSyncReads));
    });
  });

  group('chat bubble timestamps', () {
    testWidgets(
        'DM and group chat show relative XX前 within 7 days and real time beyond 7 days below bubbles',
        (tester) async {
      final fixedNow = DateTime(2026, 12, 10, 15, 0);
      final recentSec =
          DateTime(2026, 12, 10, 14, 42).millisecondsSinceEpoch ~/ 1000;
      final sixDaysAgoSec =
          DateTime(2026, 12, 4, 9, 15).millisecondsSinceEpoch ~/ 1000;
      final oldSameYearSec =
          DateTime(2026, 12, 1, 8, 5).millisecondsSinceEpoch ~/ 1000;
      final oldPrevYearSec =
          DateTime(2025, 11, 20, 21, 30).millisecondsSinceEpoch ~/ 1000;

      await withClock(Clock.fixed(fixedNow), () async {
        // 1. Direct message (私信)
        const dmChat = (
          id: '2',
          group: false,
          request: false,
          title: '私信好友',
          preview: '',
          unread: 0,
          avatar: null,
          ext: null,
        );
        final dmApi = ChatApi(
          uid: '1',
          sendText: (_, __) async {},
          getJson: (_) async => {
            'ok': 1,
            'data': {
              'msgs': [
                {
                  'id': '104',
                  'sender_id': '1',
                  'text': '我刚发的消息',
                  'time': recentSec,
                },
                {
                  'id': '103',
                  'sender_id': '2',
                  'text': '六天前的私信',
                  'time': sixDaysAgoSec,
                },
                {
                  'id': '102',
                  'sender_id': '2',
                  'text': '两周前的私信',
                  'time': oldSameYearSec,
                },
                {
                  'id': '101',
                  'sender_id': '1',
                  'text': '去年的私信',
                  'time': oldPrevYearSec,
                },
              ],
            },
          },
        );
        await tester.pumpWidget(MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: ChatThread(
            key: const ValueKey('dm-thread'),
            api: dmApi,
            chat: dmChat,
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('chat-time-104')), findsOneWidget);
        expect(find.text('18分钟前'), findsOneWidget);
        expect(find.text('6天前'), findsOneWidget);
        expect(find.text('12-01 08:05'), findsOneWidget);
        expect(find.text('2025-11-20 21:30'), findsOneWidget);

        // Timestamps are placed below their respective bubbles and keep bubble alignment.
        final myBubble =
            find.ancestor(of: find.text('我刚发的消息'), matching: find.byType(Card));
        final myTime = find.byKey(const ValueKey('chat-time-104'));
        expect(
          tester.getTopLeft(myTime).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(myBubble).dy - 1),
        );
        final peerBubble =
            find.ancestor(of: find.text('两周前的私信'), matching: find.byType(Card));
        final peerTime = find.byKey(const ValueKey('chat-time-102'));
        expect(
          tester.getTopLeft(myTime).dx,
          greaterThan(tester.getTopLeft(peerTime).dx),
        );
        expect(
          tester.getTopLeft(peerTime).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(peerBubble).dy - 1),
        );

        // 2. Group chat (群聊)
        const groupChat = (
          id: '90',
          group: true,
          request: false,
          title: '技术交流群',
          preview: '',
          unread: 0,
          avatar: null,
          ext: null,
        );
        final groupApi = ChatApi(
          uid: '1',
          sendText: (_, __) async {},
          getJson: (_) async => {
            'ok': 1,
            'data': {
              'msgs': [
                {
                  'id': '201',
                  'type': 322,
                  'text': '小明加入了群聊',
                  'time': recentSec,
                },
                {
                  'id': '202',
                  'sender_id': '2',
                  'sender_screen_name': '群友甲',
                  'text': '几天前的群消息',
                  'time': sixDaysAgoSec,
                },
                {
                  'id': '203',
                  'sender_id': '1',
                  'text': '一周外的群消息',
                  'time': oldSameYearSec,
                },
              ],
            },
          },
        );
        await tester.pumpWidget(MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: ChatThread(
            key: const ValueKey('group-thread'),
            api: groupApi,
            chat: groupChat,
          ),
        ));
        await tester.pumpAndSettle();

        // System notice should not render a bubble timestamp.
        expect(find.text('小明加入了群聊'), findsOneWidget);
        expect(find.byKey(const ValueKey('chat-time-201')), findsNothing);

        final memberBubble = find.ancestor(
            of: find.text('几天前的群消息'), matching: find.byType(Card));
        final memberTime = find.byKey(const ValueKey('chat-time-202'));
        expect(tester.widget<Text>(memberTime).data, '6天前');
        expect(
          tester.getTopLeft(memberTime).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(memberBubble).dy - 1),
        );

        final ownGroupTime = find.byKey(const ValueKey('chat-time-203'));
        expect(tester.widget<Text>(ownGroupTime).data, '12-01 08:05');
      });
    });
  });

  testWidgets('does not duplicate identical readError and sendError in ChatThread',
      (tester) async {
    Object sendFailure = const FeedException(Copy.weiboRateLimitedTryAgainLater);
    final api = ChatApi(
      uid: '1',
      getJson: (_) async =>
          throw const FeedException(Copy.weiboRateLimitedTryAgainLater),
      sendText: (_, __) async => throw sendFailure,
    );
    const chat = (
      id: '2',
      group: false,
      request: false,
      title: 'Alice',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null,
    );
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: ChatThread(api: api, chat: chat),
    ));
    await tester.pumpAndSettle();

    expect(find.text('请求过于频繁或触发微博验证，请稍后再试'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '测试');
    await tester.pump();
    await tester.tap(find.byTooltip('发送消息'));
    await tester.pumpAndSettle();

    expect(find.text('请求过于频繁或触发微博验证，请稍后再试'), findsOneWidget);

    sendFailure = const FeedException('发送失败原因不同');
    await tester.tap(find.byTooltip('发送消息'));
    await tester.pumpAndSettle();

    expect(find.text('请求过于频繁或触发微博验证，请稍后再试'), findsOneWidget);
    expect(find.text('发送失败原因不同'), findsOneWidget);
  });
}
