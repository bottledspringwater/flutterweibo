import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/supertopics/supertopic_link.dart';
import 'package:flutterweibo/text/topic_links.dart';

const id = '1008080123456789abcdef0123456789abcdef';
void main() {
  test('explicit supertopic links survive parsing and offline snapshots', () {
    final post = WeiboPost.fromJson({
      'idstr': '1',
      'text':
          '<a href="https://weibo.com/p/$id">测试超话</a> <a href="https://m.weibo.cn/search?q=test">#普通话题#</a>'
    });
    expect(post.text, '#测试[超话]# #普通话题#');
    expect(post.superTopicLinks, {'测试超话': id});
    expect(postFromSnapshot(postToSnapshot(post)).superTopicLinks,
        post.superTopicLinks);
    expect(superTopicContainerId('https://evil.test/p/$id'), isNull);
    expect(superTopicContainerId('//weibo.com/p/$id'), id);
    expect(superTopicContainerId('https://weibo.com@evil.test/p/$id'), isNull);
    expect(superTopicContainerId('https://weibo.com:8443/p/$id'), isNull);
    expect(superTopicContainerId('https://m.weibo.cn/p/index?containerid=$id'),
        id);
  });

  testWidgets(
      'mobile and desktop supertopics highlight inline without duplicate bottom button and open native supertopic',
      (tester) async {
    final mobilePost = WeiboPost.fromJson({
      'idstr': '2',
      'text':
          '正文内容<br/><a href="https://m.weibo.cn/p/index?containerid=$id">Vitaleet</a><a href="https://m.weibo.cn/k/starlink">#starlink偶像计划#</a>',
      'user': {'idstr': '10', 'screen_name': '作者'},
    });
    expect(mobilePost.text, '正文内容\n#Vitaleet[超话]##starlink偶像计划#');

    String? openedSuperTopic;
    String? openedTopic;
    var posts = 0;
    await tester.pumpWidget(MaterialApp(
      home: SuperTopicLinkScope(
        onOpen: (value) => openedSuperTopic = value,
        child: TopicLinkScope(
          onOpen: (value) => openedTopic = value,
          child: Scaffold(
            body: PostCard(
              post: mobilePost,
              onOpen: () => posts++,
            ),
          ),
        ),
      ),
    ));

    // No duplicate bottom supertopic button row below text.
    expect(find.byKey(const ValueKey('supertopic-link-$id')), findsNothing);

    await tester.tapOnText(find.textRange.ofSubstring('#Vitaleet[超话]#'));
    expect(openedSuperTopic, id);
    expect(openedTopic, isNull);
    expect(posts, 0);

    // Desktop payload: text_raw uses [超话], url_struct url_title ends with 超话.
    final desktopPost = WeiboPost.fromJson({
      'idstr': '3',
      'text': '桌面正文',
      'text_raw': '桌面正文\n#Vitaleet[超话]##starlink偶像计划#',
      'url_struct': [
        {
          'url_title': 'Vitaleet超话',
          'long_url': 'https://weibo.com/p/$id',
        },
      ],
      'user': {'idstr': '10', 'screen_name': '作者'},
    });
    openedSuperTopic = null;
    openedTopic = null;
    await tester.pumpWidget(MaterialApp(
      home: SuperTopicLinkScope(
        onOpen: (value) => openedSuperTopic = value,
        child: TopicLinkScope(
          onOpen: (value) => openedTopic = value,
          child: Scaffold(
            body: PostCard(
              post: desktopPost,
              onOpen: () => posts++,
            ),
          ),
        ),
      ),
    ));

    expect(find.byKey(const ValueKey('supertopic-link-$id')), findsNothing);
    await tester.tapOnText(find.textRange.ofSubstring('#Vitaleet[超话]#'));
    expect(openedSuperTopic, id);
    expect(openedTopic, isNull);
    expect(posts, 0);
  });
}
