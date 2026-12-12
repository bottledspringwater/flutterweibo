import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/detail/edit_history.dart';
import 'package:flutterweibo/detail/edit_history_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

void main() {
  setUp(() {
    EditHistoryStore.instance.clearForTest();
  });

  group('EditHistoryEntry & parsing', () {
    test('parseEditHistoryResponse supports statuses, data.list, and edit_at',
        () {
      final fromStatuses = parseEditHistoryResponse({
        'statuses': [
          {
            'idstr': '1001',
            'text_raw': '修改后的正文',
            'created_at': 'Mon Dec 07 10:30:00 +0800 2026',
            'source': 'iPhone 16 Pro',
            'region_name': '发布于 上海',
          },
          {
            'idstr': '1001',
            'text_raw': '原始正文内容',
            'edit_at': 'Mon Dec 07 09:15:00 +0800 2026',
            'source': 'iPhone 16 Pro',
          },
        ],
      });
      expect(fromStatuses, hasLength(2));
      expect(fromStatuses[0].text, '修改后的正文');
      expect(fromStatuses[0].source, 'iPhone 16 Pro');
      expect(fromStatuses[0].region, '上海');
      expect(fromStatuses[1].text, '原始正文内容');
      expect(fromStatuses[1].rawTime, 'Mon Dec 07 09:15:00 +0800 2026');
      expect(fromStatuses[1].createdAt, isNotNull);

      final fromDataList = parseEditHistoryResponse({
        'data': {
          'list': [
            {
              'idstr': '2002',
              'text_raw': '来自 data.list 的老版本',
              'edit_at': 'Mon Dec 07 08:00:00 +0800 2026',
            },
          ],
        },
      });
      expect(fromDataList, hasLength(1));
      expect(fromDataList.first.text, '来自 data.list 的老版本');
      expect(fromDataList.first.createdAt, isNotNull);
    });

    test('EditHistoryEntry JSON round-trip preserves rich PostImage & legacy',
        () {
      const rich = EditHistoryEntry(
        text: '带图和表情的版本 [微笑]',
        rawTime: 'Mon Dec 07 09:00:00 +0800 2026',
        source: '微博网页版',
        region: '北京',
        emojiImages: {'[微笑]': 'https://face.t.sinajs.cn/smile.png'},
        mentionLinks: {'@好友': '12345'},
        superTopicLinks: {'#测试超话#': '100808abc'},
        shortLinks: {'https://t.cn/abc': '网页链接'},
        images: [
          PostImage(
            thumbnailUrl: 'https://wx1.sinaimg.cn/orj360/pic1.jpg',
            fullUrl: 'https://wx1.sinaimg.cn/large/pic1.jpg',
            liveVideoUrl: 'https://livephoto.us.sinaimg.cn/pic1.mov',
            mediaType: 'livephoto',
            width: 1200,
            height: 900,
            picId: 'pic1',
          ),
        ],
      );

      final restored = EditHistoryEntry.fromJson(rich.toJson());
      expect(restored.text, rich.text);
      expect(restored.source, '微博网页版');
      expect(restored.region, '北京');
      expect(restored.emojiImages['[微笑]'], 'https://face.t.sinajs.cn/smile.png');
      expect(restored.mentionLinks['@好友'], '12345');
      expect(restored.superTopicLinks['#测试超话#'], '100808abc');
      expect(restored.shortLinks['https://t.cn/abc'], '网页链接');
      expect(restored.images, hasLength(1));
      expect(restored.images.first.fullUrl,
          'https://wx1.sinaimg.cn/large/pic1.jpg');
      expect(restored.images.first.isLivePhoto, isTrue);
      expect(restored.images.first.width, 1200);
      expect(restored.images.first.picId, 'pic1');

      // Legacy snapshot format (only bare thumbnail strings in `images`)
      final legacy = EditHistoryEntry.fromJson({
        'text': '旧版缓存记录',
        'raw_time': 'Mon Dec 07 08:30:00 +0800 2026',
        'images': ['https://wx2.sinaimg.cn/orj360/oldpic.jpg'],
      });
      expect(legacy.imageUrls, ['https://wx2.sinaimg.cn/orj360/oldpic.jpg']);
      expect(legacy.images, hasLength(1));
      expect(
        legacy.images.first.fullUrl,
        'https://wx2.sinaimg.cn/large/oldpic.jpg',
      );
    });

    test('EditHistoryEntry.toPost & post_snapshot editCount round-trip', () {
      final base = WeiboPost(
        id: '9001',
        author: '测试博主',
        authorUid: '88888',
        text: '最新版本正文',
        rawTime: 'Mon Dec 07 11:00:00 +0800 2026',
        source: 'iPhone',
        region: '广东',
        editCount: 2,
      );

      final snapshot = postToSnapshot(base);
      final roundTripped = postFromSnapshot(snapshot);
      expect(roundTripped.editCount, 2);

      final oldEntry = EditHistoryEntry(
        text: '最初发布的老版本正文',
        rawTime: 'Mon Dec 07 09:00:00 +0800 2026',
        createdAt: DateTime(2026, 12, 7, 9, 0),
        source: '微博客户端',
      );
      final restoredPost = oldEntry.toPost(base);
      expect(restoredPost.id, base.id);
      expect(restoredPost.author, base.author);
      expect(restoredPost.text, '最初发布的老版本正文');
      expect(restoredPost.source, '微博客户端');
      expect(restoredPost.region, '广东');
      expect(restoredPost.editCount, 0);
    });

    test('WeiboPost.fromJson ignores edit_at alone and counts real edit_count', () {
      final bogusZeroString = WeiboPost.fromJson({
        'idstr': '7001',
        'text_raw': '最近饿得好快',
        'created_at': 'Sat Dec 05 15:10:00 +0800 2026',
        'edit_at': '0',
        'user': {'idstr': '10', 'screen_name': '测试用户'},
      });
      expect(bogusZeroString.editCount, 0);

      final bogusIntAndEmpty = WeiboPost.fromJson({
        'idstr': '7002',
        'text_raw': '最近饿得好快',
        'created_at': 'Sat Dec 05 15:10:00 +0800 2026',
        'edit_at': 0,
        'user': {'idstr': '10', 'screen_name': '测试用户'},
      });
      expect(bogusIntAndEmpty.editCount, 0);

      final explicitZeroWins = WeiboPost.fromJson({
        'idstr': '7002b',
        'text_raw': '最近饿得好快',
        'created_at': 'Sat Dec 05 15:10:00 +0800 2026',
        'edit_count': 0,
        'edit_at': 'Sat Dec 05 15:20:00 +0800 2026',
        'user': {'idstr': '10', 'screen_name': '测试用户'},
      });
      expect(explicitZeroWins.editCount, 0);

      final editAtOnlyNotEdited = WeiboPost.fromJson({
        'idstr': '7003',
        'text_raw': '仅有edit_at的普通微博',
        'created_at': 'Sat Dec 05 15:10:00 +0800 2026',
        'edit_at': 'Sat Dec 05 15:20:00 +0800 2026',
        'user': {'idstr': '10', 'screen_name': '测试用户'},
      });
      expect(editAtOnlyNotEdited.editCount, 0);

      final explicitCount = WeiboPost.fromJson({
        'idstr': '7004',
        'text_raw': '已编辑两次',
        'created_at': 'Sat Dec 05 15:10:00 +0800 2026',
        'edit_count': 2,
        'user': {'idstr': '10', 'screen_name': '测试用户'},
      });
      expect(explicitCount.editCount, 2);
    });

    test(
        'EditHistoryStore ignores unedited posts, deduplicates normalized snapshots, and gates unverified archives',
        () async {
      final store = EditHistoryStore.instance;
      const unedited = WeiboPost(
        id: '7101',
        author: '作者',
        authorUid: '1',
        text: '最近饿得好快\u200B',
        rawTime: 'Sat Dec 05 15:10:00 +0800 2026',
        images: [
          PostImage(
            thumbnailUrl: 'https://wx1.sinaimg.cn/orj360/samepic.jpg',
            fullUrl: 'https://wx1.sinaimg.cn/large/samepic.jpg',
            picId: 'samepic',
          ),
        ],
      );

      store.observePost(
        unedited,
        fetcher: (_) async => const [
          EditHistoryEntry(
            text: '最近饿得好快',
            rawTime: 'Sat Dec 05 15:10:00 +0800 2026',
            images: [
              PostImage(
                thumbnailUrl: 'https://wx3.sinaimg.cn/orj360/samepic.jpg',
                fullUrl: 'https://wx3.sinaimg.cn/large/samepic.jpg',
              ),
            ],
          ),
        ],
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(store.hasLocalHistory(unedited.id), isFalse);
      expect(store.entriesFor(unedited.id), isEmpty);

      // Single unverified snapshot must not trigger 已编辑.
      store.recordSnapshots(
        '7102',
        const [
          EditHistoryEntry(
            text: '唯一正文\r\n第二行',
            rawTime: 'Sat Dec 05 15:10:00 +0800 2026',
          ),
          EditHistoryEntry(
            text: '唯一正文\n\u200B第二行  ',
            rawTime: 'Sat Dec 05 15:10:00 +0800 2026',
          ),
        ],
        verified: false,
      );
      expect(store.entriesFor('7102'), hasLength(1));
      expect(store.hasLocalHistory('7102'), isFalse);

      // Two distinct versions mark the post as genuinely edited.
      store.recordSnapshots(
        '7103',
        const [
          EditHistoryEntry(
            text: '修改后的正文',
            rawTime: 'Sat Dec 05 15:20:00 +0800 2026',
          ),
          EditHistoryEntry(
            text: '最初发布正文',
            rawTime: 'Sat Dec 05 15:10:00 +0800 2026',
          ),
        ],
        editCount: 1,
        verified: true,
      );
      expect(store.hasLocalHistory('7103'), isTrue);
      expect(store.entriesFor('7103'), hasLength(2));

      // Single verified snapshot does not qualify for hasLocalHistory.
      store.recordSnapshots(
        '7104',
        const [
          EditHistoryEntry(
            text: '唯一一条记录',
            rawTime: 'Sat Dec 05 15:10:00 +0800 2026',
          ),
        ],
        editCount: 1,
        verified: true,
      );
      expect(store.hasLocalHistory('7104'), isFalse);

      // Failed or empty remote fetch during observePost must not poison local archive.
      const editedWithBrokenRemote = WeiboPost(
        id: '7105',
        author: '作者',
        authorUid: '1',
        text: '单条正文',
        rawTime: 'Sat Dec 05 15:10:00 +0800 2026',
        editCount: 1,
      );
      store.observePost(
        editedWithBrokenRemote,
        fetcher: (_) async => throw StateError('network'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(store.hasLocalHistory('7105'), isFalse);
      expect(store.entriesFor('7105'), isEmpty);
    });

    test('fetchWeiboEditHistory queries mid and paginates until total', () async {
      final calls = <Uri>[];
      final entries = await fetchWeiboEditHistory((uri) async {
        calls.add(uri);
        final page = uri.queryParameters['page'];
        return {
          'ok': 1,
          'total': 2,
          'statuses': [
            {
              'idstr': '8801',
              'text_raw': page == '1' ? '最新版本' : '原始版本',
              'created_at': page == '1'
                  ? 'Mon Dec 07 10:30:00 +0800 2026'
                  : 'Mon Dec 07 09:30:00 +0800 2026',
            },
          ],
        };
      }, '8801');
      expect(calls.map((u) => '${u.path}?${u.query}'), [
        '/ajax/statuses/editHistory?mid=8801&page=1',
        '/ajax/statuses/editHistory?mid=8801&page=2',
      ]);
      expect(entries.map((e) => e.text), ['最新版本', '原始版本']);
    });
  });

  group('EditHistoryPage old-version restoration', () {
    testWidgets(
      'tapping an older version card restores full PostCard and allows version switching',
      (tester) async {
        final post = WeiboPost(
          id: 'edit_post_1',
          author: '地下偶像相关揭示板',
          authorUid: '123456',
          text: '修改后的当前版本内容',
          rawTime: 'Mon Dec 07 10:30:00 +0800 2026',
          createdAt: DateTime(2026, 12, 7, 10, 30),
          source: 'iPhone 16',
          region: '日本',
          editCount: 2,
        );

        final history = [
          EditHistoryEntry(
            text: '修改后的当前版本内容',
            rawTime: 'Mon Dec 07 10:30:00 +0800 2026',
            createdAt: DateTime(2026, 12, 7, 10, 30),
            source: 'iPhone 16',
          ),
          EditHistoryEntry(
            text: '第一次编辑的中间版本',
            rawTime: 'Mon Dec 07 09:45:00 +0800 2026',
            createdAt: DateTime(2026, 12, 7, 9, 45),
            source: 'iPhone 16',
          ),
          EditHistoryEntry(
            text: '最早发布的原始版本正文',
            rawTime: 'Mon Dec 07 08:20:00 +0800 2026',
            createdAt: DateTime(2026, 12, 7, 8, 20),
            source: 'iPhone 16',
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: EditHistoryPage(
              post: post,
              loadHistory: () async => history,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('编辑记录'), findsOneWidget);
        expect(find.text('当前版本'), findsOneWidget);
        expect(find.text('第 1 次编辑'), findsOneWidget);
        expect(find.text('原始版本'), findsOneWidget);
        expect(find.text('点击还原查看'), findsNWidgets(3));

        // Tap the original version card to open the full restored post view.
        await tester.tap(find.text('原始版本'));
        await tester.pumpAndSettle();

        // Restored PostCard should render the author, original text, banner,
        // and hide the blue "已编辑" badge inside the restored snapshot.
        final restoredCard = tester.widget<PostCard>(find.byType(PostCard));
        expect(restoredCard.detailLayout, isTrue);
        expect(restoredCard.showMetrics, isFalse);
        expect(restoredCard.showEditBadge, isFalse);
        expect(restoredCard.post.text, '最早发布的原始版本正文');
        expect(find.text('正在还原查看 · 原始版本'), findsOneWidget);
        expect(find.text('地下偶像相关揭示板'), findsOneWidget);
        expect(find.text('已编辑'), findsNothing);

        // Switch directly to the intermediate revision via the version pills.
        await tester.tap(find.text('第 1 次编辑'));
        await tester.pumpAndSettle();

        final switchedCard = tester.widget<PostCard>(find.byType(PostCard));
        expect(switchedCard.post.text, '第一次编辑的中间版本');
        expect(find.text('正在还原查看 · 第 1 次编辑'), findsOneWidget);
      },
    );
  });
}
