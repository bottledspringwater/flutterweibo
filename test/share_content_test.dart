import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/sharing/share_content.dart';

void main() {
  test('post shares author, plain excerpt and canonical link without fetching',
      () {
    final content = ShareContent.post(WeiboPost.fromJson({
      'id': '123',
      'user': {'screen_name': '作者'},
      'text': '<p>你好 <a href="https://weibo.com/n/test">@test</a> #话题# 😀</p>'
    }));
    expect(content.link, 'https://m.weibo.cn/detail/123');
    expect(content.text,
        '@作者\n\n你好 @test #话题# 😀\n\nhttps://m.weibo.cn/detail/123');
  });
  test('API raw text and decoded literal markup are never parsed a second time',
      () {
    final raw = ShareContent.post(WeiboPost.fromJson({
      'id': '123',
      'user': {'screen_name': '作者'},
      'text_raw': 'Use <widget> here &amp; again'
    }));
    expect(raw.excerpt, 'Use <widget> here &amp; again');
    final decoded = ShareContent.post(WeiboPost.fromJson({
      'id': '123',
      'user': {'screen_name': '作者'},
      'text': '&lt;widget&gt; &amp; literal'
    }));
    expect(decoded.excerpt, '<widget> & literal');
  });
  test('excerpt limits visible characters without splitting emoji families',
      () {
    final body = List.filled(101, '👨‍👩‍👧‍👦').join();
    final content =
        ShareContent.post(WeiboPost(id: '123', author: '作者', text: body));
    expect(content.excerpt, '${List.filled(100, '👨‍👩‍👧‍👦').join()}…');
    expect(
        ShareContent.post(WeiboPost(
                id: '123', author: '作者', text: List.filled(100, '字').join()))
            .excerpt
            .endsWith('…'),
        isFalse);
  });
  test(
      'repost uses its own author, text and target, and empty text has no blank block',
      () {
    final content = ShareContent.post(const WeiboPost(
        id: '123',
        author: '转发者',
        text: '转发说明',
        retweet: WeiboPost(id: '456', author: '原作者', text: '原文')));
    expect(content.text, '@转发者\n\n转发说明\n\nhttps://m.weibo.cn/detail/123');
    expect(
        ShareContent.post(const WeiboPost(id: '123', author: '@作者', text: ''))
            .text,
        '@作者\n\nhttps://m.weibo.cn/detail/123');
  });
  test(
      'invalid IDs cannot become arbitrary links and profile uses canonical route',
      () {
    expect(
        () => ShareContent.post(
            const WeiboPost(id: '../evil?cookie=x', author: '作者', text: '')),
        throwsFormatException);
    expect(ShareContent.profile('123', '作者').text,
        '@作者\n\nhttps://m.weibo.cn/u/123');
  });
}
