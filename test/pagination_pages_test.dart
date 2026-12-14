import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/identity/user_name.dart';
import 'package:flutterweibo/profile/profile_people_page.dart';
import 'package:flutterweibo/profile/subscriptions_page.dart';
import 'package:flutterweibo/profile/subscription_store.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/detail/sub_comment_sheet.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_pages.dart';

Widget app(Widget child) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: child,
    );

void main() {
  for (final kind in [ProfilePeopleKind.following, ProfilePeopleKind.fans]) {
    testWidgets('${kind.name} loads the next page by scrolling',
        (tester) async {
      final pages = <String>[];
      await tester.pumpWidget(app(ProfilePeoplePage(
        uid: '1',
        initialKind: kind,
        getJson: (uri) async {
          final page = uri.queryParameters['page']!;
          pages.add(page);
          return {
            'users': [
              for (final id
                  in page == '1' ? List.generate(24, (i) => i + 2) : [25, 99])
                {
                  'idstr': '$id',
                  'screen_name': 'user $id',
                  if (id == 25 && page == '1') ...{
                    'mbtype': 12,
                    'mbrank': 4,
                    'verified': true,
                  },
                  if (id == 25 && page == '2') 'mbtype': 0,
                  if (id == 99) ...{
                    'mbtype': 2,
                    'mbrank': 4,
                    'verified': true,
                    'verified_type': 3,
                  },
                }
            ],
            'ok': 1,
            'next_cursor': page == '1' ? 1 : 0
          };
        },
      )));
      await tester.pumpAndSettle();
      expect(find.text('新粉丝'), findsNothing);
      expect(pages, ['1']);
      await tester.drag(find.byType(ListView), const Offset(0, -4000));
      await tester.pumpAndSettle();
      expect(pages, ['1', '2']);
      final duplicate = find.widgetWithText(UserName, 'user 25');
      expect(duplicate, findsOneWidget);
      expect(tester.widget<UserName>(duplicate).identity.membership, isNull);
      expect(
          tester.widget<UserName>(duplicate).identity.verification, isNotNull);
      final row = find.widgetWithText(UserName, 'user 99');
      expect(row, findsOneWidget);
      expect(
          find.descendant(of: row, matching: find.text('V')), findsOneWidget);
      expect(find.descendant(of: row, matching: find.byType(Tooltip)),
          findsOneWidget);
    });
  }

  testWidgets('subscription account picker loads more without a button tap',
      (tester) async {
    final store = SubscriptionStore(
        uid: '1', read: (_) async => null, write: (_, __) async {});
    await store.setIncludeSpecial(false);
    addTearDown(store.dispose);
    final pages = <String>[];
    await tester.pumpWidget(app(SubscriptionsPage(
        store: store,
        api: SubscriptionsApi(
          uid: '1',
          post: (_, __) async => throw StateError('no writes expected'),
          getJson: (uri) async {
            if (uri.path == '/ajax/statuses/config')
              return {'ok': 1, 'data': '1'};
            final page = uri.queryParameters['page'] ?? '1';
            pages.add(page);
            return {
              'ok': 1,
              'data': {
                'follows': {
                  'users': [
                    for (final id
                        in page == '1' ? List.generate(24, (i) => i + 2) : [99])
                      {
                        'idstr': '$id',
                        'screen_name': 'user $id',
                        'special_follow': false
                      }
                  ],
                  'next_cursor': page == '1' ? 'next' : '0'
                }
              }
            };
          },
        ))));
    await tester.pumpAndSettle();
    expect(pages, isEmpty);
    await tester.tap(find.byTooltip('管理订阅'));
    await tester.pumpAndSettle();
    expect(pages, ['1']);
    await tester.drag(find.byType(ListView), const Offset(0, -4000));
    await tester.pumpAndSettle();
    expect(pages, ['1', '2']);
    expect(find.text('user 99'), findsOneWidget);
  });

  testWidgets('subscription post feed loads more by scrolling', (tester) async {
    final store = SubscriptionStore(
        uid: '1', read: (_) async => null, write: (_, __) async {});
    await store.setIncludeSpecial(false);
    await store.setSubscribed((
      id: '2',
      name: 'author',
      avatar: null,
      special: null,
      identity: const UserIdentity()
    ), true);
    addTearDown(store.dispose);
    final pages = <String>[];
    await tester.pumpWidget(app(SubscriptionsPage(
        store: store,
        api: SubscriptionsApi(
            uid: '1',
            post: (_, __) async => throw StateError('no writes'),
            getJson: (uri) async {
              if (uri.path == '/ajax/statuses/config') {
                return {'ok': 1, 'data': '1'};
              }
              final page = uri.queryParameters['page'] ?? '1';
              pages.add(page);
              return {
                'ok': 1,
                'data': {
                  'list': [
                    for (final id in page == '1'
                        ? List.generate(24, (i) => 100 - i)
                        : [76])
                      {
                        'idstr': '$id',
                        'text_raw': 'subscription post $id',
                        'user': {'idstr': '2', 'screen_name': 'author'}
                      }
                  ],
                  'since_id': page == '1' ? '77' : '76',
                  'bottom_tips_visible': page != '1'
                }
              };
            }))));
    await tester.pumpAndSettle();
    expect(pages, ['1']);
    await tester.drag(find.byType(ListView), const Offset(0, -12000));
    await tester.pumpAndSettle();
    expect(pages, ['1', '2']);
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('subscription post 76'), findsOneWidget);
  });

  testWidgets('inline sub-comments expand, load more pages and collapse',
      (tester) async {
    final cursors = <String?>[];
    Map<String, dynamic> reply(int id) => {
          'idstr': '$id',
          'text': 'reply $id',
          'user': {'screen_name': 'author'}
        };
    await tester.pumpWidget(app(PostDetailPage(
      initial: const WeiboPost(id: '123', author: 'poster', text: 'post body'),
      api: PostDetailApi(getJson: (uri) async {
        switch (uri.path) {
          case '/comments/hotflow':
            return {
              'ok': 1,
              'data': {
                'data': [
                  {
                    'idstr': '7',
                    'text': 'root comment',
                    'total_number': 25,
                    'user': {'screen_name': 'root'},
                    'comments': [reply(10)],
                  }
                ],
                'max': 0,
              }
            };
          case '/comments/hotFlowChild':
            expect(uri.queryParameters['cid'], '7');
            final rawCursor = uri.queryParameters['max_id'];
            final cursor = rawCursor == '0' ? null : rawCursor;
            cursors.add(cursor);
            return {
              'ok': 1,
              'data': [
                for (final id in cursor == null
                    ? List.generate(24, (i) => i + 10)
                    : [99])
                  reply(id)
              ],
              'max_id': cursor == null ? 'next' : '0',
              'max_id_type': 0
            };
          default:
            return {'ok': 0};
        }
      }),
    )));
    await tester.pumpAndSettle();
    expect(find.byType(PostDetailPage), findsOneWidget);
    // The embedded preview reply shows before anything is fetched.
    expect(find.text('reply 10'), findsOneWidget);
    expect(cursors, isEmpty);

    final expand = find.text('查看全部 25 条回复');
    await tester.ensureVisible(expand);
    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(find.byType(SubCommentSheet), findsOneWidget);
    expect(cursors, [null]);
    final sheetScrollable = find
        .descendant(
          of: find.byType(SubCommentSheet),
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('reply 99'),
      300,
      scrollable: sheetScrollable,
    );
    await tester.pumpAndSettle();
    expect(cursors, [null, 'next']);
    expect(find.text('reply 99', skipOffstage: false), findsOneWidget);
    expect(find.text('加载更多', skipOffstage: false), findsNothing);

    await tester.tap(find.byKey(const ValueKey('sub-comment-sheet-close')));
    await tester.pumpAndSettle();
    expect(find.byType(SubCommentSheet), findsNothing);
    expect(find.text('reply 99', skipOffstage: false), findsNothing);
    expect(find.text('reply 11', skipOffstage: false), findsNothing);
    expect(find.text('reply 10', skipOffstage: false), findsOneWidget);
    expect(find.text('查看全部 25 条回复', skipOffstage: false), findsOneWidget);
    // Re-opening within 30s reuses the cached pages immediately.
    await tester.ensureVisible(find.text('查看全部 25 条回复'));
    await tester.tap(find.text('查看全部 25 条回复'));
    await tester.pumpAndSettle();
    expect(find.byType(SubCommentSheet), findsOneWidget);
    final reopenedScrollable = find
        .descendant(
          of: find.byType(SubCommentSheet),
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('reply 99'),
      300,
      scrollable: reopenedScrollable,
    );
    expect(cursors, [null, 'next']);
    expect(find.text('reply 99', skipOffstage: false), findsOneWidget);
  });

  testWidgets('older chat pages retain the current scroll position',
      (tester) async {
    final pending = Completer<Map<String, dynamic>>();
    final cursors = <String?>[];
    await tester.pumpWidget(app(ChatThread(
      chat: (
        id: '9',
        group: true,
        request: false,
        title: 'group',
        preview: '',
        unread: 0,
        avatar: null,
        ext: null
      ),
      api: ChatApi(
          uid: '1',
          sendText: (_, __) async {},
          getJson: (uri) async {
            final cursor = uri.queryParameters['max_mid'];
            cursors.add(cursor);
            if (cursor != null) return pending.future;
            return {
              'ok': 1,
              'data': {
                'msgs': [
                  for (var id = 100; id < 140; id++)
                    {'id': '$id', 'text': 'message $id'}
                ]
              }
            };
          }),
    )));
    await tester.pumpAndSettle();
    final position = tester
        .state<ScrollableState>(find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first)
        .position;
    position.jumpTo(position.maxScrollExtent - 1);
    await tester.pump();
    await tester.pump();
    expect(cursors, [null, '100']);
    final offset = position.pixels;
    final top = tester.getTopLeft(find.text('message 100')).dy;
    pending.complete({
      'ok': 1,
      'data': {
        'msgs': [
          for (var id = 90; id < 100; id++) {'id': '$id', 'text': 'message $id'}
        ]
      }
    });
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(offset, 1));
    expect(tester.getTopLeft(find.text('message 100')).dy, closeTo(top, 1));
    expect(cursors, [null, '100']);
  });
}
