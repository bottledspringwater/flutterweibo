import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/messages_api.dart';

void main() {
  test('usable mobile comments survive desktop failure', () async {
    final api = MessagesApi(
        getJson: (uri) async {
          expect(uri.path, '/message/cmt');
          return {
            'ok': 1,
            'data': {
              'data': [
                {
                  'id': '1',
                  'user': {'id': '2', 'screen_name': 'reader'},
                  'text': 'mobile'
                }
              ],
              'maxPage': 2
            }
          };
        },
        getDesktopJson: (_) async => throw StateError('desktop must not run'));
    final result = await api.fetch(MessageKind.comments, 1);
    expect(result.items.single.text, 'mobile');
    expect(result.nextCursor, contains('\"mobile\":\"2\"'));
  });

  test('mentions merge a slower source and retry only the failed source',
      () async {
    final mobilePending = Completer<Map<String, dynamic>>();
    final desktopRead = Completer<void>();
    var mobileCalls = 0;
    var desktopListCalls = 0;
    var failDesktop = false;
    Map<String, dynamic> row(String id, {String? text, String? avatar}) => {
          'id': id,
          if (text != null) 'text': text,
          'user': {
            'id': '2',
            'screen_name': 'reader',
            if (avatar != null) 'profile_image_url': avatar
          },
        };
    Map<String, dynamic> mobileRows() => {
          'ok': 1,
          'data': {
            'data': [row('shared', text: 'mobile body'), row('mobile')],
            'maxPage': 1,
          }
        };
    final api = MessagesApi(
      getJson: (_) async {
        mobileCalls++;
        return mobileCalls == 1 ? mobilePending.future : mobileRows();
      },
      getDesktopJson: (uri) async {
        if (failDesktop) throw Exception('desktop unavailable');
        if (uri.path == '/ajax/statuses/config')
          return {'ok': 1, 'data': '123'};
        desktopListCalls++;
        if (!desktopRead.isCompleted) desktopRead.complete();
        return {
          'ok': 1,
          'data': {
            'statuses': [
              row('shared', avatar: 'https://example.com/avatar.jpg'),
              row('desktop')
            ],
            'next_cursor': 0,
          }
        };
      },
    );
    var completed = false;
    final loading = api.fetch(MessageKind.reposts, 1).then((page) {
      completed = true;
      return page;
    });
    await desktopRead.future;
    expect(completed, isFalse,
        reason:
            'A useful fast response must still allow slower source supplementation');
    mobilePending.complete(mobileRows());
    final first = await loading;
    expect(first.items.map((entry) => entry.id),
        ['shared:2', 'mobile:2', 'desktop:2']);
    expect(first.items.first.text, 'mobile body');
    expect(first.items.first.avatar, 'https://example.com/avatar.jpg');
    expect(first.hasMore, isFalse);

    failDesktop = true;
    final refreshed = await api.fetch(MessageKind.reposts, 1);
    expect(refreshed.items.map((entry) => entry.id), ['shared:2', 'mobile:2']);
    expect(refreshed.hasMore, isTrue);
    final positions = jsonDecode(refreshed.nextCursor!.substring(9)) as Map;
    expect(positions['desktop'], '');
    expect(positions.containsKey('mobile'), isFalse);
    failDesktop = false;
    final retried =
        await api.fetch(MessageKind.reposts, 2, cursor: refreshed.nextCursor);
    expect(retried.items.map((entry) => entry.id), ['shared:2', 'desktop:2']);
    expect(retried.hasMore, isFalse);
    expect(mobileCalls, 2,
        reason:
            'Completed mobile source must not restart when desktop recovers');
    expect(desktopListCalls, 2);
  });

  for (final mobileData in [
    false,
    {'unexpected': []}
  ]) {
    test(
        'fallback checks identity and starts desktop cursor independently $mobileData',
        () async {
      final requests = <Uri>[];
      final api = MessagesApi(
          expectedUid: () => '123',
          getJson: (uri) async {
            requests.add(uri);
            return {'ok': 1, 'data': mobileData};
          },
          getDesktopJson: (uri) async {
            requests.add(uri);
            if (uri.path == '/ajax/statuses/config')
              return {'ok': 1, 'data': '123'};
            return {
              'ok': 1,
              'data': {
                'comments': [
                  {
                    'id': '1',
                    'user': {'id': '2', 'screen_name': 'reader'}
                  }
                ],
                'next_cursor': 'opaque:9007199254740993'
              }
            };
          });
      final first =
          await api.fetch(MessageKind.comments, 8, cursor: 'mobile:8');
      expect(requests.last.queryParameters, isEmpty);
      expect(first.nextCursor,
          contains('\"desktop\":\"opaque:9007199254740993\"'));
      final count = requests.where((u) => u.host == 'm.weibo.cn').length;
      await api.fetch(MessageKind.comments, 9, cursor: first.nextCursor);
      expect(
          requests.last.queryParameters, {'max_id': 'opaque:9007199254740993'});
      expect(requests.where((u) => u.host == 'm.weibo.cn').length, count + 1);
    });
  }
  test('unavailable mobile identity does not block working desktop', () async {
    var desktopCalls = 0;
    final api = MessagesApi(
        getJson: (_) async => throw Exception('network'),
        getDesktopJson: (uri) async {
          desktopCalls++;
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '123'};
          return {
            'ok': 1,
            'data': {
              'comments': [
                {
                  'id': '9',
                  'user': {'id': '2', 'screen_name': 'reader'}
                }
              ],
              'next_cursor': 0
            }
          };
        });
    expect((await api.fetch(MessageKind.comments, 1)).items.single.id, '9:2');
    expect(desktopCalls, 2);
  });
  test('both genuine empty lists produce honest empty', () async {
    final api = MessagesApi(
        expectedUid: () => '123',
        getJson: (_) async => {'ok': 1, 'data': []},
        getDesktopJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '123'}
            : {
                'ok': 1,
                'data': {'comments': [], 'next_cursor': 0}
              });
    final result = await api.fetch(MessageKind.comments, 1);
    expect(result.items, isEmpty);
    expect(result.hasMore, false);
  });
  test('mobile mentions preserve originals while desktop retries independently',
      () async {
    final mobilePages = <String?>[];
    var desktopCalls = 0;
    final api = MessagesApi(getDesktopJson: (uri) async {
      if (uri.path == '/ajax/statuses/config') {
        desktopCalls++;
        if (desktopCalls <= 2) throw StateError('temporarily unavailable');
        return {'ok': 1, 'data': '123'};
      }
      expect(uri.path, '/ajax/statuses/mentions');
      expect(uri.hasQuery, isFalse);
      return {
        'ok': 1,
        'data': {'statuses': [], 'next_cursor': 0}
      };
    }, getJson: (uri) async {
      final page = uri.queryParameters['page'];
      mobilePages.add(page);
      expect(uri.path, '/message/mentionsAt');
      return {
        'ok': 1,
        'data': {
          'data': [
            {
              'id': page,
              'user': {'id': '2', 'screen_name': 'reader'},
              if (page == '2')
                'retweeted_status': {'id': '9', 'text': 'original'}
            }
          ],
          'maxPage': 2,
        }
      };
    });
    final first = await api.fetch(MessageKind.reposts, 1);
    expect(first.items.single.post!.id, '1');
    expect(first.sourceIds, ['1:2']);
    final firstPositions = jsonDecode(first.nextCursor!.substring(9)) as Map;
    expect(firstPositions['mobile'], '2');
    expect(firstPositions['desktop'], '');
    final second =
        await api.fetch(MessageKind.reposts, 2, cursor: first.nextCursor);
    expect(second.items.single.id, '2:2');
    expect(second.items.single.post!.retweet!.id, '9');
    expect(second.hasMore, isTrue,
        reason: 'Desktop still has an unconfirmed pending page');
    final secondPositions = jsonDecode(second.nextCursor!.substring(9)) as Map;
    expect(secondPositions.containsKey('mobile'), isFalse);
    expect(secondPositions['desktop'], '');
    final third =
        await api.fetch(MessageKind.reposts, 3, cursor: second.nextCursor);
    expect(third.items, isEmpty);
    expect(third.hasMore, isFalse);
    expect(mobilePages, ['1', '2']);
    expect(desktopCalls, 3);
  });
  test('likes fallback uses desktop attitudes schema', () async {
    final api = MessagesApi(
        expectedUid: () => '123',
        getJson: (_) async => {'ok': 1, 'data': false},
        getDesktopJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '123'};
          expect(uri.path, '/ajax/message/attitudes');
          return {
            'ok': 1,
            'data': {
              'attitudes': [
                {
                  'id': '1',
                  'user': {'id': '2', 'screen_name': 'reader'}
                }
              ],
              'next_cursor': 0
            }
          };
        });
    expect((await api.fetch(MessageKind.likes, 1)).items.single.text, '赞了你的微博');
  });
  test('likes include unique records and independently page both sites',
      () async {
    Map<String, dynamic> notice(String id) => {
          'id': id,
          'user': {'id': '2', 'screen_name': 'reader'},
          'status': {'idstr': id, 'text': '微博内容'},
        };
    final api = MessagesApi(
      expectedUid: () => '123',
      getJson: (uri) async {
        final first = uri.queryParameters['page'] == '1';
        return {
          'ok': 1,
          'data': {
            'data': [notice(first ? '1' : '3')],
            'maxPage': 2,
          },
        };
      },
      getDesktopJson: (uri) async {
        if (uri.path == '/ajax/statuses/config')
          return {'ok': 1, 'data': '123'};
        final first = !uri.queryParameters.containsKey('max_id');
        return {
          'ok': 1,
          'data': {
            'attitudes': first ? [notice('1'), notice('2')] : [notice('4')],
            'next_cursor': first ? 'next' : 0,
          },
        };
      },
    );
    final first = await api.fetch(MessageKind.likes, 1);
    expect(first.items.map((entry) => entry.id), ['1:2', '2:2']);
    expect(first.hasMore, isTrue);
    final second =
        await api.fetch(MessageKind.likes, 2, cursor: first.nextCursor);
    expect(second.items.map((entry) => entry.id), ['3:2', '4:2']);
    expect(second.hasMore, isFalse);
  });

  test('likes resolve a comment and its enclosing post from desktop', () async {
    final api = MessagesApi(
        expectedUid: () => '123',
        getJson: (_) async => {
              'ok': 1,
              'data': [
                {
                  'id': '1',
                  'user': {'id': '2', 'screen_name': 'reader'}
                },
              ],
            },
        getDesktopJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '123'}
            : {
                'ok': 1,
                'data': {
                  'attitudes': [
                    {
                      'id': '1',
                      'user': {'id': '2', 'screen_name': 'reader'},
                      'comment': {
                        'text': '被赞的评论',
                        'status': {'idstr': '789', 'text': '关联微博'},
                      },
                    },
                  ],
                },
              });
    for (var i = 0; i < 2; i++) {
      final entry = (await api.fetch(MessageKind.likes, 1)).items.single;
      expect(entry.text, '赞了你的评论');
      expect(entry.reply, '被赞的评论');
      expect(entry.post?.id, '789');
    }
  });
  test('reads received comments when only desktop session has messages',
      () async {
    Future<Map<String, dynamic>> getJson(Uri uri) async {
      if (uri.host == 'm.weibo.cn') return {'ok': 1, 'data': false};
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '123'};
      return {
        'ok': 1,
        'data': {
          'comments': [
            {
              'idstr': '9007199254740993',
              'text': '收到的评论',
              'user': {'idstr': '456', 'screen_name': '评论者'},
              'status': {'idstr': '789', 'text': '原帖'}
            }
          ],
          'next_cursor': '9007199254740992',
          'total_number': 475
        }
      };
    }

    final api = MessagesApi(
        getJson: getJson, getDesktopJson: getJson, expectedUid: () => '123');
    final page = await api.fetch(MessageKind.comments, 1);
    expect(page.items.map((entry) => entry.text), ['收到的评论']);
  });
}
