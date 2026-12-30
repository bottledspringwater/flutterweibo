import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_controller.dart';
import 'package:flutterweibo/messages/unread_counts.dart';

void main() {
  test('a throttled reminder cancels all subsequent reminder writes', () async {
    final api = MessagesApi(
        getJson: (_) async => throw StateError('unused'),
        getDesktopJson: (_) async => throw StateError('unused'));
    var writes = 0;
    await expectLater(api.clearNotificationReminders((uri, fields) async {
      writes++;
      return {'ok': 0, 'msg': '请求频繁'};
    }),
        throwsA(
            isA<FeedException>().having((e) => e.rateLimited, 'limit', true)));
    expect(writes, 1);
  });

  test('clears each interaction reminder even if one request fails', () async {
    final api = MessagesApi(
        getJson: (_) async => throw StateError('unused'),
        getDesktopJson: (_) async => throw StateError('unused'));
    final writes = <(Uri, Map<String, dynamic>)>[];
    await api.clearNotificationReminders((uri, fields) async {
      writes.add((uri, fields));
      if (fields['type'] == 'cmt') throw StateError('network failure');
      return {
        'ok': 1,
        'data': {'result': true}
      };
    });
    expect(writes, hasLength(8));
    for (final (uri, fields) in writes) {
      expect(uri, Uri.https('weibo.com', '/ajax/message/remind'));
      expect(fields['value'], 0);
    }
    expect(
        writes.map((write) => write.$2['type']),
        unorderedEquals([
          'mention_status',
          'attention_mention_status',
          'all_mention_cmt',
          'mention_cmt',
          'attention_mention_cmt',
          'cmt',
          'attention_cmt',
          'attitude'
        ]));
  });

  test('clearNotificationReminders selectively clears only non-zero categories',
      () async {
    final api = MessagesApi(
        getJson: (_) async => throw StateError('unused'),
        getDesktopJson: (_) async => throw StateError('unused'));
    final types = <Object?>[];
    await api.clearNotificationReminders(
      (uri, fields) async {
        types.add(fields['type']);
        return {
          'ok': 1,
          'data': {'result': true}
        };
      },
      current: const UnreadCounts(
        comments: 2,
        likes: 0,
        mentions: 0,
        mentionPosts: 0,
        mentionComments: 0,
        completeMentions: true,
      ),
    );
    expect(types, unorderedEquals(['cmt', 'attention_cmt']));
  });

  test('clearUnreadCategories clears mobile-only inbox categories when needed',
      () async {
    final api = MessagesApi(
        getJson: (_) async => throw StateError('unused'),
        getDesktopJson: (_) async => throw StateError('unused'));
    final mobileGets = <Uri>[];
    await api.clearUnreadCategories(
      const UnreadCounts(
          comments: 2, likes: 1, mentions: 3, completeMentions: false),
      getMobile: (uri) async {
        mobileGets.add(uri);
        return {'ok': 1, 'data': []};
      },
    );
    expect(
        mobileGets.map((uri) => '${uri.host}${uri.path}?${uri.query}'),
        unorderedEquals([
          'm.weibo.cn/message/mentionsAt?page=1',
          'm.weibo.cn/message/mentionsCmt?page=1',
          'm.weibo.cn/message/cmt?page=1',
          'm.weibo.cn/message/attitude?page=1',
        ]));
  });

  test(
      'clearUnreadCategories selectively clears non-zero categories and tolerates failures',
      () async {
    final api = MessagesApi(
        getJson: (_) async => throw StateError('unused'),
        getDesktopJson: (_) async => throw StateError('unused'));
    final seen = <String>[];
    await api.clearUnreadCategories(
      const UnreadCounts(
        comments: 0,
        likes: 2,
        mentions: 1,
        mentionPosts: 0,
        mentionComments: 1,
        completeMentions: true,
      ),
      getMobile: (uri) async {
        seen.add('mobile:${uri.path}');
        if (uri.path == '/message/mentionsCmt') {
          throw StateError('mobile failure');
        }
        return {'ok': 1, 'data': []};
      },
      getDesktop: (uri) async {
        seen.add('desktop:${uri.path}');
        return {'ok': 1, 'data': {}};
      },
    );
    expect(
        seen,
        unorderedEquals([
          'mobile:/message/mentionsCmt',
          'desktop:/ajax/comments/mentions',
          'mobile:/message/attitude',
          'desktop:/ajax/message/attitudes',
        ]));
  });

  test('account restored while inbox is loading cannot reveal another account',
      () async {
    String? expected = '123';
    final api = MessagesApi(
        getJson: (_) async => throw StateError('unused'),
        expectedUid: () => expected,
        getDesktopJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '123'};
          expected = '456';
          return {
            'ok': 1,
            'data': {
              'comments': [
                {
                  'idstr': '1',
                  'text': 'wrong account',
                  'user': {'idstr': '3', 'screen_name': 'user'}
                }
              ],
              'next_cursor': 0
            }
          };
        });
    await expectLater(
        api.fetch(MessageKind.comments, 1),
        throwsA(isA<FeedException>()
            .having((e) => e.needsSession, 'needsSession', true)));
  });
  final post = {
    'idstr': '10',
    'text': '原帖',
    'user': {'idstr': '1', 'screen_name': '作者'}
  };
  Map<String, dynamic> comment(String id) => {
        'idstr': id,
        'text': '回复',
        'user': {'idstr': '3', 'screen_name': '读者'},
        'status': post,
        'reply_comment': {'text': '上一条评论'},
      };
  Future<Map<String, dynamic>> noMobile(Uri _) async =>
      throw StateError('unexpected mobile request');
  test('desktop comments preserve opaque cursor, original post and reply',
      () async {
    final requests = <Uri>[];
    final api = MessagesApi(
        getJson: noMobile,
        expectedUid: () => '123',
        getDesktopJson: (uri) async {
          requests.add(uri);
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '123'};
          return {
            'ok': 1,
            'data': {
              'comments': [comment('2')],
              'next_cursor': '9007199254740993',
              'total_number': 475
            }
          };
        });
    final page = await api.fetch(MessageKind.comments, 1);
    expect(page.items.single.post!.id, '10');
    expect(page.items.single.reply, '上一条评论');
    expect(page.nextCursor, contains('\"desktop\":\"9007199254740993\"'));
    expect(page.hasMore, true);
    expect(requests.last.toString(), 'https://weibo.com/ajax/message/cmt');
    await api.fetch(MessageKind.comments, 2, cursor: page.nextCursor);
    expect(requests.last.queryParameters, {'max_id': '9007199254740993'});
  });
  test('following comments preserve the desktop filter across pages', () async {
    final requests = <Uri>[];
    final api = MessagesApi(
      getJson: noMobile,
      expectedUid: () => '123',
      getDesktopJson: (uri) async {
        if (uri.path == '/ajax/statuses/config')
          return {'ok': 1, 'data': '123'};
        requests.add(uri);
        return {
          'ok': 1,
          'data': {
            'comments': [comment('5')],
            'next_cursor': 'older'
          },
        };
      },
    );
    final first = await api.fetch(MessageKind.comments, 1,
        commentCategory: CommentCategory.following);
    await api.fetch(MessageKind.comments, 2,
        commentCategory: CommentCategory.following, cursor: first.nextCursor);
    expect(requests.map((uri) => uri.path), everyElement('/ajax/message/cmt'));
    expect(requests.map((uri) => uri.queryParameters), [
      {'filter_by_author': '1'},
      {'filter_by_author': '1', 'max_id': 'older'},
    ]);
  });

  test('sent comments use each site’s sent endpoint before accepting data',
      () async {
    final requests = <Uri>[];
    final api = MessagesApi(
      getJson: (uri) async {
        requests.add(uri);
        return {'ok': 1, 'data': false};
      },
      getDesktopJson: (uri) async {
        if (uri.path == '/ajax/statuses/config')
          return {'ok': 1, 'data': '123'};
        requests.add(uri);
        return {
          'ok': 1,
          'data': {
            'comments': [comment('5')],
            'next_cursor': 0
          },
        };
      },
    );
    final result = await api.fetch(MessageKind.comments, 1,
        commentCategory: CommentCategory.sent);
    expect(result.source, 'desktop');
    expect(requests.map((uri) => uri.path),
        ['/ajax/message/myCmt'],
        reason: 'single-site: desktop only when it succeeds');
  });

  test('likes keep mobile endpoint and actor-specific deduplication', () async {
    final api = MessagesApi(
        getDesktopJson: (_) async =>
            throw StateError('unexpected desktop request'),
        getJson: (uri) async {
          expect(uri.toString(), 'https://m.weibo.cn/message/attitude?page=1');
          return {
            'ok': 1,
            'data': {
              'data': [
                comment('2'),
                {
                  ...comment('2'),
                  'user': {'idstr': '4', 'screen_name': '另一位读者'}
                }
              ],
              'maxPage': 1
            }
          };
        });
    final page = await api.fetch(MessageKind.likes, 1);
    expect(page.items.map((e) => e.id), ['2:3', '2:4']);
    expect(page.hasMore, false);
  });
  test('post mentions include originals and reposts across desktop pages',
      () async {
    var mobileCalls = 0;
    final desktopCursors = <String?>[];
    final api = MessagesApi(
        getJson: (uri) async {
          expect(uri.queryParameters['page'], '1');
          mobileCalls++;
          if (mobileCalls <= 2) throw StateError('mobile unavailable');
          return {
            'ok': 1,
            'data': {'data': [], 'maxPage': 1}
          };
        },
        expectedUid: () => '123',
        getDesktopJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '123'};
          desktopCursors.add(uri.queryParameters['max_id']);
          if (!uri.hasQuery)
            return {
              'ok': 1,
              'data': {
                'statuses': [post],
                'next_cursor': 'next'
              }
            };
          expect(uri.queryParameters, {'max_id': 'next'});
          return {
            'ok': 1,
            'data': {
              'statuses': [
                {...post, 'idstr': '11', 'retweeted_status': post}
              ],
              'next_cursor': 0
            }
          };
        });
    final first = await api.fetch(MessageKind.reposts, 1);
    expect(first.items.single.post!.id, '10');
    expect(first.sourceIds, ['10:1']);
    expect(first.hasMore, true);
    final second =
        await api.fetch(MessageKind.reposts, 2, cursor: first.nextCursor);
    expect(second.items.single.post!.id, '11');
    expect(second.items.single.post!.retweet!.id, '10');
    expect(second.hasMore, false);
    expect(mobileCalls, 0, reason: 'desktop succeeded; mobile is not read');
    expect(desktopCursors, [null, 'next']);
  });
  test('identity failure and account mismatch are not empty inboxes', () async {
    for (final uid in ['0', '', '456']) {
      var listRequested = false;
      final api = MessagesApi(
          getJson: noMobile,
          expectedUid: () => '123',
          getDesktopJson: (uri) async {
            if (uri.path == '/ajax/statuses/config')
              return {'ok': 1, 'data': uid};
            listRequested = true;
            return {
              'ok': 1,
              'data': {'comments': []}
            };
          });
      await expectLater(
          api.fetch(MessageKind.comments, 1),
          throwsA(isA<FeedException>()
              .having((e) => e.needsSession, 'needsSession', true)));
      expect(listRequested, false);
    }
  });
  test('desktop false payload is rejected; only real empty array ends paging',
      () async {
    for (final data in [
      false,
      true,
      {'unexpected': []},
      {'comments': <dynamic>[], 'next_cursor': 0}
    ]) {
      final api = MessagesApi(
          getJson: noMobile,
          expectedUid: () => '123',
          getDesktopJson: (uri) async => uri.path == '/ajax/statuses/config'
              ? {'ok': 1, 'data': '123'}
              : {'ok': 1, 'data': data});
      if (data is Map && data.containsKey('comments')) {
        final page = await api.fetch(MessageKind.comments, 1);
        expect(page.items, isEmpty);
        expect(page.hasMore, false);
      } else {
        await expectLater(
            api.fetch(MessageKind.comments, 1), throwsA(isA<FeedException>()));
      }
    }
  });
  test(
      'mobile empty and failed desktop remains an error rather than fake empty',
      () async {
    final api = MessagesApi(
        getJson: (_) async => {'ok': 1, 'data': false},
        getDesktopJson: noMobile);
    await expectLater(api.fetch(MessageKind.likes, 1), throwsA(isA<Object>()));
  });
  test('shape diagnostics never include private values or dynamic keys', () {
    final shape = messageResponseShape({
      'data': {
        'comments': [],
        'next_cursor': 'private-cursor',
        'private-id': 'secret',
        'text': 'private body'
      }
    });
    expect(shape, contains('list(0)'));
    expect(shape, isNot(contains('secret')));
    expect(shape, isNot(contains('private')));
  });
  test('paging retry preserves cursor and rows; refresh clears cursor',
      () async {
    var fail = false;
    final requests = <String?>[];
    final controller = MessagesController(load: (page, cursor) async {
      requests.add(cursor);
      if (fail) throw Exception('network');
      return MessagePage([MessageEntry(id: '$page', author: '用户', text: '消息')],
          sourceIds: ['$page'],
          hasMore: page < 2,
          nextCursor: page < 2 ? '9007199254740993' : null);
    });
    await controller.refresh();
    fail = true;
    await controller.more();
    expect(controller.items.length, 1);
    final pagingError = controller.error;
    expect(pagingError, isNotNull);
    await controller.sync();
    expect(controller.error, pagingError);
    fail = false;
    await controller.retry();
    expect(requests, [null, '9007199254740993', null, '9007199254740993']);
    expect(controller.error, isNull);
    expect(controller.items.length, 2);
    await controller.refresh();
    expect(requests.last, null);
    expect(controller.items.length, 1);
    controller.dispose();
  });
  test('repeated mobile source rows stop despite increasing page cursor',
      () async {
    final controller = MessagesController(
        load: (page, _) async => MessagePage([],
            sourceIds: ['same'],
            hasMore: true,
            nextCursor: 'mobile:${page + 1}'));
    await controller.refresh();
    expect(controller.hasMore, true);
    await controller.more();
    expect(controller.hasMore, false);
    controller.dispose();
  });
  test('cursor progress allows empty pages and stops repeating cursors',
      () async {
    final controller = MessagesController(
        load: (_, __) async => const MessagePage([],
            sourceIds: [], hasMore: true, nextCursor: 'next'));
    await controller.refresh();
    expect(controller.hasMore, true);
    await controller.more();
    expect(controller.hasMore, false);
    controller.dispose();
  });

  test(
      'first page returns empty without error when mobile has data:false and desktop confirms empty array',
      () async {
    final emptyDesktopApi = MessagesApi(
      expectedUid: () => '123',
      getJson: (_) async => {'ok': 1, 'data': false},
      getDesktopJson: (uri) async {
        if (uri.path == '/ajax/statuses/config') {
          return {'ok': 1, 'data': '123'};
        }
        return {
          'ok': 1,
          'data': {'comments': [], 'attitudes': [], 'next_cursor': 0},
        };
      },
    );

    final sent = await emptyDesktopApi.fetch(MessageKind.comments, 1,
        commentCategory: CommentCategory.sent);
    expect(sent.items, isEmpty);
    expect(sent.hasMore, isFalse);

    final mentionCmt = await emptyDesktopApi.fetch(MessageKind.reposts, 1,
        mentionCategory: MentionCategory.comments);
    expect(mentionCmt.items, isEmpty);
    expect(mentionCmt.hasMore, isFalse);

    final likes = await emptyDesktopApi.fetch(MessageKind.likes, 1);
    expect(likes.items, isEmpty);
    expect(likes.hasMore, isFalse);

    final realFailureApi = MessagesApi(
      expectedUid: () => '123',
      getJson: (_) async => throw const FeedException('timeout'),
      getDesktopJson: (uri) async {
        if (uri.path == '/ajax/statuses/config') {
          return {'ok': 1, 'data': '123'};
        }
        return {
          'ok': 1,
          'data': {'comments': [], 'next_cursor': 0},
        };
      },
    );
    // Desktop is the single primary source: a confirmed empty page is final
    // and the failing mobile site is never consulted.
    final confirmed = await realFailureApi.fetch(MessageKind.comments, 1,
        commentCategory: CommentCategory.sent);
    expect(confirmed.items, isEmpty);
  });

  test('single malformed notification row is isolated when valid rows exist while all-malformed page fails',
      () async {
    final mixedApi = MessagesApi(
      expectedUid: () => '123',
      getDesktopJson: (uri) async {
        if (uri.path == '/ajax/statuses/config') {
          return {'ok': 1, 'data': '123'};
        }
        return {
          'ok': 1,
          'data': {
            'comments': [
              'not-a-map',
              {
                'idstr': '9001',
                'text': '正常评论',
                'created_at': 'Tue Dec 09 20:00:00 +0800 2026',
                'user': {'idstr': '77', 'screen_name': '正常用户'},
                'status': {'idstr': '5001', 'text': '原微博'},
              },
            ],
            'next_cursor': 0,
          },
        };
      },
      getJson: (_) async => {'ok': 1, 'data': false},
    );

    final mixed = await mixedApi.fetch(MessageKind.comments, 1);
    expect(mixed.items.map((e) => e.text), ['正常评论']);

    final allBadApi = MessagesApi(
      expectedUid: () => '123',
      getDesktopJson: (uri) async {
        if (uri.path == '/ajax/statuses/config') {
          return {'ok': 1, 'data': '123'};
        }
        return {
          'ok': 1,
          'data': {
            'comments': ['not-a-map'],
            'next_cursor': 0,
          },
        };
      },
      getJson: (_) async => throw const FeedException('mobile down'),
    );

    await expectLater(
      allBadApi.fetch(MessageKind.comments, 1),
      throwsA(isA<FeedException>()),
    );
  });
}
