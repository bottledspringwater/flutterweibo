import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

void main() {
  testWidgets(
      'own block exposes unblock and reloads posts only after successful removal',
      (tester) async {
    var blocked = true;
    final writes = <String>[];
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/api/config')
        return {
          'ok': 1,
          'data': {'login': true, 'uid': '7', 'st': 't'}
        };
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '7'};
      if (uri.path == '/ajax/profile/info')
        return {
          'ok': 1,
          'data': {
            'user': {'id': 12},
            'block': blocked,
            'block_me': false
          }
        };
      if (uri.queryParameters['containerid'] == 'posts')
        return {
          'ok': 1,
          'data': {
            'statuses': [
              {
                'idstr': '123',
                'text': 'visible post',
                'user': {'id': 12, 'screen_name': 'Alice'}
              }
            ]
          }
        };
      return {
        'ok': 1,
        'data': {
          'userInfo': {'id': 12, 'screen_name': 'Alice'},
          'tabsInfo': {
            'tabs': [
              {'tab_type': 'weibo', 'containerid': 'posts'}
            ]
          }
        }
      };
    }

    final actions = PostActionsApi(
        getJson: get,
        postForm: (_, __) async => throw StateError('unexpected'),
        desktopGetJson: get,
        desktopPostForm: (uri, body) async {
          writes.add(uri.path);
          expect(body, {'uid': '12'});
          blocked = false;
          return {'ok': 1};
        });
    await tester.pumpWidget(PostActions(
        api: actions,
        child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: ProfilePage(uid: '12', getJson: get))));
    await tester.pumpAndSettle();
    expect(find.text('You blocked this account'), findsOneWidget);
    expect(find.text('visible post'), findsNothing);
    await tester.tap(find.text('Unblock'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Unblock'));
    await tester.pumpAndSettle();
    expect(writes, ['/ajax/statuses/deleteFilters']);
    expect(find.text('You blocked this account'), findsNothing);
    expect(find.text('visible post'), findsOneWidget);
  });
  testWidgets('only explicit remote restrictions show the blocked-by state',
      (tester) async {
    for (final flag in [null, true]) {
      Future<Map<String, dynamic>> get(Uri uri) async {
        if (uri.path == '/api/config')
          return {
            'ok': 1,
            'data': {'login': true, 'uid': '7', 'st': 't'}
          };
        if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '7'};
        if (uri.path == '/ajax/profile/info')
          return {
            'ok': 1,
            'data': {
              'user': {'id': 12},
              if (flag != null) 'block_me': flag
            }
          };
        return {
          'ok': 1,
          'data': {
            'userInfo': {'id': 12, 'screen_name': 'Alice'}
          }
        };
      }

      await tester.pumpWidget(PostActions(
          api: PostActionsApi(
              getJson: get,
              postForm: (_, __) async => throw StateError('unexpected'),
              desktopGetJson: get,
              desktopPostForm: (_, __) async => throw StateError('unexpected')),
          child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home:
                  ProfilePage(key: ValueKey(flag), uid: '12', getJson: get))));
      await tester.pumpAndSettle();
      expect(find.text('This account has restricted interactions with you'),
          flag == true ? findsOneWidget : findsNothing);
    }
  });
}
