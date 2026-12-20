import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/profile/follow_groups.dart';
import 'package:flutterweibo/profile/follow_groups_page.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/profile/subscription_feed.dart';
import 'package:material_ui/material_ui.dart';

class _EditorFixture {
  FollowGroupsOwner? owner = ('123', 1, 1);
  String desktopUid = '123';
  bool desktopAvailable = true;
  bool specialFollow = false;
  int groupsChangedCalls = 0;

  final List<({String listId, String name, String mode, int count})> custom = [
    (listId: '301', name: '摄影', mode: 'private', count: 1),
    (listId: '302', name: '设计', mode: 'public', count: 2),
  ];

  final Map<String, Set<String>> membership = {
    '301': {'901'},
    '302': {'902'},
  };

  final getCalls = <Uri>[];
  final jsonWrites = <(Uri uri, Map<String, dynamic> body)>[];
  final formWrites = <(Uri uri, Map<String, String> body)>[];

  Future<Map<String, dynamic>> Function(Uri, Map<String, dynamic>)?
      jsonOverride;
  Future<Map<String, dynamic>> Function(Uri, Map<String, String>)?
      formOverride;
  void Function(Uri uri, void Function(FollowGroupsOwner?) setOwner)?
      mutateOwnerBeforeSend;

  late final groups = FollowGroups(
    owner: () => owner,
    hasDesktopCredential: () => desktopAvailable,
    getJson: get,
    guardedPostJson: postJson,
    guardedPostForm: postForm,
    onGroupsChanged: () => groupsChangedCalls++,
  );

  Future<Map<String, dynamic>> get(Uri uri) async {
    getCalls.add(uri);
    switch (uri.path) {
      case '/ajax/statuses/config':
        return {'ok': 1, 'data': desktopUid};
      case '/ajax/feed/allGroups':
        return {
          'ok': 1,
          'groups': [
            {
              'title': '默认分组',
              'group': [
                {'gid': '211', 'title': '互相关注'},
              ],
            },
            {
              'title': '我的分组',
              'group': [
                for (final g in custom)
                  {'gid': '2${g.listId}', 'title': g.name, 'idstr': g.listId},
              ],
            },
          ],
        };
      case '/ajax/profile/getGroups':
        final targetUid = uri.queryParameters['target_uid'];
        return {
          'ok': 1,
          'data': {
            'lists': [
              {
                'idstr': '100',
                'name': '全部关注',
                'mode': 'system',
                'member_count': 10,
              },
              {
                'idstr': 'more',
                'name': '更多',
                'mode': 'system',
              },
              for (final g in custom)
                {
                  'idstr': g.listId,
                  'name': g.name,
                  'mode': g.mode,
                  'member_count': g.count,
                  if (targetUid != null)
                    'exist': membership[g.listId]?.contains(targetUid) == true
                        ? 1
                        : 0,
                },
            ],
          },
        };
      case '/ajax/profile/getGroupList':
        final targetUid = uri.queryParameters['uid'] ?? '';
        return {
          'ok': 1,
          'data': [
            for (final entry in membership.entries)
              if (entry.value.contains(targetUid)) {'idstr': entry.key},
          ],
        };
      case '/ajax/profile/info':
        final targetUid = uri.queryParameters['uid'] ?? '';
        return {
          'ok': 1,
          'data': {
            'user': {
              'idstr': targetUid,
              'screen_name': '用户$targetUid',
              'special_follow': specialFollow,
            },
          },
        };
      case '/ajax/profile/getGroupMembers':
        final listId = uri.queryParameters['list_id'] ?? '';
        final members = membership[listId] ?? const <String>{};
        return {
          'ok': 1,
          'data': {
            'next_cursor': 0,
            'users': [
              for (final uid in members)
                {
                  'idstr': uid,
                  'screen_name': uid == '901' ? '小王' : '用户$uid',
                  'description': '成员简介',
                },
            ],
          },
        };
      case '/ajax/friendships/friends':
        return {
          'ok': 1,
          'data': {
            'next_cursor': 0,
            'users': [
              {'idstr': '901', 'screen_name': '小王', 'description': '已在组内'},
              {'idstr': '902', 'screen_name': '小李', 'description': '可添加好友'},
            ],
          },
        };
      default:
        return {'ok': 0};
    }
  }

