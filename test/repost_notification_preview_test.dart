import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/reading/cached_image.dart';

const original = {
  'idstr': '100',
  'text': '原帖正文',
  'user': {'idstr': '7', 'screen_name': '原作者'},
  'pics': [
    {'url': 'https://example.invalid/original.jpg'}
  ],
};

Map<String, dynamic> notification(MessageKind kind,
        {bool originalMention = false, bool deleted = false}) =>
    {
      'idstr': '200',
      'text': '通知正文',
      'user': {'idstr': '42', 'screen_name': '转发者'},
      if (kind == MessageKind.reposts && !originalMention)
        'retweeted_status': {...original, if (deleted) 'deleted': true},
      if (kind != MessageKind.reposts) 'status': original,
    };

MessagesApi api(Map<String, dynamic> row, {List<Uri>? calls}) {
  Future<Map<String, dynamic>> read(Uri uri) async {
    calls?.add(uri);
    if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '123'};
    if (uri.path == '/statuses/show') return {'ok': 1, 'data': original};
    if (uri.path == '/api/statuses/repostTimeline') {
      return {
        'ok': 1,
        'data': {'data': [], 'max': 0}
      };
    }
    final field = uri.path == '/ajax/statuses/mentions'
        ? 'statuses'
        : uri.path.endsWith('/attitudes')
            ? 'attitudes'
            : 'comments';
    return {
      'ok': 1,
      'data': {
        if (uri.host == 'weibo.com') field: [row] else 'data': [row],
        'maxPage': 1,
        'next_cursor': 0,
      }
    };
  }

  return MessagesApi(getJson: read, getDesktopJson: read);
}

Widget app(MessagesApi api,
        {MessageKind kind = MessageKind.reposts,
        bool embedded = true,
        MentionCategory category = MentionCategory.posts}) =>
    MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        body: MessagesPage(
          api: api,
          kind: kind,
          embedded: embedded,
          embeddedCategory: kind == MessageKind.reposts ? category.index : null,
          onLogin: () async {},
          sessionGeneration: () => 0,
        ),
      ),
    );

void main() {
  for (final embedded in [false, true]) {
    for (final category in [
      MentionCategory.posts,
      MentionCategory.followingPosts
    ]) {
      testWidgets('repost shows its original ($embedded, ${category.name})',
          (tester) async {
        final calls = <Uri>[];
        await tester.pumpWidget(app(
            api(notification(MessageKind.reposts), calls: calls),
            embedded: embedded,
            category: category));
        await tester.pumpAndSettle();
        expect(find.text('通知正文'), findsOneWidget);
        expect(find.text('原作者：原帖正文'), findsOneWidget);
        expect(find.textContaining('转发者：'), findsNothing);
        if (embedded) {
          expect(
              find.byWidgetPredicate((w) =>
                  w is CachedImage &&
                  w.url == 'https://example.invalid/original.jpg'),
              findsOneWidget);
        }
        await tester.tap(find.text('原作者：原帖正文'));
        await tester.pumpAndSettle();
        expect(find.byType(PostDetailPage), findsOneWidget);
        expect(
            calls
                .singleWhere((u) => u.path == '/statuses/show')
                .queryParameters['id'],
            '100');
        expect(
            calls
                .singleWhere((u) => u.path == '/api/statuses/repostTimeline')
                .queryParameters['id'],
            '100');
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final kind in [MessageKind.comments, MessageKind.likes]) {
    testWidgets('${kind.name} keeps its existing original reference',
        (tester) async {
      await tester.pumpWidget(app(api(notification(kind)), kind: kind));
      await tester.pumpAndSettle();
      expect(find.text('原作者：原帖正文'), findsOneWidget);
      expect(find.text('通知正文'), findsOneWidget);
    });
  }

  for (final category in [
    MentionCategory.comments,
    MentionCategory.followingComments
  ]) {
    testWidgets('${category.name} keeps the mentioned comment original',
        (tester) async {
      await tester.pumpWidget(
          app(api(notification(MessageKind.comments)), category: category));
      await tester.pumpAndSettle();
      expect(find.text('通知正文'), findsOneWidget);
      expect(find.text('原作者：原帖正文'), findsOneWidget);
    });
  }

  testWidgets('original mentions do not quote themselves', (tester) async {
    await tester.pumpWidget(app(
        api(notification(MessageKind.reposts, originalMention: true)),
        category: MentionCategory.originalPosts));
    await tester.pumpAndSettle();
    expect(find.text('通知正文'), findsOneWidget);
    expect(find.textContaining('转发者：'), findsNothing);
    expect(find.textContaining('原作者：'), findsNothing);
  });

  testWidgets('deleted original keeps its reference but cannot be opened',
      (tester) async {
    final calls = <Uri>[];
    await tester.pumpWidget(app(
        api(notification(MessageKind.reposts, deleted: true), calls: calls)));
    await tester.pumpAndSettle();
    expect(find.text('原作者：原帖正文'), findsOneWidget);
    expect(find.text('已被删除'), findsOneWidget);
    await tester.tap(find.text('原作者：原帖正文'));
    await tester.pumpAndSettle();
    expect(find.byType(PostDetailPage), findsNothing);
    expect(calls.where((u) => u.path == '/statuses/show'), isEmpty);
  });

  test('cached repost keeps its original reference', () async {
    final entry = (await api(notification(MessageKind.reposts))
            .fetch(MessageKind.reposts, 1))
        .items
        .single;
    final restored = MessageEntry.fromCache(entry.toCache());
    expect(restored.post!.id, '200');
    expect(restored.post!.retweet!.id, '100');
    expect(restored.post!.retweet!.author, '原作者');
    expect(restored.post!.retweet!.text, '原帖正文');
  });
}
