import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/identity/user_name.dart';
import 'package:flutterweibo/profile/new_followers_api.dart';
import 'package:flutterweibo/profile/new_followers_page.dart';

Widget screen(NewFollowersApi api) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: NewFollowersPage(api: api),
    );

Map<String, dynamic> response(String id, String name) => {
      'ok': 1,
      'new_follows': {
        'list': [
          {'idstr': id, 'screen_name': name}
        ]
      },
    };

void main() {
  testWidgets('duplicate continuation clears a revoked membership only',
      (tester) async {
    final next = Completer<Map<String, dynamic>>();
    final api = NewFollowersApi(
        uid: '42',
        getJson: (uri) async {
          if (uri.path == '/ajax/statuses/config') {
            return {'ok': 1, 'data': '42'};
          }
          if (uri.queryParameters['page'] == '2') return next.future;
          return {
            'ok': 1,
            'new_follows': {
              'list': [
                {
                  'idstr': '11',
                  'screen_name': 'New fan',
                  'mbtype': 12,
                  'mbrank': 4,
                  'svip': 1,
                  'verified': true,
                },
              ],
            },
          };
        });
    await tester.pumpWidget(screen(api));
    await tester.pump();
    expect(find.widgetWithText(UserName, 'New fan'), findsOneWidget);
    expect(find.byTooltip('SVIP 4'), findsOneWidget);
    expect(find.text('V'), findsOneWidget);

    next.complete({
      'ok': 1,
      'new_follows': {
        'list': [
          {
            'idstr': '11',
            'screen_name': 'New fan',
            'mbtype': 0,
          },
        ],
      },
    });
    await tester.pumpAndSettle();
    expect(find.byTooltip('SVIP 4'), findsNothing);
    expect(find.text('V'), findsOneWidget);
  });

  testWidgets('short lists automatically continue and duplicate pages stop',
      (tester) async {
    final pages = <int>[];
    final api = NewFollowersApi(
        uid: '42',
        getJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '42'};
          final page = int.parse(uri.queryParameters['page']!);
          pages.add(page);
          return response(page == 1 ? '11' : '12',
              page == 1 ? 'First new fan' : 'Second new fan');
        });
    await tester.pumpWidget(screen(api));
    await tester.pumpAndSettle();
    expect(pages, [1, 2, 3]);
    expect(find.text('First new fan'), findsOneWidget);
    expect(find.text('Second new fan'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(pages, [1, 2, 3]);
  });

  testWidgets('failed continuation preserves rows and waits for explicit retry',
      (tester) async {
    final pages = <int>[];
    var failed = false;
    final api = NewFollowersApi(
        uid: '42',
        getJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '42'};
          final page = int.parse(uri.queryParameters['page']!);
          pages.add(page);
          if (page == 1) return response('11', 'Preserved fan');
          if (!failed) {
            failed = true;
            throw StateError('Temporary failure');
          }
          return {
            'ok': 1,
            'new_follows': {'list': []}
          };
        });
    await tester.pumpWidget(screen(api));
    await tester.pumpAndSettle();
    expect(pages, [1, 2]);
    expect(find.text('Preserved fan'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(pages, [1, 2]);
    await tester.tap(find.widgetWithText(TextButton, '重试'));
    await tester.pumpAndSettle();
    expect(pages, [1, 2, 2]);
    expect(find.text('Preserved fan'), findsOneWidget);
  });

  testWidgets('changing owner discards a pending previous account response',
      (tester) async {
    final oldResponse = Completer<Map<String, dynamic>>();
    final old = NewFollowersApi(
        uid: '42',
        getJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '42'};
          return oldResponse.future;
        });
    final next = NewFollowersApi(
        uid: '43',
        getJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '43'};
          if (uri.queryParameters['page'] == '1')
            return response('13', 'Current account fan');
          return {
            'ok': 1,
            'new_follows': {'list': []}
          };
        });
    await tester.pumpWidget(screen(old));
    await tester.pump();
    await tester.pumpWidget(screen(next));
    await tester.pumpAndSettle();
    oldResponse.complete(response('11', 'Previous account fan'));
    await tester.pumpAndSettle();
    expect(find.text('Current account fan'), findsOneWidget);
    expect(find.text('Previous account fan'), findsNothing);
  });
}
