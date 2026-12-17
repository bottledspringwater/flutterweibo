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
    ValueChanged<Uri>? openArticleWeb,
    ValueNotifier<int>? generation}) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (_, child) => PostEmbedScope(
      loadArticle: load,
      onOpenWeb: (_, uri) => open?.call(uri),
      onOpenArticleWeb:
          openArticleWeb == null ? null : (_, uri) => openArticleWeb(uri),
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

  testWidgets(
      'unreadable article keeps preview, shows notice and opens the web fallback',
      (tester) async {
    Uri? opened;
    await mountCard(tester, WeiboPost.fromJson(status(article)),
        load: (_) async =>
            '<div class="WB_editor_iframe"><p>Preview only</p></div><div class="paywall"></div>',
        open: (uri) => opened = uri);
    await tester.tap(find.text('Article title'));
    await tester.pumpAndSettle();
    expect(find.text('Preview only'), findsOneWidget);
    expect(
        find.text(
            'Membership or purchase required. Unlock on Weibo web, then try again.'),
        findsOneWidget);
    final fallback = find.text('Read full article on the web');
    expect(fallback, findsOneWidget);
    await tester.ensureVisible(fallback);
    await tester.tap(fallback);
    expect(opened, Uri.parse(articleUrl));
  });

  testWidgets('both reader web actions prefer the article web callback',
      (tester) async {
    final articleOpens = <Uri>[];
    final embedOpens = <Uri>[];
    await mountCard(tester, WeiboPost.fromJson(status(article)),
        load: (_) async => null,
        open: embedOpens.add,
        openArticleWeb: articleOpens.add);
    await tester.tap(find.byType(PostArticleCard));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byType(AppBar),
      matching: find.byIcon(Icons.open_in_new_rounded),
    ));
    final fallback = find.text('Read full article on the web');
    await tester.ensureVisible(fallback);
    await tester.tap(fallback);
    expect(articleOpens, [Uri.parse(articleUrl), Uri.parse(articleUrl)]);
    expect(embedOpens, isEmpty);
  });

  testWidgets(
      'V+ article attempts authenticated load and renders unlocked or locked preview',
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
    expect(post.article?.webOnly, false);
    expect(post.article?.author, 'V+ author');
    var requests = 0;
    var unlocked = false;
    await mountCard(tester, post, load: (_) async {
      requests++;
      return unlocked
          ? jsonEncode({
              'code': 100000,
              'data': {
                'title': 'V+ title',
                'is_vclub': 1,
                'pay_status': 0,
                'pay_info': {'member': true},
                'content': '<p>Member full content</p>',
              },
            })
          : jsonEncode({
              'code': 100000,
              'data': {
                'title': 'V+ title',
                'is_vclub': 1,
                'pay_status': 0,
                'pay_info': {'pay_text': '以下内容仅V+会员可见', 'member': false},
                'content': '<p>Free intro paragraph</p>',
              },
            });
    });
    await tester.tap(find.text('V+ title'));
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(find.text('V+ summary'), findsOneWidget);
    expect(find.text('Free intro paragraph'), findsOneWidget);
    expect(find.text('以下内容仅V+会员可见'), findsOneWidget);
    expect(find.text('Retry loading'), findsOneWidget);
    expect(find.text('Read full article on the web'), findsOneWidget);

    unlocked = true;
    await tester.ensureVisible(find.text('Retry loading'));
    await tester.tap(find.text('Retry loading'));
    await tester.pumpAndSettle();
    expect(requests, 2);
    expect(find.text('Member full content'), findsOneWidget);
    expect(find.text('Read full article on the web'), findsNothing);
    expect(find.text('Retry loading'), findsNothing);
  });

  testWidgets(
      'non-retryable article hides Retry button instead of rendering it disabled',
      (tester) async {
    await mountCard(
      tester,
      WeiboPost.fromJson(status({
        'type': 'article',
        'page_url': articleUrl,
        'content1': 'Web fallback only',
        'content2_html': 'Summary text',
      })),
    );
    await tester.tap(find.text('Web fallback only'));
    await tester.pumpAndSettle();
    expect(find.text('Retry loading'), findsNothing);
    expect(find.text('Read full article on the web'), findsOneWidget);
  });

  test('recognizes supported HTTP/HTTPS, geoshow, and fragment article URLs',
      () {
    expect(articleIdFromUrl(Uri.parse(articleUrl)), '2309404991583169675468');
    expect(
      articleIdFromUrl(Uri.parse(articleUrl.replaceFirst('https:', 'http:'))),
      '2309404991583169675468',
    );
    expect(
      articleIdFromUrl(Uri.parse(
          'https://card.weibo.com/article/m/show/id/2309404991583169675468')),
      '2309404991583169675468',
    );
    expect(
      articleIdFromUrl(Uri.parse(
          'https://weibo.com/ttarticle/x/m/geoshow/id/2309405375029705048376?domain=sports')),
      '2309405375029705048376',
    );
    expect(
        articleIdFromUrl(Uri.parse(
            articleUrl.replaceFirst('weibo.com', 'weibo.com.example.org'))),
        isNull);
    const id = '2309405375039041568889';
    for (final host in ['weibo.com', 'www.weibo.com', 'm.weibo.cn']) {
      for (final suffix in [
        '?id=$id',
        '#id=$id',
        '#/id=$id',
        '?id=$id#id=1000000001'
      ]) {
        final url = Uri.parse('https://$host/ttarticle/x/m/show$suffix');
        expect(articleIdFromUrl(url), id);
      }
    }
    expect(articleIdFromUrl(Uri.parse('https://media.weibo.cn/article?id=$id')),
        id);
    for (final url in [
      'https://weibo.com:444/ttarticle/x/m/show?id=$id',
      'https://user@media.weibo.cn/article?id=$id',
      'https://weibo.com/ttarticle/x/m/show?id=%FF#id=$id',
      'https://weibo.com/ttarticle/p/show#id=$id',
    ]) {
      expect(articleIdFromUrl(Uri.parse(url)), isNull, reason: url);
    }
  });

  test('resolves prefixed object IDs and matching short article links', () {
    const id = '2309405375039041568889';
    const short = 'https://t.cn/article';
    const long = 'https://media.weibo.cn/article?id=$id';
    final page = {...article, 'page_url': short, 'object_id': '1022:$id'};
    expect(PostArticle.fromPage(page)?.id, id);
    final resolved = PostArticle.fromPage(page, status: {
      'url_struct': [
        {'short_url': 'https://t.cn/other', 'long_url': articleUrl},
        {'short_url': short, 'long_url': short, 'h5_target_url': long},
      ],
    });
    expect(resolved?.id, id);
    expect(resolved?.url, long);
  });

  testWidgets(
      'desktop article sections render without invisible or footer text',
      (tester) async {
    Uri? requested;
    await mountCard(
        tester,
        WeiboPost.fromJson(status({
          'object_type': 'article',
          'page_title': 'Article',
          'page_url':
              'https://card.weibo.com/article/m/show/id/2309404991583169675468',
        })), load: (uri) async {
      requested = uri;
      return '''
        <h1 node-type="articleTitle">Desktop title</h1>
        <div class="authorinfo"><span class="author1">Desktop author</span>
          <span class="time">2026-01-01</span><span>发布于 安徽</span></div>
        <div class="WB_editor_iframe_new"><section>\u200B\u200B<section>正文</section>
          <figure><img srcset="//wx1.sinaimg.cn/s.jpg 320w, //wx1.sinaimg.cn/l.jpg 960w"></figure>
          <div class="artical_add_box">Footer</div></section></div>
      ''';
    });
    await tester.tap(find.byType(PostArticleCard));
    await tester.pumpAndSettle();
    expect(requested, Uri.parse(articleUrl));
    expect(find.text('Desktop title'), findsOneWidget);
    expect(find.text('Desktop author · 2026-01-01 · 安徽'), findsOneWidget);
    expect(find.text('正文'), findsOneWidget);
    expect(find.textContaining('\u200B'), findsNothing);
    expect(find.text('Footer'), findsNothing);
    expect(
        find.byWidgetPredicate(
            (w) => w is CachedImage && w.url.endsWith('/l.jpg')),
        findsOneWidget);
  });

  testWidgets('desktop region comes from the editor label outside the body',
      (tester) async {
    await mountCard(tester, WeiboPost.fromJson(status(article)),
        load: (_) async => '''
          <div class="authorinfo"><span class="time">12-11 20:37</span></div>
          <div class="main_editor">
            <div class="WB_editor_iframe_new"><p>发布于 上海</p></div>
            <div>发布于 安徽</div>
          </div>''');
    await tester.tap(find.byType(PostArticleCard));
    await tester.pumpAndSettle();
    expect(find.text('Article author · 12-11 20:37 · 安徽'), findsOneWidget);
    expect(find.text('发布于 上海'), findsOneWidget);
  });

  for (final paid in [false, true]) {
    testWidgets(
        'article JSON backfills metadata and honors payment (paid: $paid)',
        (tester) async {
      await mountCard(
          tester,
          WeiboPost.fromJson(status({
            'object_type': 'article',
            'page_title': 'Article',
            'page_url': articleUrl,
          })),
          load: (_) async => jsonEncode({
                'code': 100000,
                'data': {
                  'title': 'JSON title',
                  'userinfo': {'screen_name': 'JSON author'},
                  'cover_img': {
                    'full_image': {'url': '//wx1.sinaimg.cn/json-cover.jpg'}
                  },
                  'create_at': '2026-03-04',
                  'region_info': {'region_show': '上海'},
                  'content': '<p>Full article body</p>',
                  'follow_to_read': 1,
                  'is_pay': paid ? 1 : 0,
                  'pay_status': 0,
                },
              }));
      await tester.tap(find.byType(PostArticleCard));
      await tester.pumpAndSettle();
      expect(find.text('JSON title'), findsOneWidget);
      expect(find.text('JSON author · 2026-03-04 · 上海'), findsOneWidget);
      expect(
          find.byWidgetPredicate(
              (w) => w is CachedImage && w.url.endsWith('/json-cover.jpg')),
          findsOneWidget);
      expect(find.text('Full article body'), findsOneWidget);
      expect(
          find.text(
              'Membership or purchase required. Unlock on Weibo web, then try again.'),
          paid ? findsOneWidget : findsNothing);
      expect(find.text('Read full article on the web'),
          paid ? findsOneWidget : findsNothing);
    });
  }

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
      (w) =>
          w is Text &&
          w.textSpan != null &&
          w.textSpan!.toPlainText().contains('官方主页'),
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
