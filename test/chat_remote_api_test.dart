import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/chat_group_page.dart';
import 'package:flutterweibo/messages/chat_remote_api.dart';

const _search = '/webim/2/direct_messages/messageboxsearch.json';
const _query = '/webim/query_group.json';
const _membership = '/webim/groupchat/is_members.json';

Map<String, dynamic> _group({
  String owner = '1',
  List<Object?> admins = const ['2'],
  String name = '原群名',
  List<Object?>? members,
}) =>
    {
      'result': true,
      'id': '90',
      'name': name,
      'owner': owner,
      'admins': admins,
      'round_avatar': 'https://example.com/group.jpg',
      'summary': '群介绍',
      'member_count': members?.length ?? 3,
      'member_infos': members ??
          [
            {'uid': '1', 'screen_name': '群主'},
            {'uid': '2', 'screen_name': '管理员'},
            {'uid': '3', 'screen_name': '成员'},
          ],
    };

class _Server {
  Map<String, dynamic> group = _group();
  Map<String, dynamic> groupMessages = {'messages': <Object>[]};
  Map<String, dynamic> search = {
    'contacts': {'contact_result_list': <Object>[]},
    'groups': {
      'group_member_result_list': <Object>[],
      'group_result_list': <Object>[]
    },
  };
  Map<String, dynamic> membership = {'90': true};
  Map<String, dynamic> result = {'result': true};
  Map<String, dynamic> friends = {
    'friends': [
      {
        'items': [
          {
            'id': '2',
            'screen_name': '好友甲',
            'profile_image_url': 'https://example.com/f.jpg'
          },
          {'id': '3', 'screen_name': '好友乙'},
          {'id': '4', 'screen_name': '好友丙'},
        ]
      }
    ]
  };
  final reads = <(String, Map<String, String>)>[];
  final writes = <(String, Map<String, String>)>[];
  void Function(String, Map<String, String>)? onWrite;

  Future<Map<String, dynamic>> get(
      String path, Map<String, String> args) async {
    reads.add((path, Map.of(args)));
    return switch (path) {
      _query => Map.of(group),
      '/webim/groupchat/query_message.json' => Map.of(groupMessages),
      _membership => Map.of(membership),
      _search => Map.of(search),
      '/webim/query_bilateral_friends.json' => Map.of(friends),
      _ => throw StateError('Unexpected GET $path'),
    };
  }

  Future<Map<String, dynamic>> post(
      String path, Map<String, String> args) async {
    writes.add((path, Map.of(args)));
    onWrite?.call(path, args);
    return result;
  }

  ChatRemoteApi api({String uid = '1', bool Function()? isCurrent}) =>
      ChatRemoteApi(uid: uid, get: get, post: post, isCurrent: isCurrent);
}

Matcher _call(String path, Map<String, String> args) =>
    isA<(String, Map<String, String>)>()
        .having((call) => call.$1, 'path', path)
        .having((call) => call.$2, 'arguments', args);

