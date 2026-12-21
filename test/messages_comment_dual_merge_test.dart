import 'dart:async';
import 'dart:convert';
import 'package:flutterweibo/session/request_scheduler.dart';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/messages/message_cache.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_controller.dart';

const _photo = 'https://wx1.sinaimg.cn/large/comment.jpg';
const _links = [
  {
    'url_short': 'https://t.cn/short',
    'url_long': 'https://example.com/video',
    'media_info': {'object_id': 'video:123'},
  },
];

Map<String, dynamic> _comment(String id, {bool desktop = false}) => {
      'idstr': id,
      'text': desktop
          ? '同一条评论 [笑]'
          : '同一条评论 <img alt="[笑]" src="https://h5.sinaimg.cn/m/emoticon/icon/default/emoji.png">',
      'user': {
        'idstr': '2',
        'screen_name': '读者',
        if (desktop) ...{'verified': true, 'verified_type': 0},
        if (!desktop) ...{'mbtype': 12, 'mbrank': 5},
      },
      'rootidstr': desktop ? '30' : '40',
      'status': {'idstr': '20', 'text': desktop ? '桌面原帖正文' : '原帖摘要'},
      if (desktop) ...{
        'reply_comment': {
          'idstr': '50',
          'text': '回复 <a href="https://weibo.com/u/9">@作者</a>',
          'user': {'screen_name': '作者'},
        },
        'url_objects': _links,
      } else
        'pics': [
          {
            'large': {'url': _photo}
          }
        ],
    };

Map<String, dynamic> _mobile(List<Map<String, dynamic>> rows, {int max = 1}) =>
    {
      'ok': 1,
      'data': {'data': rows, 'maxPage': max}
    };

Map<String, dynamic> _desktop(List<Map<String, dynamic>> rows,
        {Object next = 0}) =>
    {
      'ok': 1,
      'data': {'comments': rows, 'next_cursor_str': next}
    };

Map<String, dynamic> _positions(MessagePage page) =>
    jsonDecode(page.nextCursor!.split(':').skip(1).join(':'))
        as Map<String, dynamic>;