  Future<Map<String, dynamic>> postJson(
    Uri uri,
    Map<String, dynamic> fields,
    void Function() beforeSend,
  ) async {
    mutateOwnerBeforeSend?.call(uri, (next) => owner = next);
    beforeSend();
    jsonWrites.add((uri, fields));
    if (jsonOverride case final customHandler?) {
      return customHandler(uri, fields);
    }
    switch (uri.path) {
      case '/ajax/profile/createGroup':
        final name = '${fields['name']}';
        final isOpen = fields['isOpen'] == true;
        final mode = isOpen ? 'public' : 'private';
        final id = '${300 + custom.length + 1}';
        custom.add((listId: id, name: name, mode: mode, count: 0));
        membership[id] = <String>{};
        return {
          'ok': 1,
          'data': {'idstr': id, 'name': name, 'mode': mode, 'member_count': 0},
        };
      case '/ajax/profile/updateGroup':
        final id = '${fields['list_id']}';
        final name = '${fields['name']}';
        final mode = fields['isOpen'] == true ? 'public' : 'private';
        final idx = custom.indexWhere((g) => g.listId == id);
        if (idx >= 0) {
          final prev = custom[idx];
          custom[idx] =
              (listId: id, name: name, mode: mode, count: prev.count);
        }
        return {'ok': 1};
      case '/ajax/profile/destroyGroup':
        final id = '${fields['list_id']}';
        custom.removeWhere((g) => g.listId == id);
        membership.remove(id);
        return {'ok': 1};
      case '/ajax/profile/updateGroupOrder':
        return {'ok': 1};
      case '/ajax/profile/setGroup':
        final uids = '${fields['uids']}'
            .split(',')
            .where((s) => s.isNotEmpty)
            .toList();
        final listIds = '${fields['list_ids']}'
            .split(',')
            .where((s) => s.isNotEmpty)
            .toSet();
        final originIds = '${fields['origin_list_ids']}'
            .split(',')
            .where((s) => s.isNotEmpty)
            .toSet();
        for (final id in originIds.difference(listIds)) {
          membership[id]?.removeAll(uids);
        }
        for (final id in listIds.difference(originIds)) {
          membership.putIfAbsent(id, () => <String>{}).addAll(uids);
        }
        return {
          'ok': 1,
          'data': {'result': true},
        };
      default:
        return {'ok': 0};
    }
  }

  Future<Map<String, dynamic>> postForm(
    Uri uri,
    Map<String, String> fields,
    void Function() beforeSend,
  ) async {
    mutateOwnerBeforeSend?.call(uri, (next) => owner = next);
    beforeSend();
    formWrites.add((uri, fields));
    if (formOverride case final customHandler?) {
      return customHandler(uri, fields);
    }
    if (uri.path == '/ajax/friendships/specialAdd') {
      specialFollow = true;
      return {'ok': 1, 'result': true};
    }
    if (uri.path == '/ajax/friendships/specialDestory') {
      specialFollow = false;
      return {'ok': 1, 'result': true};
    }
    return {'ok': 0};
  }
}

