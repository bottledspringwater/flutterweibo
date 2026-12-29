import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/messages/chat_links.dart';
import 'package:flutterweibo/sharing/share_content.dart';

void main() {
  test('recognizes personal page posts and statuses only', () {
    for (final url in [
      'http://weibo.com/p/1000001616779081_Ryb7NhquO',
      'https://weibo.com/p/1000001616779081_5381459194153430',
      'https://weibo.com/statuses/Ryb7NhquO',
      'https://weibo.com/statuses?id=Ryb7NhquO',
      'https://share.api.weibo.cn/share?mid=Ryb7NhquO',
    ]) {
      expect(sharedWeiboPostId(url), '5381459194153430', reason: url);
    }
    for (final prefix in ['100808', '100101', '230940']) {
      expect(
          sharedWeiboPostId(
              'https://weibo.com/p/${prefix}1616779081_Ryb7NhquO'),
          isNull);
    }
  });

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

  test('native post slugs encode decimal chunks and round-trip', () {
    expect(encodeWeiboPostSlug('5371373963970679'), 'RtWLigEXd');
    expect(sharedWeiboPostId('http://weibo.com/6575819332/RtWLigEXd'),
        '5371373963970679');
    expect(encodeWeiboPostSlug('10000000'), '10000');
    for (final id in ['', '0', '01', 'abc', ' 1', '123456789012345678901']) {
      expect(encodeWeiboPostSlug(id), isNull);
    }
  });

  test('native chat URLs trim and validate both identifiers', () {
    expect(
        weiboNativeChatPostUrl(
            postId: ' 5371373963970679 ', authorUid: ' 6575819332 '),
        'http://weibo.com/6575819332/RtWLigEXd');
    expect(weiboNativeChatPostUrl(postId: 'bad', authorUid: '123'), isNull);
    for (final uid in [null, '', 'abc', '01', '123456789012345678901']) {
      expect(weiboNativeChatPostUrl(postId: '123', authorUid: uid), isNull);
    }
  });

  test('post shares a native URL in chat when the author UID is valid', () {
    const id = '5371373963970679';
    const mobile = 'https://m.weibo.cn/detail/$id';
    const native = 'http://weibo.com/6575819332/RtWLigEXd';
    final content = ShareContent.post(const WeiboPost(
        id: id, authorUid: '6575819332', author: 'Author', text: 'Body'));
    expect(content.link, mobile);
    expect(content.chatLink, native);
    expect(content.chatText, native);
    for (final uid in [null, 'abc']) {
      final fallback = ShareContent.post(
          WeiboPost(id: id, authorUid: uid, author: 'Author', text: 'Body'));
      expect(fallback.chatLink, mobile);
      expect(fallback.chatText, mobile);
    }
  });
}
