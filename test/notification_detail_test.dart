import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/detail/sub_comment_sheet.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';

void main() {
  for (final (kind, root, resolved) in [
    (MessageKind.comments, false, false),
    (MessageKind.comments, true, true),
    (MessageKind.reposts, false, true),
  ]) {
    testWidgets(
        'notification opens detail: ${kind.name}, root=$root, resolved=$resolved',
        (tester) async {
      const original = {'idstr': '100', 'text': '原帖'};
      final row = {
        'idstr': '200',
        'text': '通知正文',
        'user': {'idstr': '42', 'screen_name': '读者'},
        if (kind == MessageKind.reposts) 'retweeted_status': original,
        if (kind == MessageKind.comments) 'status': original,
        if (root) 'rootidstr': '300',
      };
      final calls = <Uri>[];
      final api = MessagesApi(
        getDesktopJson: (_) async => throw StateError('unused'),
        getJson: (uri) async {
          calls.add(uri);
          switch (uri.path) {
            case '/message/cmt':
            case '/message/mentionsAt':
              return {
                'ok': 1,
                'data': [row]
              };
            case '/statuses/show':
              return {'ok': 1, 'data': original};
            case '/comments/hotFlowChild':
              return {
                'ok': 1,
                'data': [
                  {...row, 'text': '已读取的目标'}
                ],
              };
            default:
              return {
                'ok': 1,
                'data': {
                  'data': [
                    if (kind == MessageKind.reposts) {...row, 'text': '已读取的目标'},
                  ],
                  'max': 0,
                }
              };
          }
        },
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: MessagesPage(
          kind: kind,
          api: api,
          onLogin: () async {},
          sessionGeneration: () => 0,
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('通知正文'));
      await tester.pumpAndSettle();

      if (root) {
        expect(find.byType(PostDetailPage), findsOneWidget);
        // The original post stays at the top of the inline thread.
        expect(find.text('原帖'), findsWidgets);
        expect(find.text('已读取的目标').hitTestable(), findsOneWidget);
        expect(find.text('收起回复'), findsOneWidget);
        expect(
            calls
                .singleWhere((uri) => uri.path == '/comments/hotFlowChild')
                .queryParameters['cid'],
            '300');
        await tester.pumpWidget(const SizedBox.shrink());
        return;
      }

      expect(
          calls
              .singleWhere((uri) => uri.path == '/statuses/show')
              .queryParameters['id'],
          '100');
      final listPath = kind == MessageKind.reposts
          ? '/api/statuses/repostTimeline'
          : '/comments/hotflow';
      expect(
          calls
              .singleWhere((uri) => uri.path == listPath)
              .queryParameters['id'],
          '100');
      expect(find.text(resolved ? '已读取的目标' : '通知正文').hitTestable(),
          findsOneWidget);
      expect(find.text('来自通知'), resolved ? findsNothing : findsOneWidget);
      final replyCalls =
          calls.where((uri) => uri.path == '/comments/hotFlowChild');
      expect(replyCalls, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
      'long sub-comment notification opens SubCommentSheet, hydrates root, and highlights target',
      (tester) async {
    const original = {'idstr': '100', 'text': '原帖'};
    final targetReply = {
      'idstr': '200',
      'text': '目标楼中楼通知正文',
      'user': {'idstr': '42', 'screen_name': '读者'},
      'status': original,
      'rootidstr': '300',
    };
    final api = MessagesApi(
      getDesktopJson: (_) async => throw StateError('unused'),
      getJson: (uri) async {
        switch (uri.path) {
          case '/message/cmt':
            return {
              'ok': 1,
              'data': [targetReply],
            };
          case '/statuses/show':
            return {'ok': 1, 'data': original};
          case '/comments/hotFlowChild':
            return {
              'ok': 1,
              'total_number': 12,
              'rootComment': {
                'idstr': '300',
                'text': '根评论头部正文',
                'reply_count': 12,
                'user': {'idstr': '99', 'screen_name': '根评论作者'},
              },
              'data': [
                targetReply,
                {
                  'idstr': '201',
                  'text': '另一条楼中楼',
                  'user': {'idstr': '43', 'screen_name': '路人'},
                },
              ],
            };
          default:
            return {
              'ok': 1,
              'data': {'data': const [], 'max': 0},
            };
        }
      },
    );
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: MessagesPage(
        kind: MessageKind.comments,
        api: api,
        onLogin: () async {},
        sessionGeneration: () => 0,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('目标楼中楼通知正文'));
    await tester.pumpAndSettle();

    expect(find.byType(PostDetailPage), findsOneWidget);
    expect(find.byType(SubCommentSheet), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SubCommentSheet),
        matching: find.text('根评论作者'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(SubCommentSheet),
        matching: find.text('根评论头部正文'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(SubCommentSheet),
        matching: find.text('目标楼中楼通知正文'),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
