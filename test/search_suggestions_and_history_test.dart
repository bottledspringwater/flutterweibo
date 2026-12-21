import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_history_store.dart';
import 'package:flutterweibo/search/search_page.dart';

Map<String, dynamic> suggestions(String field, String keyword,
        {List<Map<String, Object>> users = const []}) =>
    {
      'ok': 1,
      'data': {
        field: [
          {'suggestion': keyword}
        ],
        'users': users,
      },
    };

const suggestedUser = {
  'id': 42,
  'screen_name': 'Suggested account',
  'description': '<b>Account bio</b>',
  'profile_image_url': 'https://example.test/avatar.png',
  'verified': true,
  'verified_type': 0,
  'mbtype': 12,
  'mbrank': 5,
};

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('desktop uses q and parses the official hotquery and user shapes',
      () async {
    final api = SearchApi(getJson: (uri) async {
      expect(uri.host, 'weibo.com');
      expect(uri.path, '/ajax/side/search');
      expect(uri.queryParameters, {'q': 'with space'});
      return suggestions('hotquery', '<em>hot</em> phrase',
          users: [suggestedUser]);
    });
    final result = await api.suggest(' with space ');
    expect(result.keywords, ['hot phrase']);
    final user = result.users.single;
    expect(user.uid, '42');
    expect(user.name, 'Suggested account');
    expect(user.description, 'Account bio');
    expect(user.avatar, 'https://example.test/avatar.png');
    expect(user.identity.verification, Verification.personal);
    expect(user.identity.rank, 5);
  });

  for (final fails in [false, true]) {
    test('mobile fallback after desktop ${fails ? 'failure' : 'empty result'}',
        () async {
      final requests = <Uri>[];
      final api = SearchApi(getJson: (uri) async {
        requests.add(uri);
        if (uri.host == 'weibo.com') {
          if (fails) throw StateError('unavailable');
          return {
            'ok': 1,
            'data': {'hotquery': [], 'users': []}
          };
        }
        expect(uri.host, 'm.weibo.cn');
        expect(uri.path, '/api/search/suggest');
        expect(uri.queryParameters, {'keyword': 'query'});
        return suggestions('suggestion', 'mobile result',
            users: [suggestedUser]);
      });
      final result = await api.suggest('query');
      expect(requests, hasLength(2));
      expect(result.keywords, ['mobile result']);
      expect(result.users.single.uid, '42');
    });
  }

  test('history persists, deduplicates, bounds and isolates owners', () async {
    final store = SearchHistoryStore();
    for (var i = 0; i < 21; i++) {
      await store.record('1', 'term $i');
    }
    await Future.wait([
      store.record('1', ' term 2 '),
      store.record('2', 'account two'),
      store.record(null, 'guest term'),
    ]);
    final reopened = SearchHistoryStore();
    expect(await reopened.read('1'), [
      'term 2',
      'term 20',
      for (var i = 19; i >= 3; i--) 'term $i',
      'term 1'
    ]);
    expect(await reopened.read('2'), ['account two']);
    expect(await reopened.read(null), ['guest term']);
    await reopened.remove('1', 'term 2');
    expect(await reopened.read('1'), isNot(contains('term 2')));
    await reopened.clear('1');
    expect(await reopened.read('1'), isEmpty);
    expect(await reopened.read('2'), ['account two']);
    expect(await reopened.read(null), ['guest term']);
  });

  Widget page(
    Future<Map<String, dynamic>> Function(Uri) get, {
    SearchHistoryStore? history,
    String? uid,
    int Function()? generation,
    SearchKind? kind,
    bool hot = false,
  }) =>
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: SearchPage(
          api: SearchApi(
              getJson: get,
              profileUid: kind == SearchKind.profile ? '9' : null,
              readHistory: kind == SearchKind.history ? () async => [] : null),
          detailApi: PostDetailApi(getJson: get),
          historyStore: history,
          historyUid: uid,
          sessionGeneration: generation,
          initialKind: kind,
          showHotSearch: hot,
          embedded: true,
        ),
      );

  Future<void> type(WidgetTester tester, String value) async {
    await tester.enterText(find.byType(TextField), value);
    await tester.pump();
  }

  testWidgets('debounces and rejects obsolete responses and fallback on switch',
      (tester) async {
    final queries = <String>[];
    final responses = <String, Completer<Map<String, dynamic>>>{};
    var generation = 0;
    await tester.pumpWidget(page((uri) {
      final query =
          (uri.queryParameters['q'] ?? uri.queryParameters['keyword'])!;
      queries.add(query);
      return (responses[query] = Completer()).future;
    }, generation: () => generation));
    await type(tester, 'first');
    await tester.pump(const Duration(milliseconds: 100));
    await type(tester, 'second');
    await tester.pump(const Duration(milliseconds: 449));
    expect(queries, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    expect(queries, ['second']);
    await type(tester, 'third');
    await tester.pump(const Duration(milliseconds: 450));
    responses['third']!.complete(suggestions('hotquery', 'current phrase'));
    await tester.pump();
    responses['second']!.complete(suggestions('hotquery', 'stale phrase'));
    await tester.pump();
    expect(find.text('current phrase'), findsOneWidget);
    expect(find.text('stale phrase'), findsNothing);

    await type(tester, 'previous account');
    await tester.pump(const Duration(milliseconds: 450));
    generation++;
    responses['previous account']!.completeError(StateError('old session'));
    await tester.pump();
    expect(queries, ['second', 'third', 'previous account']);
    expect(find.text('current phrase'), findsNothing);

    await type(tester, 'another account');
    await tester.pump(const Duration(milliseconds: 450));
    generation++;
    responses['another account']!
        .complete(suggestions('hotquery', 'old account phrase'));
    await tester.pump();
    expect(find.text('old account phrase'), findsNothing);
  });

  for (final kind in [SearchKind.profile, SearchKind.history]) {
    testWidgets('${kind.name} does not request global suggestions',
        (tester) async {
      final requests = <Uri>[];
      await tester.pumpWidget(page((uri) async {
        requests.add(uri);
        return {};
      }, kind: kind));
      await type(tester, 'scoped');
      await tester.pump(const Duration(milliseconds: 500));
      expect(requests, isEmpty);
    });
  }

  testWidgets('suggestion selection searches and recalls a stored query',
      (tester) async {
    final searches = <String>[];
    final store = SearchHistoryStore();
    await tester.pumpWidget(page((uri) async {
      if (uri.path == '/ajax/side/search') {
        return suggestions('hotquery', 'suggested phrase');
      }
      searches.add(uri.queryParameters['containerid'] ?? uri.path);
      return {
        'ok': 1,
        'data': {'cards': []}
      };
    }, history: store, uid: '42'));
    await type(tester, 'sug');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    await tester.tap(find.text('suggested phrase'));
    await tester.pumpAndSettle();
    expect(searches.single, contains('q=suggested phrase'));
    expect(await store.read('42'), ['suggested phrase']);
    await tester.tap(find.byIcon(Icons.clear));
    await tester.pumpAndSettle();
    await tester.tap(find.text('suggested phrase'));
    await tester.pumpAndSettle();
    expect(searches, hasLength(2));
  });

  testWidgets('recent searches precede hot topics and support pull to refresh',
      (tester) async {
    final store = SearchHistoryStore();
    await store.record(null, 'guest query');
    var hotReads = 0;
    await tester.pumpWidget(page((uri) async {
      if (uri.path == '/api/container/getIndex') {
        return {
          'ok': 1,
          'data': {'cards': []}
        };
      }
      expect(uri.path, '/ajax/side/hotSearch');
      hotReads++;
      return {
        'ok': 1,
        'data': {
          'realtime': [
            {'word': 'Hot topic', 'rank': 0}
          ]
        },
      };
    }, history: store, hot: true));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('guest query')).dy,
        lessThan(tester.getTopLeft(find.text('Hot topic')).dy));
    await tester.drag(find.text('Hot topic'), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(hotReads, 2);
    await tester.tap(find.text('guest query'));
    await tester.pumpAndSettle();
    expect(find.text('Hot topic'), findsNothing);
    await type(tester, '');
    await tester.pumpAndSettle();
    expect(find.text('Hot topic'), findsOneWidget);
    expect(find.text('guest query'), findsOneWidget);
  });

  testWidgets('suggested user opens the profile route', (tester) async {
    await tester.pumpWidget(page((uri) async => uri.path == '/ajax/side/search'
        ? suggestions('hotquery', 'a phrase', users: [suggestedUser])
        : {'ok': 0}));
    await type(tester, 'suggest');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    expect(find.text('Account bio'), findsOneWidget);
    await tester.tap(find.text('Suggested account'));
    await tester.pumpAndSettle();
    expect(tester.widget<ProfilePage>(find.byType(ProfilePage)).uid, '42');
  });

  testWidgets(
      'history remove and destructive confirmation affect only its owner',
      (tester) async {
    final store = SearchHistoryStore();
    await store.record('1', 'keep until confirm');
    await store.record('1', 'remove this');
    await store.record('2', 'other account');
    await tester.pumpWidget(page((_) async => {}, history: store, uid: '1'));
    await tester.pumpAndSettle();
    expect(find.text('Recent searches'), findsOneWidget);
    expect(find.text('other account'), findsNothing);
    await tester.tap(find.byTooltip('Remove remove this'));
    await tester.pumpAndSettle();
    expect(await store.read('1'), ['keep until confirm']);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Clear recent searches?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await store.read('1'), ['keep until confirm']);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Clear')));
    await tester.pumpAndSettle();
    expect(await store.read('1'), isEmpty);
    expect(await store.read('2'), ['other account']);
  });

  for (final limited in [true, false]) {
    test('desktop suggestion failure still queries mobile (limited=$limited)',
        () async {
      final result = await SearchApi(getJson: (uri) async {
        if (uri.host == 'weibo.com')
          throw FeedException('desktop',
              rateLimited: limited, needsSession: !limited);
        return suggestions('suggestion', 'mobile');
      }).suggest('query');
      expect(result.keywords, ['mobile']);
    });
  }
  test('account change stops suggestion fallback', () async {
    final requests = <Uri>[];
    final api = SearchApi(getJson: (uri) async {
      requests.add(uri);
      throw const FeedException('changed', kind: FeedErrorKind.accountChanged);
    });
    final result = await api.suggest('weibo');
    expect(result.isEmpty, isTrue);
    expect(requests.map((u) => u.host), ['weibo.com']);
  });

  testWidgets('IME composing input does not trigger suggest requests',
      (tester) async {
    final requests = <Uri>[];
    await tester.pumpWidget(page((uri) async {
      requests.add(uri);
      return suggestions('hotquery', 'ok');
    }));
    final field = tester.widget<TextField>(find.byType(TextField));
    field.controller!.value = const TextEditingValue(
      text: 'wei bo',
      selection: TextSelection.collapsed(offset: 6),
      composing: TextRange(start: 0, end: 6),
    );
    field.onChanged?.call('wei bo');
    await tester.pump(const Duration(milliseconds: 500));
    expect(requests, isEmpty);
  });

  test('SearchHistoryStore caps history at 20 items in MRU order', () async {
    final store = SearchHistoryStore();
    addTearDown(store.dispose);

    expect(SearchHistoryStore.maxItems, 20);
    for (var i = 1; i <= 25; i++) {
      await store.record('1', 'term $i');
    }
    var recent = await store.read('1');
    expect(recent, hasLength(20));
    expect(recent.first, 'term 25');
    expect(recent.last, 'term 6');
    expect(recent, isNot(contains('term 5')));

    await store.record('1', 'term 6');
    recent = await store.read('1');
    expect(recent, hasLength(20));
    expect(recent.first, 'term 6');
    expect(recent.last, 'term 7');
  });

  testWidgets(
      'recent searches collapse to two rows by default and toggle cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final store = SearchHistoryStore();
    addTearDown(store.dispose);
    for (var i = 1; i <= 12; i++) {
      await store.record('1', 'multi word recent term $i');
    }

    await tester.pumpWidget(page(
      (_) async => {
        'ok': 1,
        'data': {'realtime': []}
      },
      history: store,
      uid: '1',
      hot: true,
    ));
    await tester.pumpAndSettle();

    final toggle = find.byKey(const ValueKey('search-recent-toggle'));
    final wrap = find.byKey(const ValueKey('search-recent-wrap'));
    expect(toggle, findsOneWidget);
    expect(find.descendant(of: toggle, matching: find.text('Expand')),
        findsOneWidget);
    expect(find.text('multi word recent term 12').hitTestable(), findsOneWidget);
    expect(find.text('multi word recent term 1').hitTestable(), findsNothing);

    final collapsedHeight = tester.getSize(wrap).height;

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.descendant(of: toggle, matching: find.text('Collapse')),
        findsOneWidget);
    expect(find.text('multi word recent term 1').hitTestable(), findsOneWidget);
    final expandedHeight = tester.getSize(wrap).height;
    expect(expandedHeight, greaterThan(collapsedHeight));

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.descendant(of: toggle, matching: find.text('Expand')),
        findsOneWidget);
    expect(find.text('multi word recent term 1').hitTestable(), findsNothing);
    expect(tester.getSize(wrap).height, collapsedHeight);

    await store.clear('1');
    await store.record('1', 'alpha');
    await store.record('1', 'beta');
    await tester.pumpAndSettle();
    expect(toggle, findsNothing);
    expect(find.text('alpha').hitTestable(), findsOneWidget);
    expect(find.text('beta').hitTestable(), findsOneWidget);
  });
}
