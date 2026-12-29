import 'dart:ui' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_links.dart';

void main() {
  const page = 'http://weibo.com/p/1000001616779081_Ryb7NhquO';
  const detail = 'https://m.weibo.cn/detail/5381459194153430';
  const fx =
      'https://mapp.api.weibo.cn/fx/ba242b24e86a65e16f1e16033b041ce1.html';
  test('personal page and nested status share one rich HTTPS card', () {
    final links = parseChatLinks('<a href="$page">网页链接</a>', {
      'url_objects': [
        {
          'url_long': page,
          'title': '网页链接',
          'status': {
            'idstr': '5381459194153430',
            'text': '正文',
            'user': {'screen_name': 'LD__DL'}
          }
        }
      ]
    });
    expect(links.single, (url: detail, title: 'LD__DL: 正文'));
    expect(sharedWeiboPostId(links.single.url), '5381459194153430');
  });

  test('fx aliases yield to status and long URLs', () {
    for (final target in [
      {
        'status': {'idstr': '5377459008832479'}
      },
      {'url_long': 'https://m.weibo.cn/detail/5377459008832479'},
    ]) {
      final links = parseChatLinks(fx, {
        'url_objects': [
          {'url_short': fx, ...target}
        ]
      });
      expect(links.single.url, 'https://m.weibo.cn/detail/5377459008832479');
    }
    for (final host in ['mapp', 'share']) {
      final bare = '$host.api.weibo.cn/fx/abcdef.html';
      expect(parseChatLinks(bare, {}).single.url, 'https://$bare');
    }
  });

  test('legacy personal-page duplicates collapse on cache read', () {
    final message = chatMessageFromCache({
      'id': '1',
      'sender': '群友',
      'text': '',
      'mine': false,
      'showAvatar': true,
      'links': [
        {'url': detail, 'title': 'LD__DL: 正文'},
        {'url': page, 'title': '网页链接'},
      ],
    });
    expect(message.links.single, (url: detail, title: 'LD__DL: 正文'));
  });

  test('deduplicates protocol-relative and cleartext short links', () {
    const post = 'weibo.com/1699432410/5101234567890125';
    final links = parseChatLinks('<a href="//t.cn/A6video">网页链接</a>', {
      'url_objects': [
        {
          'url_ori': 'http://t.cn/A6video',
          'info': {
            'url_short': 'http://t.cn/A6video',
            'url_long': 'http://$post',
          }
        },
      ],
      'page_info': {'page_url': 'https://$post'},
    });
    expect(links.single.url, 'https://$post');
  });

  test('deduplicates base62, native and mobile post destinations', () {
    const id = '5101234567890123';
    final links = parseChatLinks('https://t.cn/A6dup', {
      'url_objects': [
        {
          'url_ori': 'http://t.cn/A6dup',
          'info': {
            'url_long': 'https://weibo.com/12/P0w7ex6A3',
            'title': '网页链接',
          }
        },
      ],
      'page_info': {'scheme': 'sinaweibo://detail?mblogid=$id'},
      'attachment': {
        'card_info': {
          'url': 'https://m.weibo.cn/status/$id',
          'status': {
            'idstr': id,
            'text': '通车',
            'user': {'screen_name': '新华社'}
          }
        }
      },
    });
    expect(links.single.title, '新华社: 通车');
    expect(sharedWeiboPostId(links.single.url), id);
  });

  test('deduplicates legacy cached links and retains rich titles', () {
    final message = chatMessageFromCache({
      'id': '1',
      'sender': '群友',
      'text': '',
      'mine': false,
      'showAvatar': true,
      'links': [
        {'url': 'https://weibo.com/12/5101234567890123', 'title': '网页链接'},
        {
          'url': 'https://m.weibo.cn/detail/5101234567890123',
          'title': '新华社: 通车'
        },
      ],
    });
    expect(message.links.single.title, '新华社: 通车');
  });

  test('inline references never become cards across chat payload shapes', () {
    const topicSearch = 'https://m.weibo.cn/search?containerid=100103type%3D1';
    final links = parseChatLinks(
      '<a href="/n/Alice">@Alice</a> <a href="/k/topic">#topic#</a> '
      'https://t.cn/mention https://t.cn/topic $topicSearch '
      'https://m.weibo.cn/detail/123 https://example.org/n/Alice',
      {
        'url_struct': [
          {
            'url_short': 'https://t.cn/mention',
            'url_long': 'https://www.weibo.com/n/Alice',
          },
          {
            'url_short': 'https://t.cn/topic',
            'url_long': topicSearch,
            'url_title': '&#35;topic&#35;',
          },
          {'url_short': 'https://t.cn/unknown', 'url_title': 'A short link'},
        ],
        'url_objects': [
          {
            'url_long':
                'https://m.weibo.cn/sinaurl?u=https%3A%2F%2Fweibo.com%2Fu%2F10001',
            'title': '%40Alice',
          },
          {'url': 'https://weibo.com/u/10002', 'title': 'Profile card'},
          {
            'url': 'https://weibo.com/ttarticle/p/show?id=123',
            'title': 'Article'
          },
          {'url': 'https://weibo.com/p/100808123', 'title': 'Supertopic'},
        ],
        'page_info': {'page_url': '/k/other', 'title': '#other#'},
      },
    );
    expect(
        links.map((link) => link.url),
        unorderedEquals([
          'https://m.weibo.cn/detail/123',
          'https://example.org/n/Alice',
          'https://t.cn/unknown',
          'https://weibo.com/u/10002',
          'https://weibo.com/ttarticle/p/show?id=123',
          'https://weibo.com/p/100808123',
        ]));
  });

  test('reaction parsing and chat cache preserve counts and selection',
      () async {
    final raw = [
      {'name': '[赞]', 'count': '3', 'selected': 1},
      {'name': ' [心] ', 'count': 2, 'selected': 0},
      {'name': '哈哈', 'count': 1, 'selected': '1'},
      {'name': '[ ]', 'count': 2},
      {'name': 'doge', 'count': 0},
      {'name': '鼓掌', 'count': -2},
      42,
    ];
    final info = {'attitudes': raw};
    final parsed = parseChatReactions({'attitude_info': info});
    expect(parsed, [
      (name: '赞', count: 3, selected: true),
      (name: '心', count: 2, selected: false),
      (name: '哈哈', count: 1, selected: true),
    ]);
    expect(parseChatReactions(info), parsed);
    expect(parseChatReactions(raw), parsed);
    expect(parsed.clear, throwsUnsupportedError);
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (_) async => {
        'ok': 1,
        'data': {
          'msgs': [
            {'id': '501', 'text': '群聊', 'attitude_info': info}
          ],
        },
      },
    );
    final messages = await api.history((
      id: '90',
      group: true,
      request: false,
      title: '',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null,
    ));
    expect(messages.single.reactions, parsed);
    final cached = chatMessageToCache(messages.single);
    expect(chatMessageFromCache(cached).reactions, parsed);
    cached.remove('reactions');
    expect(chatMessageFromCache(cached).reactions, isEmpty);
  });

  test('system classification survives caching without guessing from sender',
      () async {
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'msgs': [
                  {'id': '3', 'type': 322, 'text': '群通知'},
                  {'id': '4', 'type': 321, 'sub_type': 0, 'text': '普通消息'},
                  {'id': '5', 'type': 321, 'sub_type': 1, 'text': '系统提示'},
                  {
                    'id': '6',
                    'type': 321,
                    'sub_type': 0,
                    'dm_type': 9,
                    'text': '系统事件'
                  },
                  {'id': '7', 'sender_screen_name': '粉丝群', 'text': '普通消息'}
                ]
              }
            });
    final messages = await api.history((
      id: '2',
      group: true,
      request: false,
      title: '群聊',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null
    ));
    expect(messages.map((m) => chatMessageToCache(m)['isNotice']),
        [true, false, true, true, false]);
    final cached = chatMessageToCache(messages.first);
    expect(
        chatMessageToCache(chatMessageFromCache(cached))['isNotice'], isTrue);
    for (final text in ['你撤回了一条消息', '风险提示：谨防诈骗']) {
      final legacy = chatMessageFromCache({
        ...cached,
        'isNotice': false,
        'showAvatar': true,
        'text': text,
        'links': [
          {'url': 'https://help.weibo.com/rules'}
        ],
      });
      expect(legacy.isNotice, isTrue);
      expect(legacy.showMemberAvatar, isFalse);
      expect(legacy.links, isEmpty);
    }
    cached.remove('isNotice');
    expect(
        chatMessageToCache(chatMessageFromCache(cached))['isNotice'], isFalse);
  });

  test('deleted image metadata is removed from cache reads and writes',
      () async {
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'msgs': [
                  {
                    'id': '4',
                    'deleted': true,
                    'attachment': {
                      'original_image': {
                        'url': 'https://example.com/deleted.jpg'
                      }
                    }
                  }
                ]
              }
            });
    final items = await api.history((
      id: '2',
      group: false,
      request: false,
      title: 'DM',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null
    ));
    expect(items.single.image, isNull);
    final row = chatMessageToCache(items.single)
      ..['image'] = {
        'original_image': {'url': 'https://example.com/old.jpg'}
      };
    expect(chatMessageFromCache(row).image, isNull);
    expect(chatMessageToCache(chatMessageFromCache(row))['image'], isNull);
  });

  test(
      'image attachments survive chat history/cache and old caches remain readable',
      () async {
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'msgs': [
                  {
                    'id': '4',
                    'sender_id': '1',
                    'attachment': {
                      'original_image': {
                        'url': '//example.com/private.png',
                        'width': 640,
                        'height': 480
                      },
                      'thumbnail': {'url': '//example.com/thumb.png'}
                    }
                  },
                  {'id': '3', 'text': 'older text'}
                ]
              }
            });
    final messages = await api.history((
      id: '2',
      group: false,
      request: false,
      title: 'DM',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null
    ));
    final image = messages.last.image!;
    expect(image.fullUrl, 'https://example.com/private.png');
    expect(image.thumbnailUrl, 'https://example.com/thumb.png');
    expect(messages.last.text, '');
    expect(
        chatMessageFromCache(chatMessageToCache(messages.last)).image!.fullUrl,
        image.fullUrl);
    final old = chatMessageToCache(messages.first)..remove('image');
    expect(chatMessageFromCache(old).image, isNull);
  });

  test('keeps web links and labels from private chat and offline storage',
      () async {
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
            {'id': '4', 'text': '看 https://example.org/article。'},
            {'id': '3', 'text': '<a href="javascript:alert(1)">网页链接</a>'},
            {
              'id': '2',
              'text': '网页链接',
              'url_objects': [
                {'url_short': 'https://t.cn/test', 'url_title': '分享文章'},
              ]
            },
            {'id': '1', 'text': '<a href="//t.cn/a?x=1&amp;y=2">网页链接</a>'},
          ],
        },
      },
    );
    final messages = await api.history(chat);
    expect(messages.map((message) => message.links.map((link) => link.url)), [
      ['https://t.cn/a?x=1&y=2'],
      ['https://t.cn/test'],
      [],
      ['https://example.org/article'],
    ]);
    expect(messages[1].links.single.title, '分享文章');
    final cached = chatMessageToCache(messages.first);
    expect(chatMessageFromCache(cached).links, messages.first.links);
    cached.remove('links');
    expect(chatMessageFromCache(cached).links, isEmpty);
  });

  test('reads the conversation avatar field used by the mobile inbox',
      () async {
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (_) async => {
        'ok': 1,
        'data': [
          {
            'scheme': '/message/chat?uid=2',
            'user': {'avatar_large': '//example.com/contact.jpg'},
          },
          {
            'scheme': '/message/chat?gid=3',
            'user': {'avatar_large': 'https://example.com/group.jpg'},
          },
          {
            'scheme': '/message/chat?uid=4',
            'user': {
              'avatar_large': 'invalid',
              'profile_image_url': 'https://example.com/fallback.jpg',
            },
          },
          {'scheme': '/message/chat?gid=5'},
        ],
      },
    );
    final result = await api.conversations(1);
    expect(result.items.map((item) => item.avatar), [
      'https://example.com/contact.jpg',
      'https://example.com/group.jpg',
      'https://example.com/fallback.jpg',
      null,
    ]);
  });

  test('reads group member avatars from the user map and inline sender',
      () async {
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (_) async => {
        'ok': 1,
        'data': {
          'users': {
            '2': {
              'screen_name': '小林',
              'profile_image_url': '//example.com/2.jpg'
            },
          },
          'msgs': [
            {'id': '3', 'sender_id': 2, 'text': '你好'},
            {
              'mid': '4',
              'from_user': {
                'idstr': '4',
                'screen_name': '小陈',
                'profile_image_url': 'https://example.com/4.jpg'
              },
              'text': '早上好',
            },
            {'id': '5', 'sender_id': 5, 'type': 322, 'text': '群通知'},
          ],
        },
      },
    );
    final messages = await api.history((
      id: '9',
      group: true,
      request: false,
      title: '群聊',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null,
    ));
    expect(messages.map((item) => item.senderAvatar), [
      'https://example.com/2.jpg',
      'https://example.com/4.jpg',
      null,
    ]);
    expect(messages.take(2).map((item) => item.sender), ['小林', '小陈']);
    expect(messages.map((item) => item.showMemberAvatar), [true, true, false]);
  });

  test('routes private and group history with distinct cursors', () async {
    final calls = <Uri>[];
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (uri) async {
        calls.add(uri);
        if (uri.path == '/message/msglist') {
          return {
            'ok': 1,
            'data': [
              {
                'scheme': '/message/chat?uid=2',
                'user': {'screen_name': '联系人'}
              },
              {'scheme': '/message/chat?gid=3', 'title': '群组'},
              {'scheme': 'https://example.com/message/chat?uid=4'},
            ],
          };
        }
        return {
          'ok': 1,
          'data': {
            'msgs': [
              {'id': '5', 'sender_id': '1', 'text': '测试'},
            ],
          },
        };
      },
    );
    final result = await api.conversations(1);
    expect(result.items.map((chat) => chat.title), ['联系人', '群组']);
    expect((await api.history(result.items.first, olderThan: '6')).single.mine,
        isTrue);
    expect(calls.last.path, '/api/chat/list');
    expect(calls.last.queryParameters['max_id'], '6');
    await api.history(result.items.last, olderThan: '6');
    expect(calls.last.path, '/api/groupchat/list');
    expect(calls.last.queryParameters['max_mid'], '6');
  });

  test('explicit chat sends use the matching target field', () async {
    final paths = <String>[];
    final bodies = <Map<String, String>>[];
    final api = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': true, 'st': 'fixture'}
      },
      postForm: (uri, fields) async {
        paths.add(uri.path);
        bodies.add(fields);
        return {'ok': 1};
      },
    );
    await api.sendChat('2', '私信', group: false);
    await api.sendChat('3', '群聊', group: true);
    expect(paths, ['/api/chat/send', '/api/groupchat/send']);
    expect(bodies, [
      {'uid': '2', 'content': '私信', 'st': 'fixture'},
      {'gid': '3', 'content': '群聊', 'st': 'fixture'},
    ]);
  });

  test(
      'unwrapWeiboRedirectUrl and parseChatLinks extract group cards, sinaurl, and scheme-less URLs',
      () async {
    expect(
      unwrapWeiboRedirectUrl(
          'https://m.weibo.cn/sinaurl?u=https%3A%2F%2Fweibo.com%2F12%2F5101234567890123'),
      'https://weibo.com/12/5101234567890123',
    );
    expect(
      unwrapWeiboRedirectUrl('sinaweibo://detail?mblogid=5101234567890123'),
      'https://m.weibo.cn/detail/5101234567890123',
    );
    expect(
      sharedWeiboPostId(
          'https://share.api.weibo.cn/share/123456,5101234567890123.html'),
      '5101234567890123',
    );

    const groupChat = (
      id: '90',
      group: true,
      request: false,
      title: '讨论群',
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
            {
              'id': '101',
              'type': 17,
              'sender_id': '2',
              'sender_screen_name': '群友甲',
              'text': '分享内容',
              'url_objects': [
                {
                  'info': {
                    'url_short': 'https://t.cn/A6group1',
                    'url_long': 'https://weibo.com/12/5101234567890123',
                    'title': '微博卡片',
                    'status': {
                      'idstr': '5101234567890123',
                      'user': {'screen_name': '原博主'},
                      'text': '原博内容',
                    },
                  },
                },
              ],
            },
            {
              'id': '102',
              'type': 0,
              'sender_id': '3',
              'sender_screen_name': '群友乙',
              'text': '看看 m.weibo.cn/detail/5101234567890124，很有用',
            },
          ],
        },
      },
    );
    final messages = await api.history(groupChat);
    expect(messages, hasLength(2));
    expect(messages.first.isNotice, isFalse);
    expect(messages.first.showMemberAvatar, isTrue);
    expect(messages.first.links.single.url,
        'https://weibo.com/12/5101234567890123');
    expect(messages.last.links.single.url,
        'https://m.weibo.cn/detail/5101234567890124');
  });

  test(
      'parseChatMessageTime parses RFC, ISO/slash, Unix sec/ms and rejects invalid',
      () {
    expect(
      parseChatMessageTime('Mon Dec 07 10:30:00 +0800 2026')?.toUtc(),
      DateTime.utc(2026, 12, 7, 2, 30),
    );
    expect(
      parseChatMessageTime(null, 1733550000),
      DateTime.fromMillisecondsSinceEpoch(1733550000 * 1000, isUtc: true),
    );
    expect(
      parseChatMessageTime(null, null, 1733550000123),
      DateTime.fromMillisecondsSinceEpoch(1733550000123, isUtc: true),
    );
    expect(
      parseChatMessageTime('2026/12/7 9:05:30'),
      DateTime(2026, 12, 7, 9, 5, 30),
    );
    expect(
      parseChatMessageTime('1733550000'),
      DateTime.fromMillisecondsSinceEpoch(1733550000 * 1000, isUtc: true),
    );
    expect(parseChatMessageTime('0', '', null), isNull);
    expect(parseChatMessageTime('not-a-time'), isNull);
  });

  test(
      'formatChatMessageTime shows relative XX前 within 7 days and absolute time beyond 7 days',
      () {
    final now = DateTime(2026, 12, 10, 15, 0);
    String zh(DateTime sentAt) => translateUi(
        formatChatMessageTime(sentAt, now: now), const Locale('zh'));
    String en(DateTime sentAt) => translateUi(
        formatChatMessageTime(sentAt, now: now), const Locale('en'));

    expect(zh(DateTime(2026, 12, 10, 14, 59, 30)), '刚刚');
    expect(en(DateTime(2026, 12, 10, 14, 59, 30)), 'Just now');
    expect(zh(DateTime(2026, 12, 10, 14, 45)), '15分钟前');
    expect(en(DateTime(2026, 12, 10, 14, 45)), '15 min ago');
    expect(zh(DateTime(2026, 12, 10, 10, 0)), '5小时前');
    expect(en(DateTime(2026, 12, 10, 10, 0)), '5 hr ago');
    expect(zh(DateTime(2026, 12, 4, 15, 0)), '6天前');
    expect(en(DateTime(2026, 12, 4, 15, 0)), '6 days ago');
    // Boundary: exactly 7 days or older shows absolute time.
    expect(zh(DateTime(2026, 12, 3, 15, 0)), '12-03 15:00');
    expect(en(DateTime(2026, 12, 3, 15, 0)), '12-03 15:00');
    // Different year includes year.
    expect(zh(DateTime(2025, 11, 20, 8, 5)), '2025-11-20 08:05');
  });

  test('sentAt survives ChatApi.history and cache serialization cleanly',
      () async {
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (_) async => {
        'ok': 1,
        'data': {
          'msgs': [
            {
              'id': '20',
              'sender_id': '2',
              'text': '带有 created_at',
              'created_at': 'Thu Dec 10 14:40:00 +0800 2026',
            },
            {
              'id': '19',
              'sender_id': '1',
              'text': '带有 unix time',
              'time': 1764741600,
            },
          ],
        },
      },
    );
    final messages = await api.history((
      id: '2',
      group: false,
      request: false,
      title: '私信',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null,
    ));
    expect(messages[0].sentAt,
        DateTime.fromMillisecondsSinceEpoch(1764741600 * 1000, isUtc: true));
    expect(messages[1].sentAt?.toUtc(), DateTime.utc(2026, 12, 10, 6, 40));

    final cached = chatMessageToCache(messages[1]);
    expect(
      chatMessageFromCache(cached).sentAt,
      DateTime.fromMillisecondsSinceEpoch(
        messages[1].sentAt!.millisecondsSinceEpoch,
        isUtc: true,
      ),
    );
    final legacy = Map<String, dynamic>.from(cached)..remove('sentAt');
    expect(chatMessageFromCache(legacy).sentAt, isNull);
  });
}
