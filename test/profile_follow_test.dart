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
    final writes = <String>[];
    final pending = Completer<void>();
    Future<Map<String, dynamic>> get(Uri uri) async {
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
    final button = find.byKey(const ValueKey('profile-follow'));
    expect(button, findsOneWidget);
    await tester.tap(button);
    await tester.pump();
    await tester.tap(button);
    await tester.pump();
    expect(writes, ['/api/friendships/create']);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('已关注'), findsOneWidget);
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
}
