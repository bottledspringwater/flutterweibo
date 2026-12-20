import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/profile/profile_page.dart';

void main() {
  testWidgets(
      'profile follow verifies state, disables duplicates and confirms unfollow',
      (tester) async {
    var following = false;
    var headerFetches = 0;
    final writes = <String>[];
    final pending = Completer<void>();
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.queryParameters['type'] == 'uid') headerFetches++;
      if (uri.path == '/api/config')
        return {
          'ok': 1,
          'data': {'uid': '7', 'login': true, 'st': 't'}
        };
      if (uri.host == 'weibo.com') return {'ok': 0};
      return {
        'ok': 1,
        'data': {
          'userInfo': {'id': '12', 'screen_name': '作者', 'following': following}
        }
      };
    }

    final actions = PostActionsApi(
        getJson: get,
        postForm: (uri, _) async {
          writes.add(uri.path);
          if (writes.length == 1) await pending.future;
          following = !following;
          return {'ok': 1};
        });
    await tester.pumpWidget(PostActions(
        api: actions,
        child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: ProfilePage(uid: '12', getJson: get))));
    await tester.pumpAndSettle();
    expect(headerFetches, 1);
    final button = find.byKey(const ValueKey('profile-follow'));
    expect(button, findsOneWidget);
    await tester.tap(button);
    await tester.pump();
    await tester.tap(button);
    await tester.pump();
    expect(writes, ['/api/friendships/create']);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.descendant(of: button, matching: find.text('已关注')),
        findsOneWidget);
    expect(find.widgetWithText(SnackBar, '已关注'), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('取消关注'));
    await tester.pumpAndSettle();
    expect(writes, ['/api/friendships/create', '/api/friendships/destory']);
    expect(
        find.descendant(of: button, matching: find.text('关注')), findsOneWidget);
  });
  testWidgets(
      'self profile and unknown relationship do not expose follow action',
      (tester) async {
    for (final owner in ['12', '7']) {
      Future<Map<String, dynamic>> get(Uri uri) async {
        if (uri.path == '/api/config')
          return {
            'ok': 1,
            'data': {'uid': owner, 'login': true, 'st': 't'}
          };
        return {
          'ok': 1,
          'data': {
            'userInfo': {
              'id': '12',
              'screen_name': '作者',
              if (owner == '12') 'following': false
            }
          }
        };
      }

      await tester.pumpWidget(PostActions(
          api: PostActionsApi(
              getJson: get,
              postForm: (_, __) async => throw StateError('unexpected write')),
          child: MaterialApp(
              home:
                  ProfilePage(key: ValueKey(owner), uid: '12', getJson: get))));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('profile-follow')), findsNothing);
    }
  });

  testWidgets(
      'mutual follow shows 互相关注 and unfollowing follower shows 回关 and 关注了你',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var following = true;
    final name = List.filled(40, '长').join();
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/api/config') {
        return {
          'ok': 1,
          'data': {'uid': '7', 'login': true, 'st': 't'}
        };
      }
      if (uri.host == 'weibo.com') return {'ok': 0};
      return {
        'ok': 1,
        'data': {
          'userInfo': {
            'id': '12',
            'screen_name': name,
            'following': following,
            'follow_me': true,
          }
        }
      };
    }

    final actions = PostActionsApi(
      getJson: get,
      postForm: (_, __) async {
        following = !following;
        return {'ok': 1};
      },
    );

    await tester.pumpWidget(PostActions(
      api: actions,
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: ProfilePage(uid: '12', getJson: get),
      ),
    ));
    await tester.pumpAndSettle();

    final button = find.byKey(const ValueKey('profile-follow'));
    expect(find.descendant(of: button, matching: find.text('互相关注')),
        findsOneWidget);
    expect(find.byIcon(Icons.swap_horiz_rounded), findsOneWidget);
    final badge = find.byKey(const ValueKey('profile-follows-you'));
    final followers = find.bySemanticsLabel(RegExp(r'^粉丝 '));
    final headerName = find.text(name);
    final header = find.ancestor(of: headerName, matching: find.byType(Column)).at(1);
    final initialHeight = tester.getSize(header).height;
    final initialName = tester.getRect(headerName);
    final initialStats = tester.getRect(followers);
    expect(badge, findsNothing);

    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消关注'));
    await tester.pumpAndSettle();

    expect(
        find.descendant(of: button, matching: find.text('回关')), findsOneWidget);
    expect(badge, findsOneWidget);
    expect(find.text('关注了你'), findsOneWidget);
    final statsRow = find.ancestor(of: badge, matching: find.byType(Row)).first;
    expect(find.descendant(of: statsRow, matching: followers), findsOneWidget);
    expect(find.descendant(of: statsRow, matching: headerName), findsNothing);
    expect(tester.getRect(badge).right, tester.getRect(statsRow).right);
    expect(tester.getSize(header).height, initialHeight);
    expect(tester.getRect(headerName), initialName);
    expect(tester.getRect(followers), initialStats);

    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.descendant(of: button, matching: find.text('互相关注')),
        findsOneWidget);
    expect(badge, findsNothing);
  });

  testWidgets(
      'desktop follow_me true supplies the badge and actions despite mobile false',
      (tester) async {
    var following = false;
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/api/config') {
        return {
          'ok': 1,
          'data': {'uid': '7', 'login': true, 'st': 't'}
        };
      }
      if (uri.path == '/ajax/profile/info') {
        return {
          'ok': 1,
          'data': {
            'user': {'id': 12, 'following': following, 'follow_me': true},
            'tabList': <Object>[],
          }
        };
      }
      if (uri.path == '/ajax/profile/detail') {
        return {'ok': 1, 'data': <String, dynamic>{}};
      }
      return {
        'ok': 1,
        'data': {
          'userInfo': {
            'id': '12',
            'screen_name': '桌面互关',
            'following': following,
            'follow_me': false,
          }
        }
      };
    }

    await tester.pumpWidget(PostActions(
      api: PostActionsApi(
          getJson: get,
          postForm: (_, __) async {
            following = true;
            return {'ok': 1};
          }),
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: ProfilePage(uid: '12', getJson: get),
      ),
    ));
    await tester.pumpAndSettle();

    final badge = find.byKey(const ValueKey('profile-follows-you'));
    final button = find.byKey(const ValueKey('profile-follow'));
    expect(badge, findsOneWidget);
    expect(
        find.descendant(of: button, matching: find.text('回关')), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('互相关注'), findsOneWidget);
    expect(badge, findsNothing);
  });
}
