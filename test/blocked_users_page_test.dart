import 'package:flutterweibo/ui/app_ui.dart' show AppRow;
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/profile/blocked_users_page.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/identity/identity_display_settings.dart';

void main() {
  testWidgets('blocked account names obey the global membership preference',
      (tester) async {
    final settings = IdentityDisplaySettings(write: (_) async {});
    var reads = 0;
    final api = PostActionsApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {'login': true, 'uid': '7'}
            },
        postForm: (_, __) async => throw StateError('unexpected'),
        desktopGetJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '7'};
          reads++;
          return {
            'ok': 1,
            'card_group': [
              {
                'title_sub': 'Alice',
                'user': {
                  'mbtype': 12,
                  'mbrank': 7,
                  'svip': 1,
                  'verified': true,
                  'verified_type': 0
                }
              }
            ],
            'next_cursor': 0,
          };
        });
    await tester.pumpWidget(IdentityDisplayScope(
        settings: settings,
        child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: BlockedUsersPage(actions: api))));
    await tester.pumpAndSettle();
    expect(find.byTooltip('SVIP 7'), findsOneWidget);
    await settings.setShowMembership(false);
    await tester.pump();
    expect(find.byTooltip('SVIP 7'), findsNothing);
    expect(find.byTooltip('Verified account'), findsOneWidget);
    expect(reads, 1);
    await tester.pumpWidget(const SizedBox());
    settings.dispose();
  });
  testWidgets(
      'short lists auto-page, stop on failure and remove only after confirmation and success',
      (tester) async {
    final pages = <String>[];
    var fail = true;
    var writes = 0;
    final pending = Completer<Map<String, dynamic>>();
    final api = PostActionsApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {'login': true, 'uid': '7'}
            },
        postForm: (_, __) async => throw StateError('unexpected'),
        desktopGetJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '7'};
          final page = uri.queryParameters['page']!;
          pages.add(page);
          if (page == '2' && fail)
            throw const FeedException('temporary failure');
          return {
            'ok': 1,
            'card_group': [
              {
                'title_sub': page == '1' && writes == 0 ? 'Alice' : 'Bob',
                'desc1': '微博/互动/关注'
              }
            ],
            'next_cursor': page == '1' && writes == 0 ? 2 : 0,
            'total': 2
          };
        },
        desktopPostForm: (uri, body) async {
          writes++;
          expect(uri.path, '/ajax/setting/deleteFilteredUser');
          expect(body, {'screen_name': 'Alice'});
          return pending.future;
        });
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: BlockedUsersPage(actions: api)));
    await tester.pumpAndSettle();
    expect(pages, ['1', '2']);
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('temporary failure'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(pages, ['1', '2', '2']);
    expect(find.text('Bob'), findsOneWidget);
    final aliceButton = find.descendant(
        of: find.ancestor(
            of: find.text('Alice'), matching: find.byType(AppRow)),
        matching: find.text('Unblock'));
    await tester.tap(aliceButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(writes, 0);
    await tester.tap(aliceButton);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Unblock'));
    await tester.pump();
    expect(writes, 1);
    expect(find.text('Alice'), findsOneWidget);
    pending.complete({'ok': 1});
    await tester.pumpAndSettle();
    expect(pages, ['1', '2', '2', '1']);
    expect(find.text('Alice'), findsNothing);
    expect(find.text('Bob'), findsOneWidget);
  });
}
