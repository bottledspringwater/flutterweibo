import 'dart:async';
import 'dart:convert';
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/article_reader_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/cached_image.dart';

const articleUrl =
    'https://weibo.com/ttarticle/p/show?id=2309404991583169675468';
const pollUrl = 'https://weibo.com/p/1001011234';
const article = {
  'object_type': 'article',
  'page_url': articleUrl,
  'page_title': 'Article title',
  'page_desc': 'Article summary',
  'page_pic': {'url': '//wx1.sinaimg.cn/large/cover.jpg'},
  'author_name': 'Article author',
};

Map<String, dynamic> poll([String kind = 'hudongvote']) => {
      'object_type': kind,
      'page_url': pollUrl,
      'card_info': {
        'vote_object': {
          'content': 'Poll title',
          'state': 0,
          'is_multi_select': 1,
          'part_info': '12',
          'vote_list': [
            {'content': 'First option', 'part_num': '9', 'part_ratio': '.75'},
            {'content': 'Second option'},
          ],
        },
      },
    };

Map<String, dynamic> status(Map<String, dynamic> page, {bool quoted = false}) =>
    {
      'id': 42,
      'user': {'screen_name': 'Poster'},
      if (quoted)
        'retweeted_status': {
          'id': 41,
          'user': {'screen_name': 'Original poster'},
          'page_info': page,
        }
      else
        'page_info': page,
    };

WeiboPost roundTrip(WeiboPost post) => postFromSnapshot(
    jsonDecode(jsonEncode(postToSnapshot(post))) as Map<String, dynamic>);

Future<void> mountCard(WidgetTester tester, WeiboPost post,
    {ArticleHtmlLoader? load,
    ValueChanged<Uri>? open,
    ValueNotifier<int>? generation}) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (_, child) => PostEmbedScope(
      loadArticle: load,
      onOpenWeb: (_, uri) => open?.call(uri),
      sessionGeneration: () => generation?.value ?? 0,
      sessionChanges: generation,
      child: child!,
    ),
    home: Scaffold(body: SingleChildScrollView(child: PostCard(post: post))),
  ));
}

