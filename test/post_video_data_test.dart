import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';

void main() {
  test(
      'a known video object retains its original-page fallback without a stream',
      () {
    final videos = parsePostVideos({
      'page_info': {
        'type': 'video',
        'object_id': '1034:123',
        'page_pic': {'url': 'https://wx1.sinaimg.cn/cover.jpg'},
      }
    });
    expect(videos, hasLength(1));
    expect(
        Uri.parse(videos.single.pageUrl!).queryParameters['fid'], '1034:123');
    expect(videos.single.streamUrl, isNull);
  });
  test('two unresolved video shortlinks with the same title remain distinct',
      () {
    final videos = parsePostVideos({
      'text': '<a href="https://t.cn/One">作者的微博视频</a>'
          '<a href="https://t.cn/Two">作者的微博视频</a>',
    });
    expect(videos.map((video) => video.pageUrl),
        ['https://t.cn/One', 'https://t.cn/Two']);
  });
  test('keeps the signed stream, cover and duration and merges its body link',
      () {
    final post = WeiboPost.fromJson({
      'id': 1,
      'text_raw': '正文 作者的微博视频',
      'text': '<a href="https://t.cn/VideoOne">作者的微博视频</a>',
      'page_info': {
        'type': 'video',
        'object_id': '1034:123',
        'page_title': '作者的微博视频',
        'page_url': 'https://video.weibo.com/show?fid=1034:123',
        'page_pic': {'url': '//wx1.sinaimg.cn/cover.jpg'},
        'media_info': {
          'stream_url': 'https://f.video.weibocdn.com/low.mp4',
          'stream_url_hd':
              'https://f.video.weibocdn.com/hd.mp4?Expires=5&ssig=abc',
          'duration': 93.5,
        },
      },
    });
    expect(post.text, '正文 作者的微博视频');
    expect(post.videos, hasLength(1));
    final video = post.videos.single;
    expect(video.streamUrl,
        'https://f.video.weibocdn.com/hd.mp4?Expires=5&ssig=abc');
    expect(video.pageUrl, 'https://video.weibo.com/show?fid=1034:123');
    expect(video.coverUrl, 'https://wx1.sinaimg.cn/cover.jpg');
    expect(video.duration, const Duration(milliseconds: 93500));
  });

  test('reads HTML video anchors even when text_raw is present', () {
    final post = WeiboPost.fromJson({
      'id': 1,
      'text_raw': '纯文本摘要',
      'text': '<a href="/s/video/show?object_id=1034:42&amp;from=feed">视频</a>'
          '<a href="https://weibo.com/tv/show/1034:42">同一个视频</a>'
          '<a href="https://t.cn/Another">另一位作者的微博视频</a>'
          '<a href="https://t.cn/Article">网页链接</a>'
          '<a href="https://weibo.com/u/1">用户</a>',
    });
    expect(post.videos, hasLength(2));
    expect(post.videos.first.pageUrl,
        'https://m.weibo.cn/s/video/show?object_id=1034:42&from=feed');
    expect(post.videos.first.streamUrl, isNull);
    expect(post.videos.last.pageUrl, 'https://t.cn/Another');
  });

  test('goto is a webpage, not a playable stream', () {
    final videos = parsePostVideos({
      'page_info': {
        'type': 'video',
        'media_info': {
          'goto': 1,
          'stream_url': 'https://video.weibo.com/show?fid=1034:99',
        },
      },
    });
    expect(videos, hasLength(1));
    expect(videos.single.streamUrl, isNull);
    expect(videos.single.pageUrl, 'https://video.weibo.com/show?fid=1034:99');
  });

  test('extracts videos inside the quoted post', () {
    final post = WeiboPost.fromJson({
      'id': 1,
      'text': '转发',
      'retweeted_status': {
        'id': 2,
        'text': '<a href="https://video.weibo.com/show?fid=1034:2">原视频</a>',
      },
    });
    expect(post.videos, isEmpty);
    expect(post.retweet!.videos.single.objectId, '1034:2');
  });

  test('does not classify articles or unsafe links as videos', () {
    expect(
        parsePostVideos({
          'text': '<a href="javascript:alert(1)">作者的微博视频</a>'
              '<a href="file:///tmp/video.mp4">作者的微博视频</a>'
              '<a href="https://video.weibo.com.evil.test/show?fid=1034:1">链接</a>'
              '<a href="https://user:pass@video.weibo.com/show?fid=1034:1">视频</a>',
          'page_info': {
            'type': 'article',
            'page_url': 'https://weibo.com/ttarticle/p/show?id=1',
            'media_info': {'stream_url': 'https://example.com/article.html'},
          },
        }),
        isEmpty);
    expect(
        parsePostVideos({
          'page_info': {'type': 'video', 'media_info': []}
        }),
        isEmpty);
  });

  test('reads mixed video attachments and URL entity expansion', () {
    final videos = parsePostVideos({
      'text_raw': 'https://t.cn/One 和 https://t.cn/Two',
      'mix_media_info': {
        'items': [
          {
            'type': 'pic',
            'data': {'url': 'https://example.com/pic.jpg'}
          },
          {
            'type': 'video',
            'data': {
              'object_id': '1034:1',
              'page_pic': 'https://wx1.sinaimg.cn/one.jpg',
              'media_info': {
                'mp4_720p_mp4': 'https://f.video.weibocdn.com/one.mp4'
              },
            }
          },
        ],
      },
      'url_struct': [
        {
          'short_url': 'https://t.cn/One',
          'object_type': 'video',
          'long_url': 'https://weibo.com/tv/show/1034:1',
          'url_title': '第一个'
        },
        {
          'short_url': 'https://t.cn/Two',
          'object_type': 'video',
          'long_url': 'https://video.weibo.com/show?fid=1034:2',
          'url_title': '第二个'
        },
      ],
    });
    expect(videos, hasLength(2));
    expect(videos.first.streamUrl, 'https://f.video.weibocdn.com/one.mp4');
    expect(videos.first.pageUrl, 'https://weibo.com/tv/show/1034:1');
    expect(videos.last.pageUrl, 'https://video.weibo.com/show?fid=1034:2');
  });
}
