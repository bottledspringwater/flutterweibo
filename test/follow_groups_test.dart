import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/identity/user_name.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/profile/follow_groups.dart';
import 'package:flutterweibo/profile/follow_groups_page.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

const desktopMutual = '互相关注';
const custom = '摄影';
const fallback = '旅行';
const group = FollowGroup(
  HomeBoard('desktop-group:20123', custom, HomeSource.desktopGroup, '20123'),
  isDefault: false,
  memberId: '30123',
);

class Fixture {
  FollowGroupsOwner? owner = ('123', 1, 1);
  String desktopUid = '123';
  bool desktopAvailable = true, desktopEmpty = false, mobileUnavailable = false;
  bool failSecondMemberPage = false;
  Map<String, dynamic>? secondMemberPage;
  List<Map<String, String>> profileGroups = [];
  String expectedMemberId = '30123';
  Completer<Map<String, dynamic>>? desktopPending;
  Completer<Map<String, dynamic>>? mobilePending;
  Completer<Map<String, dynamic>>? membersPending;
  Completer<void> mobileRequested = Completer<void>();
  final requests = <Uri>[];
  late final groups = FollowGroups(
    owner: () => owner,
    hasDesktopCredential: () => desktopAvailable,
    getJson: get,
  );

  Iterable<Uri> calls(String path) => requests.where((uri) => uri.path == path);

  Future<Map<String, dynamic>> get(Uri uri) async {
    requests.add(uri);
    switch (uri.path) {
      case '/ajax/statuses/config':
        expect(uri.queryParameters, {'type': 'uid'});
        return {'ok': 1, 'data': desktopUid};
      case '/ajax/feed/allGroups':
        expect(uri.host, 'weibo.com');
        if (desktopPending case final pending?) return pending.future;
        return {
          'ok': 1,
          'groups': desktopEmpty
              ? []
              : [
                  {
                    'title': '默认分组',
                    'group': [
                      {'gid': '21123', 'title': desktopMutual},
                    ],
                  },
                  {
                    'title': '我的分组',
                    'group': [
                      {'gid': '20123', 'title': custom, 'idstr': '30123'},
                    ],
                  },
                  {
                    'title': '我的频道',
                    'group': [
                      {'gid': '55123', 'title': '频道'},
                    ],
                  },
                ],
        };
      case '/api/config/list':
        expect(uri.host, 'm.weibo.cn');
        if (!mobileRequested.isCompleted) mobileRequested.complete();
        if (mobilePending case final pending?) return pending.future;
        if (mobileUnavailable) return {'ok': 1, 'data': {}};
        return mobileDirectory;
      case '/ajax/feed/groupstimeline':
      case '/feed/group':
        final mobile = uri.host == 'm.weibo.cn';
        final second = uri.queryParameters['max_id'] == 'next';
        expect(uri.queryParameters, {
          if (mobile) 'gid': '20124' else 'list_id': '20123',
          if (!mobile) ...{
            'refresh': '4',
            'count': '20',
            if (second) 'fast_refresh': '1',
          },
          if (second) 'max_id': 'next' else if (!mobile) 'max_id': '0',
        });
        return {
          'ok': 1,
          'data': {
            'statuses': [
              {
                'idstr': second ? '102' : '101',
                'text': second ? '第二篇微博' : '分组微博'
              },
            ],
            if (mobile)
              'max_id': second ? '0' : 'next'
            else
              'max_id_str': second ? '0' : 'next',
          },
        };
      case '/ajax/profile/getGroups':
        expect(uri.queryParameters, {'showBilateral': '1'});
        return {
          'ok': 1,
          'data': {'lists': profileGroups}
        };
      case '/ajax/profile/getGroupMembers':
        expect(uri.host, 'weibo.com');
        expect(uri.queryParameters['list_id'], expectedMemberId);
        switch (uri.queryParameters['page']) {
          case '1':
            if (membersPending case final pending?) return pending.future;
            return memberPage('91', '小林', cursor: 42);
          case '2':
            if (failSecondMemberPage) return {'ok': 0};
            return secondMemberPage ?? memberPage('92', '小张', cursor: '0');
          default:
            throw StateError('Unexpected page ${uri.queryParameters}');
        }
      default:
        return {'ok': 0};
    }
  }
}