void main() {
  test('article and both poll types survive JSON snapshots and legacy caches',
      () {
    final parsed = roundTrip(WeiboPost.fromJson(status(article, quoted: true)));
    expect(parsed.retweet!.article!.title, 'Article title');
    expect(parsed.retweet!.article!.summary, 'Article summary');
    expect(parsed.retweet!.article!.author, 'Article author');
    expect(parsed.retweet!.article!.coverUrl,
        'https://wx1.sinaimg.cn/large/cover.jpg');
    expect(parsed.retweet!.article!.id, '2309404991583169675468');
    expect(parsed.retweet!.article!.url, articleUrl);
    final byType = WeiboPost.fromJson(
        status({...article, 'object_type': 'webpage', 'type': 'article'}));
    expect(byType.article?.title, 'Article title');
    for (final type in ['vote', 'hudongvote']) {
      final model = roundTrip(WeiboPost.fromJson(status(poll(type)))).poll!;
      expect(model.title, 'Poll title');
      expect(model.participants, 12);
      expect(model.multiple, true);
      expect(model.ended, true);
      expect(model.url, pollUrl);
      expect(model.options.first.votes, 9);
      expect(model.options.first.fraction, .75);
      expect(model.options.last.fraction, isNull);
    }
    final legacy = roundTrip(const WeiboPost(id: 'old', author: '', text: ''));
    expect(legacy.article, isNull);
    expect(legacy.poll, isNull);
  });

  test('uses the owning mobile post when the poll link is app-only', () {
    final page = {...poll(), 'page_url': 'sinaweibo://detail?mblogid=41'};
    final original = WeiboPost.fromJson(status(page));
    final quoted = WeiboPost.fromJson(status(page, quoted: true));
    expect(original.poll?.url, 'https://m.weibo.cn/detail/42');
    expect(quoted.retweet?.poll?.url, 'https://m.weibo.cn/detail/41');
  });

  for (final quoted in [false, true]) {
    testWidgets('article and poll cards render (quoted: $quoted)',
        (tester) async {
      await mountCard(
          tester, WeiboPost.fromJson(status(article, quoted: quoted)));
      expect(find.byType(PostArticleCard), findsOneWidget);
      expect(find.text('Article summary'), findsOneWidget);

      Uri? opened;
      await mountCard(
          tester, WeiboPost.fromJson(status(poll(), quoted: quoted)),
          open: (uri) => opened = uri);
      expect(find.byType(PostPollCard), findsOneWidget);
      expect(find.text('Second option'), findsOneWidget);
      expect(find.textContaining('0%'), findsNothing);
      final digits = tester
          .widgetList<Text>(find.descendant(
              of: find.byType(PostPollCard), matching: find.byType(Text)))
          .where((text) => RegExp(r'\d').hasMatch(text.data ?? ''));
      expect(digits, isNotEmpty);
      for (final text in digits) {
        expect(text.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()));
      }
      await tester.tap(find.text('View poll'));
      expect(opened, Uri.parse(pollUrl));
    });
  }

  testWidgets('opens the article with metadata, native text and viewable image',
      (tester) async {
    final response = Completer<String?>();
    await mountCard(tester, WeiboPost.fromJson(status(article)),
        load: (_) => response.future);
    await tester.tap(find.text('Article title'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ArticleReaderPage), findsOneWidget);
    expect(find.text('Article summary'), findsWidgets);
    response.complete('''
      <div class="WB_editor_iframe">
      <p>Native paragraph</p><h2>Native heading</h2>
      <blockquote>Native quote</blockquote>
      <img src="//wx1.sinaimg.cn/large/illustration.jpg">
      </div>
    ''');
    await tester.pumpAndSettle();
    expect(find.text('Native paragraph'), findsOneWidget);
    expect(find.text('Native heading'), findsOneWidget);
    expect(find.text('Native quote'), findsOneWidget);
    final illustration = find.byWidgetPredicate(
      (widget) =>
          widget is CachedImage && widget.url.endsWith('/illustration.jpg'),
    );
    expect(illustration, findsOneWidget);
    await tester.ensureVisible(illustration);
    await tester.tap(illustration);
    await tester.pumpAndSettle();
    final viewer = tester.widget<ImageViewer>(find.byType(ImageViewer));
    expect(viewer.images.single.fullUrl, endsWith('/illustration.jpg'));
  });

  testWidgets('renders an image-only article as native content',
      (tester) async {
    await mountCard(tester, WeiboPost.fromJson(status(article)),
        load: (_) async =>
            '<div class="WB_editor_iframe"><p><img src="//wx1.sinaimg.cn/large/body.jpg"></p></div>');
    await tester.tap(find.text('Article title'));
    await tester.pumpAndSettle();
    expect(
        find.byWidgetPredicate(
          (widget) => widget is CachedImage && widget.url.endsWith('/body.jpg'),
        ),
        findsOneWidget);
    expect(find.text('Read full article on the web'), findsNothing);
  });

  testWidgets('unreadable article keeps summary and opens the web fallback',
      (tester) async {
    Uri? opened;
    await mountCard(tester, WeiboPost.fromJson(status(article)),
        load: (_) async =>
            '<div class="WB_editor_iframe"><p>Preview only</p></div><div class="paywall"></div>',
        open: (uri) => opened = uri);
    await tester.tap(find.text('Article title'));
    await tester.pumpAndSettle();
    expect(find.text('Preview only'), findsNothing);
    final fallback = find.text('Read full article on the web');
    expect(fallback, findsOneWidget);
    await tester.tap(fallback);
    expect(opened, Uri.parse(articleUrl));
  });

  testWidgets('V+ article metadata keeps the preview and uses the web session',
      (tester) async {
    final post = roundTrip(WeiboPost.fromJson({
      ...status({
        'type': 'article',
        'page_url': articleUrl,
        'content1': 'V+ title',
        'content2_html': '<b>V+ summary</b>',
        'user': {'screen_name': 'V+ author'},
      }),
      'mblog_vip_type': 2,
    }));
    expect(post.article?.webOnly, true);
    expect(post.article?.author, 'V+ author');
    var requests = 0;
    await mountCard(tester, post, load: (_) async {
      requests++;
      return null;
    });
    await tester.tap(find.text('V+ title'));
    await tester.pumpAndSettle();
    expect(find.text('V+ summary'), findsOneWidget);
    expect(find.text('Read full article on the web'), findsOneWidget);
    expect(requests, 0);
  });

  test('recognizes only supported official article document URLs', () {
    expect(articleIdFromUrl(Uri.parse(articleUrl)), '2309404991583169675468');
    expect(
      articleIdFromUrl(Uri.parse(
          'https://card.weibo.com/article/m/show/id/2309404991583169675468')),
      '2309404991583169675468',
    );
    expect(
        articleIdFromUrl(Uri.parse(
            articleUrl.replaceFirst('weibo.com', 'weibo.com.example.org'))),
        isNull);
    expect(
        articleIdFromUrl(Uri.parse(articleUrl.replaceFirst('https:', 'http:'))),
        isNull);
  });

  testWidgets('account changes discard an old response and close the reader',
      (tester) async {
    final generation = ValueNotifier(0);
    addTearDown(generation.dispose);
    final response = Completer<String?>();
    await mountCard(tester, WeiboPost.fromJson(status(article)),
        load: (_) => response.future, generation: generation);
    await tester.tap(find.text('Article title'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    generation.value++;
    response.complete(
        '<div class="WB_editor_iframe"><p>Old account body</p></div>');
    await tester.pumpAndSettle();
    expect(find.text('Old account body'), findsNothing);
    expect(find.byType(ArticleReaderPage), findsNothing);
  });

  testWidgets(
      'article reader converts HTML anchors and bare URLs into clickable external links',
      (tester) async {
    final launched = <Uri>[];
    const richArticle = PostArticle(
      title: 'Link article',
      summary: 'See summary link https://example.com/summary。',
      id: '2309404991583169675468',
      url: articleUrl,
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: ArticleReaderPage(
          article: richArticle,
          openExternalLink: (uri) async {
            launched.add(uri);
            return true;
          },
          loadArticle: (_) async => '''
            <div class="WB_editor_iframe">
              <p>点击这里访问 <a href="https://example.com/anchor?a=1">官方主页</a> 查看详情。</p>
              <blockquote>原文直链：https://example.org/bare-url)</blockquote>
              <p><a href="javascript:alert(1)">不安全链接</a></p>
            </div>
          ''',
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap the HTML anchor link inside the paragraph.
    final anchorRich = find.byWidgetPredicate(
      (w) => w is Text && w.textSpan != null && w.textSpan!.toPlainText().contains('官方主页'),
    );
    expect(anchorRich, findsOneWidget);
    final anchorSpan = tester.widget<Text>(anchorRich).textSpan! as TextSpan;
    final clickableAnchor = anchorSpan.children!
        .whereType<TextSpan>()
        .firstWhere((s) => s.text == '官方主页');
    expect(clickableAnchor.recognizer, isNotNull);
    (clickableAnchor.recognizer! as TapGestureRecognizer).onTap!();
    await tester.pump();
    expect(launched, [Uri.parse('https://example.com/anchor?a=1')]);

    // Tap the bare URL inside the quote block (trailing `)` trimmed cleanly).
    final quoteRich = find.byWidgetPredicate(
      (w) =>
          w is Text &&
          w.textSpan != null &&
          w.textSpan!.toPlainText().contains('https://example.org/bare-url'),
    );
    expect(quoteRich, findsOneWidget);
    final quoteSpan = tester.widget<Text>(quoteRich).textSpan! as TextSpan;
    final clickableBare = quoteSpan.children!
        .whereType<TextSpan>()
        .firstWhere((s) => s.text == 'https://example.org/bare-url');
    expect(clickableBare.recognizer, isNotNull);
    (clickableBare.recognizer! as TapGestureRecognizer).onTap!();
    await tester.pump();
    expect(launched.last, Uri.parse('https://example.org/bare-url'));

    // Tap the bare URL inside the article summary (trailing Chinese `。` trimmed).
    final summaryRich = find.byWidgetPredicate(
      (w) =>
          w is Text &&
          w.textSpan != null &&
          w.textSpan!.toPlainText().contains('https://example.com/summary'),
    );
    expect(summaryRich, findsOneWidget);
    final summarySpan = tester.widget<Text>(summaryRich).textSpan! as TextSpan;
    final clickableSummary = summarySpan.children!
        .whereType<TextSpan>()
        .firstWhere((s) => s.text == 'https://example.com/summary');
    (clickableSummary.recognizer! as TapGestureRecognizer).onTap!();
    await tester.pump();
    expect(launched.last, Uri.parse('https://example.com/summary'));

    // Unsafe `javascript:` anchor must NOT become clickable.
    expect(find.text('不安全链接'), findsOneWidget);
    final unsafeText = tester.widget<Text>(find.text('不安全链接'));
    expect(unsafeText.textSpan, isNull);
  });
}