void main() {
  testWidgets('group member menu confirms removal with a danger button',
      (tester) async {
    final server = _Server();
    server.group.remove('round_avatar');
    server.onWrite = (_, __) {
      server.group = _group(members: [
        {'uid': '1', 'screen_name': '群主'},
        {'uid': '2', 'screen_name': '管理员'}
      ])
        ..remove('round_avatar');
    };
    final strings = lookupAppLocalizations(const Locale('zh'));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: ChatGroupPage(api: server.api(), id: '90'),
    ));
    await tester.pumpAndSettle();

    Future<void> confirmRemoval() async {
      await tester.tap(find.descendant(
        of: find.widgetWithText(ListTile, '成员'),
        matching: find.byTooltip(strings.moreOptions),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.tap(find.text(strings.chatGroupRemoveMember));
      await tester.pumpAndSettle();
    }

    await confirmRemoval();
    final button =
        find.widgetWithText(FilledButton, strings.chatGroupRemoveMember);
    final danger = Theme.of(tester.element(button)).colorScheme.error;
    expect(
        tester.widget<FilledButton>(button).style!.backgroundColor!.resolve({}),
        danger);
    await tester.tap(find.text(strings.cancel));
    await tester.pumpAndSettle();
    expect(server.writes, isEmpty);

    await confirmRemoval();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(server.writes.single,
        _call('/webim/groupchat/kick.json', {'id': '90', 'uids': '3'}));
    expect(find.text('成员'), findsNothing);
    expect(find.byTooltip(strings.moreOptions), findsOneWidget);
  });

  test('search uses official nested results and preserves user/group identity',
      () async {
    final server = _Server()
      ..search = {
        'contacts': {
          'contact_result_list': [
            {
              'uid': '90',
              'remark': '',
              'nickname': 'Alice',
              'avatar_large': '//example.com/u.jpg'
            },
            {'uid': '90', 'nickname': 'duplicate'},
            {'uid': '0'},
            {'uid': '90/escape'},
            {'uid': true},
          ]
        },
        'groups': {
          'group_member_result_list': [
            {'gid': '90', 'name': 'Member group'},
            {'gid': '90', 'name': 'duplicate'},
          ],
          'group_result_list': [
            {'gid': '91', 'name': 'Public nonmember'},
            {'gid': '92', 'name': 'Confirmed member'},
          ]
        },
      }
      ..membership = {'90': true, '91': false, '92': '1'};
    final items = await server.api().search(' Alice ');
    expect(items.map((item) => (item.id, item.group, item.title)), [
      ('90', false, 'Alice'),
      ('90', true, 'Member group'),
      ('92', true, 'Confirmed member'),
    ]);
    expect(items.first.avatar, 'https://example.com/u.jpg');
    expect(
        server.reads.first,
        _call(_search,
            {'key': 'Alice', 'pagecount': '20', 'types': 'contact,group'}));
    expect(server.reads.last, _call(_membership, {'gids': '90,91,92'}));
    expect(items.every((item) => !item.request && item.unread == 0), isTrue);
  });

  test('empty query avoids a request and malformed search is an error',
      () async {
    final server = _Server();
    expect(await server.api().search('   '), isEmpty);
    expect(server.reads, isEmpty);
    server.search = {'contacts': 'bad'};
    await expectLater(
        server.api().search('a'), throwsA(isA<ChatRemoteException>()));
  });

  test('ambiguous membership flags never expose nonmember groups', () async {
    for (final flag in [
      null,
      'true',
      'yes',
      1.0,
      2,
      -1,
      {},
      ['1']
    ]) {
      final server = _Server()
        ..search = {
          'contacts': {'contact_result_list': []},
          'groups': {
            'group_result_list': [
              {'gid': '90', 'name': 'Public'}
            ]
          },
        }
        ..membership = {'90': flag};
      expect(await server.api().search('a'), isEmpty, reason: '$flag');
    }
  });

  test(
      'group info parses exact current user role without another user injection',
      () async {
    final server = _Server();
    final owner = await server.api().groupInfo('90');
    expect((owner.id, owner.name, owner.owner, owner.description),
        ('90', '原群名', '1', '群介绍'));
    expect(owner.role, ChatGroupRole.owner);
    expect(owner.canManage, isTrue);
    expect(owner.members.map((member) => (member.id, member.isAdmin)),
        [('1', false), ('2', true), ('3', false)]);
    final admin = await server.api(uid: '2').groupInfo('90');
    expect(admin.role, ChatGroupRole.admin);
    final member = await server.api(uid: '3').groupInfo('90');
    expect(member.role, ChatGroupRole.member);
    expect(member.canManage, isFalse);
    final unknown = await server.api(uid: '4').groupInfo('90');
    expect(unknown.canManage, isFalse);
    expect(
        server.reads.first,
        _call(_query, {
          'id': '90',
          'is_pc': '1',
          'query_member': '1',
          'query_all_member': '1',
          'sort_by_jp': '1',
          'query_member_count': '5000'
        }));
  });

  test('a nonmember cannot manage even if listed as owner or admin', () async {
    final server = _Server()..membership = {'90': false};
    final group = await server.api().groupInfo('90');
    expect(group.isMember, isFalse);
    expect(group.role, ChatGroupRole.none);
    expect(group.canManage, isFalse);
    await expectLater(server.api().renameGroup('90', '新群名'),
        throwsA(isA<ChatRemoteException>()));
    expect(server.writes, isEmpty);
  });

  test('malformed owner/admin values cannot grant management permission',
      () async {
    final server = _Server();
    server.group['owner'] = true;
    server.group['admins'] = [
      true,
      {'uid': '1', 'is_admin': true}
    ];
    final info = await server.api().groupInfo('90');
    expect(info.role, ChatGroupRole.member);
    expect(info.canManage, isFalse);
  });

  test('malformed group and IDs fail closed before requests or mutations',
      () async {
    final server = _Server();
    for (final gid in ['', '0', '-1', '90/path', ' 90']) {
      await expectLater(server.api().groupInfo(gid), throwsArgumentError);
    }
    expect(server.reads, isEmpty);
    server.group['id'] = '91';
    await expectLater(
        server.api().groupInfo('90'), throwsA(isA<ChatRemoteException>()));
    server.group = {'result': true};
    await expectLater(
        server.api().groupInfo('90'), throwsA(isA<ChatRemoteException>()));
  });

  test('rename rechecks permissions immediately before writing and reads back',
      () async {
    final server = _Server()..onWrite = (path, args) {};
    server.onWrite = (_, args) {
      server.group = _group(name: args['name']!);
    };
    final api = server.api(uid: '2');
    expect((await api.renameGroup('90', '新群名')).name, '新群名');
    expect(server.writes, [
      _call('/webim/groupchat/update.json', {'id': '90', 'name': '新群名'})
    ]);
    server.group = _group(admins: []);
    await expectLater(
        api.renameGroup('90', '不可写'), throwsA(isA<ChatRemoteException>()));
    expect(server.writes.length, 1);
    expect(server.reads.where((read) => read.$1 == _query).length, 3);
  });

  test('unknown mutation result is unconfirmed with no automatic retry',
      () async {
    for (final result in <Map<String, dynamic>>[
      {},
      {'result': 'true'},
      {'result': 2},
      {'result': false}
    ]) {
      final server = _Server()..result = result;
      await expectLater(server.api().renameGroup('90', '新群名'),
          throwsA(isA<ChatRemoteException>()));
      expect(server.writes.length, 1);
    }
  });

  test('acknowledged rename with unchanged readback remains unconfirmed',
      () async {
    final server = _Server();
    await expectLater(
        server.api().renameGroup('90', '新群名'),
        throwsA(isA<ChatRemoteException>()
            .having((e) => e.unconfirmed, 'unconfirmed', true)));
    expect(server.writes.length, 1);
  });

  test('empty or overlimit group names never reach mutation', () async {
    final server = _Server();
    for (final name in ['', '   ', '一二三四五六七八九十一二三四五六']) {
      await expectLater(
          server.api().renameGroup('90', name), throwsArgumentError);
    }
    expect(server.writes, isEmpty);
  });

  test('leave checks membership and confirms absence without deleting history',
      () async {
    final server = _Server();
    server.onWrite = (_, __) {
      server.membership = {'90': false};
    };
    await server.api(uid: '3').leaveGroup('90');
    expect(server.writes, [
      _call('/webim/groupchat/exit.json', {'id': '90', 'keep_entrance': '0'})
    ]);
    expect(server.reads.last.$1, _membership);
  });

  test('leave is unconfirmed while membership remains or is unknown', () async {
    for (final flag in [true, null, 'false', {}]) {
      final server = _Server();
      server.onWrite = (_, __) {
        server.membership = {'90': flag};
      };
      await expectLater(
          server.api(uid: '3').leaveGroup('90'),
          throwsA(isA<ChatRemoteException>()
              .having((e) => e.unconfirmed, 'unconfirmed', true)));
      expect(server.writes.length, 1);
    }
  });

  test('remove member prevents admin removing owner/admin/self', () async {
    final server = _Server();
    final api = server.api(uid: '2');
    for (final target in ['1', '2']) {
      await expectLater(
          api.removeMember('90', target), throwsA(isA<ChatRemoteException>()));
    }
    expect(server.writes, isEmpty);
    server.onWrite = (_, __) {
      server.group = _group(members: [
        {'uid': '1', 'screen_name': '群主'},
        {'uid': '2', 'screen_name': '管理'}
      ]);
    };
    final changed = await api.removeMember('90', '3');
    expect(changed.members.map((m) => m.id), ['1', '2']);
    expect(server.writes.single,
        _call('/webim/groupchat/kick.json', {'id': '90', 'uids': '3'}));
  });

  test('admin changes require owner and confirm exact target role on readback',
      () async {
    final server = _Server();
    await expectLater(server.api(uid: '2').setAdmin('90', '3', true),
        throwsA(isA<ChatRemoteException>()));
    expect(server.writes, isEmpty);
    server.onWrite = (_, __) {
      server.group = _group(admins: ['2', '3']);
    };
    final added = await server.api().setAdmin('90', '3', true);
    expect(added.members.singleWhere((m) => m.id == '3').isAdmin, isTrue);
    expect(
        server.writes.last,
        _call(
            '/webim/groupchat/add_admin.json', {'id': '90', 'admin_uid': '3'}));
    server.onWrite = (_, __) {
      server.group = _group();
    };
    final removed = await server.api().setAdmin('90', '3', false);
    expect(removed.members.singleWhere((m) => m.id == '3').isAdmin, isFalse);
    expect(
        server.writes.last,
        _call('/webim/groupchat/delete_admin.json',
            {'id': '90', 'admin_uid': '3'}));
  });

  test('stale operation drops result and never begins a mutation', () async {
    final server = _Server();
    var current = false;
    final api = server.api(isCurrent: () => current);
    await expectLater(
        api.renameGroup('90', '新群名'), throwsA(isA<ChatRemoteException>()));
    expect(server.writes, isEmpty);
    current = true;
    final response = Completer<Map<String, dynamic>>();
    final staleApi = ChatRemoteApi(
        uid: '1',
        isCurrent: () => current,
        get: (_, __) => response.future,
        post: server.post);
    final pending = staleApi.search('a');
    current = false;
    response.complete(server.search);
    await expectLater(pending, throwsA(isA<ChatRemoteException>()));
  });

  test(
      'bilateral friend selection only exposes valid unique official user rows',
      () async {
    final server = _Server()
      ..friends = {
        'friends': [
          {
            'items': [
              {
                'id': '2',
                'screen_name': '好友甲',
                'profile_image_url': 'https://example.com/f.jpg'
              },
              {'id': '2', 'screen_name': '重复'},
              {'uid': '3', 'screen_name': '好友乙'},
              {'id': true},
            ]
          }
        ]
      };
    final friends = await server.api().bilateralFriends();
    expect(friends.map((m) => (m.id, m.name)), [('2', '好友甲'), ('3', '好友乙')]);
    expect(friends.first.avatar, 'https://example.com/f.jpg');
  });

  test(
      'create checks reciprocal friends and verifies owner/name/members on readback',
      () async {
    final server = _Server()..result = {'id': '90'};
    server.onWrite = (_, args) {
      server.group = _group(name: args['name']!);
      server.group['summary'] = args['summary'];
    };
    final group =
        await server.api().createGroup('新群名', ['2', '3'], description: '新介绍');
    expect(group.name, '新群名');
    expect(
        server.writes.single,
        _call('/webim/groupchat/create.json',
            {'name': '新群名', 'summary': '新介绍', 'members': '2,3'}));
    expect(server.reads.first.$1, '/webim/query_bilateral_friends.json');
  });

  test('create rejects insufficient or nonfriend recipients without writing',
      () async {
    final server = _Server();
    for (final members in [
      ['2'],
      ['2', '2'],
      ['2', '5'],
      ['1', '2']
    ]) {
      await expectLater(server.api().createGroup('新群名', members),
          throwsA(anyOf(isA<ArgumentError>(), isA<ChatRemoteException>())));
    }
    expect(server.writes, isEmpty);
  });

  test('create unknown ID or mismatched readback is unconfirmed without retry',
      () async {
    final server = _Server()..result = {'result': true};
    await expectLater(
        server.api().createGroup('新群名', ['2', '3']),
        throwsA(isA<ChatRemoteException>()
            .having((e) => e.unconfirmed, 'unconfirmed', true)));
    expect(server.writes.length, 1);
    server.result = {'id': '90'};
    await expectLater(
        server.api().createGroup('新群名', ['2', '3']),
        throwsA(isA<ChatRemoteException>()
            .having((e) => e.unconfirmed, 'unconfirmed', true)));
    expect(server.writes.length, 2);
  });

  test('invite separates exact pending IDs from members confirmed on readback',
      () async {
    final server = _Server()
      ..group = _group(members: [
        {'uid': '1', 'screen_name': '群主'},
        {'uid': '2', 'screen_name': '管理'}
      ])
      ..result = {
        'need_validate_invite_uids': ['4']
      };
    server.onWrite = (_, __) {
      server.group = _group();
    };
    final result = await server.api().inviteMembers('90', ['3', '4']);
    expect(result.info.id, '90');
    expect(result.pendingIds, ['4']);
    expect(server.writes.single,
        _call('/webim/groupchat/join.json', {'id': '90', 'uids': '3,4'}));
  });

  test('invite rejects membership/permission changes and nonfriend recipients',
      () async {
    final server = _Server();
    await expectLater(server.api(uid: '3').inviteMembers('90', ['4']),
        throwsA(isA<ChatRemoteException>()));
    await expectLater(server.api().inviteMembers('90', ['5']),
        throwsA(isA<ChatRemoteException>()));
    server.membership = {'90': false};
    await expectLater(server.api().inviteMembers('90', ['4']),
        throwsA(isA<ChatRemoteException>()));
    expect(server.writes, isEmpty);
  });

  test('invented invite pending flags or unrelated IDs remain unconfirmed',
      () async {
    for (final pending in [
      true,
      {'uid': '4'},
      ['99'],
      'yes'
    ]) {
      final server = _Server()..result = {'need_validate_invite_uids': pending};
      await expectLater(
          server.api().inviteMembers('90', ['4']),
          throwsA(isA<ChatRemoteException>()
              .having((e) => e.unconfirmed, 'unconfirmed', true)));
      expect(server.writes.length, 1);
    }
  });

  test(
      'admin cap uses canonical admin IDs even when member listing is incomplete',
      () async {
    final server = _Server()
      ..group = _group(
          admins: ['2', '5', '6', '7', '8', '9', '10', '11', '12', '13']);
    await expectLater(server.api().setAdmin('90', '3', true),
        throwsA(isA<ChatRemoteException>()));
    expect(server.writes, isEmpty);
  });

  test('mixed malformed admin IDs cannot grant role or confirm admin removal',
      () async {
    final server = _Server()
      ..group = _group(admins: [
        '2',
        {'uid': '3'}
      ]);
    expect((await server.api(uid: '2').groupInfo('90')).canManage, isFalse);
    server.group = _group();
    server.onWrite = (_, __) {
      server.group = _group(admins: ['invalid']);
    };
    await expectLater(
        server.api().setAdmin('90', '2', false),
        throwsA(isA<ChatRemoteException>()
            .having((e) => e.unconfirmed, 'unconfirmed', true)));
  });

  test('partial member readback cannot confirm successful removal', () async {
    final server = _Server();
    server.onWrite = (_, __) {
      server.group = _group(members: [
        {'uid': '1', 'screen_name': '群主'}
      ]);
      server.group['member_count'] = 3;
    };
    await expectLater(
        server.api().removeMember('90', '3'),
        throwsA(isA<ChatRemoteException>()
            .having((e) => e.unconfirmed, 'unconfirmed', true)));
    expect(server.writes.length, 1);
  });

  test(
      'ordinary members can invite only when member invitations explicitly allowed',
      () async {
    final server = _Server()..group = _group();
    for (final flag in [null, true, 'false', {}, 0.0]) {
      server.group['disable_invite'] = flag;
      expect((await server.api(uid: '3').groupInfo('90')).canInvite, isFalse);
    }
    server.group['disable_invite'] = '0';
    expect((await server.api(uid: '3').groupInfo('90')).canInvite, isTrue);
  });

  test('readback failure after a write stays unconfirmed and is never retried',
      () async {
    final server = _Server();
    server.onWrite = (_, __) {
      server.group = {'error': 'temporarily unavailable'};
    };
    await expectLater(
        server.api().renameGroup('90', '新群名'),
        throwsA(isA<ChatRemoteException>()
            .having((e) => e.unconfirmed, 'unconfirmed', true)));
    expect(server.writes.length, 1);
  });

  test('queryGroupMessageLinks extracts nested WebIM group card URLs by mid',
      () async {
    final server = _Server()
      ..groupMessages = {
        'messages': [
          {
            'mid': '501',
            'content': '分享内容',
            'url_objects': [
              {
                'info': {
                  'url_short': 'https://t.cn/A6test',
                  'url_long': 'https://weibo.com/12/5101234567890123',
                  'title': '原博分享',
                },
              },
            ],
          },
          {
            'mid': '502',
            'content': '普通文本无链接',
          },
        ],
      };
    final linksById = await server.api().queryGroupMessageLinks('90', count: 40);
    expect(
      server.reads.last,
      _call('/webim/groupchat/query_message.json',
          {'id': '90', 'convert_emoji': '1', 'count': '40'}),
    );
    expect(linksById.keys, ['501']);
    expect(
      linksById['501'],
      [(url: 'https://weibo.com/12/5101234567890123', title: '原博分享')],
    );
  });
}
