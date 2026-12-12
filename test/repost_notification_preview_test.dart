import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/message_cache.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_controller.dart';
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

  test('WeiboPost parses retweeted_status images from pic_ids, pic_urls, and top-level *_pic',
      () {
    const pid = '006abc123y5678901234567890abcdef';
    final fromPicIds = WeiboPost.fromJson({
      'idstr': '201',
      'text': '转发微博',
      'user': {'idstr': '42', 'screen_name': '转发者'},
      'retweeted_status': {
        'idstr': '101',
        'text': '仅返回 pic_ids 的原帖',
        'user': {'idstr': '7', 'screen_name': '原作者'},
        'pic_ids': [pid],
      },
    });
    expect(fromPicIds.retweet!.images, hasLength(1));
    expect(fromPicIds.retweet!.images.single.picId, pid);
    expect(fromPicIds.retweet!.images.single.thumbnailUrl,
        contains('/orj360/$pid.jpg'));

    final fromPicUrls = WeiboPost.fromJson({
      'idstr': '202',
      'text': '转发微博',
      'user': {'idstr': '42', 'screen_name': '转发者'},
      'retweeted_status': {
        'idstr': '102',
        'text': '仅返回 pic_urls 的原帖',
        'user': {'idstr': '7', 'screen_name': '原作者'},
        'pic_urls': [
          {
            'thumbnail_pic':
                'https://wx1.sinaimg.cn/thumbnail/006abc123456789012345678.jpg',
          }
        ],
      },
    });
    expect(fromPicUrls.retweet!.images, hasLength(1));
    expect(fromPicUrls.retweet!.images.single.thumbnailUrl,
        'https://wx1.sinaimg.cn/thumbnail/006abc123456789012345678.jpg');
    expect(fromPicUrls.retweet!.images.single.viewerUrl,
        'https://wx1.sinaimg.cn/large/006abc123456789012345678.jpg');

    final fromTopLevel = WeiboPost.fromJson({
      'idstr': '203',
      'text': '转发微博',
      'user': {'idstr': '42', 'screen_name': '转发者'},
      'retweeted_status': {
        'idstr': '103',
        'text': '仅返回顶级 *_pic 的原帖',
        'user': {'idstr': '7', 'screen_name': '原作者'},
        'thumbnail_pic': 'https://wx2.sinaimg.cn/thumbnail/abc123.jpg',
        'bmiddle_pic': 'https://wx2.sinaimg.cn/bmiddle/abc123.jpg',
        'original_pic': 'https://wx2.sinaimg.cn/large/abc123.jpg',
      },
    });
    expect(fromTopLevel.retweet!.images, hasLength(1));
    expect(fromTopLevel.retweet!.images.single.thumbnailUrl,
        'https://wx2.sinaimg.cn/bmiddle/abc123.jpg');
    expect(fromTopLevel.retweet!.images.single.fullUrl,
        'https://wx2.sinaimg.cn/large/abc123.jpg');

    final fromThumbOnly = WeiboPost.fromJson({
      'idstr': '204',
      'text': '转发微博',
      'user': {'idstr': '42', 'screen_name': '转发者'},
      'retweeted_status': {
        'idstr': '104',
        'text': '仅返回 thumbnail_pic 的原帖',
        'user': {'idstr': '7', 'screen_name': '原作者'},
        'thumbnail_pic': 'https://wx2.sinaimg.cn/thumbnail/abc123.jpg',
      },
    });
    expect(fromThumbOnly.retweet!.images, hasLength(1));
    expect(fromThumbOnly.retweet!.images.single.thumbnailUrl,
        'https://wx2.sinaimg.cn/thumbnail/abc123.jpg');
    expect(fromThumbOnly.retweet!.images.single.viewerUrl,
        'https://wx2.sinaimg.cn/large/abc123.jpg');
  });

  test('MessagesController refresh preserves cached retweet thumbnail when online omits images',
      () async {
    final dir = await Directory.systemTemp.createTemp('msg_cache_test_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final cache = MessageCache(directory: () async => dir)
        .notifications('123', MessageKind.reposts, MentionCategory.followingPosts);
    final cachedEntry = (await api(notification(MessageKind.reposts)).fetch(
      MessageKind.reposts,
      1,
      mentionCategory: MentionCategory.posts,
    ))
        .items
        .single;
    await cache.write([cachedEntry]);

    final freshSparseRow = {
      'idstr': '200',
      'text': '通知正文（已更新计数或格式）',
      'user': {'idstr': '42', 'screen_name': '转发者'},
      'retweeted_status': {
        'idstr': '100',
        'text': '原帖正文',
        // Desktop mentions payload omits user & pics on the quoted original
      },
    };
    final controller = MessagesController(
      cache: cache,
      load: (_, __) async => MessagePage(
        [
          (await api(freshSparseRow).fetch(
            MessageKind.reposts,
            1,
            mentionCategory: MentionCategory.followingPosts,
          ))
              .items
              .single,
        ],
        sourceIds: const ['200:42'],
        hasMore: false,
      ),
    );
    addTearDown(controller.dispose);
    await controller.open();
    final retweet = controller.items.single.post!.retweet!;
    expect(retweet.author, '原作者');
    expect(retweet.images, hasLength(1));
    expect(retweet.images.single.thumbnailUrl,
        'https://example.invalid/original.jpg');
  });

  testWidgets(
      'MessagesPage retains cached retweet thumbnail after filtered desktop refresh completes',
      (tester) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('msg_widget_cache_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final messageCache = MessageCache(directory: () async => dir);
      final snapshot = messageCache.notifications(
          '123', MessageKind.reposts, MentionCategory.followingPosts);
      final cachedEntry = (await api(notification(MessageKind.reposts)).fetch(
        MessageKind.reposts,
        1,
        mentionCategory: MentionCategory.posts,
      ))
          .items
          .single;
      await snapshot.write([cachedEntry]);

      final freshSparseRow = {
        'idstr': '200',
        'text': '通知正文',
        'user': {'idstr': '42', 'screen_name': '转发者'},
        'retweeted_status': {
          'idstr': '100',
          'text': '原帖正文',
          'user': {'idstr': '7', 'screen_name': '原作者'},
        },
      };
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Scaffold(
          body: MessagesPage(
            api: api(freshSparseRow),
            kind: MessageKind.reposts,
            embedded: true,
            embeddedCategory: MentionCategory.followingPosts.index,
            cache: messageCache,
            cacheUid: '123',
            onLogin: () async {},
            sessionGeneration: () => 0,
          ),
        ),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('原作者：原帖正文'), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) =>
            w is CachedImage &&
            w.url == 'https://example.invalid/original.jpg'),
        findsOneWidget,
      );
    });
  });
}
