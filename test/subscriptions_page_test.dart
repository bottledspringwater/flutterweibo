import 'dart:io';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/ui/app_ui.dart' show AppRow;
import 'dart:async';
import 'package:flutterweibo/identity/identity_display_settings.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/identity/user_name.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/profile/subscription_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/profile/subscriptions_page.dart';

void main() {
  testWidgets(
      'offline subscription restores local outer authors only and issues no requests',
      (tester) async {
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('subscriptions-')))!;
    final reading = ReadingStore(directory: () async => dir)..owner.value = '1';
    final store = SubscriptionStore(
        uid: '1',
        read: (_) async =>
            '{"owner":"1","includeSpecial":true,"users":[{"id":"2","name":"user"}]}',
        write: (_, __) async {});
    addTearDown(() async {
      store.dispose();
      reading.dispose();
      await dir.delete(recursive: true);
    });
    var reads = 0;
    await tester.runAsync(() async {
      final posts = [
        for (final id in ['2', '3'])
          postToSnapshot(WeiboPost(
              id: id, authorUid: id, author: 'name', text: 'offline $id'))
      ];
      await reading
          .saveSharedSnapshot('1', 'subscriptions:local:v1', {'posts': posts});
      await tester.pumpWidget(app(SubscriptionsPage(
          store: store,
          reading: reading,
          autoRefreshOnInit: false,
          api: SubscriptionsApi(
              uid: '1',
              getJson: (_) async {
                reads++;
                return {};
              },
              post: (_, __) async => fail('no write')))));
    });
    for (var i = 0; i < 100 && find.text('offline 2').evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump();
    }
    expect(find.text('offline 2'), findsOneWidget);
    expect(find.text('offline 3'), findsNothing);
    expect(reads, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('unverified special authors never flash into the timeline',
      (tester) async {
    final store = SubscriptionStore(
        uid: '1', read: (_) async => null, write: (_, __) async {});
    addTearDown(store.dispose);
    final membership = Completer<Map<String, dynamic>>();
    var stillSpecial = true;
    final api = SubscriptionsApi(
        uid: '1',
        post: (_, __) async => fail('no writes'),
        getJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '1'};
          if (uri.path == '/api/config/list')
            return {
              'ok': 1,
              'data': {
                'groups': [
                  {'name': '特别关注', 'gid': '987654'}
                ]
              }
            };
          if (uri.path == '/ajax/profile/info') {
            final target = uri.queryParameters['uid'];
            if (target == '3' && stillSpecial) return membership.future;
            return {
              'ok': 1,
              'data': {
                'user': {'idstr': target, 'special_follow': false}
              }
            };
          }
          return {
            'ok': 1,
            'data': {
              'statuses': [
                post('100', '不应闪现的陌生帖子', '99'),
                post('90', '真正特别关注的帖子', '3')
              ],
              'max_id': 0
            }
          };
        });
    await tester.pumpWidget(app(SubscriptionsPage(api: api, store: store)));
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('不应闪现的陌生帖子'), findsNothing);
      expect(find.text('真正特别关注的帖子'), findsNothing);
    }
    membership.complete({
      'ok': 1,
      'data': {
        'user': {'idstr': '3', 'special_follow': true}
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('不应闪现的陌生帖子'), findsNothing);
    expect(find.text('真正特别关注的帖子'), findsOneWidget);
    stillSpecial = false;
    final refresh = tester
        .widget<RefreshIndicator>(find.bySubtype<RefreshIndicator>())
        .onRefresh();
    await tester.pumpAndSettle();
    await refresh;
    expect(find.text('真正特别关注的帖子'), findsNothing);
    expect(find.text('不应闪现的陌生帖子'), findsNothing);
  });

  test('desktop identity mismatch prevents changing special follows', () async {
    final api = SubscriptionsApi(
      uid: '1',
      getJson: (_) async => {'ok': 1, 'data': '99'},
      post: (_, __) async => fail('writes must not cross accounts'),
    );
    await expectLater(api.setSpecial('2', true), throwsA(isA<FeedException>()));
  });

  testWidgets(
      'subscription adds local accounts to a post feed without writing special follows',
      (tester) async {
    final saved = <String, String>{};
    var failStorage = false;
    var storageWrites = 0;
    final store = SubscriptionStore(
        uid: '1',
        read: (key) async => saved[key],
        write: (key, value) async {
          if (failStorage) throw StateError('disk');
          saved[key] = value;
          storageWrites++;
        });
    addTearDown(store.dispose);
    final display = IdentityDisplaySettings(write: (_) async {});
    addTearDown(display.dispose);
    var writes = 0;
    var followingIdentity = <String, dynamic>{
      'mbtype': 12,
      'mbrank': 6,
      'svip': 1,
      'verified': true,
      'verified_type': 2,
    };
    final api = SubscriptionsApi(
        uid: '1',
        getJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '1'};
          if (uri.path == '/ajax/profile/info')
            return {
              'ok': 1,
              'data': {
                'user': {'idstr': '3', 'special_follow': true}
              }
            };
          if (uri.path == '/api/config/list')
            return {
              'ok': 1,
              'data': {
                'groups': [
                  {'name': '特别关注', 'gid': '987654'}
                ]
              }
            };
          if (uri.path == '/feed/group')
            return {
              'ok': 1,
              'data': {
                'statuses': [post('30', '特别关注微博', '3')],
                'max_id': 0
              }
            };
          if (uri.path == '/ajax/statuses/mymblog')
            return {
              'ok': 1,
              'data': {
                'list': [post('40', '本地订阅微博', '2')],
                'bottom_tips_visible': true
              }
            };
          return {
            'ok': 1,
            'data': {
              'follows': {
                'users': [
                  {
                    'idstr': '2',
                    'screen_name': '小林',
                    ...followingIdentity,
                  }
                ],
                'next_cursor': 0
              }
            }
          };
        },
        post: (_, __) async {
          writes++;
          return {'ok': 1, 'result': true};
        });
    await tester.pumpWidget(IdentityDisplayScope(
      settings: display,
      child: app(SubscriptionsPage(api: api, store: store)),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsNothing);
    expect(find.byType(TextField), findsNothing);
    final toolbar = tester.getRect(find.byType(AppBar));
    final feed = tester.getRect(find.byType(ListView));
    expect(feed.top - toolbar.bottom, lessThanOrEqualTo(1));
    expect(find.text('特别关注微博'), findsOneWidget);
    await openManagement(tester);
    expect(find.widgetWithText(UserName, '小林'), findsOneWidget);
    final strings = AppLocalizations.of(tester.element(find.byType(ListView)))!;
    expect(find.byTooltip(strings.identitySvipLevel(6)), findsOneWidget);
    expect(find.byTooltip(strings.identityVerified), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '订阅'));
    await tester.pumpAndSettle();
    expect(store.users.single.id, '2');
    expect(store.users.single.identity.rank, 6);
    final snapshot = saved.values.single;
    await display.setShowMembership(false);
    await tester.pumpAndSettle();
    expect(find.byTooltip(strings.identitySvipLevel(6)), findsNothing);
    expect(find.byTooltip(strings.identityVerified), findsOneWidget);
    await display.setShowMembership(true);
    await tester.pumpAndSettle();
    expect(find.byTooltip(strings.identitySvipLevel(6)), findsOneWidget);
    expect(saved.values.single, snapshot);

    Future<void> refreshAccounts() async {
      final refresh = tester
          .widget<RefreshIndicator>(find.bySubtype<RefreshIndicator>())
          .onRefresh();
      await tester.pumpAndSettle();
      await refresh;
    }

    followingIdentity = {};
    await refreshAccounts();
    expect(find.byTooltip(strings.identitySvipLevel(6)), findsOneWidget);
    expect(storageWrites, 1);
    followingIdentity = {'verified': true, 'verified_type': 0};
    await refreshAccounts();
    expect(find.byTooltip(strings.identitySvipLevel(6)), findsOneWidget);
    expect(store.users.single.identity.rank, 6);
    expect(store.users.single.identity.verification, Verification.personal);
    expect(storageWrites, 2);
    final verifiedSnapshot = saved.values.single;

    followingIdentity = {'mbtype': 0};
    failStorage = true;
    await refreshAccounts();
    expect(find.byTooltip(strings.identitySvipLevel(6)), findsNothing);
    expect(find.byTooltip(strings.identityVerified), findsOneWidget);
    expect(find.text(strings.subscriptionSaveFailed), findsOneWidget);
    expect(store.users.single.identity.rank, 6);
    expect(saved.values.single, verifiedSnapshot);

    failStorage = false;
    await refreshAccounts();
    expect(store.users.single.identity.membership, isNull);
    expect(storageWrites, 3);
    await refreshAccounts();
    expect(storageWrites, 3);
    followingIdentity = {};
    await refreshAccounts();
    expect(find.byTooltip(strings.identitySvipLevel(6)), findsNothing);
    expect(find.byTooltip(strings.identityVerified), findsOneWidget);
    expect(storageWrites, 3);
    final reopened = SubscriptionStore(
        uid: '1',
        read: (key) async => saved[key],
        write: (key, value) async => saved[key] = value);
    addTearDown(reopened.dispose);
    await tester.pumpWidget(IdentityDisplayScope(
      settings: display,
      child: app(SubscriptionsPage(
          key: const ValueKey('reopened'), api: api, store: reopened)),
    ));
    await tester.pumpAndSettle();
    await openManagement(tester);
    expect(reopened.users.single.identity.membership, isNull);
    expect(reopened.users.single.identity.verification, Verification.personal);
    expect(find.byTooltip(strings.identitySvipLevel(6)), findsNothing);
    expect(find.byTooltip(strings.identityVerified), findsOneWidget);
    expect(writes, 0);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.text('本地订阅微博'), findsOneWidget);
    expect(find.text('特别关注微博'), findsOneWidget);
    await openManagement(tester);
    expect(find.text('同时看特别关注'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(tester.getBottomLeft(find.byType(Switch)).dy,
        lessThan(tester.getTopLeft(find.widgetWithText(AppRow, '小林')).dy));
    await tester.tap(find.text('同时看特别关注'));
    await tester.pumpAndSettle();
    expect(reopened.includeSpecial, isFalse);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.text('本地订阅微博'), findsOneWidget);
    expect(find.text('特别关注微博'), findsNothing);
    await openManagement(tester);
    await tester.tap(find.widgetWithText(TextButton, '取消订阅'));
    await tester.pumpAndSettle();
    expect(reopened.users, isEmpty);
    expect(writes, 0);
  });

  testWidgets(
      'autoRefreshOnInit false defers initial subscription fetch until manual refresh',
      (tester) async {
    var postFetches = 0;
    final store = SubscriptionStore(
      uid: '1',
      read: (_) async =>
          '{"owner":"1","includeSpecial":false,"users":[{"id":"2","name":"小林"}]}',
      write: (_, __) async {},
    );
    addTearDown(store.dispose);
    final api = SubscriptionsApi(
      uid: '1',
      getJson: (uri) async {
        if (uri.path == '/ajax/statuses/config') {
          return {'ok': 1, 'data': '1'};
        }
        postFetches++;
        return {
          'ok': 1,
          'data': {
            'list': [post('10', '手动刷新后加载', '2')],
            'bottom_tips_visible': true,
          },
        };
      },
      post: (_, __) async => fail('subscriptions are local only'),
    );

    await tester.pumpWidget(app(SubscriptionsPage(
      api: api,
      store: store,
      autoRefreshOnInit: false,
    )));
    await tester.pumpAndSettle();
    expect(postFetches, 0);
    expect(find.text('准备好了'), findsOneWidget);

    await tester.tap(find.text('刷新'));
    await tester.pumpAndSettle();
    expect(postFetches, 1);
    expect(find.text('手动刷新后加载'), findsOneWidget);
  });

  testWidgets('two mounted pages preserve shared subscriptions on refresh',
      (tester) async {
    String? saved;
    SubscriptionStore open() => SubscriptionStore(
        uid: '1',
        read: (_) async => saved,
        write: (_, value) async => saved = value);
    final store = open();
    addTearDown(store.dispose);
    await store.setIncludeSpecial(false);
    var sparseFirstPage = false;
    var verifiesFirstPage = false;
    SubscriptionsApi api(String id, String name) => SubscriptionsApi(
        uid: '1',
        post: (_, __) async => fail('subscriptions are local only'),
        getJson: (uri) async => switch (uri.path) {
              '/ajax/statuses/config' => {'ok': 1, 'data': '1'},
              '/ajax/profile/followContent' => {
                  'ok': 1,
                  'data': {
                    'follows': {
                      'users': [
                        {
                          'idstr': id,
                          'screen_name': name,
                          if (id != '2' || !sparseFirstPage) ...{
                            'mbtype': 12,
                            'mbrank': 5,
                          },
                          if (id == '2' && verifiesFirstPage) 'verified': true,
                        },
                        if (id == '3')
                          {
                            'idstr': '2',
                            'screen_name': '甲',
                            'mbtype': 0,
                          },
                      ],
                      'next_cursor': 0,
                    }
                  }
                },
              '/api/config/list' => {
                  'ok': 1,
                  'data': {
                    'groups': [
                      {'name': '特别关注', 'gid': '987654'}
                    ]
                  }
                },
              '/feed/group' => {
                  'ok': 1,
                  'data': {'statuses': [], 'max_id': 0}
                },
              _ => {
                  'ok': 1,
                  'data': {'list': [], 'bottom_tips_visible': true}
                },
            });

    await tester
        .pumpWidget(app(SubscriptionsPage(api: api('2', '甲'), store: store)));
    await tester.pumpAndSettle();
    await openManagement(tester);
    final strings = AppLocalizations.of(tester.element(find.byType(ListView)))!;
    expect(find.byTooltip(strings.identityVipLevel(5)), findsOneWidget);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(navigator.push<void>(MaterialPageRoute(
        builder: (_) => SubscriptionsPage(api: api('3', '乙'), store: store))));
    await tester.pumpAndSettle();
    await openManagement(tester);
    for (final name in ['甲', '乙']) {
      await tester.tap(find.descendant(
          of: find.widgetWithText(AppRow, name),
          matching: find.widgetWithText(TextButton, '订阅')));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('同时看特别关注'));
    await tester.pumpAndSettle();
    expect(store.includeSpecial, isTrue);
    navigator.pop();
    await tester.pumpAndSettle();

    sparseFirstPage = true;
    Future<void> refreshAccounts() async {
      final refresh = tester
          .widget<RefreshIndicator>(find.bySubtype<RefreshIndicator>())
          .onRefresh();
      await tester.pumpAndSettle();
      await refresh;
    }

    await refreshAccounts();
    expect(
        find.descendant(
            of: find.widgetWithText(AppRow, '甲'),
            matching: find.byTooltip(strings.identityVipLevel(5))),
        findsNothing);
    verifiesFirstPage = true;
    await refreshAccounts();

    final restored = open();
    addTearDown(restored.dispose);
    await restored.initialize();
    expect(restored.includeSpecial, isTrue);
    expect(restored.users.map((user) => user.id), ['2', '3']);
    expect(restored.users.first.identity.membership, isNull);
    expect(restored.users.first.identity.verification, Verification.generic);
    expect(restored.users.last.identity.rank, 5);
  });

  testWidgets(
      'account search can subscribe a result and keeps bottom tab style',
      (tester) async {
    final store = SubscriptionStore(
        uid: '1', read: (_) async => null, write: (_, __) async {});
    addTearDown(store.dispose);
    final queries = <String>[];
    final api = SubscriptionsApi(
        uid: '1',
        getJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '1'};
          if (uri.path == '/api/config/list')
            return {
              'ok': 1,
              'data': {
                'groups': [
                  {'name': '特别关注', 'gid': '987654'}
                ]
              }
            };
          if (uri.path == '/feed/group')
            return {
              'ok': 1,
              'data': {'statuses': [], 'max_id': 0}
            };
          if (uri.path == '/api/container/getIndex') {
            queries.add(uri.queryParameters['containerid']!);
            return {
              'ok': 1,
              'data': {
                'cards': uri.queryParameters['page'] == '1'
                    ? [
                        {
                          'user': {
                            'idstr': '4',
                            'screen_name': '小雨',
                            'mbtype': 12,
                            'mbrank': 5,
                          }
                        }
                      ]
                    : []
              }
            };
          }
          return {
            'ok': 1,
            'data': {
              'follows': {'users': [], 'next_cursor': 0}
            }
          };
        },
        post: (_, __) async => fail('subscriptions are local only'));
    await tester.pumpWidget(app(SubscriptionsPage(api: api, store: store)));
    await tester.pumpAndSettle();
    await openManagement(tester);
    expect(find.byType(Switch), findsOneWidget);
    await tester.enterText(find.byType(TextField), '小雨');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(queries, isNotEmpty);
    expect(queries.first, contains('小雨'));
    expect(find.widgetWithText(UserName, '小雨'), findsOneWidget);
    final strings = AppLocalizations.of(tester.element(find.byType(ListView)))!;
    expect(find.byTooltip(strings.identityVipLevel(5)), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '订阅'));
    await tester.pumpAndSettle();
    expect(store.users.single.id, '4');
    expect(store.users.single.identity.rank, 5);
    expect(find.widgetWithText(TextButton, '取消订阅'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Map<String, dynamic> post(String id, String text, String uid) => {
      'idstr': id,
      'text_raw': text,
      'created_at': '2026-11-25T22:00:00+08:00',
      'user': {'idstr': uid, 'screen_name': '作者$uid'}
    };
Widget app(Widget page) => MaterialApp(
    locale: const Locale('zh'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates
    ],
    home: page);

Future<void> openManagement(WidgetTester tester) async {
  final trigger = find.byTooltip('管理订阅');
  expect(trigger, findsOneWidget);
  await tester.tap(trigger);
  await tester.pumpAndSettle();
  expect(find.byType(BottomSheet), findsNothing);
  expect(find.byType(TextField), findsOneWidget);
}
