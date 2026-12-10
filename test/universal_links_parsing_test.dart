import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/chat_links.dart';
import 'package:flutterweibo/supertopics/supertopic_link.dart';
import 'package:flutterweibo/text/topic_links.dart';
import 'package:material_ui/material_ui.dart';

const _liveUrl = 'https://weibo.com/l/wblive/p/show/1022:2321325373960371437702';

Widget _app(
  Widget child, {
  void Function(Uri)? onOpenWeb,
  void Function(String)? onOpenTopic,
  void Function(String)? onOpenSuperTopic,
}) =>
    MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (_, body) => TopicLinkScope(
        onOpen: onOpenTopic ?? (_) {},
        child: SuperTopicLinkScope(
          onOpen: onOpenSuperTopic ?? (_) {},
          child: PostEmbedScope(
            onOpenWeb: (_, uri) => onOpenWeb?.call(uri),
            child: body!,
          ),
        ),
      ),
      home: Scaffold(body: child),
    );

Future<void> _tapSpanText(
    WidgetTester tester, Finder richFinder, String label) async {
  final paragraph = tester.renderObject<RenderParagraph>(richFinder);
  final plain = paragraph.text.toPlainText(includePlaceholders: false);
  final start = plain.indexOf(label);
  expect(start, greaterThanOrEqualTo(0),
      reason: 'Could not find "$label" in "$plain"');
  final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: start + label.length));
  await tester.tapAt(paragraph.localToGlobal(boxes.first.toRect().center));
}

