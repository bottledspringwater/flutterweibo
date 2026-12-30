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
  test('liked activity matches metadata on cards and embedded posts', () {
    expect(isLikedContextLabel(null), isFalse);
    expect(isLikedContextLabel('她昨天赞过的微博 (19)'), isTrue);
    expect(isLikedContextLabel('赞了这条微博'), isTrue);
    expect(isLikedContextLabel('点赞'), isFalse);
    expect(isWeiboLikedActivityRow({'mblogtypename': '赞过的微博'}), isTrue);
    expect(isWeiboLikedActivityRow({
      'title': {'text': '赞过的微博'},
      'mblog': {'id': 1}
    }), isTrue);
    expect(isWeiboLikedActivityRow({
      'mblog': {'card_type_name': '赞了这条微博'}
    }), isTrue);
    expect(isWeiboLikedActivityRow({'id': 1, 'text': '赞过的微博'}), isFalse);
  });

  test('article matching prefers IDs and normalized URLs over titles', () {
    const article = PostArticle(
        title: 'Channel story', id: '1', url: 'http://example.com/story/');
    expect(article.matches(const PostArticle(title: 'Other', id: '1')), isTrue);
    expect(
        article.matches(const PostArticle(
            title: 'Other', url: 'https://example.com/story')),
        isTrue);
    expect(
        article.matches(const PostArticle(title: ' channel STORY ')), isTrue);
    expect(article.matches(const PostArticle(title: 'Channel story', id: '2')),
        isFalse);
    expect(
        article.matches(const PostArticle(
            title: 'Channel story', url: 'https://example.com/elsewhere')),
        isFalse);
  });

  for (final (outer, quoted, check)
      in <(Map<String, Object>, Map<String, Object>, void Function(WeiboPost))>[
    (
      {'type': 'article', 'content1': 'Story', 'content2': 'Summary'},
      {'type': 'article', 'content1': 'Story', 'author_name': 'Original'},
      (post) {
        expect(post.article, isNull);
        expect(post.retweet!.article!.summary, 'Summary');
        expect(post.retweet!.article!.author, 'Original');
      },
    ),
    (
      {
        'type': 'vote',
        'page_title': 'Poll',
        'part_info': 5,
        'vote_list': [
          {'content': 'Option A'}
        ],
      },
      {'type': 'vote', 'page_title': 'poll', 'is_multi_select': false},
      (post) {
        expect(post.poll, isNull);
        expect(post.retweet!.poll!.options.single.text, 'Option A');
        expect(post.retweet!.poll!.participants, 5);
        expect(post.retweet!.poll!.multiple, isFalse);
      },
    ),
    (
      {
        'type': 'live',
        'object_id': '1:12345',
        'page_title': 'Channel live',
        'live_status': 1,
      },
      {'type': 'live', 'object_id': '1:12345'},
      (post) {
        expect(post.live, isNull);
        expect(post.retweet!.live!.title, 'Channel live');
        expect(post.retweet!.live!.isLive, isTrue);
      },
    ),
  ]) {
    test('repost gives the quoted ${outer['type']} card ownership', () {
      final post = WeiboPost.fromJson({
        'idstr': '1',
        'page_info': outer,
        'retweeted_status': {'idstr': '2', 'page_info': quoted},
      });
      check(postFromSnapshot(postToSnapshot(post)));
    });
  }

  test('short links use local entities before outer entities and card titles',
      () {
    final post = WeiboPost.fromJson({
      'url_struct': [
        {'short_url': 'https://t.cn/one', 'url_title': 'Outer duplicate'},
        {
          'short_url': 'https://t.cn/two',
          'url_title': 'Outer title',
          'long_url': 'https://example.com/two',
        },
      ],
      'retweeted_status': {
        'text_raw': 'https://t.cn/one https://t.cn/two https://t.cn/three',
        'url_struct': [
          {'short_url': 'https://t.cn/one', 'url_title': 'Local title'},
        ],
        'page_info': {
          'content1': 'Channel title',
          'media_info': {'h5_url': 'http://t.cn/three'},
        },
      },
    });
    final quoted = post.retweet!;
    expect(quoted.text, 'Local title Outer title Channel title');
    expect(quoted.shortLinks.values,
        ['https://t.cn/one', 'https://example.com/two', 'http://t.cn/three']);
  });

  test('short-link anchors recognize both attributes and unwrap Weibo URLs',
      () {
    final redirect =
        Uri.https('weibo.cn', '/sinaurl', {'u': 'https://example.com/channel'});
    final post = WeiboPost.fromJson({
      'text_raw': 'https://t.cn/href https://t.cn/data https://t.cn/wrapped',
      'text': '<a href="https://t.cn/href" data-url="$redirect">Channel</a> '
          '<a href="https://example.com/other" data-url="https://t.cn/data">Other</a> '
          '<a href="https://weibo.cn/sinaurl?u=https%3A%2F%2Ft.cn%2Fwrapped" '
          'data-url="https://example.com/third">Third</a>',
    });
    expect(post.text, 'Channel Other Third');
    expect(post.shortLinks.values, [
      'https://example.com/channel',
      'https://example.com/other',
      'https://example.com/third',
    ]);
  });

  test('page links supply titles without treating mention anchors as links',
      () {
    final post = WeiboPost.fromJson({
      'text_raw': 'https://t.cn/page https://t.cn/short https://t.cn/mention',
      'text':
          '<a href="/n/Someone" data-url="https://t.cn/mention">@Someone</a>',
      'page_info': {
        'page_title': 'Channel title',
        'page_url': 'http://t.cn/page',
        'short_url': 'https://t.cn/short',
      },
    });
    expect(post.text, 'Channel title Channel title https://t.cn/mention');
  });

  for (final label in ['微博视频', '查看图片']) {
    test('ignores generic page title $label for short links', () {
      final post = WeiboPost.fromJson({
        'text_raw': 'https://t.cn/one',
        'page_info': {'page_title': label, 'short_url': 'https://t.cn/one'},
      });
      expect(post.text, 'https://t.cn/one');
    });
  }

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

  group('liked-posts context', () {
    const label = '她昨天 14:41 赞过的微博 (19)';
    Map<String, dynamic> mblog({String uid = '1'}) => {
          'id': '9',
          'text': 'hi',
          'user': {'id': int.parse(uid)},
          'title': {'text': label},
        };
    test('parses as social context directly', () {
      final ctx = parsePostFeedContext(mblog());
      expect(ctx?.kind, PostFeedContextKind.socialContext);
      expect(ctx?.label, label);
    });
    test('survives outer card title wrapping', () {
      final page = FeedPage.fromJson({
        'ok': 1,
        'data': {
          'cards': [
            {
              'title': {'text': label},
              'mblog': {
                'id': '9',
                'text': 'hi',
                'user': {'id': 1}
              }
            }
          ]
        }
      });
      expect(page.posts.single.feedContext?.kind,
          PostFeedContextKind.socialContext);
    });
    test('kept when author is viewer', () {
      final ctx = parsePostFeedContext(mblog(), viewerUid: '1');
      expect(ctx?.kind, PostFeedContextKind.socialContext);
    });
  });
}
