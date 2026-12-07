import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/text/mention_profile_page.dart';
import 'package:flutterweibo/text/mention_links.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';

Map<String, dynamic> users(List<(String, String)> rows) => {
      'ok': 1,
      'data': {
        'cards': [
          for (final row in rows)
            {
              'user': {'idstr': row.$1, 'screen_name': row.$2}
            }
        ]
      }
    };
void main() {
  test('resolver chooses unique exact nickname rather than first search result',
      () async {
    final resolver = MentionUserResolver(SearchApi(getJson: (uri) async {
      expect(uri.queryParameters['containerid'], '100103type=3&q=Alice');
      return users([('1', 'Alice fan'), ('2', 'Alice')]);
    }));
    expect((await resolver.resolve('Alice'))?.uid, '2');
  });
  test('ambiguous exact names and fuzzy-only results cannot choose a profile',
      () async {
    for (final rows in [
      [('1', 'Alice'), ('2', 'Alice')],
      [('1', 'Alice fan')]
    ]) {
      expect(
          await MentionUserResolver(
              SearchApi(getJson: (_) async => users(rows))).resolve('Alice'),
          isNull);
    }
  });
  testWidgets('resolved nickname opens a native profile within the same route',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: MentionProfilePage(
            target: const MentionTarget('Alice'),
            getJson: (uri) async => {
                  'ok': 1,
                  'data': {
                    'userInfo': {'id': 2, 'screen_name': 'Alice'}
                  }
                },
            searchJson: (_) async => users([('2', 'Alice')]),
            generation: () => 0)));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(find.byType(SearchPage), findsNothing);
  });
  testWidgets('unresolved nickname falls back to user search', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: MentionProfilePage(
            target: const MentionTarget('Alice'),
            getJson: (_) async => {},
            searchJson: (_) async => users([('1', 'Alice fan')]),
            generation: () => 0)));
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsOneWidget);
    expect(find.byType(ProfilePage), findsNothing);
  });
  testWidgets(
      'network failure offers retry and stale session cannot open profile',
      (tester) async {
    var revision = 0, calls = 0;
    final pending = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(MaterialApp(
        home: MentionProfilePage(
            target: const MentionTarget('Alice'),
            getJson: (_) async => {},
            searchJson: (_) async {
              calls++;
              if (calls == 1) throw const FeedException('offline');
              return pending.future;
            },
            generation: () => revision)));
    await tester.pumpAndSettle();
    expect(find.text('offline'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(calls, 2);
    revision++;
    pending.complete(users([('2', 'Alice')]));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsNothing);
    expect(find.byType(SearchPage), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
  });
  testWidgets(
      'a pending nickname lookup cannot reopen the profile after leaving',
      (tester) async {
    final pending = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(MaterialApp(
        home: MentionProfilePage(
            target: const MentionTarget('Alice'),
            getJson: (_) async => {},
            searchJson: (_) => pending.future,
            generation: () => 0)));
    await tester.pump();
    await tester.pumpWidget(const MaterialApp(home: Text('Returned')));
    pending.complete(users([('2', 'Alice')]));
    await tester.pumpAndSettle();
    expect(find.text('Returned'), findsOneWidget);
    expect(find.byType(ProfilePage), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