final mobileDirectory = {
  'ok': 1,
  'data': {
    'groups': [
      {'gid': '21123', 'name': desktopMutual},
      {'gid': '20124', 'name': fallback},
    ],
  },
};

Map<String, dynamic> memberPage(String uid, String name,
        {required Object cursor}) =>
    {
      'ok': 1,
      'data': {
        'next_cursor': cursor,
        'users': [
          {
            'idstr': uid,
            'screen_name': name,
            'description': '简介',
            'verified': true,
            'verified_type': 0,
            'mbtype': 12,
            'mbrank': 7,
          },
        ],
      },
    };

Widget app(Widget home) => MaterialApp(
      home: home,
      locale: const Locale('zh'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
    );

void main() {
  test('expired desktop directory falls back to mobile groups', () async {
    final fixture = Fixture();
    final groups = FollowGroups(
        owner: () => fixture.owner,
        hasDesktopCredential: () => true,
        getJson: (uri) async {
          if (uri.path == '/ajax/feed/allGroups')
            throw const FeedException('expired', needsSession: true);
          return fixture.get(uri);
        });
    addTearDown(groups.dispose);
    await groups.refresh();
    expect(groups.groups!.last.board.label, fallback);
  });

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('home discovery keeps custom groups on both sites', () async {
    final fixture = Fixture();
    final api = HomeBoardsApi(fixture.get);
    expect((await api.discoverMobile(signedIn: true)).map((b) => b.label),
        [fallback]);
    expect(await api.discoverMobile(signedIn: false), isEmpty);
    expect(
        (await api.discoverDesktop('123'))
            .where((b) => b.needsLogin)
            .map((b) => b.label),
        [custom]);
  });

  test('uses the verified desktop directory before falling back to mobile',
      () async {
    final fixture = Fixture();
    final groups = fixture.groups;
    addTearDown(groups.dispose);
    await groups.refresh();
    expect(groups.groups!.map((g) => (g.board.label, g.isDefault)),
        [(desktopMutual, true), (custom, false)]);
    expect(groups.groups!.last.memberId, '30123');
    expect(fixture.requests.map((uri) => uri.path), [
      '/ajax/statuses/config',
      '/ajax/feed/allGroups',
      '/ajax/statuses/config'
    ]);

    fixture.requests.clear();
    fixture.desktopUid = '456';
    await groups.refresh();
    expect(fixture.calls('/ajax/feed/allGroups'), isEmpty);
    expect(groups.groups!.map((g) => (g.board.label, g.isDefault)),
        [(desktopMutual, true), (fallback, false)]);
    expect(groups.groups!.last.memberId, isNull);

    fixture.desktopUid = '123';
    fixture.desktopEmpty = true;
    await groups.refresh();
    expect(fixture.calls('/ajax/feed/allGroups'), hasLength(1));
    expect(fixture.calls('/api/config/list'), hasLength(2));
  });

  test('shows persisted cache before refresh and isolates switch and logout',
      () async {
    final setup = Fixture();
    await setup.groups.refresh();
    setup.groups.dispose();

    final fixture = Fixture()
      ..desktopAvailable = false
      ..mobilePending = Completer<Map<String, dynamic>>();
    final groups = fixture.groups;
    addTearDown(groups.dispose);
    final refresh = groups.refresh();
    await fixture.mobileRequested.future;
    expect(groups.loading, isTrue);
    expect(groups.groups!.map((g) => g.board.label), [desktopMutual, custom]);

    fixture.owner = ('456', 2, 2);
    groups.accountChanged();
    expect(groups.groups, isNull);
    final next = groups.refresh();
    fixture.mobilePending!.complete(mobileDirectory);
    await Future.wait([refresh, next]);
    expect(groups.groups!.last.board.label, fallback);

    fixture.owner = null;
    groups.accountChanged();
    await groups.clearCache('123');
    expect(groups.groups, isNull);

    fixture.owner = ('123', 3, 3);
    fixture.mobilePending = null;
    fixture.mobileUnavailable = true;
    await groups.refresh();
    expect(groups.groups, isNull);
    expect(groups.failed, isTrue);
    fixture.owner = ('456', 4, 4);
    await groups.refresh();
    expect(groups.groups!.last.board.label, fallback);
    expect(groups.failed, isTrue);
  });

  test('a request finishing after logout cannot repopulate the cache',
      () async {
    final fixture = Fixture()
      ..desktopAvailable = false
      ..mobilePending = Completer<Map<String, dynamic>>();
    final groups = fixture.groups;
    addTearDown(groups.dispose);
    final refresh = groups.refresh();
    await fixture.mobileRequested.future;
    fixture.owner = null;
    groups.accountChanged();
    await groups.clearCache('123');
    fixture.mobilePending!.complete(mobileDirectory);
    await refresh;

    fixture.owner = ('123', 3, 1);
    fixture.mobilePending = null;
    fixture.mobileUnavailable = true;
    await groups.refresh();
    expect(groups.groups, isNull);
  });

  test('members endpoint is desktop-only and requires the matching UID',
      () async {
    final fixture = Fixture()..desktopUid = '456';
    addTearDown(fixture.groups.dispose);
    final uri = Uri.https('weibo.com', '/ajax/profile/getGroupMembers');
    expect(isWeiboApiUri(uri, site: WeiboSite.desktop), isTrue);
    expect(isWeiboApiUri(Uri.https('m.weibo.cn', uri.path)), isFalse);
    await expectLater(fixture.groups.members(fixture.owner!, group, 1),
        throwsA(isA<FollowGroupsSessionUnavailable>()));
    expect(fixture.calls(uri.path), isEmpty);
  });

  test('gets the profile tab ID when the feed only provides a GID', () async {
    const mutual = FollowGroup(
      HomeBoard('desktop-group:10009123', desktopMutual,
          HomeSource.desktopGroup, '10009123'),
      isDefault: true,
    );
    final fixture = Fixture()
      ..expectedMemberId = '909'
      ..profileGroups = [
        {'idstr': '0', 'name': '全部关注'},
        {'idstr': '909', 'name': desktopMutual},
      ];
    addTearDown(fixture.groups.dispose);
    final first = await fixture.groups.members(fixture.owner!, mutual, 1);
    final next = await fixture.groups
        .members(fixture.owner!, mutual, 2, listId: first.listId);
    expect(next.listId, '909');
    expect(fixture.calls('/ajax/profile/getGroups'), hasLength(1));
    expect(fixture.calls('/ajax/profile/getGroupMembers'), hasLength(2));

    fixture.profileGroups = [];
    fixture.expectedMemberId = '10009123';
    final fallback = await fixture.groups.members(fixture.owner!, mutual, 1);
    expect(fallback.listId, '10009123');
  });

  test('members discard responses after a session generation changes',
      () async {
    final fixture = Fixture()
      ..membersPending = Completer<Map<String, dynamic>>();
    addTearDown(fixture.groups.dispose);
    final future = fixture.groups.members(fixture.owner!, group, 1);
    final failure =
        expectLater(future, throwsA(isA<FollowGroupsSessionUnavailable>()));
    await Future<void>.delayed(Duration.zero);
    expect(fixture.calls('/ajax/profile/getGroupMembers'), hasLength(1));
    fixture.owner = ('123', 1, 2);
    fixture.groups.accountChanged();
    fixture.membersPending!.complete(memberPage('91', '小林', cursor: 0));
    await failure;
  });

  test('keeps paging with an absent cursor and ends on an empty page',
      () async {
    final fixture = Fixture()
      ..membersPending = Completer<Map<String, dynamic>>();
    addTearDown(fixture.groups.dispose);
    final response = memberPage('91', '小林', cursor: 0);
    (response['data'] as Map).remove('next_cursor');
    fixture.membersPending!.complete(response);
    expect((await fixture.groups.members(fixture.owner!, group, 1)).hasMore,
        isTrue);
    fixture.membersPending = Completer<Map<String, dynamic>>()
      ..complete({
        'ok': 1,
        'data': {'users': [], 'next_cursor': 99}
      });
    expect((await fixture.groups.members(fixture.owner!, group, 1)).hasMore,
        isFalse);
  });

  for (final desktop in [true, false]) {
    testWidgets(
        'opens and pages an independent ${desktop ? 'desktop' : 'mobile'} timeline',
        (tester) async {
      final fixture = Fixture()..desktopAvailable = desktop;
      addTearDown(fixture.groups.dispose);
      await tester.pumpWidget(app(FollowGroupsPage(groups: fixture.groups)));
      await tester.pumpAndSettle();
      expect(find.text('默认分组'), findsOneWidget);
      expect(find.text('自定义分组'), findsOneWidget);
      await tester.tap(find.text(desktop ? custom : fallback));
      await tester.pumpAndSettle();
      expect(find.byType(FeedList), findsOneWidget);
      expect(find.text('分组微博'), findsOneWidget);
      expect(find.text('第二篇微博'), findsOneWidget);
      expect(
          fixture.calls(desktop ? '/ajax/feed/groupstimeline' : '/feed/group'),
          hasLength(2));
    });
  }

  testWidgets('opens members, auto-paginates, and opens the member profile',
      (tester) async {
    final fixture = Fixture();
    addTearDown(fixture.groups.dispose);
    await tester.pumpWidget(app(FollowGroupsPage(groups: fixture.groups)));
    await tester.pumpAndSettle();
    final action = find.descendant(
      of: find.ancestor(of: find.text(custom), matching: find.byType(AppRow)),
      matching: find.text('查看成员'),
    );
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.byType(FollowGroupMembersPage), findsOneWidget);
    expect(
        fixture
            .calls('/ajax/profile/getGroupMembers')
            .map((uri) => uri.queryParameters['page']),
        ['1', '2']);
    final name = tester.widget<UserName>(find.widgetWithText(UserName, '小林'));
    expect(name.identity.verification, Verification.personal);
    expect(name.identity.membership, Membership.vip);
    expect(find.text('V'), findsNWidgets(2));
    expect(find.text('简介'), findsNWidgets(2));
    expect(find.text('小张'), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
    await tester.tap(find.text('小林'));
    await tester.pumpAndSettle();
    expect(tester.widget<ProfilePage>(find.byType(ProfilePage)).uid, '91');
  });

  testWidgets('member paging pauses on failure and retries the same page',
      (tester) async {
    final fixture = Fixture()..failSecondMemberPage = true;
    addTearDown(fixture.groups.dispose);
    await tester.pumpWidget(app(FollowGroupMembersPage(
        groups: fixture.groups, group: group, owner: fixture.owner!)));
    await tester.pumpAndSettle();
    expect(find.text('小林'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    final requests = fixture.calls('/ajax/profile/getGroupMembers');
    expect(requests.map((uri) => uri.queryParameters['page']), ['1', '2']);

    fixture.failSecondMemberPage = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(requests.map((uri) => uri.queryParameters['page']), ['1', '2', '2']);
    expect(find.text('小张'), findsOneWidget);
  });

  testWidgets('a scroll loads the next long-list page and stops repeats',
      (tester) async {
    final repeated = {
      'ok': 1,
      'data': {
        'next_cursor': 81,
        'users': [
          for (var i = 1; i <= 20; i++) {'idstr': '$i', 'screen_name': '成员 $i'},
        ],
      },
    };
    final fixture = Fixture()
      ..membersPending = (Completer<Map<String, dynamic>>()..complete(repeated))
      ..secondMemberPage = repeated;
    addTearDown(fixture.groups.dispose);
    await tester.pumpWidget(app(FollowGroupMembersPage(
        groups: fixture.groups, group: group, owner: fixture.owner!)));
    await tester.pumpAndSettle();
    final calls = fixture.calls('/ajax/profile/getGroupMembers');
    expect(calls.map((uri) => uri.queryParameters['page']), ['1']);

    final list = find.byType(ListView);
    await tester.drag(list, const Offset(0, -1100));
    await tester.pumpAndSettle();
    expect(calls.map((uri) => uri.queryParameters['page']), ['1', '2']);
    expect(find.text('成员 20'), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
  });

  testWidgets('unavailable member access has a retry and can recover',
      (tester) async {
    final fixture = Fixture()..desktopAvailable = false;
    addTearDown(fixture.groups.dispose);
    await tester.pumpWidget(app(FollowGroupMembersPage(
        groups: fixture.groups, group: group, owner: fixture.owner!)));
    await tester.pumpAndSettle();
    expect(find.text('暂时无法查看成员，请重试。'), findsOneWidget);
    expect(fixture.requests, isEmpty);

    fixture.desktopAvailable = true;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('小林'), findsOneWidget);
    fixture.owner = ('456', 2, 2);
    fixture.groups.accountChanged();
    await tester.pumpAndSettle();
    expect(find.text('小林'), findsNothing);
  });

  for (final loggedIn in [true, false]) {
    testWidgets(
        'home and account entries are ${loggedIn ? 'visible' : 'hidden'}',
        (tester) async {
      final fixture = Fixture();
      addTearDown(fixture.groups.dispose);
      await tester.pumpWidget(app(Builder(
        builder: (context) => ClientShell(
          feedBuilder: (_, scroll) => ListView(controller: scroll),
          onFeedSelected: (_) {},
          accountStatus: '登录状态',
          authenticated: loggedIn,
          onLogin: () {},
          onSearch: (_, __) {},
          onProfile: () {},
          onPeople: () {},
          onClearSession: () async {},
          onFollowGroups: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                  builder: (_) => FollowGroupsPage(groups: fixture.groups))),
          accountPageBuilder: (_, scroll, __) => ProfilePage(
            uid: '1',
            scrollController: scroll,
            getJson: (_) async => {'ok': 0},
            onFollowGroups: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                    builder: (_) => FollowGroupsPage(groups: fixture.groups))),
            selfTabs: const [
              ProfileSelfTab(id: ProfileSelfTab.posts, label: '微博'),
            ],
          ),
        ),
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-feed-menu')));
      await tester.pumpAndSettle();
      expect(find.text('关注分组'), loggedIn ? findsOneWidget : findsNothing);
      if (loggedIn) {
        final action = find.ancestor(
            of: find.text('关注分组'), matching: find.byType(TextButton));
        final groupTile = find.byKey(const ValueKey('home-board-secret'));
        expect(tester.getCenter(find.text('我的分组')).dy,
            closeTo(tester.getCenter(action).dy, 1));
        expect(tester.getCenter(action).dx,
            greaterThan(tester.getCenter(groupTile).dx));
        expect(
            find.descendant(
                of: action, matching: find.byIcon(Icons.chevron_right_rounded)),
            findsOneWidget);
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(find.byType(FollowGroupsPage), findsOneWidget);
      }
      if (loggedIn) {
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
      } else {
        await tester.tapAt(const Offset(400, 40));
      }
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('我的'));
      await tester.pumpAndSettle();
      expect(find.text('关注分组 ›'), loggedIn ? findsOneWidget : findsNothing);
      if (loggedIn) {
        await tester.tap(find.text('关注分组 ›'));
        await tester.pumpAndSettle();
        expect(find.byType(FollowGroupsPage), findsOneWidget);
      }
    });
  }
}
