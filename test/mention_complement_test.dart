import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/messages/messages_api.dart';

Map<String, dynamic> row(String id, {String actor = '2', bool full = false}) =>
    {
      'idstr': id,
      'text': full ? '完整提及' : '',
      'user': {
        'idstr': actor,
        'screen_name': '读者',
        if (full) 'profile_image_url': 'https://example.com/avatar.jpg'
      },
      if (full) ...{
        'rootidstr': '99',
        'pic': {'url': 'https://example.com/comment.jpg'},
        'reply_comment': {
          'idstr': '98',
          'text': '上文',
          'user': {'screen_name': '作者'}
        },
        'status': {'idstr': '97', 'text': '原帖'}
      },
    };
Map<String, dynamic> mobile(List<Map<String, dynamic>> rows, {int max = 1}) => {
      'ok': 1,
      'data': {'data': rows, 'maxPage': max}
    };
Map<String, dynamic> desktop(List<Map<String, dynamic>> rows,
        {bool comments = true, String next = '0'}) =>
    {
      'ok': 1,
      'data': {
        comments ? 'comments' : 'statuses': rows,
        'next_cursor_str': next
      }
    };
void main() {
  test('both endpoints supplement matching mention notification fields',
      () async {
    final api = MessagesApi(
        expectedUid: () => '123',
        getJson: (_) async => mobile([row('10')]),
        getDesktopJson: (uri) async => uri.path.endsWith('/config')
            ? {'ok': 1, 'data': '123'}
            : desktop([row('10', full: true), row('10', actor: '3')]));
    final page = await api.fetch(MessageKind.reposts, 1,
        mentionCategory: MentionCategory.comments);
    expect(page.items, hasLength(2));
    final entry = page.items.first;
    expect(entry.id, '10:2');
    expect(entry.text, '完整提及');
    expect(entry.avatar, 'https://example.com/avatar.jpg');
    expect(entry.rootCommentId, '99');
    expect(entry.replyId, '98');
    expect(entry.reply, '上文');
    expect(entry.images, hasLength(1));
    expect(entry.post!.id, '97');
  });
  test('post mentions read the desktop site first with its media metadata',
      () async {
    var mobileCalls = 0;
    final rich = row('10', full: true)
      ..['pics'] = [
        {
          'large': {'url': 'https://example.com/post.jpg'}
        }
      ]
      ..['retweeted_status'] = {'idstr': '90', 'text': '被转发正文'};
    final api = MessagesApi(
        getJson: (_) async {
          mobileCalls++;
          return mobile([row('10')..['text'] = '首选正文']);
        },
        getDesktopJson: (uri) async => uri.path.endsWith('/config')
            ? {'ok': 1, 'data': '123'}
            : desktop([rich], comments: false));
    final entry = (await api.fetch(MessageKind.reposts, 1)).items.single;
    expect(entry.text, '完整提及');
    expect(entry.post!.images.single.fullUrl, 'https://example.com/post.jpg');
    expect(entry.post!.retweet!.id, '90');
    expect(entry.post!.avatarUrl, 'https://example.com/avatar.jpg');
    expect(mobileCalls, 0);
  });

  test('mention paging follows the active desktop source exact cursor',
      () async {
    final calls = <Uri>[];
    final api = MessagesApi(
        expectedUid: () => '123',
        getJson: (uri) async {
          calls.add(uri);
          return mobile([row('10')], max: 2);
        },
        getDesktopJson: (uri) async {
          if (uri.path.endsWith('/config')) return {'ok': 1, 'data': '123'};
          calls.add(uri);
          return desktop([row('20')],
              comments: false,
              next: uri.queryParameters['max_id'] == null
                  ? '9007199254740993'
                  : '0');
        });
    final first = await api.fetch(MessageKind.reposts, 1);
    final second =
        await api.fetch(MessageKind.reposts, 2, cursor: first.nextCursor);
    expect(calls.where((u) => u.path == '/message/mentionsAt'), isEmpty);
    expect(calls.last.queryParameters['max_id'], '9007199254740993');
    expect(second.hasMore, isFalse);
  });
  for (final category in [MentionCategory.posts, MentionCategory.comments]) {
    test('${category.name}: desktop-only last page ends without mobile',
        () async {
      final isComment = category == MentionCategory.comments;
      final requests = <Uri>[];
      final api = MessagesApi(
          expectedUid: () => '123',
          getJson: (uri) async {
            requests.add(uri);
            return {'ok': 1, 'data': false};
          },
          getDesktopJson: (uri) async {
            if (uri.path.endsWith('/config')) return {'ok': 1, 'data': '123'};
            requests.add(uri);
            return desktop([row('10')], comments: isComment);
          });
      final first =
          await api.fetch(MessageKind.reposts, 1, mentionCategory: category);
      expect(first.items.single.id, '10:2');
      expect(first.hasMore, isFalse);
      expect(requests.map((uri) => uri.host), ['weibo.com']);
    });
  }

  test('mobile fallback page can be retried after an unavailable response',
      () async {
    var unavailable = true;
    final api = MessagesApi(
        getJson: (uri) async {
          if (uri.queryParameters['page'] == '1') {
            return mobile([row('10')], max: 2);
          }
          return unavailable
              ? {'ok': 1, 'data': false}
              : mobile([row('11')], max: 2);
        },
        getDesktopJson: (uri) async =>
            throw const FeedException('desktop unavailable'));
    final first = await api.fetch(MessageKind.reposts, 1);
    await expectLater(
        api.fetch(MessageKind.reposts, 2, cursor: first.nextCursor),
        throwsA(isA<FeedException>()));
    unavailable = false;
    final next =
        await api.fetch(MessageKind.reposts, 2, cursor: first.nextCursor);
    expect(next.items.single.id, '11:2');
  });

  test('mention cursor rejects another category or signed-in account',
      () async {
    var uid = '123';
    var calls = 0;
    final api = MessagesApi(
        expectedUid: () => uid,
        getJson: (_) async {
          calls++;
          return mobile([row('10')], max: 2);
        },
        getDesktopJson: (_) async => throw StateError('offline'));
    final first = await api.fetch(MessageKind.reposts, 1);
    final previous = calls;
    await expectLater(
        api.fetch(MessageKind.reposts, 2,
            cursor: first.nextCursor,
            mentionCategory: MentionCategory.comments),
        throwsA(isA<FeedException>()));
    uid = '456';
    await expectLater(
        api.fetch(MessageKind.reposts, 2, cursor: first.nextCursor),
        throwsA(isA<FeedException>()));
    expect(calls, previous);
  });
  test('stalled desktop mention source times out and falls back to mobile',
      () async {
    final api = MessagesApi(
        commentSourceTimeout: const Duration(milliseconds: 20),
        getJson: (_) async => mobile([row('10')]),
        getDesktopJson: (uri) => uri.path.endsWith('/config')
            ? Future.value({'ok': 1, 'data': '123'})
            : Completer<Map<String, dynamic>>().future);
    final page = await api
        .fetch(MessageKind.reposts, 1)
        .timeout(const Duration(seconds: 1));
    expect(page.items.single.id, '10:2');
  });
  test('empty mention success cannot hide other source failure', () async {
    final api = MessagesApi(
        getJson: (_) async => mobile([]),
        getDesktopJson: (_) async => throw StateError('offline'));
    await expectLater(
        api.fetch(MessageKind.reposts, 1), throwsA(isA<FeedException>()));
  });
  test('repeated mobile mention page stops requesting more pages', () async {
    final api = MessagesApi(
        getJson: (_) async => mobile([row('10')], max: 99),
        getDesktopJson: (_) async => throw const FeedException(
            Copy.yourWebSessionHasExpiredPleaseLog,
            needsSession: true));
    final first = await api.fetch(MessageKind.reposts, 1);
    final second =
        await api.fetch(MessageKind.reposts, 2, cursor: first.nextCursor);
    expect(second.hasMore, isFalse);
  });
  test('mention supplementation never mixes different related posts', () async {
    final first = row('10', full: true);
    final second = row('10', full: true)
      ..['status'] = {
        'idstr': '96',
        'text': '另一个原帖',
        'pics': [
          {
            'large': {'url': 'https://example.com/wrong.jpg'}
          }
        ]
      };
    final api = MessagesApi(
        getJson: (_) async => mobile([first]),
        getDesktopJson: (uri) async => uri.path.endsWith('/config')
            ? {'ok': 1, 'data': '123'}
            : desktop([second]));
    final entry = (await api.fetch(MessageKind.reposts, 1,
            mentionCategory: MentionCategory.comments))
        .items
        .single;
    // Single-site read: only the answering site's related post is shown and
    // nothing is borrowed from the other site's different post.
    expect(entry.post!.id, '96');
    expect(entry.post!.images.single.fullUrl, 'https://example.com/wrong.jpg');
  });
  test(
      'failed mention source resumes its pending page without restarting completed source',
      () async {
    var mobileCalls = 0;
    var desktopCalls = 0;
    final desktopPositions = <String?>[];
    final api = MessagesApi(getJson: (_) async {
      mobileCalls++;
      return mobile([row('10')]);
    }, getDesktopJson: (uri) async {
      if (uri.path.endsWith('/config')) return {'ok': 1, 'data': '123'};
      desktopPositions.add(uri.queryParameters['max_id']);
      desktopCalls++;
      if (desktopCalls == 1)
        return desktop([row('20')], comments: false, next: 'next');
      if (desktopCalls == 2) throw StateError('temporarily offline');
      return desktop([row('21')], comments: false);
    });
    final first = await api.fetch(MessageKind.reposts, 1);
    await expectLater(
        api.fetch(MessageKind.reposts, 2, cursor: first.nextCursor),
        throwsA(isA<FeedException>()));
    final retry =
        await api.fetch(MessageKind.reposts, 2, cursor: first.nextCursor);
    expect(retry.items.single.id, '21:2');
    expect(retry.hasMore, isFalse);
    expect(desktopPositions, [null, 'next', 'next']);
    expect(mobileCalls, 0, reason: 'desktop is the only active source');
  });
  test('account change during mention requests discards both responses',
      () async {
    var uid = '123';
    final pending = Completer<Map<String, dynamic>>();
    final api = MessagesApi(
        expectedUid: () => uid,
        getJson: (_) => pending.future,
        getDesktopJson: (_) async => throw StateError('offline'));
    final loading = api.fetch(MessageKind.reposts, 1);
    final assertion = expectLater(
        loading,
        throwsA(isA<FeedException>()
            .having((e) => e.needsSession, 'needsSession', isTrue)));
    uid = '456';
    pending.complete(mobile([row('10')]));
    await assertion;
  });
}