void main() {
  test('mobile HTML without text_raw preserves Weibo Live and data-url anchors',
      () {
    final post = WeiboPost.fromJson({
      'idstr': '5373961464451470',
      'user': {'screen_name': '白泠Mio-StarHoney'},
      'text': '我在<a href="https://m.weibo.cn/search?q=%23%E5%BE%AE%E5%8D%9A%E7%9B%B4%E6%92%AD%23">#微博直播#</a>开播啦，快来看看吧 '
          '<a href="$_liveUrl"><span class="url-icon"><img src="//h5.sinaimg.cn/live.png" alt=""></span>'
          '<span class="surl-text">白泠Mio-StarHoney的微博直播</span></a> '
          '<a data-url="https://example.org/docs" href="">资料链接</a> '
          '<a href="/status/5373961464451470">全文</a>',
    });

    expect(post.text, contains('白泠Mio-StarHoney的微博直播'));
    final liveRange = post.shortLinks.entries
        .where((e) => e.value == _liveUrl)
        .map((e) => e.key)
        .single;
    final bounds = liveRange.split(':').map(int.parse).toList();
    expect(
      post.text.substring(bounds[0], bounds[1]),
      '白泠Mio-StarHoney的微博直播',
    );
    expect(post.shortLinks.values, contains('https://example.org/docs'));

    final jsPost = WeiboPost.fromJson({
      'idstr': '5373961464451471',
      'text': '<a href="javascript:void(0)" data-url="https://example.org/js">点此</a>',
    });
    expect(jsPost.shortLinks.values, ['https://example.org/js']);
    // #微博直播# search anchor and self full-text anchor must stay out of webLinks.
    expect(
      post.shortLinks.values.any((u) => u.contains('search?q=')),
      isFalse,
    );
    expect(
      post.shortLinks.values.any((u) => u.contains('/status/')),
      isFalse,
    );
  });

  test('plaintext URLs in text_raw and url_struct supertopics are preserved', () {
    const cid = '1008080123456789abcdef0123456789abcdef';
    final post = WeiboPost.fromJson({
      'idstr': '1001',
      'text_raw': '直链 https://weibo.com/123456/AbCdEf 和外部 https://dart.dev/docs。',
      'url_struct': [
        {
          'short_url': 'https://t.cn/StTopic',
          'long_url': 'https://weibo.com/p/$cid',
          'url_title': '#测试超话[超话]#',
        }
      ],
    });

    expect(
      post.shortLinks.values,
      containsAll(['https://weibo.com/123456/AbCdEf', 'https://dart.dev/docs']),
    );
    expect(post.superTopicLinks, {'#测试超话[超话]#': cid});
  });

  test('PostLive.fromPage, snapshot roundtrip, and reconcilePostMedia preserve links',
      () {
    final desktop = WeiboPost.fromJson({
      'idstr': '5373961464451470',
      'user': {'screen_name': '主播'},
      'text_raw': '看直播 https://t.cn/Live123',
      'url_struct': [
        {
          'short_url': 'https://t.cn/Live123',
          'long_url': _liveUrl,
          'url_title': '主播的微博直播',
        }
      ],
      'page_info': {
        'type': 'live',
        'page_title': '主播的深夜电台',
        'page_url': _liveUrl,
        'page_pic': {'url': 'https://wx1.sinaimg.cn/large/cover.jpg'},
        'media_info': {'live_status': 1},
      },
    });
    expect(desktop.live, isNotNull);
    expect(desktop.live!.liveId, '1022:2321325373960371437702');
    expect(desktop.live!.isLive, isTrue);

    final snapRestored = postFromSnapshot(postToSnapshot(desktop));
    expect(snapRestored.live?.liveId, desktop.live!.liveId);
    expect(snapRestored.live?.title, '主播的深夜电台');
    expect(snapRestored.shortLinks, desktop.shortLinks);

    // Simulate mobile statuses/show returning plain text with missing metadata.
    const mobile = WeiboPost(
      id: '5373961464451470',
      author: '主播',
      text: '看直播 主播的微博直播',
    );
    final reconciled = reconcilePostMedia(mobile, desktop);
    expect(reconciled.shortLinks, desktop.shortLinks);
    expect(reconciled.live?.liveId, desktop.live!.liveId);
  });

  testWidgets(
      'PostCard renders clickable #topic#, inline mobile live link, and PostLiveCard',
      (tester) async {
    final openedWeb = <Uri>[];
    final openedTopics = <String>[];
    final post = WeiboPost.fromJson({
      'idstr': '5373961464451470',
      'user': {'screen_name': '白泠Mio-StarHoney'},
      'text': '我在<a href="https://m.weibo.cn/search?q=%23%E5%BE%AE%E5%8D%9A%E7%9B%B4%E6%92%AD%23">#微博直播#</a>开播啦 '
          '<a href="$_liveUrl"><span class="surl-text">白泠的微博直播</span></a>',
      'page_info': {
        'type': 'live',
        'page_title': '白泠深夜歌回',
        'page_url': _liveUrl,
        'media_info': {'live_status': 1},
      },
    });

    await tester.pumpWidget(
      _app(
        SingleChildScrollView(child: PostCard(post: post)),
        onOpenWeb: openedWeb.add,
        onOpenTopic: openedTopics.add,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(PostLiveCard), findsOneWidget);
    expect(find.text('白泠深夜歌回'), findsOneWidget);

    final bodyFinder = find.byWidgetPredicate((w) =>
        w is RichText &&
        w.text.toPlainText(includePlaceholders: false).contains('#微博直播#'));
    await _tapSpanText(tester, bodyFinder, '#微博直播#');
    expect(openedTopics, ['#微博直播#']);

    await _tapSpanText(tester, bodyFinder, '白泠的微博直播');
    expect(openedWeb.map((u) => u.toString()), contains(_liveUrl));

    openedWeb.clear();
    await tester.tap(find.byType(PostLiveCard));
    expect(openedWeb.map((u) => u.toString()), contains(_liveUrl));
  });

  test('DetailEntry comments & sub-comments parse inline web/live/image links',
      () async {
    final api = PostDetailApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {
          'data': [
            {
              'idstr': '9001',
              'text': '看这里 <a href="$_liveUrl">直播间</a> 和 https://dart.dev',
              'user': {'idstr': '42', 'screen_name': '评论者'},
              'comments': [
                {
                  'idstr': '9002',
                  'text': '回复 <a href="https://weibo.com/ttarticle/p/show?id=1234567890">长文章</a>',
                  'user': {'idstr': '43', 'screen_name': '子评论者'},
                }
              ],
            }
          ],
          'max': 1,
        },
      },
    );

    final result = await api.fetchEntries('5373961464451470', DetailTab.comments);
    expect(result.entries, hasLength(1));
    final entry = result.entries.single;
    expect(entry.webLinks.values, containsAll([_liveUrl, 'https://dart.dev']));
    expect(entry.replies, hasLength(1));
    expect(
      entry.replies.single.webLinks.values,
      contains('https://weibo.com/ttarticle/p/show?id=1234567890'),
    );
  });

  testWidgets('EmojiText shifts linkOffset accurately for notification previews',
      (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(
      _app(
        EmojiText(
          '作者：看这个 网页链接！',
          webLinks: const {'4:8': 'https://example.org/hello'},
          linkOffset: 3,
          onOpenWeb: opened.add,
        ),
        onOpenWeb: opened.add,
      ),
    );
    await tester.pumpAndSettle();

    final finder = find.byWidgetPredicate((w) =>
        w is RichText &&
        w.text.toPlainText(includePlaceholders: false) == '作者：看这个 网页链接！');
    await _tapSpanText(tester, finder, '网页链接');
    expect(opened.map((u) => u.toString()), ['https://example.org/hello']);
  });

  testWidgets('PostDetailPage renders clickable links in comment rows',
      (tester) async {
    final opened = <Uri>[];
    const post = WeiboPost(id: '500', author: '作者', text: '主帖');
    final api = PostDetailApi(
      getJson: (uri) async {
        if (uri.path == '/statuses/show') {
          return {
            'ok': 1,
            'data': {'idstr': '500', 'text': '主帖', 'user': {'screen_name': '作者'}}
          };
        }
        if (uri.path == '/comments/hotflow' || uri.path == '/api/comments/show') {
          return {
            'ok': 1,
            'data': {
              'data': [
                {
                  'idstr': '9100',
                  'text': '点我 <a href="$_liveUrl">看直播</a>',
                  'user': {'idstr': '77', 'screen_name': '路人'},
                }
              ],
              'max': 1,
            },
          };
        }
        return {'ok': 1, 'data': {'data': []}};
      },
    );

    await tester.pumpWidget(
      _app(
        PostDetailPage(initial: post, api: api),
        onOpenWeb: opened.add,
      ),
    );
    await tester.pumpAndSettle();

    final commentFinder = find.byWidgetPredicate((w) =>
        w is RichText &&
        w.text.toPlainText(includePlaceholders: false).contains('点我 看直播'));
    expect(commentFinder, findsOneWidget);
    await _tapSpanText(tester, commentFinder, '看直播');
    expect(opened.map((u) => u.toString()), [_liveUrl]);
  });

  test('weiboTopicQueryFromUri decodes encoded, double-encoded, and literal-% topics safely',
      () {
    final mobileTopic = Uri.parse(
      'https://m.weibo.cn/search?containerid=231522type%3D1%26t%3D10%26q%3D%23%E5%AE%9D%E6%A0%BC%E4%B8%BD%E6%82%A6%E5%9C%A8%E6%8C%87%E9%97%B4%23&extparam=%23%E5%AE%9D%E6%A0%BC%E4%B8%BD%E6%82%A6%E5%9C%A8%E6%8C%87%E9%97%B4%23&launchid=10000360-page_H5',
    );
    expect(weiboTopicQueryFromUri(mobileTopic), '#宝格丽悦在指间#');
    expect(isWeiboTopicSearchUri(mobileTopic), isTrue);

    final doubleEncoded = Uri.parse(
      'https://m.weibo.cn/search?containerid=231522type%3D1%26q%3D%2523%25E4%25B8%25AD%25E6%2596%2587%2523',
    );
    expect(weiboTopicQueryFromUri(doubleEncoded), '#中文#');

    final literalPercent = Uri.parse(
      'https://m.weibo.cn/search?containerid=231522type%3D1%26q%3D%23100%25%E5%A5%BD%E8%AF%84%23',
    );
    expect(weiboTopicQueryFromUri(literalPercent), '#100%好评#');

    expect(
      weiboTopicQueryFromUri(
        Uri.parse('https://s.weibo.com/weibo/%23%E4%B8%AD%E6%96%87%23'),
      ),
      '#中文#',
    );
    expect(
      weiboTopicQueryFromUri(
        Uri.parse('https://m.weibo.cn/k/%E4%B8%AD%E6%96%87'),
      ),
      '#中文#',
    );
    expect(
      weiboTopicQueryFromUri(
        Uri.parse('https://m.weibo.cn/k/100%25%E5%A5%BD%E8%AF%84'),
      ),
      '#100%好评#',
    );

    expect(
      weiboTopicQueryFromUri(
        Uri.parse('https://m.weibo.cn/search?containerid=231522&bad=%E5%AE'),
      ),
      isNull,
    );
    expect(
      weiboTopicQueryFromUri(Uri.parse('https://m.weibo.cn/k/bad%E5%AE')),
      isNull,
    );
    expect(
      weiboTopicQueryFromUri(Uri.parse('https://m.weibo.cn/k/bad%ZZ')),
      '#bad%ZZ#',
    );
  });

  test('FeedPage.fromJson parses mobile trendtop statuses cleanly and guards malformed URIs',
      () {
    final page = FeedPage.fromJson({
      'ok': 1,
      'data': {
        'page': 2,
        'statuses': [
          {
            'id': '5374191680881004',
            'text':
                '<a href="https://m.weibo.cn/search?containerid=231522type%3D1%26t%3D10%26q%3D%23%E5%AE%9D%E6%A0%BC%E4%B8%BD%E6%82%A6%E5%9C%A8%E6%8C%87%E9%97%B4%23&extparam=%23%E5%AE%9D%E6%A0%BC%E4%B8%BD%E6%82%A6%E5%9C%A8%E6%8C%87%E9%97%B4%23&launchid=10000360-page_H5"><span class="surl-text">#宝格丽悦在指间#</span></a> 与<a href="/n/张凌赫z">@张凌赫z</a> 在<a href="https://m.weibo.cn/p/index?extparam=%E8%B6%85%E8%AF%9D&containerid=100808660dd6018f64f6c71f4fe0b7f4e71e11">超话</a> 看<a href="https://video.weibo.com/show?fid=1034:5374018535227399"><span class="surl-text">官博的微博视频</span></a> <a href="https://example.org/test?bad=%ZZ">外部</a> ...<a href="/status/5374191680881004">全文</a>',
            'user': {'id': 7051114584, 'screen_name': '张凌赫z'},
            'pics': [
              {
                'pid': 'p1',
                'url': 'https://wx3.sinaimg.cn/orj360/p1.jpg',
                'videoSrc': 'https://video.weibo.com/media/play?livephoto=bad%ZZ',
                'type': 'livephoto',
              }
            ],
            'page_info': {
              'type': 'video',
              'object_type': 11,
              'page_url':
                  'https://video.weibo.com/show?fid=1034%3A5374018535227399&bad=%ZZ',
              'object_id': '1034:5374018535227399',
              'page_title': '官博的微博视频',
              'media_info': {
                'stream_url': 'https://f.video.weibocdn.com/o0/sample.mp4',
              },
            },
          }
        ],
      },
    });

    expect(page.posts, hasLength(1));
    final post = page.posts.single;
    expect(post.text, contains('#宝格丽悦在指间#'));
    expect(post.text, contains('@张凌赫z'));
    expect(
      post.shortLinks.values.any((url) => url.contains('containerid=231522')),
      isFalse,
    );
    expect(
      post.shortLinks.values.any((url) => url.contains('/status/')),
      isFalse,
    );
    expect(post.superTopicLinks, {'超话': '100808660dd6018f64f6c71f4fe0b7f4e71e11'});
    expect(post.videos, hasLength(1));
    expect(post.videos.single.objectId, '1034:5374018535227399');
  });

  test('sibling URI parsers return null safely on malformed percent-escapes', () {
    expect(
      superTopicContainerId(
          'https://m.weibo.cn/p/index?containerid=100808a&bad=%E5%AE'),
      isNull,
    );
    expect(
      superTopicContainerId('https://m.weibo.cn/p/bad%E5%AE'),
      isNull,
    );
    expect(
      weiboLiveIdFromUrl(
          'https://weibo.com/l/wblive?live_id=1022:123456&bad=%E5%AE'),
      isNull,
    );
    expect(
      articleIdFromUrl(Uri.parse(
          'https://weibo.com/ttarticle/p/show?id=1234567890&bad=%E5%AE')),
      isNull,
    );
    expect(
      unwrapWeiboRedirectUrl(
          'https://weibo.cn/sinaurl?u=https%3A%2F%2Fexample.org&bad=%E5%AE'),
      'https://weibo.cn/sinaurl?u=https%3A%2F%2Fexample.org&bad=%E5%AE',
    );
    expect(
      sharedWeiboPostId(
          'https://share.api.weibo.cn/share/12345.html?weibo_id=12345&bad=%E5%AE'),
      '12345',
    );
    expect(
      sharedWeiboPostId('https://m.weibo.cn/detail?id=12345&bad=%E5%AE'),
      isNull,
    );
    expect(
      sharedWeiboProfileId('https://m.weibo.cn/u/bad%E5%AE'),
      isNull,
    );
  });
}
