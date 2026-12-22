import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

void main() {
  test('fresh posts refresh unconfirmed VIP on the author or quote', () async {
    const legacy = {
      'known': true,
      'membershipKnown': true,
      'membership': 'vip',
      'rank': 6
    };
    final old = UserIdentity.fromSnapshot(legacy);
    final confirmed = UserIdentity.fromSnapshot({...legacy, 'svipKnown': true});
    WeiboPost fresh(UserIdentity author, UserIdentity quote) => WeiboPost(
        id: '123',
        author: 'A',
        authorUid: '5',
        text: 'body',
        receivedAt: DateTime.now(),
        canRepost: true,
        liked: false,
        favorited: true,
        identity: author,
        retweet:
            WeiboPost(id: '456', author: 'B', text: 'quote', identity: quote));
    var reads = 0;
    final api = PostDetailApi(getJson: (uri) async {
      expect(uri.path, '/statuses/show');
      reads++;
      const user = {'mbtype': 12, 'mbrank': 6, 'svip': 1};
      return {
        'ok': 1,
        'data': {
          'idstr': '123',
          'text': 'body',
          'user': {...user, 'idstr': '5'},
          'retweeted_status': {'idstr': '456', 'text': 'quote', 'user': user}
        }
      };
    });
    final current = fresh(confirmed, confirmed);
    expect(
        (await api.fetchPost('123', initial: current, reuseFresh: true)).post,
        same(current));
    expect(reads, 0);
    for (final initial in [fresh(old, confirmed), fresh(confirmed, old)]) {
      final detail =
          await api.fetchPost('123', initial: initial, reuseFresh: true);
      expect(detail.post.identity.membership, Membership.svip);
      expect(detail.post.retweet!.identity.membership, Membership.svip);
    }
    expect(reads, 2);
  });

  test('fresh complete live post skips show only on initial open', () async {
    var reads = 0;
    final row = {
      'idstr': '123',
      'user': {'idstr': '5', 'screen_name': 'A'},
      'can_repost': true,
      'text': 'body',
      'liked': false,
      'favorited': true
    };
    final api = PostDetailApi(getJson: (uri) async {
      reads++;
      return {'ok': 1, 'data': row};
    });
    final post = WeiboPost.fromJson(row);
    final detail = await api.fetchPost('123', initial: post, reuseFresh: true);
    expect(detail.post, same(post));
    expect(reads, 0);
    await api.fetchPost('123', initial: post);
    expect(reads, 1);
    await api.fetchPost('123',
        initial: WeiboPost.fromJson({...row, 'liked': null}), reuseFresh: true);
    expect(reads, 2);
  });
  test('time comments preserve the server-selected filter and cursor',
      () async {
    final requests = <Uri>[];
    final api = PostDetailApi(getJson: (uri) async {
      requests.add(uri);
      final flow = uri.queryParameters['flow'];
      return {
        'ok': 1,
        'data': [],
        'filter_group': [
          {'title': '按热度', 'param': 'flow=0'},
          {'title': '按时间', 'param': 'flow=1'},
        ],
        'max_id': flow != null && requests.length == 2 ? '987' : 0,
      };
    });
    final first = await api.fetchEntries('123', DetailTab.comments,
        authorUid: '42', order: DetailOrder.time);
    expect(first.hasMore, isTrue);
    final next = await api.fetchEntries('123', DetailTab.comments,
        authorUid: '42', order: DetailOrder.time, cursor: first.cursor);
    expect(next.hasMore, isFalse);
    expect(
        requests.map((uri) => uri.queryParameters['flow']), [null, '1', '1']);
    expect(requests.last.queryParameters['max_id'], '987');
  });

  test('reply cursors and repost page numbers stay independent', () async {
    final requests = <Uri>[];
    Map<String, dynamic> row(String id) => {
          'idstr': id,
          'text': '正文',
          'user': {'id': 12, 'screen_name': '作者'},
        };
    final api = PostDetailApi(getJson: (uri) async {
      requests.add(uri);
      if (uri.path == '/comments/hotFlowChild') {
        return {
          'ok': 1,
          'data': [row('2')],
          'max_id': requests.length == 1 ? '345' : 0,
          'max_id_type': 1,
        };
      }
      return {
        'ok': 1,
        'data': {
          'data': [row('3')],
          'hot_data': [row('4')],
          'max': 8
        },
      };
    });
    final replies = await api.fetchReplies('1');
    expect(replies.entries.single.id, '2');
    await api.fetchReplies('1', cursor: replies.cursor);
    expect(requests.last.queryParameters, {
      'cid': '1',
      'max_id': '345',
      'max_id_type': '1',
    });
    final reposts = await api.fetchEntries('123', DetailTab.reposts, page: 2);
    expect(requests.last.queryParameters['page'], '2');
    expect(reposts.entries.single.id, '3');
    expect(reposts.hasMore, isTrue);
  });

  test('time-sorted replies restart with a mobile cursor after desktop failure',
      () async {
    final requests = <Uri>[];
    Map<String, dynamic> row(String id, String time) => {
          'idstr': id,
          'text': '回复 $id',
          'created_at': 'Mon Nov 23 16:$time:00 +0800 2026',
          'user': {'screen_name': '作者'},
        };
    final api = PostDetailApi(
      canReadDesktopMedia: () => true,
      getJson: (uri) async {
        requests.add(uri);
        final cursor = uri.queryParameters['max_id'];
        if (uri.host == 'weibo.com') {
          if (cursor != null) throw StateError('Desktop unavailable');
          return {
            'ok': 1,
            'data': [row('12', '58')],
            'max_id': 'desktop-next',
          };
        }
        expect(uri.path, '/comments/hotFlowChild');
        expect(uri.queryParameters['flow'], isNull);
        return {
          'ok': 1,
          'data': [row('11', '41'), row('10', '57')],
          'max_id': cursor == '0' ? 'mobile-next' : '0',
        };
      },
    );
    Future<DetailEntries> page([FeedCursor? cursor]) => api.fetchReplies('1',
        authorUid: '42', order: DetailOrder.time, cursor: cursor);

    final first = await page();
    final fallback = await page(first.cursor);
    expect(fallback.entries.map((entry) => entry.id), ['10', '11']);
    await page(fallback.cursor);
    expect(requests.map((uri) => uri.queryParameters['max_id']),
        [null, 'desktop-next', '0', 'mobile-next']);
    expect(requests.map((uri) => uri.host),
        ['weibo.com', 'weibo.com', 'm.weibo.cn', 'm.weibo.cn']);
  });

  test(
      'detail extends truncated body and keeps media and explicit restrictions',
      () async {
    final paths = <String>[];
    final api = PostDetailApi(getJson: (uri) async {
      paths.add(uri.path);
      if (uri.path.endsWith('extend'))
        return {
          'ok': 1,
          'data': {'longTextContent': '完整<br>正文'}
        };
      return {
        'ok': 1,
        'data': {
          'idstr': '123',
          'text': '截断',
          'isLongText': true,
          'can_repost': false,
          'visible': {'text': '仅粉丝可见'},
          'pics': [
            {'url': 'https://example.com/p.jpg'}
          ]
        }
      };
    });
    final detail = await api.fetchPost('123');
    expect(detail.post.text, '完整\n正文');
    expect(detail.post.images, hasLength(1));
    expect(detail.canRepost, false);
    expect(detail.visibility, '仅粉丝可见');
    expect(paths, ['/statuses/show', '/statuses/extend']);
  });
  test('mobile liked state and restricted visibility control actions',
      () async {
    final api = PostDetailApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'idstr': '123',
                'text': '正文',
                'liked': true,
                'visible': {'type': 1},
              },
            });
    final detail = await api.fetchPost('123');
    expect(detail.liked, isTrue);
    expect(detail.canRepost, isFalse);
  });

  test('lists preserve page protocol, normalize users, and stop at max page',
      () async {
    Uri? request;
    final api = PostDetailApi(getJson: (uri) async {
      request = uri;
      return {
        'ok': 1,
        'data': {
          'data': [
            {
              'id': '7',
              'user': {'screen_name': '用户'},
              'text': '<b>评论</b>'
            }
          ],
          'max': 2
        }
      };
    });
    final page = await api.fetchEntries('123', DetailTab.comments, page: 2);
    expect(request!.path, '/api/comments/show');
    expect(request!.queryParameters['page'], '2');
    expect(page.entries.single.text, '评论');
    expect(page.hasMore, false);
  });
  test('denial and malformed success are not empty lists', () async {
    for (final response in [
      {'ok': 0, 'msg': '仅粉丝可见'},
      {'ok': 1, 'data': {}}
    ]) {
      final api = PostDetailApi(getJson: (_) async => response);
      await expectLater(api.fetchEntries('123', DetailTab.reposts),
          throwsA(isA<FeedException>()));
    }
  });
  test('new paths are narrowly allowed', () {
    expect(isWeiboApiUri(Uri.parse('https://m.weibo.cn/statuses/show?id=123')),
        true);
    expect(
        isWeiboApiUri(Uri.parse('https://m.weibo.cn/statuses/extend?id=123')),
        true);
    expect(
        isWeiboApiUri(Uri.parse('https://m.weibo.cn/statuses/destroy')), false);
  });

  test(
      'empty mobile reposts/attitudes and zero-comment time sorting return empty lists without throwing',
      () async {
    final emptyApi = PostDetailApi(getJson: (uri) async {
      if (uri.path == '/ajax/statuses/buildComments') {
        return {'ok': 1, 'data': [], 'max_id': 0};
      }
      return {'ok': 0, 'msg': '这里还没有内容'};
    });

    final reposts = await emptyApi.fetchEntries('123', DetailTab.reposts);
    expect(reposts.entries, isEmpty);
    expect(reposts.hasMore, isFalse);

    final likes = await emptyApi.fetchEntries('123', DetailTab.likes);
    expect(likes.entries, isEmpty);
    expect(likes.hasMore, isFalse);

    final zeroTime = await emptyApi.fetchEntries('123', DetailTab.comments,
        authorUid: '42', order: DetailOrder.time);
    expect(zeroTime.entries, isEmpty);
    expect(zeroTime.hasMore, isFalse);

    final calls = <String?>[];
    final fallbackApi = PostDetailApi(getJson: (uri) async {
      calls.add(uri.queryParameters['flow']);
      return {
        'ok': 1,
        'data': [
          {
            'idstr': '99',
            'text': '评论',
            'user': {'screen_name': '作者'},
          }
        ],
        'max_id': 0,
      };
    });
    final nonEmpty = await fallbackApi.fetchEntries('123', DetailTab.comments,
        authorUid: '42', order: DetailOrder.time);
    expect(nonEmpty.entries, hasLength(1));
    expect(calls, [null, '1']);
  });

  test('reposts accept an empty list with a blank message', () async {
    final api = PostDetailApi(
      getJson: (_) async => {'ok': 0, 'msg': '', 'data': []},
    );
    final result = await api.fetchEntries('123', DetailTab.reposts);
    expect(result.entries, isEmpty);
    expect(result.hasMore, isFalse);
  });

  test('likes accept a nested empty list without a message', () async {
    final api = PostDetailApi(
      getJson: (_) async => {
        'ok': 0,
        'data': {'data': [], 'total_number': 0},
      },
    );
    final result = await api.fetchEntries('123', DetailTab.likes);
    expect(result.entries, isEmpty);
    expect(result.hasMore, isFalse);
  });

  test('reposts reject a bare ok zero response', () async {
    final api = PostDetailApi(getJson: (_) async => {'ok': 0});
    await expectLater(
      api.fetchEntries('123', DetailTab.reposts),
      throwsA(isA<FeedException>().having(
          (e) => e.effectiveKind, 'kind', FeedErrorKind.invalidResponse)),
    );
  });

  test('mobile empty comment message with trailing callout returns empty list',
      () async {
    final api = PostDetailApi(
      getJson: (_) async => {'ok': 0, 'msg': '还没有人评论哦~快来抢沙发！'},
    );
    final result = await api.fetchEntries('123', DetailTab.comments);
    expect(result.entries, isEmpty);
    expect(result.hasMore, isFalse);
  });

  test('server error preserves endpoint, source, weiboCode, and diagnosticTag',
      () async {
    final api = PostDetailApi(getJson: (_) async => {'ok': 0, 'errno': 100005});
    await expectLater(
      api.fetchEntries('123', DetailTab.reposts),
      throwsA(isA<FeedException>()
          .having((e) => e.effectiveKind, 'kind', FeedErrorKind.rateLimited)
          .having((e) => e.weiboCode, 'weiboCode', 100005)
          .having((e) => e.endpoint, 'endpoint', '/api/statuses/repostTimeline')
          .having((e) => e.source, 'source', 'mobile')
          .having((e) => e.diagnosticTag, 'diagnosticTag', isNotNull)),
    );
  });
}