Widget _app(Widget home) => MaterialApp(
      home: home,
      locale: const Locale('zh'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
    );

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('followGroupNameError validates empty, CJK, and emoji runes up to 8',
      () {
    expect(followGroupNameError(''), FollowGroupNameError.empty);
    expect(followGroupNameError('   \t '), FollowGroupNameError.empty);
    expect(followGroupNameError('abcdefgh'), isNull);
    expect(followGroupNameError('一二三四五六七八'), isNull);
    expect(followGroupNameError(' 📷摄影日常✨ '), isNull); // 7 runes trimmed
    expect(followGroupNameError('一二三四五六七八九'), FollowGroupNameError.tooLong);
    expect(followGroupNameError('12345678📷'), FollowGroupNameError.tooLong);
  });

  test('special follow and membership edits invalidate both viewer caches', () async {
    final fixture = _EditorFixture();
    final groups = fixture.groups;
    addTearDown(groups.dispose);
    addTearDown(ProfileMemoryCache.clear);
    addTearDown(SpecialFollowCache.clear);
    var reads = 0;
    Future<bool> special() async {
      final json = await SpecialFollowCache.read('123',
          Uri.https('weibo.com', '/ajax/profile/detail', {'uid': '901'}),
          (_) async {
            reads++;
            return {'ok': 1, 'data': {'special_follow': fixture.specialFollow}};
          });
      return json['data']['special_follow'] as bool;
    }
    void seed() => ProfileRelationCache.writeDetail('123', '901', const ProfileDetailRelation());
    seed();
    expect(await special(), isFalse);
    expect(await special(), isFalse);
    expect(reads, 1);
    await groups.setSpecialFollow(fixture.owner!, '901', true);
    expect(ProfileRelationCache.readDetail('123', '901'), isNull);
    expect(await special(), isTrue);
    expect(reads, 2);
    seed();
    await groups.addMembersToGroup(fixture.owner!, '302', ['901']);
    expect(ProfileRelationCache.readDetail('123', '901'), isNull);
    expect(await special(), isTrue);
    expect(reads, 3);
  });

  test('FollowGroups write APIs verify payloads, identity, and sync callbacks',
      () async {
    final fixture = _EditorFixture();
    final groups = fixture.groups;
    addTearDown(groups.dispose);

    // 1. createGroup
    final created = await groups.createGroup(
      fixture.owner!,
      ' 旅行 ',
      isPublic: true,
    );
    expect(created.listId, '303');
    expect(created.name, '旅行');
    expect(created.isPublic, isTrue);
    expect(fixture.jsonWrites.last.$1.path, '/ajax/profile/createGroup');
    expect(fixture.jsonWrites.last.$2, {'name': '旅行', 'isOpen': true});
    expect(fixture.callsWhere(fixture.getCalls, '/ajax/statuses/config'),
        isNotEmpty);
    expect(fixture.groupsChangedCalls, 1);

    // 2. updateGroup
    await groups.updateGroup(
      fixture.owner!,
      '303',
      '精选旅行',
      isPublic: false,
    );
    expect(fixture.jsonWrites.last.$1.path, '/ajax/profile/updateGroup');
    expect(fixture.jsonWrites.last.$2, {
      'list_id': '303',
      'name': '精选旅行',
      'isOpen': false,
    });
    expect(fixture.groupsChangedCalls, 2);

    // 3. updateGroupOrder keeps system IDs first and excludes "more"
    await groups.updateGroupOrder(fixture.owner!, ['303', '302', '301']);
    expect(fixture.jsonWrites.last.$1.path, '/ajax/profile/updateGroupOrder');
    expect(fixture.jsonWrites.last.$2, {'list_ids': '100,303,302,301'});
    expect(fixture.groupsChangedCalls, 3);

    // 4. destroyGroup
    await groups.destroyGroup(fixture.owner!, '303');
    expect(fixture.jsonWrites.last.$1.path, '/ajax/profile/destroyGroup');
    expect(fixture.jsonWrites.last.$2, {'list_id': '303'});
    expect(fixture.groupsChangedCalls, 4);

    // 5. setUserGroups, addMembersToGroup, removeMembersFromGroup
    await groups.setUserGroups(
      fixture.owner!,
      uids: ['901'],
      listIds: ['301', '302'],
      originListIds: ['301'],
    );
    expect(fixture.jsonWrites.last.$1.path, '/ajax/profile/setGroup');
    expect(fixture.jsonWrites.last.$2, {
      'uids': '901',
      'list_ids': '301,302',
      'list_name': '',
      'origin_list_ids': '301',
    });

    await groups.addMembersToGroup(fixture.owner!, '301', ['902']);
    expect(fixture.jsonWrites.last.$2, {
      'uids': '902',
      'list_ids': '301',
      'list_name': '',
      'origin_list_ids': '',
    });

    await groups.removeMembersFromGroup(fixture.owner!, '301', ['902']);
    expect(fixture.jsonWrites.last.$2, {
      'uids': '902',
      'list_ids': '',
      'list_name': '',
      'origin_list_ids': '301',
    });

    // 6. setSpecialFollow uses form POST to specialAdd / specialDestory
    await groups.setSpecialFollow(fixture.owner!, '901', true);
    expect(fixture.formWrites.last.$1.path, '/ajax/friendships/specialAdd');
    expect(fixture.formWrites.last.$2, {'touid': '901'});
    expect(fixture.specialFollow, isTrue);

    await groups.setSpecialFollow(fixture.owner!, '901', false);
    expect(
        fixture.formWrites.last.$1.path, '/ajax/friendships/specialDestory');
    expect(fixture.formWrites.last.$2, {'touid': '901'});
    expect(fixture.specialFollow, isFalse);

    // 7. Rejects setGroup when data.result == false
    fixture.jsonOverride = (_, __) async => {
          'ok': 1,
          'data': {'result': false},
        };
    await expectLater(
      () => groups.setUserGroups(
        fixture.owner!,
        uids: ['901'],
        listIds: ['302'],
        originListIds: ['301'],
      ),
      throwsA(isA<FeedException>()),
    );

    // 8. Sanitizes / passes through server msg on ok: 0
    fixture.jsonOverride = (_, __) async => {
          'ok': 0,
          'msg': '分组数量已达上限 <b>20</b>',
        };
    await expectLater(
      () => groups.createGroup(fixture.owner!, '新分组'),
      throwsA(isA<FeedException>().having(
        (e) => e.displayMessage,
        'displayMessage',
        '分组数量已达上限 20',
      )),
    );

    // 9. Generation / account change guard in beforeSend aborts write
    fixture.jsonOverride = null;
    fixture.mutateOwnerBeforeSend = (uri, setOwner) {
      if (uri.path == '/ajax/profile/createGroup') {
        setOwner(('456', 2, 2));
      }
    };
    await expectLater(
      () => groups.createGroup(('123', 1, 1), '串号'),
      throwsA(isA<FeedException>().having(
        (e) => e.displayMessage,
        'displayMessage',
        Copy.followGroupsAccountChanged,
      )),
    );
    expect(
      fixture.jsonWrites.where((w) => w.$2['name'] == '串号'),
      isEmpty,
    );
  });

  testWidgets(
      'FollowGroupsPage supports create, rename, delete, and reorder modes',
      (tester) async {
    final fixture = _EditorFixture();
    addTearDown(fixture.groups.dispose);

    await tester.pumpWidget(_app(FollowGroupsPage(groups: fixture.groups)));
    await tester.pumpAndSettle();

    expect(find.text('摄影'), findsOneWidget);
    expect(find.text('设计'), findsOneWidget);

    // Create new group
    await tester.tap(find.byKey(const ValueKey('follow-groups-create')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '美食');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(
      fixture.jsonWrites
          .any((w) => w.$1.path == '/ajax/profile/createGroup' && w.$2['name'] == '美食'),
      isTrue,
    );
    expect(find.text('美食'), findsOneWidget);

    // Rename group via row ⋯ menu
    await tester.tap(find.byKey(const ValueKey('follow-group-more-2301')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑名称与公开'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '街拍');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(
      fixture.jsonWrites.any(
        (w) =>
            w.$1.path == '/ajax/profile/updateGroup' &&
            w.$2['list_id'] == '301' &&
            w.$2['name'] == '街拍',
      ),
      isTrue,
    );
    expect(find.text('街拍'), findsOneWidget);

    // Delete group via row ⋯ menu + confirm dialog
    await tester.tap(find.byKey(const ValueKey('follow-group-more-2302')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除分组'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '删除分组'));
    await tester.pumpAndSettle();
    expect(
      fixture.jsonWrites.any(
        (w) =>
            w.$1.path == '/ajax/profile/destroyGroup' &&
            w.$2['list_id'] == '302',
      ),
      isTrue,
    );
    expect(find.text('设计'), findsNothing);

    // Enter reorder mode, drag first item down, and save order
    await tester.tap(find.byKey(const ValueKey('follow-groups-reorder')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('follow-groups-reorder-save')),
        findsOneWidget);
    final list = tester.widget<ReorderableListView>(find.byType(ReorderableListView));
    list.onReorderItem!(0, 1);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('follow-groups-reorder-save')));
    await tester.pumpAndSettle();
    expect(
      fixture.jsonWrites.last.$1.path,
      '/ajax/profile/updateGroupOrder',
    );
    expect(
      fixture.jsonWrites.last.$2,
      {'list_ids': '100,303,301'},
    );
  });

  testWidgets(
      'FollowGroupMembersPage batch-adds members and removes without unfollowing',
      (tester) async {
    final fixture = _EditorFixture();
    addTearDown(fixture.groups.dispose);
    const group = FollowGroup(
      HomeBoard('desktop-group:2301', '摄影', HomeSource.desktopGroup, '2301'),
      isDefault: false,
      memberId: '301',
    );

    await tester.pumpWidget(_app(FollowGroupMembersPage(
      groups: fixture.groups,
      group: group,
      owner: fixture.owner!,
    )));
    await tester.pumpAndSettle();

    expect(find.text('小王'), findsOneWidget);

    // Open Add Members sheet
    await tester.tap(find.byKey(const ValueKey('follow-group-add-members')));
    await tester.pumpAndSettle();
    expect(find.text('已在分组'), findsOneWidget);
    expect(find.text('小李'), findsOneWidget);

    // Select 小李 and submit
    await tester.tap(find.text('小李'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('follow-group-add-submit')));
    await tester.pumpAndSettle();

    expect(
      fixture.jsonWrites.any(
        (w) =>
            w.$1.path == '/ajax/profile/setGroup' &&
            w.$2['uids'] == '902' &&
            w.$2['list_ids'] == '301',
      ),
      isTrue,
    );
    expect(find.text('小李'), findsOneWidget);

    // Remove 小李 from group via per-member ⋯
    await tester.tap(find.byKey(const ValueKey('group-member-more-902')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移出此分组'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '移出此分组'));
    await tester.pumpAndSettle();

    expect(
      fixture.jsonWrites.any(
        (w) =>
            w.$1.path == '/ajax/profile/setGroup' &&
            w.$2['uids'] == '902' &&
            w.$2['origin_list_ids'] == '301' &&
            w.$2['list_ids'] == '',
      ),
      isTrue,
    );
    expect(find.text('小李'), findsNothing);
  });

  testWidgets(
      'ProfilePage exposes group assignment when following and hides when unfollowed or self',
      (tester) async {
    final fixture = _EditorFixture();
    addTearDown(fixture.groups.dispose);
    var following = true;
    const targetUid = '901';

    Future<Map<String, dynamic>> profileGet(Uri uri) async {
      if (uri.path == '/api/config') {
        return {
          'ok': 1,
          'data': {'uid': '123', 'login': true, 'st': 't'},
        };
      }
      if (uri.path == '/api/container/getIndex') {
        return {
          'ok': 1,
          'data': {
            'userInfo': {
              'id': targetUid,
              'screen_name': '小王',
              'following': following,
            },
          },
        };
      }
      return fixture.get(uri);
    }

    final actions = PostActionsApi(
      getJson: profileGet,
      postForm: (_, __) async => {'ok': 1},
    );

    // 1. Following other user -> circular button and ⋯ menu item both appear
    await tester.pumpWidget(_app(
      PostActions(
        api: actions,
        child: FollowGroupsScope.value(
          groups: fixture.groups,
          child: ProfilePage(uid: targetUid, getJson: profileGet),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final setGroupButton = find.byKey(const ValueKey('profile-set-group'));
    expect(setGroupButton, findsOneWidget);

    // Open ⋯ menu and verify 设置分组 entry exists
    await tester.tap(find.byKey(const ValueKey('profile-actions')));
    await tester.pumpAndSettle();
    expect(find.text('设置分组'), findsOneWidget);
    // Tap 设置分组 from menu to open sheet
    await tester.tap(find.text('设置分组'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('follow-group-check-301')), findsOneWidget);
    expect(find.byKey(const ValueKey('follow-group-check-302')), findsOneWidget);
    // Toggle 302 ON and special follow ON, then save
    await tester.tap(find.byKey(const ValueKey('follow-group-check-302')));
    await tester.tap(find.byKey(const ValueKey('follow-group-special-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('follow-group-sheet-save')));
    await tester.pumpAndSettle();

    expect(
      fixture.jsonWrites.any(
        (w) =>
            w.$1.path == '/ajax/profile/setGroup' &&
            w.$2['uids'] == '901' &&
            w.$2['list_ids'] == '301,302',
      ),
      isTrue,
    );
    expect(
      fixture.formWrites.any(
        (w) =>
            w.$1.path == '/ajax/friendships/specialAdd' &&
            w.$2['touid'] == '901',
      ),
      isTrue,
    );

    // 2. Not following -> hidden
    following = false;
    await tester.pumpWidget(_app(
      PostActions(
        api: actions,
        child: FollowGroupsScope.value(
          groups: fixture.groups,
          child: ProfilePage(
            key: const ValueKey('unfollowed'),
            uid: targetUid,
            getJson: profileGet,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-set-group')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('profile-actions')));
    await tester.pumpAndSettle();
    expect(find.text('设置分组'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // 3. Self profile -> hidden
    await tester.pumpWidget(_app(
      PostActions(
        api: actions,
        child: FollowGroupsScope.value(
          groups: fixture.groups,
          child: ProfilePage(
            key: const ValueKey('self'),
            uid: '123',
            getJson: profileGet,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-set-group')), findsNothing);
  });
}

extension on _EditorFixture {
  Iterable<Uri> callsWhere(List<Uri> list, String path) =>
      list.where((u) => u.path == path);
}
