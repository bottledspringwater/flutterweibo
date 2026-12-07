import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/search/advanced_search.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_controller.dart';
import 'package:flutterweibo/session/weibo_transport.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/web_session.dart';

const _searchHtml = '''
<html><head><title>猫 - 微博搜索</title></head><body>
<div class="card-wrap" mid="101" action-type="feed_list_item">
  <div class="avator"><img src="//tvax.sinaimg.cn/avatar.jpg"></div>
  <a class="name" href="//weibo.com/42" nick-name="小猫">小猫</a>
  <div class="from"><a title="2026-12-06 11:20">今天 11:20</a>
    来自 <a>微博网页版</a></div>
  <p node-type="feed_list_content">缩略正文</p>
  <p node-type="feed_list_content_full" style="display:none">
    <b>完整</b> &amp; 正文<br>第二行<a action-type="fl_unfold">收起</a></p>
  <div class="media-piclist"><img src="//wx1.sinaimg.cn/thumb150/cat.jpg"></div>
  <div class="card-act"><ul>
    <li><a action-type="feed_list_forward">转发 12</a></li>
    <li><a action-type="feed_list_comment">评论 1,234</a></li>
    <li><a action-type="feed_list_like"><em>56</em></a></li>
  </ul></div>
</div>
<div mid='102' action-type='feed_list_item'>
  <a nick-name='第二位' href='/u/43'>第二位</a>
  <p node-type='feed_list_content'>普通正文 &lt;3</p>
</div>
<ul class="page-list"><li><a href="?page=3" aria-label="下一页">下一页</a></li></ul>
</body></html>
''';

