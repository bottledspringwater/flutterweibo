import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/detail/edit_history.dart';
import 'package:flutterweibo/detail/edit_history_page.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/emoji/safe_emoji_text.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/grouped_repost_card.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/ui_text.dart';

void main() {
  setUp(() {
    EditHistoryStore.instance.clearForTest();
  });

  Widget app(Widget home) => MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      );

  const edited = WeiboPost(id: '9002', author: '作者', text: '', editCount: 1);

  test('diff keeps words, links, emoticons and grapheme clusters intact', () {
    const equal = EditDiffOp.equal;
    const del = EditDiffOp.delete;
    const add = EditDiffOp.insert;
    for (final (before, after) in [
      ('旧', '新'),
      ('test_v12', 'test_v13'),
      ('[微笑]', '[笑哭]'),
      ('👨‍👩‍👧‍👦', '👨‍👩‍👧'),
      ('🏳️‍🌈', '🏳️'),
      ('1️⃣', '2️⃣'),
      ('https://t.cn/abc', 'https://t.cn/abd'),
    ]) {
      final diff = computeEditTextDiff('前$before 后', '前$after 后');
      expect(diff.map((s) => (s.op, s.text)), [
        (equal, '前'),
        (del, before),
        (add, after),
        (equal, ' 后'),
      ]);
    }
    final diff = computeEditTextDiff('旧中甲', '新中乙');
    expect(diff.map((s) => (s.op, s.text)), [
      (del, '旧'),
      (add, '新'),
      (equal, '中'),
      (del, '甲'),
      (add, '乙'),
    ]);
    expect(computeEditTextDiff('', ''), isEmpty);
    expect(computeEditTextDiff('原文', '').single.op, del);
    expect(computeEditTextDiff('原文', '原文').single.op, equal);
    final large = computeEditTextDiff('前${'甲' * 700}后', '前${'乙' * 700}后');
    expect(large.map((s) => s.op), [equal, del, add, equal]);
  });

  test('edit flags apply only when the count is missing', () {
    int count(Map<String, dynamic> fields) => WeiboPost.fromJson({
          'idstr': '9100',
          'text_raw': '正文',
          'user': {'idstr': '10', 'screen_name': '作者'},
          ...fields,
        }).editCount;

    const config = {'edited': true};
    expect(count({'edit_config': config}), 1);
    expect(count({'edited': true}), 1);
    expect(count({'edit_count': 0, 'edit_config': config}), 0);
  });

  test('media reconciliation keeps the larger fallback edit count', () {
    const post = WeiboPost(id: '9002', author: '作者', text: '');
    expect(reconcilePostMedia(post, edited).editCount, 1);
  });

  const rawTime = 'Sat Dec 05 15:10:00 +0800 2026';
  String timestamp(WidgetTester tester) =>
      ui(tester.element(find.byType(Scaffold)), formatWeiboTime(rawTime));

  testWidgets('timeline edit label follows time and opens the post',
      (tester) async {
    var opened = 0;
    await tester.pumpWidget(app(Scaffold(
      body: PostCard(
        post: const WeiboPost(
          id: '9101',
          author: '作者',
          text: '正文',
          rawTime: rawTime,
          source: 'iPhone',
          region: '上海',
          editCount: 1,
        ),
        onOpen: () => opened++,
      ),
    )));
    final expected = '${timestamp(tester)} · 已编辑 · iPhone · 上海';
    final metadata = find.byWidgetPredicate(
        (w) => w is SafeEmojiText && w.data == expected);
    expect(metadata, findsOneWidget);
    await tester.tap(metadata);
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(find.byType(EditHistoryPage), findsNothing);
  });

  testWidgets('edited quotes show the label with or without time',
      (tester) async {
    for (final time in ['', rawTime]) {
      await tester.pumpWidget(app(Scaffold(
        body: PostCard(
          post: WeiboPost(
            id: '9102',
            author: '转发者',
            text: '转发',
            retweet: WeiboPost(
              id: '9103',
              author: '作者',
              text: '正文',
              rawTime: time,
              editCount: 1,
            ),
          ),
        ),
      )));
      final expected = time.isEmpty ? '已编辑' : '${timestamp(tester)} · 已编辑';
      expect(find.byWidgetPredicate(
          (w) => w is SafeEmojiText && w.data == expected), findsOneWidget);
    }
  });

  testWidgets('grouped reposts show edits beside the reposter time',
      (tester) async {
    await tester.pumpWidget(app(Scaffold(
      body: GroupedRepostCard(
        posts: const [
          WeiboPost(
            id: '9104',
            author: '转发者',
            text: '转发',
            rawTime: rawTime,
            editCount: 1,
            retweet: WeiboPost(id: '9105', author: '作者', text: '正文'),
          ),
        ],
        buildPost: (post) => PostCard(post: post),
        readingKey: (id) => ValueKey(id),
      ),
    )));
    expect(find.text('${timestamp(tester)} · 已编辑'), findsOneWidget);
  });

  testWidgets('feed metadata opens post, detail badge opens history',
      (tester) async {
    var opened = 0;
    await tester.pumpWidget(app(Scaffold(
        body: PostCard(
      post: const WeiboPost(
          id: '9003', author: '作者', text: '新', source: 'iPhone'),
      onOpen: () => opened++,
    ))));
    expect(find.textContaining('已编辑'), findsNothing);
    EditHistoryStore.instance.recordSnapshots(
        '9003',
        const [
          EditHistoryEntry(text: '新'),
          EditHistoryEntry(text: '旧'),
        ],
        verified: true);
    await tester.pumpAndSettle();
    final metadata = find.byWidgetPredicate(
        (w) => w is SafeEmojiText && w.data == 'iPhone · 已编辑');
    expect(tester.widget<SafeEmojiText>(metadata).style?.fontSize, 11);
    await tester.tap(metadata);
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(find.byType(EditHistoryPage), findsNothing);

    await tester.pumpWidget(app(const Scaffold(
        body: PostCard(
      post: edited,
      detailLayout: true,
    ))));
    await tester.tap(find.byKey(const ValueKey('detail-post-edited-badge')));
    await tester.pumpAndSettle();
    expect(find.byType(EditHistoryPage), findsOneWidget);
  });

  testWidgets('edited post with no text or media has history in more menu',
      (tester) async {
    final api = PostDetailApi(getJson: (uri) async {
      if (uri.path == '/statuses/show') {
        return {
          'ok': 1,
          'data': {
            'idstr': edited.id,
            'text_raw': '',
            'edit_count': 1,
            'user': {'idstr': '42', 'screen_name': edited.author},
          }
        };
      }
      if (uri.path == '/ajax/statuses/editHistory') {
        return {'ok': 1, 'statuses': []};
      }
      return {
        'ok': 1,
        'data': {'data': []}
      };
    });
    await tester.pumpWidget(app(PostDetailPage(initial: edited, api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看编辑记录'));
    await tester.pumpAndSettle();
    expect(find.byType(EditHistoryPage), findsOneWidget);
  });

  testWidgets('a mention cannot take the digit from a keycap', (tester) async {
    await tester.pumpWidget(app(EditHistoryPage(
      post: edited,
      loadHistory: () async => const [
        EditHistoryEntry(text: '@user1️⃣ @valid'),
        EditHistoryEntry(text: ''),
      ],
    )));
    await tester.pumpAndSettle();
    final chips = find.descendant(
        of: find.byKey(const ValueKey('edit-history-diff-text-0')),
        matching: find.byType(EmojiText));
    expect(tester.widgetList<EmojiText>(chips).map((w) => w.text), ['@valid']);
  });

  testWidgets('a fully deleted body retains its text and original link target',
      (tester) async {
    Uri? opened;
    await tester.pumpWidget(app(PostEmbedScope(
      onOpenWeb: (_, uri) => opened = uri,
      child: EditHistoryPage(
        post: edited,
        loadHistory: () async => const [
          EditHistoryEntry(text: ''),
          EditHistoryEntry(
              text: '旧正文链接', shortLinks: {'3:5': 'https://t.cn/abc'}),
        ],
      ),
    )));
    await tester.pumpAndSettle();
    final diff = find.byKey(const ValueKey('edit-history-diff-text-0'));
    final root = tester.widget<Text>(diff).textSpan! as TextSpan;
    final deleted = root.children!.whereType<TextSpan>().first;
    expect(deleted.text, '旧正文');
    expect(deleted.style?.decoration, TextDecoration.lineThrough);
    await tester
        .tap(find.descendant(of: diff, matching: find.byType(EmojiText)));
    await tester.pumpAndSettle();
    expect(opened, Uri.parse('https://t.cn/abc'));
    expect(find.byType(PostCard), findsNothing);
  });

  testWidgets('only newer versions highlight text and image changes',
      (tester) async {
    await tester.pumpWidget(app(EditHistoryPage(
        post: edited,
        loadHistory: () async => const [
              EditHistoryEntry(text: '新正文', imageUrls: [
                'https://wx1.sinaimg.cn/large/new.jpg',
                'https://wx1.sinaimg.cn/large/same.jpg?size=1',
              ]),
              EditHistoryEntry(text: '旧正文', imageUrls: [
                'https://wx2.sinaimg.cn/orj360/old.jpg',
                'https://wx2.sinaimg.cn/orj360/same.jpg',
              ]),
            ])));
    await tester.pumpAndSettle();
    final rich = tester
        .widget<Text>(find.byKey(const ValueKey('edit-history-diff-text-0')));
    final spans = (rich.textSpan! as TextSpan).children!.whereType<TextSpan>();
    TextStyle? style(String text) =>
        spans.singleWhere((s) => s.text == text).style;
    expect(style('旧')?.decoration, TextDecoration.lineThrough);
    expect(style('旧')?.backgroundColor, isNotNull);
    expect(style('新')?.backgroundColor, isNotNull);
    expect(style('正文')?.backgroundColor, isNull);
    expect(find.byKey(const ValueKey('edit-history-img-added-0-0')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('edit-history-img-removed-0-0')),
        findsOneWidget);
    expect(find.text('新增'), findsOneWidget);
    expect(find.text('已移除'), findsOneWidget);
    expect(find.text('原始版本'), findsOneWidget);
    expect(
        find.byKey(const ValueKey('edit-history-diff-text-1')), findsNothing);
    expect(tester.widget<EmojiText>(find.byType(EmojiText)).text, '旧正文');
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
      expect(
          restored.emojiImages['[微笑]'], 'https://face.t.sinajs.cn/smile.png');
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

    test('WeiboPost.fromJson ignores edit_at alone and counts real edit_count',
        () {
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

    test('fetchWeiboEditHistory queries mid and paginates until total',
        () async {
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
        expect(find.text('点击还原查看'), findsNothing);

        // Tap the original version card to open the full restored post view.
        await tester.tap(find.text('原始版本'));
        await tester.pumpAndSettle();

        // Restored PostCard should render the author, original text, AppBar title,
        // and hide the blue "已编辑" badge inside the restored snapshot.
        final restoredCard = tester.widget<PostCard>(find.byType(PostCard));
        expect(restoredCard.detailLayout, isTrue);
        expect(restoredCard.showMetrics, isFalse);
        expect(restoredCard.showEditBadge, isFalse);
        expect(restoredCard.post.text, '最早发布的原始版本正文');
        expect(find.textContaining('正在还原查看'), findsNothing);
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text('原始版本'),
          ),
          findsOneWidget,
        );
        expect(find.text('地下偶像相关揭示板'), findsOneWidget);
        expect(find.text('已编辑'), findsNothing);

        // Switch directly to the intermediate revision via the version pills.
        await tester.tap(find.text('第 1 次编辑'));
        await tester.pumpAndSettle();

        final switchedCard = tester.widget<PostCard>(find.byType(PostCard));
        expect(switchedCard.post.text, '第一次编辑的中间版本');
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text('第 1 次编辑'),
          ),
          findsOneWidget,
        );
      },
    );
  });
}
