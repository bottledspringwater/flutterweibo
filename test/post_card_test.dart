import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';

void main() {
  testWidgets('duplicate cached embeds render once with quoted metadata',
      (tester) async {
    const post = WeiboPost(
      id: '1',
      author: 'Reposter',
      text: 'Repost',
      article: PostArticle(title: 'Story', summary: 'Full summary'),
      poll: PostPoll(title: 'Poll', options: [PostPollOption(text: 'Option')]),
      live: PostLive(liveId: '1:12345', title: 'Channel live'),
      retweet: WeiboPost(
        id: '2',
        author: 'Original',
        text: 'Original post',
        article: PostArticle(title: 'Story'),
        poll: PostPoll(title: 'poll'),
        live: PostLive(liveId: '1:12345', title: '微博直播'),
      ),
    );
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: PostCard(post: post)),
      ),
    ));
    final article =
        tester.widget<PostArticleCard>(find.byType(PostArticleCard));
    final poll = tester.widget<PostPollCard>(find.byType(PostPollCard));
    final live = tester.widget<PostLiveCard>(find.byType(PostLiveCard));
    expect(article.article.summary, 'Full summary');
    expect(poll.poll.title, 'poll');
    expect(poll.poll.options.single.text, 'Option');
    expect(live.live.title, 'Channel live');
  });

  for (final quoted in [false, true]) {
    testWidgets(
        'dragging ${quoted ? "quoted" : "main"} text moves the whole card without selecting text',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var opened = 0;
      const body = '第一行微博正文，希望列表自然滚动\n第二行微博正文，包含长句和表情 👍\n第三行微博正文\n第四行微博正文';
      final outer = ScrollController();
      addTearDown(outer.dispose);
      final post = WeiboPost(
          id: '1',
          author: '作者',
          text: quoted ? '转发说明' : body,
          retweet: quoted
              ? const WeiboPost(id: '2', author: '原作者', text: body)
              : null);
      await tester.pumpWidget(MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: ThemeData(platform: defaultTargetPlatform),
          home: Scaffold(
              body: ListView(controller: outer, children: [
            const SizedBox(height: 100),
            PostCard(
                post: post,
                onOpen: () => opened++,
                onOpenRetweet: (_) => opened++),
            const SizedBox(height: 1500),
          ]))));
      final text = find.text(body);
      final card = find.byType(PostCard);
      final cardStart = tester.getTopLeft(card).dy;
      final textOffset = tester.getTopLeft(text).dy - cardStart;
      final gesture = await tester.startGesture(tester.getCenter(text));
      await gesture.moveBy(const Offset(0, -30));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -50));
      await tester.pump();
      expect(outer.offset, greaterThan(0));
      expect(tester.getTopLeft(card).dy, lessThan(cardStart));
      expect(
          tester.getTopLeft(text).dy - tester.getTopLeft(card).dy, textOffset);
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.longPressAt(tester.getTopLeft(text) + const Offset(15, 12));
      await tester.pumpAndSettle();
      expect(find.text('复制'), findsNothing);
      expect(find.byType(SelectionArea), findsNothing);
      expect(opened, 0);
    },
        variant: TargetPlatformVariant(
            {TargetPlatform.android, TargetPlatform.iOS}));
  }
}
