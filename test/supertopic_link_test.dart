import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/supertopics/supertopic_link.dart';

const id = '1008080123456789abcdef0123456789abcdef';
void main() {
  test('explicit supertopic links survive parsing and offline snapshots', () {
    final post = WeiboPost.fromJson({
      'idstr': '1',
      'text':
          '<a href="https://weibo.com/p/$id">测试超话</a> <a href="https://m.weibo.cn/search?q=test">#普通话题#</a>'
    });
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
  testWidgets('supertopic chip opens native topic without opening the post',
      (tester) async {
    String? opened;
    var posts = 0;
    await tester.pumpWidget(MaterialApp(
        home: SuperTopicLinkScope(
            onOpen: (value) => opened = value,
            child: Scaffold(
                body: PostCard(
                    post: const WeiboPost(
                        id: '1',
                        author: 'a',
                        text: '测试超话',
                        superTopicLinks: {'测试超话': id}),
                    onOpen: () => posts++)))));
    await tester.tap(find.byKey(const ValueKey('supertopic-link-$id')));
    expect(opened, id);
    expect(posts, 0);
  });
}
