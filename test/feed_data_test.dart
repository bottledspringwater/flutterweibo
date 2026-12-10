import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';

class _ExplodingMap extends MapBase<String, dynamic> {
  @override
  dynamic operator [](Object? key) => throw const FormatException('bad field');

  @override
  void operator []=(String key, dynamic value) {}

  @override
  void clear() {}

  @override
  Iterable<String> get keys => throw const FormatException('bad keys');

  @override
  dynamic remove(Object? key) => null;
}

void main() {
  test('post metadata survives a cached snapshot', () {
    final post = WeiboPost.fromJson({
      'idstr': '1',
      'is_top': '1',
      'visible': {'type': 6, 'text': '<b>好友圈</b>'},
    });
    final restored = postFromSnapshot(postToSnapshot(post));
    expect(restored.pinned, isTrue);
    expect(restored.visibilityType, 6);
    expect(restored.visibilityLabel, '好友圈');
  });

  test('desktop image IDs preserve order and retweet images', () {
    final fixture = {
      'idstr': '1',
      'pic_ids': ['b', 'a'],
      'pic_infos': {
        'a': {
          'large': {'url': 'https://wx1.sinaimg.cn/large/a.jpg'}
        },
        'b': {
          'bmiddle': {'url': 'https://wx1.sinaimg.cn/bmiddle/b.jpg'},
          'large': {
            'url': 'https://wx1.sinaimg.cn/large/b.jpg',
            'width': 120,
            'height': 80
          }
        },
      },
    };
    final post = WeiboPost.fromJson({...fixture, 'retweeted_status': fixture});
    expect(post.images.map((p) => p.fullUrl), [
      'https://wx1.sinaimg.cn/large/b.jpg',
      'https://wx1.sinaimg.cn/large/a.jpg'
    ]);
    expect(post.images.first.width, 120);
    expect(post.retweet!.images.length, 2);
  });

  test('reads nested mobile cards, emoji, retweets and image sizes', () {
    final page = FeedPage.fromJson({
      'ok': 1,
      'data': {
        'cards': [
          {'card_type': 4, 'title': '频道说明'},
          {
            'card_type': 11,
            'card_group': [
              {
                'card_type': 9,
                'mblog': {
                  'idstr': '101',
                  'text':
                      '<p>你好<img alt="[微笑]" src="emoji.png"></p><p>第二行 &amp; 第三行</p>',
                  'created_at': 'Fri Oct 02 20:08:51 +0800 2026',
                  'source': '<a>微博网页版</a>',
                  'user': {
                    'screen_name': '作者',
                    'profile_image_url': 'https://example.com/avatar.jpg'
                  },
                  'pics': [
                    {
                      'url': 'https://example.com/small.jpg',
                      'large': {
                        'url': 'https://example.com/large.jpg',
                        'width': 1200,
                        'height': 800
                      }
                    },
                  ],
                  'retweeted_status': {
                    'id': 99,
                    'text': '原微博',
                    'user': {'screen_name': '原作者'}
                  },
                },
              },
            ],
          },
        ],
        'cardlistInfo': {'since_id': 'next-token', 'page': 2},
      },
    });

    expect(page.posts.map((post) => post.id), ['101']);
    final post = page.posts.single;
    expect(post.text, '你好[微笑]\n第二行 & 第三行');
    expect(post.createdAt, DateTime.utc(2026, 10, 2, 12, 8, 51));
    expect(post.source, '微博网页版');
    expect(post.images.single.fullUrl, 'https://example.com/large.jpg');
    expect(post.images.single.width, 1200);
    expect(post.retweet?.author, '原作者');
    expect(page.next?.parameters, {'since_id': 'next-token'});
  });

  test('accepts hotspot statuses and uses the server next-page value', () {
    final page = FeedPage.fromJson({
      'ok': 1,
      'data': {
        'statuses': [
          {
            'id': 200,
            'text': '热点正文',
            'user': {'screen_name': '热点作者'}
          },
        ],
        'page': 7,
      },
    });
    expect(page.posts.single.text, '热点正文');
    expect(page.next?.parameters, {'page': '7'});
  });

  test('does not present a login response as an empty successful page', () {
    expect(
      () =>
          FeedPage.fromJson({'ok': -100, 'url': 'https://passport.weibo.com/'}),
      throwsA(isA<FeedException>()
          .having((error) => error.needsSession, 'needsSession', true)),
    );
    expect(() => FeedPage.fromJson({'ok': 1, 'data': {}}),
        throwsA(isA<FeedException>()));
  });

  test('empty or terminal pages have no continuation', () {
    expect(
        FeedPage.fromJson({
          'ok': 1,
          'data': {'cards': [], 'page': 2}
        }).next,
        isNull);
    expect(
        FeedPage.fromJson({
          'ok': 1,
          'data': {
            'statuses': [
              {'id': 1, 'text': '正文'}
            ],
            'page': 0
          }
        }).next,
        isNull);
  });

  test('isolates single post parse failure so valid posts on page still load',
      () {
    final page = FeedPage.fromJson({
      'ok': 1,
      'data': {
        'statuses': [
          {
            'idstr': '100',
            'text': 'bad post',
            'user': _ExplodingMap(),
          },
          {
            'idstr': '200',
            'text': 'good post',
            'user': {'screen_name': '正常作者'},
          },
        ],
      },
    });
    expect(page.posts.map((p) => p.id), ['200']);
    expect(page.posts.single.text, 'good post');

    expect(
      () => FeedPage.fromJson({
        'ok': 1,
        'data': {
          'statuses': [
            {
              'idstr': '100',
              'text': 'only bad post',
              'user': _ExplodingMap(),
            },
          ],
        },
      }),
      throwsFormatException,
    );
  });
}