void main() {
  test('timed out comment reads relinquish queued demand', () async {
    final demand = ReadDemand();
    final pending = Completer<Map<String, dynamic>>();
    final api = MessagesApi(
        commentSourceTimeout: const Duration(milliseconds: 10),
        getJson: (_) async => _mobile([_comment('10')]),
        getDesktopJson: (_) {
          demand.join();
          demand.check();
          return pending.future;
        });
    final result = await api.fetch(MessageKind.comments, 1,
        commentCategory: CommentCategory.sent);
    expect(result.source, 'mobile');
    expect(
        demand.check,
        throwsA(isA<FeedException>()
            .having((e) => e.kind, 'kind', FeedErrorKind.accountChanged)));
    pending.complete({'ok': 0});
  });

  for (final (kind, comment, mention, mobilePath, desktopPath) in [
    (
      MessageKind.comments,
      CommentCategory.received,
      MentionCategory.posts,
      '/message/cmt',
      '/ajax/message/cmt'
    ),
    (
      MessageKind.comments,
      CommentCategory.sent,
      MentionCategory.posts,
      '/message/myCmt',
      '/ajax/message/myCmt'
    ),
    (
      MessageKind.reposts,
      CommentCategory.received,
      MentionCategory.comments,
      '/message/mentionsCmt',
      '/ajax/comments/mentions'
    ),
  ]) {
    test('$mobilePath reads desktop only and keeps its context', () async {
      var mobileCalls = 0;
      final api = MessagesApi(getJson: (uri) async {
        mobileCalls++;
        return _mobile([_comment('10')]);
      }, getDesktopJson: (uri) async {
        if (uri.path.endsWith('/config')) return {'ok': 1, 'data': '1'};
        expect(uri.path, desktopPath);
        return _desktop([_comment('10', desktop: true)]);
      });
      final result = await api.fetch(kind, 1,
          commentCategory: comment, mentionCategory: mention);
      expect(mobileCalls, 0, reason: 'single-site primary read');
      final entry = result.items.single;
      expect(entry.targetEntryId, '10');
      expect(entry.rootCommentId, '30');
      expect(entry.replyId, '50');
      expect(entry.replyAuthor, '作者');
      expect(entry.reply, '回复 @作者');
      expect(entry.replyMentionLinks.values.single, contains('\n9'));
      expect(entry.post?.text, '桌面原帖正文');
      expect(entry.toCache()['urlObjects'], _links);
      expect(entry.identity.verification, Verification.personal);
      expect(MessageEntry.fromCache(entry.toCache()).toCache()['urlObjects'],
          _links);
    });

    test('$mobilePath falls back to mobile when desktop fails', () async {
      final api = MessagesApi(getJson: (uri) async {
        expect(uri.path, mobilePath);
        return _mobile([_comment('10')]);
      }, getDesktopJson: (uri) async {
        throw const FeedException('desktop down');
      });
      final result = await api.fetch(kind, 1,
          commentCategory: comment, mentionCategory: mention);
      final entry = result.items.single;
      expect(entry.images.single.fullUrl, _photo);
      expect(entry.imageDataKnown, isTrue);
      expect(entry.emojiImages, contains('[笑]'));
      expect(entry.identity.membership, Membership.vip);
    });
  }

  for (final (kind, comment, mention) in [
    (MessageKind.comments, CommentCategory.following, MentionCategory.posts),
    (
      MessageKind.reposts,
      CommentCategory.received,
      MentionCategory.followingComments
    ),
  ]) {
    test('$kind following filter keeps desktop membership and cursor',
        () async {
      final requests = <Map<String, String>>[];
      final api = MessagesApi(
        getJson: (_) async => _mobile([_comment('10'), _comment('99')]),
        getDesktopJson: (uri) async {
          if (uri.path.endsWith('/config')) return {'ok': 1, 'data': '1'};
          requests.add(uri.queryParameters);
          final first = uri.queryParameters['max_id'] == null;
          return _desktop([_comment(first ? '10' : '11', desktop: true)],
              next: first ? 'opaque:next' : 0);
        },
      );
      final first = await api.fetch(kind, 1,
          commentCategory: comment, mentionCategory: mention);
      final second = await api.fetch(kind, 2,
          cursor: first.nextCursor,
          commentCategory: comment,
          mentionCategory: mention);
      expect(first.items.single.targetEntryId, '10');
      expect(second.items.single.targetEntryId, '11');
      expect(requests, [
        {'filter_by_author': '1'},
        {'filter_by_author': '1', 'max_id': 'opaque:next'},
      ]);
      await expectLater(
          api.fetch(MessageKind.comments, 2, cursor: first.nextCursor),
          throwsA(isA<FeedException>()));
    });
  }

  test('desktop pages never touch mobile', () async {
    final mobilePages = <String?>[];
    final desktopCursors = <String?>[];
    final api = MessagesApi(getJson: (uri) async {
      mobilePages.add(uri.queryParameters['page']);
      return _mobile([_comment('11')], max: 2);
    }, getDesktopJson: (uri) async {
      if (uri.path.endsWith('/config')) return {'ok': 1, 'data': '1'};
      final cursor = uri.queryParameters['max_id'];
      desktopCursors.add(cursor);
      return cursor == null
          ? _desktop([_comment('10', desktop: true)], next: '9007199254740993')
          : _desktop([_comment('12', desktop: true)]);
    });

    Future<MessagePage> read(int page, [String? cursor]) =>
        api.fetch(MessageKind.reposts, page,
            cursor: cursor, mentionCategory: MentionCategory.comments);
    final first = await read(1);
    expect(_positions(first), containsPair('desktop', '9007199254740993'));
    expect(_positions(first), isNot(contains('mobile')));
    final second = await read(2, first.nextCursor);
    expect(second.items.single.targetEntryId, '12');
    expect(second.hasMore, isFalse);
    expect(mobilePages, isEmpty);
    expect(desktopCursors, [null, '9007199254740993']);
  });

  test('mobile results survive an unavailable desktop session', () async {
    final api = MessagesApi(
        getJson: (_) async => _mobile([_comment('10')]),
        getDesktopJson: (_) async =>
            throw const FeedException('unavailable', needsSession: true));
    final result = await api.fetch(MessageKind.comments, 1,
        commentCategory: CommentCategory.sent);
    expect(result.items.single.images.single.fullUrl, _photo);
    expect(result.source, 'mobile');
  });

  test('a failed desktop first page falls back to mobile and desktop retries',
      () async {
    var desktopAttempts = 0;
    final mobilePages = <String?>[];
    final api = MessagesApi(getJson: (uri) async {
      mobilePages.add(uri.queryParameters['page']);
      return _mobile([_comment('10')], max: 3);
    }, getDesktopJson: (uri) async {
      if (uri.path.endsWith('/config')) return {'ok': 1, 'data': '1'};
      expect(uri.queryParameters['max_id'], isNull);
      if (++desktopAttempts == 1) throw StateError('offline');
      return _desktop([_comment('11', desktop: true)]);
    });
    Future<MessagePage> read(int page, [String? cursor]) =>
        api.fetch(MessageKind.reposts, page,
            cursor: cursor, mentionCategory: MentionCategory.comments);
    final first = await read(1);
    expect(first.items.single.targetEntryId, '10');
    final continued = await read(2, first.nextCursor);
    expect(continued.items.single.targetEntryId, '11');
    expect(continued.hasMore, isFalse);
    expect(desktopAttempts, 2);
    expect(mobilePages, ['1']);
  });

  test('an actorless desktop tombstone is a deleted row', () async {
    final api = MessagesApi(
      getJson: (_) async => _mobile([_comment('10')]),
      getDesktopJson: (uri) async => uri.path.endsWith('/config')
          ? {'ok': 1, 'data': '1'}
          : _desktop([
              {'idstr': '10', 'deleted': true, 'postDeleted': true}
            ]),
    );
    final entry = (await api.fetch(MessageKind.comments, 1)).items.single;
    expect(entry.deleted, isTrue);
    expect(entry.postDeleted, isTrue);
  });

  test('cache writes preserve complementary fields and confirmed tombstones',
      () async {
    final dir = await Directory.systemTemp.createTemp('dual-comments-');
    addTearDown(() => dir.delete(recursive: true));
    final cache = MessageCache(directory: () async => dir);
    final snapshot = cache.notifications(
        '1', MessageKind.comments, CommentCategory.received);
    Future<MessageEntry> readApi(List<Map<String, dynamic>> mobile,
        List<Map<String, dynamic>> desktop) async {
      // An empty desktop list means that site is unavailable (mobile fallback).
      final api = MessagesApi(
        getJson: (_) async => _mobile(mobile),
        getDesktopJson: (uri) async => desktop.isEmpty
            ? throw const FeedException('unavailable', needsSession: true)
            : uri.path.endsWith('/config')
                ? {'ok': 1, 'data': '1'}
                : _desktop(desktop),
      );
      return (await api.fetch(MessageKind.comments, 1)).items.single;
    }

    final mobile = await readApi([_comment('10')], []);
    final desktop = await readApi([], [_comment('10', desktop: true)]);
    await snapshot.write([desktop]);
    await snapshot.write([mobile]);
    final cached = (await snapshot.read()).single;
    expect(cached.replyId, '50');
    expect(cached.toCache()['urlObjects'], _links);
    expect(cached.images.single.fullUrl, _photo);
    expect(cached.post?.text, '桌面原帖正文');
    await snapshot.write([desktop]);
    expect((await snapshot.read()).single.images.single.fullUrl, _photo);

    final deleted = await readApi([
      {'idstr': '10', 'deleted': true}
    ], []);
    final hiddenPost = await readApi([], [
      {..._comment('10', desktop: true), 'postDeleted': true}
    ]);
    final controller = MessagesController(
        cache: snapshot,
        load: (_, __) async {
          return MessagePage([hiddenPost],
              sourceIds: [hiddenPost.id], hasMore: false);
        });
    addTearDown(controller.dispose);
    await controller.open();
    expect(controller.items.single.postDeleted, isTrue);

    await snapshot.write([deleted]);
    await snapshot.write([cached]);
    final restored = (await snapshot.read()).single;
    expect(restored.id, '10:2');
    expect(restored.deleted, isTrue);
    expect(restored.postDeleted, isTrue);
  });
}