void main() {
  test('maps every filter dimension to the desktop search parameters', () {
    const defaults = AdvancedSearchFilter();
    expect(defaults.isActive, isFalse);
    expect(defaults.activeCount, 0);
    expect(defaults.toQueryParameters('猫 & 狗'), {
      'q': '猫 & 狗',
      'Refer': 'g',
      'typeall': '1',
      'suball': '1',
    });
    const types = {
      AdvancedSearchType.hot: ('xsort', 'hot'),
      AdvancedSearchType.original: ('scope', 'ori'),
      AdvancedSearchType.following: ('atten', '1'),
      AdvancedSearchType.verified: ('vip', '1'),
      AdvancedSearchType.media: ('category', '4'),
      AdvancedSearchType.viewpoint: ('viewpoint', '1'),
    };
    for (final MapEntry(key: type, value: (key, value)) in types.entries) {
      expect(AdvancedSearchFilter(type: type).toQueryParameters('q'),
          {'q': 'q', 'Refer': 'g', key: value, 'suball': '1'});
    }
    const media = {
      AdvancedSearchMedia.image: 'haspic',
      AdvancedSearchMedia.video: 'hasvideo',
      AdvancedSearchMedia.music: 'hasmusic',
      AdvancedSearchMedia.link: 'haslink',
    };
    for (final MapEntry(key: type, value: key) in media.entries) {
      expect(AdvancedSearchFilter(media: type).toQueryParameters('q'),
          {'q': 'q', 'Refer': 'g', 'typeall': '1', key: '1'});
    }
  });

  test('serializes relative and custom ranges with unpadded hours', () {
    final now = DateTime(2026, 12, 6, 0, 15);
    const starts = {
      AdvancedSearchTimePreset.hour1: '2026-12-05-23',
      AdvancedSearchTimePreset.hour24: '2026-12-05-0',
      AdvancedSearchTimePreset.day7: '2026-11-29-0',
      AdvancedSearchTimePreset.day30: '2026-11-06-0',
    };
    for (final entry in starts.entries) {
      final query = AdvancedSearchFilter(timePreset: entry.key)
          .toQueryParameters('猫', now: now);
      expect(query['timescope'], 'custom:${entry.value}:2026-12-06-0');
    }
    final filter = AdvancedSearchFilter(
      type: AdvancedSearchType.original,
      media: AdvancedSearchMedia.video,
      timePreset: AdvancedSearchTimePreset.custom,
      customStart: DateTime(2026, 12, 1),
      customEnd: DateTime(2026, 12, 6, 23),
    );
    expect(filter.isActive, isTrue);
    expect(filter.activeCount, 3);
    expect(filter.toQueryParameters('猫', page: 2), {
      'q': '猫',
      'Refer': 'g',
      'page': '2',
      'scope': 'ori',
      'hasvideo': '1',
      'timescope': 'custom:2026-12-01-0:2026-12-06-23',
    });
  });

  test('local filters match repost media, links, originals and time bounds',
      () {
    final start = DateTime(2026, 12, 1), end = DateTime(2026, 12, 6, 23);
    const shared = WeiboPost(
      id: '10',
      author: '甲',
      text: '旧微博',
      images: [
        PostImage(
            thumbnailUrl: 'https://wx1.sinaimg.cn/a',
            fullUrl: 'https://wx1.sinaimg.cn/a'),
      ],
      videos: [
        PostVideo(title: '', streamUrl: 'https://video.weibo.com/a.mp4')
      ],
    );
    final post = WeiboPost(
      id: '11',
      author: '乙',
      text: '猫',
      createdAt: start,
      shortLinks: const {'链接': 'https://t.cn/test'},
      retweet: shared,
    );
    expect(
        const AdvancedSearchFilter(type: AdvancedSearchType.original)
            .matchesLocal(post),
        isFalse);
    for (final media in [
      AdvancedSearchMedia.image,
      AdvancedSearchMedia.video,
      AdvancedSearchMedia.link
    ]) {
      expect(AdvancedSearchFilter(media: media).matchesLocal(post), isTrue);
    }
    final range = AdvancedSearchFilter(
      timePreset: AdvancedSearchTimePreset.custom,
      customStart: start,
      customEnd: end,
    );
    expect(range.matchesLocal(post), isTrue);
    expect(
        range.matchesLocal(
            WeiboPost(id: '1', author: '', text: '', createdAt: end)),
        isTrue);
    expect(
        range.matchesLocal(WeiboPost(
            id: '2',
            author: '',
            text: '',
            createdAt: end.add(const Duration(seconds: 1)))),
        isFalse);
    expect(range.matchesLocal(shared), isFalse);
  });

  test(
      'parses cards with full text, author, time, images, counts and next page',
      () {
    final result = parseDesktopSearchHtml(_searchHtml);
    expect(result.posts.map((post) => post.id), ['101', '102']);
    final post = result.posts.first;
    expect(post.author, '小猫');
    expect(post.authorUid, '42');
    expect(post.avatarUrl, 'https://tvax.sinaimg.cn/avatar.jpg');
    expect(post.createdAt, DateTime.utc(2026, 12, 6, 3, 20));
    expect(post.source, '微博网页版');
    expect(post.text, '完整 & 正文\n第二行');
    expect(post.images.single.thumbnailUrl,
        'https://wx1.sinaimg.cn/thumb150/cat.jpg');
    expect(post.images.single.fullUrl, 'https://wx1.sinaimg.cn/large/cat.jpg');
    expect((post.reposts, post.comments, post.likes), (12, 1234, 56));
    expect(result.posts[1].text, '普通正文 <3');
    expect(result.posts[1].authorUid, '43');
    expect(result.hasMore, isTrue);
    expect(result.next?.parameters['page'], '3');
  });

  test('recognizes next classes and ignores previous or disabled links', () {
    expect(
        parseDesktopSearchHtml('<a class="next" href="?page=2">下一页</a>')
            .hasMore,
        isTrue);
    expect(parseDesktopSearchHtml('''
      <ul class="page-list"><li><a href="?page=1">上一页</a></li>
      <li><span class="next disabled">下一页</span></li></ul>
    ''').hasMore, isFalse);
  });

  test('login and visitor documents ask the user to restore their session', () {
    for (final page in [
      '<script>location.href="https://passport.weibo.com/visitor"</script>',
      '<title>Sina Visitor System</title>',
      '<title>登录 - 微博</title>',
    ]) {
      expect(
          () => parseDesktopSearchHtml(page),
          throwsA(isA<FeedException>()
              .having((e) => e.needsSession, 'needsSession', true)));
    }
  });

  test('advanced post tabs use desktop search and restart from page one',
      () async {
    final requests = <Uri>[];
    final controller = WeiboSearchController(
        api: SearchApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'cards': []}
      },
      getSearchHtml: (uri) async {
        requests.add(uri);
        return _searchHtml;
      },
    ));
    addTearDown(controller.dispose);
    await controller.select(SearchKind.realtime);
    await controller.submit('猫 & 狗');
    await controller.setAdvancedFilter(
        const AdvancedSearchFilter(type: AdvancedSearchType.original));
    await controller.loadMore();
    expect(requests.map((uri) => (uri.host, uri.path)),
        [('s.weibo.com', '/weibo'), ('s.weibo.com', '/weibo')]);
    expect(requests.first.queryParameters,
        {'q': '猫 & 狗', 'Refer': 'g', 'scope': 'ori', 'suball': '1'});
    expect(requests.last.queryParameters['page'], '3');
    expect(controller.current.hasMore, isFalse);
    expect(controller.current.posts, hasLength(2));

    await controller.select(SearchKind.users);
    await controller.setAdvancedFilter(
        const AdvancedSearchFilter(type: AdvancedSearchType.original));
    expect(controller.kind, SearchKind.posts);
    expect(requests.last.queryParameters['page'], isNull);
  });

  test('mobile category IDs select results and extract related users',
      () async {
    final requests = <Uri>[];
    final api = SearchApi(getJson: (uri) async {
      requests.add(uri);
      return {
        'ok': 1,
        'data': {
          'cards': [
            {
              'card_type': 11,
              'card_group': [
                {
                  'card_type': 10,
                  'user': {'id': 42, 'screen_name': '相关账号'}
                },
              ]
            },
            {
              'card_type': 8,
              'title_sub': '#猫#',
              'desc1': '话题简介',
              'scheme': 'https://m.weibo.cn/p/100808test'
            },
            {
              'card_type': 9,
              'mblog': {'idstr': '101', 'text': '正文'}
            },
          ],
        },
      };
    });
    const ids = {
      SearchKind.posts: 1,
      SearchKind.realtime: 61,
      SearchKind.users: 3,
      SearchKind.images: 63,
      SearchKind.videos: 64,
      SearchKind.hot: 60,
      SearchKind.topics: 38,
      SearchKind.superTopics: 98,
    };
    for (final entry in ids.entries) {
      final result = await api.search('猫', entry.key);
      expect(requests.last.host, 'm.weibo.cn');
      expect(requests.last.queryParameters['containerid'],
          '100103type=${entry.value}&q=猫');
      if (entry.key == SearchKind.posts) {
        expect(result.posts.single.id, '101');
        expect(result.users.single.uid, '42');
      }
      if (entry.key == SearchKind.topics) {
        expect(result.topics.single.name, '#猫#');
        expect(result.topics.single.description, '话题简介');
      }
      if (entry.key == SearchKind.superTopics) {
        expect(result.topics.single.id, '100808test');
      }
    }
    expect(requests, hasLength(ids.length));
  });

  test('desktop transport rejects destinations outside search before restoring',
      () async {
    final session = WebSession(site: WeiboSite.desktop);
    addTearDown(session.dispose);
    final transport = WeiboTransport(session);
    addTearDown(transport.close);
    for (final url in [
      'http://s.weibo.com/weibo',
      'https://weibo.com/weibo',
      'https://s.weibo.com:8443/weibo',
      'https://user@s.weibo.com/weibo',
      'https://s.weibo.com/weibo/extra',
    ]) {
      await expectLater(
          transport.getSearchHtml(Uri.parse(url)),
          throwsA(
            isA<FeedException>()
                .having((e) => e.needsSession, 'needsSession', false),
          ));
    }
  });

  test('local search opens empty and combines keyword and media without HTTP',
      () async {
    final controller = WeiboSearchController(
        api: SearchApi(
      getJson: (_) async => throw StateError('unexpected HTTP request'),
      readHistory: () async => parseDesktopSearchHtml(_searchHtml).posts,
    ));
    addTearDown(controller.dispose);
    await controller.select(SearchKind.history);
    expect(controller.current.posts, hasLength(2));
    await controller.submit('第二');
    expect(controller.current.posts, hasLength(2));
    await controller.setAdvancedFilter(
        const AdvancedSearchFilter(media: AdvancedSearchMedia.image));
    expect(controller.current.posts.single.id, '101');
    await controller.submit('缩略');
    expect(controller.current.posts, isEmpty);
  });
}
