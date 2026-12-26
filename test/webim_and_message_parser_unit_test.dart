import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/messages/api/message_clear.dart';
import 'package:flutterweibo/messages/api/message_complement.dart';
import 'package:flutterweibo/messages/api/message_context.dart';
import 'package:flutterweibo/messages/api/message_deleted.dart';
import 'package:flutterweibo/messages/api/message_diagnostics.dart';
import 'package:flutterweibo/messages/api/message_likes.dart';
import 'package:flutterweibo/messages/api/message_models.dart';
import 'package:flutterweibo/messages/api/message_row_parser.dart';
import 'package:flutterweibo/messages/unread_counts.dart';
import 'package:flutterweibo/messages/webim/webim_ack.dart';
import 'package:flutterweibo/messages/webim/webim_authority.dart';
import 'package:flutterweibo/messages/webim/webim_cookies.dart';
import 'package:flutterweibo/messages/webim/webim_models.dart';
import 'package:flutterweibo/messages/webim/webim_transport.dart';
import 'package:flutterweibo/messages/webim/webim_upload.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';

class _TestCookieStore extends SessionCookieStore {
  @override
  Future<List<Cookie>> read(InAppWebViewController? controller) async =>
      [Cookie(name: 'SUB', value: 'sub-val', domain: '.weibo.com')];
  @override
  Future<String> userAgent() async => 'test-ua';
  @override
  Future<void> write(io.Cookie cookie) async {}
  @override
  Future<bool> clear() async => true;
}

Map<String, dynamic> _commentRow(
  String id, {
  String uid = '20',
  String screenName = '评论者',
  String text = '正文',
  String createdAt = 'Tue Dec 09 20:00:00 +0800 2026',
  Map<String, dynamic>? status,
  Map<String, dynamic>? replyComment,
}) =>
    {
      'idstr': id,
      'text': text,
      'created_at': createdAt,
      'user': {'idstr': uid, 'screen_name': screenName},
      if (status != null) 'status': status,
      if (replyComment != null) 'reply_comment': replyComment,
    };

void main() {
  group('webim_models, webim_ack & webim_upload', () {
    test('WebImJar, WebImContext and WebImCachedIdentity preserve fields', () {
      const jar = WebImJar('SUB=abc', 'fp-123');
      const ctx = WebImContext('100', 3, jar, 'Mozilla/5.0');
      final expires = DateTime.utc(2026, 12, 27, 12);
      final cached = (context: ctx, expiresAt: expires);
      expect(jar.header, 'SUB=abc');
      expect(jar.fingerprint, 'fp-123');
      expect(cached.context.uid, '100');
      expect(cached.context.generation, 3);
      expect(cached.context.userAgent, 'Mozilla/5.0');
      expect(cached.expiresAt, expires);
    });

    test('webImMessageActionRejected detects rejections and 3-min limits', () {
      expect(webImMessageActionRejected({'ok': 1}), isFalse);
      expect(webImMessageActionRejected({'error': ''}), isFalse);
      for (final bad in <Map<String, dynamic>>[
        {'error': 'denied'},
        {'error_code': 100},
        {'result': false},
        {'ok': '0'},
        {'error_msg': '超过三分钟无法撤回'},
        {'msg': 'Cannot recall Over 3 Mins'},
      ]) {
        expect(webImMessageActionRejected(bad), isTrue, reason: '$bad');
      }
    });

    test('webImAcknowledged validates endpoint-specific acks and negatives', () {
      const dmSend = '/webim/2/direct_messages/new.json';
      const groupSend = '/webim/groupchat/send_message.json';
      const groupCreate = '/webim/groupchat/create.json';
      const groupJoin = '/webim/groupchat/join.json';
      const unreadPath = '/webim/2/direct_messages/set_unread_count.json';
      const genericWrite = '/webim/groupchat/update.json';

      expect(webImAcknowledged(dmSend, {'id': '99', 'ok': 0}), isFalse);
      expect(webImAcknowledged(dmSend, {'id': '99', 'result': '0'}), isFalse);
      expect(webImAcknowledged(dmSend, {'idstr': '9007199254740993'}), isTrue);
      expect(webImAcknowledged(groupSend, {'mid': 12345}), isTrue);
      expect(webImAcknowledged(dmSend, {'id': '0'}), isFalse);
      expect(webImAcknowledged(groupCreate, {'id': '888'}), isTrue);
      expect(webImAcknowledged(groupCreate, {'id': '0123'}), isFalse);
      expect(webImAcknowledged(groupJoin, {'need_validate_invite_uids': ['11', 22]}), isTrue);
      expect(webImAcknowledged(groupJoin, {'need_validate_invite_uids': '11,22'}), isTrue);
      expect(webImAcknowledged(groupJoin, {'need_validate_invite_uids': ''}), isFalse);
      expect(webImAcknowledged(groupJoin, {'need_validate_invite_uids': {'11': true}}), isFalse);
      expect(webImAcknowledged(unreadPath, {}), isTrue);
      expect(webImAcknowledged(unreadPath, {'code': '0'}), isTrue);
      expect(webImAcknowledged(unreadPath, {'error': 'fail'}), isFalse);
      expect(webImAcknowledged(unreadPath, {'error_code': 1}), isFalse);
      expect(webImAcknowledged(genericWrite, {'ok': 1}), isFalse);
      expect(webImAcknowledged(genericWrite, {'result': '1'}), isTrue);
    });

    test('webImUnconfirmedFrom and upload helpers preserve validation rules', () {
      const origin = FeedException(
        Copy.weiboRateLimitedTryAgainLater,
        rateLimited: true,
        kind: FeedErrorKind.rateLimited,
        httpStatus: 429,
        weiboCode: 10023,
        endpoint: '/webim/2/direct_messages/new.json',
        source: 'webim',
        errorType: 'RateLimit',
      );
      final wrapped = webImUnconfirmedFrom(origin);
      expect(wrapped.displayMessage, Copy.deliveryCouldNotBeConfirmedRefreshThe);
      expect(wrapped.rateLimited, isTrue);
      expect(wrapped.httpStatus, 429);
      expect(wrapped.weiboCode, 10023);
      expect(() => webImUnconfirmed(), throwsA(isA<FeedException>()));

      expect(webImUploadInitInvalid('tok', 64), isFalse);
      expect(webImUploadInitInvalid('tok\r\n', 64), isTrue);
      expect(webImUploadInitInvalid('tok', 0), isTrue);
      expect(webImUploadedFid({'fid': 'fid_123'}), 'fid_123');
      expect(webImUploadedFid({'fid': '0'}), isNull);
      expect(webImUploadedFid({'fid': 'bad fid'}), isNull);
      final chunk = buildWebImChunk(
        name: 'a.txt',
        index: 0,
        chunks: 1,
        token: 'tok',
        offset: 0,
        target: '9',
        data: [65, 66],
      );
      final payload = latin1.decode(chunk.body);
      expect(payload, contains('filename="a.txt"'));
      expect(payload, contains('\r\n\r\nAB\r\n--${chunk.boundary}--\r\n'));
    });
  });

  group('webim_authority & webim_cookies', () {
    test('WebImAuthority.current enforces site, owner, generation & disposal', () {
      final session = WebSession(site: WeiboSite.desktop, store: _TestCookieStore());
      addTearDown(session.dispose);
      var owner = '100';
      final authority = WebImAuthority(
          session: session, owner: () => owner, cookiesFor: (_) async => []);
      authority.current('100', session.generation);
      owner = '200';
      expect(() => authority.current('100', session.generation), throwsA(isA<FeedException>()));
      owner = '100';
      expect(() => authority.current('100', session.generation + 1), throwsA(isA<FeedException>()));
      authority.disposed = true;
      expect(() => authority.current('100', session.generation), throwsA(isA<FeedException>()));

      final mobile = WebSession(site: WeiboSite.mobile, store: _TestCookieStore());
      addTearDown(mobile.dispose);
      final mobileAuth = WebImAuthority(
          session: mobile, owner: () => '100', cookiesFor: (_) async => []);
      expect(() => mobileAuth.current('100', mobile.generation), throwsA(isA<FeedException>()));
    });

    test('WebImAuthority.jar validates domains, paths, expiry, syntax & hash', () async {
      final session = WebSession(site: WeiboSite.desktop, store: _TestCookieStore());
      addTearDown(session.dispose);
      var rejected = 0;
      session.onAuthenticationRejected = () => rejected++;
      final now = DateTime.now().millisecondsSinceEpoch;
      var provided = <Cookie>[
        Cookie(name: 'Z', value: 'z', domain: '.API.WEIBO.COM', path: '/webim'),
        Cookie(name: 'SUB', value: 'abc', domain: '.weibo.com', path: '/'),
        Cookie(name: 'BAD_DOM', value: '1', domain: '..weibo.com', path: '/'),
        Cookie(name: 'SUB_DOM', value: '1', domain: 'sub.weibo.com', path: '/'),
        Cookie(name: 'BAD_PATH', value: '1', domain: '.weibo.com', path: '/webim2'),
        Cookie(name: 'EXPIRED', value: '1', domain: '.weibo.com', path: '/', expiresDate: now - 1000),
      ];
      final authority = WebImAuthority(
          session: session, owner: () => '1', cookiesFor: (_) async => provided);
      final uri = Uri.https('api.weibo.com', WebImPaths.identityPath);
      final jar1 = await authority.jar(uri, '1', session.generation);
      expect(jar1.header, 'SUB=abc; Z=z');

      provided = provided.reversed.toList();
      final jar2 = await authority.jar(uri, '1', session.generation);
      expect(jar2.fingerprint, jar1.fingerprint);
      final context = WebImContext('1', session.generation, jar1, 'ua');
      await authority.guard(context, uri);

      provided = [Cookie(name: 'SUB', value: 'rotated', domain: '.weibo.com')];
      await expectLater(
        authority.guard(context, uri),
        throwsA(isA<FeedException>().having(
            (e) => e.displayMessage, 'msg', Copy.yourLoginHasChangedTryAgain2)),
      );
      for (final bad in [
        [Cookie(name: 'SUB', value: 'bad;val', domain: '.weibo.com')],
        [
          Cookie(name: 'SUB', value: 'abc', domain: '.weibo.com'),
          Cookie(name: 'BAD NAME', value: 'ok', domain: '.weibo.com'),
        ],
      ]) {
        provided = bad;
        await expectLater(
          authority.jar(uri, '1', session.generation),
          throwsA(isA<FeedException>().having(
              (e) => e.displayMessage, 'msg', Copy.unableToReadYourSavedLoginTry)),
        );
      }
      provided = [];
      await expectLater(
        authority.jar(uri, '1', session.generation),
        throwsA(isA<FeedException>().having((e) => e.needsSession, 'needsSession', isTrue)),
      );
      expect(rejected, 1);
    });

    test('readCookiesWithRetry enforces budget and safe native ref-counting', () async {
      registerNativeWebImTransport();
      releaseNativeWebImTransport();
      releaseNativeWebImTransport();
      var attempts = 0;
      await expectLater(
        readCookiesWithRetry(
          () {
            attempts++;
            return Completer<List<Cookie>>().future;
          },
          attemptTimeout: const Duration(milliseconds: 25),
          maxAttempts: 4,
          totalBudget: const Duration(milliseconds: 40),
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(attempts, lessThanOrEqualTo(2));
    });
  });

  group('message_models', () {
    test('readJsonMap, sortMessageEntriesByTime and mergeMessageSourceIds', () {
      final typed = <String, dynamic>{'k': 'v'};
      expect(identical(readJsonMap(typed), typed), isTrue);
      expect(readJsonMap(<dynamic, dynamic>{'a': 1}), {'a': 1});
      expect(readJsonMap(null), isEmpty);
      expect(readJsonMap([1, 2]), isEmpty);

      const e1 = MessageEntry(
          id: '1:1', author: 'A', text: 't1', time: 'Tue Dec 09 10:00:00 +0800 2026');
      const e2 = MessageEntry(
          id: '2:1', author: 'B', text: 't2', time: 'Tue Dec 09 12:00:00 +0800 2026');
      const eBad = MessageEntry(id: '3:1', author: 'C', text: 't3', time: 'bad');
      expect(sortMessageEntriesByTime([e1, eBad, e2]).map((e) => e.id), ['2:1', '1:1', '3:1']);
      expect(sortMessageEntriesByTime(const []), isEmpty);
      expect(sortMessageEntriesByTime([e1]).single.id, '1:1');

      expect(
        mergeMessageSourceIds([
          const MessagePage([], sourceIds: ['a', 'b'], hasMore: false),
          const MessagePage([], sourceIds: ['b', 'c'], hasMore: false),
        ]),
        ['a', 'b', 'c'],
      );
      expect(
        mergeMessageSourceIds([const MessagePage([], sourceIds: ['only'], hasMore: false)]),
        ['only'],
      );
    });

    test('previousIn, supplementFrom, threadRootCommentId, cache round-trip', () {
      const full1 = MessageEntry(
        id: '10:2',
        author: '读者',
        identity: UserIdentity(
            membership: Membership.svip,
            rank: 5,
            verification: Verification.gold,
            known: true,
            svipKnown: true),
        text: '评论正文',
        targetEntryId: '10',
        rootCommentId: '50',
        replyId: '30',
        emojiImages: {'[笑]': 'https://h5.sinaimg.cn/emoji.png'},
        mentionLinks: {'0:2': '@A\n1'},
        webLinks: {'3:10': 'https://example.com'},
        images: [
          PostImage(
              thumbnailUrl: 'https://wx1.sinaimg.cn/orj360/a.jpg',
              fullUrl: 'https://wx1.sinaimg.cn/large/a.jpg',
              viewerUrl: 'https://wx1.sinaimg.cn/large/a.jpg'),
        ],
        urlObjects: [
          {'url_short': 'https://t.cn/1'}
        ],
      );
      const full2 = MessageEntry(id: '10:3', author: '他', text: '其他');
      const tombstone = MessageEntry(id: '10:', author: '微博用户', text: '', deleted: true);

      expect(full1.threadRootCommentId, '50');
      expect(
        const MessageEntry(id: '10:2', author: 'A', text: 'x', targetEntryId: '10', replyId: '10')
            .threadRootCommentId,
        isNull,
      );
      expect(tombstone.previousIn({'10:2': full1}), same(full1));
      expect(tombstone.previousIn({'10:2': full1, '10:3': full2}), isNull);
      expect(full1.previousIn({'10:': tombstone}), same(tombstone));

      final supplemented = tombstone.supplementFrom(full1);
      expect(supplemented.id, '10:2');
      expect(supplemented.deleted, isTrue);
      expect(supplemented.images, hasLength(1));

      final restored = MessageEntry.fromCache(full1.toCache());
      expect(restored.id, '10:2');
      expect(restored.identity.membership, Membership.svip);
      expect(restored.emojiImages, {'[笑]': 'https://h5.sinaimg.cn/emoji.png'});
      expect(restored.urlObjects.single['url_short'], 'https://t.cn/1');
      expect(commentUrlObjects(['bad', {'ok': 1}]).single, {'ok': 1});
      expect(commentUrlObjects(const []), isEmpty);
    });
  });

  group('message_row_parser', () {
    test('rejects invalid envelopes, cursor types, and all-malformed pages', () {
      expect(
        () => parseMessageSourcePage(
          kind: MessageKind.comments,
          page: 1,
          desktop: false,
          category: CommentCategory.received,
          json: {'ok': 1, 'data': false},
          path: '/message/cmt',
          sourceName: 'mobile',
        ),
        throwsA(isA<UnavailableMobileNotifications>()),
      );
      expect(
        () => parseMessageSourcePage(
          kind: MessageKind.comments,
          page: 1,
          desktop: true,
          category: CommentCategory.received,
          json: {'ok': 1, 'data': {'comments': 'not-a-list'}},
          path: '/ajax/message/cmt',
          sourceName: 'desktop',
        ),
        throwsA(isA<FeedException>()),
      );
      expect(
        () => parseMessageSourcePage(
          kind: MessageKind.comments,
          page: 1,
          desktop: true,
          category: CommentCategory.received,
          json: {
            'ok': 1,
            'data': {
              'comments': ['bad', {'idstr': '1', 'user': <String, dynamic>{}}],
            }
          },
          path: '/ajax/message/cmt',
          sourceName: 'desktop',
        ),
        throwsA(isA<FeedException>()
            .having((e) => e.displayMessage, 'msg', Copy.unableToReadThisNotification)),
      );
      expect(
        () => parseMessageSourcePage(
          kind: MessageKind.comments,
          page: 1,
          desktop: true,
          category: CommentCategory.received,
          json: {
            'ok': 1,
            'data': {'comments': [_commentRow('1')], 'next_cursor': {'bad': true}}
          },
          path: '/ajax/message/cmt',
          sourceName: 'desktop',
        ),
        throwsA(isA<FeedException>()
            .having((e) => e.displayMessage, 'msg', Copy.unableToLoadTheNextPageTry)),
      );
    });

    test('parses partial/deleted rows, long cursors, likes and comment roots', () {
      final desktopPage = parseMessageSourcePage(
        kind: MessageKind.comments,
        page: 1,
        desktop: true,
        category: CommentCategory.received,
        cursor: 'prev',
        json: {
          'ok': 1,
          'data': {
            'comments': [
              null,
              {'idstr': '101', 'deleted': 1},
              {
                ..._commentRow('102', text: ''),
                'rootidstr': '0',
                'reply_comment': {
                  'idstr': '88',
                  'rootidstr': '77',
                  'text': '被回复',
                  'user': {'idstr': '9', 'screen_name': '原评'},
                },
                'status': {'idstr': '55', 'deleted': 1},
              },
            ],
            'next_cursor_str': '9007199254740993',
            'next_cursor': 0,
          },
        },
        path: '/ajax/message/cmt',
        sourceName: 'desktop',
      );
      expect(desktopPage.items, hasLength(2));
      expect(desktopPage.items[0].id, '101:');
      expect(desktopPage.items[0].deleted, isTrue);
      expect(desktopPage.items[0].text, '发来一条评论');
      expect(desktopPage.items[1].rootCommentId, '77');
      expect(desktopPage.items[1].postDeleted, isTrue);
      expect(desktopPage.items[1].post, isNull);
      expect(desktopPage.nextCursor, 'desktop:9007199254740993');

      final repeatedCursor = parseMessageSourcePage(
        kind: MessageKind.comments,
        page: 1,
        desktop: true,
        category: CommentCategory.received,
        cursor: '9007199254740993',
        json: {
          'ok': 1,
          'data': {'comments': [_commentRow('103')], 'next_cursor_str': '9007199254740993'},
        },
        path: '/ajax/message/cmt',
        sourceName: 'desktop',
      );
      expect(repeatedCursor.hasMore, isFalse);
      expect(repeatedCursor.nextCursor, isNull);

      final likesPage = parseMessageSourcePage(
        kind: MessageKind.likes,
        page: 1,
        desktop: false,
        category: CommentCategory.received,
        json: {
          'ok': 1,
          'data': {
            'data': [
              {
                'idstr': '201',
                'text': '',
                'user': {'idstr': '4', 'screen_name': '赞者'},
                'comment': {
                  'idstr': '301',
                  'text': '评论',
                  'status': {'idstr': '401', 'text': '微博'},
                },
              },
            ],
            'maxPage': 3,
          },
        },
        path: '/message/attitude',
        sourceName: 'mobile',
      );
      expect(likesPage.items.single.targetEntryId, isNull);
      expect(likesPage.items.single.rootCommentId, isNull);
      expect(likesPage.items.single.text, '赞了你的评论');
      expect(likesPage.items.single.post?.id, '401');
      expect(likesPage.nextCursor, 'mobile:2');
    });
  });

  group('compound cursors, duplicate filtering & message_clear', () {
    test('fetchComplementPage normalizes cursors and filters duplicates', () async {
      final ctx = MessagesApiContext(
        expectedUid: () => '1',
        getJson: (uri) async => {
          'ok': 1,
          'data': {
            'data': [_commentRow('10', uid: '2'), {'idstr': '10', 'deleted': 1}],
            'maxPage': 3,
          },
        },
        getDesktopJson: (_) async => throw const FeedException('down'),
      );
      final page = await fetchComplementPage(
          ctx, MessageKind.comments, CommentCategory.received, null);
      expect(page.items.single.id, '10:2');
      expect(page.items.single.deleted, isTrue);

      for (final badCursor in [
        'likes:{}',
        'comments:{"category":"sent","mobile":"1"}',
        'comments:{"category":"received","mobile":"0"}',
        'comments:{"category":"received","mobile":"1","unknown":1}',
      ]) {
        await expectLater(
          fetchComplementPage(ctx, MessageKind.comments, CommentCategory.received, badCursor),
          throwsA(isA<FeedException>().having(
              (e) => e.displayMessage, 'msg', Copy.unableToLoadTheNextPageRefresh)),
        );
      }

      final desktopCtx = MessagesApiContext(
        expectedUid: () => '1',
        getJson: (_) async => throw StateError('unused'),
        getDesktopJson: (uri) async {
          if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '1'};
          expect(uri.queryParameters['max_id'], '9007199254740993');
          return {
            'ok': 1,
            'data': {
              'comments': [_commentRow('11', uid: '2')],
              'next_cursor_str': '9007199254740992',
            },
          };
        },
      );
      final resumed = await fetchComplementPage(desktopCtx, MessageKind.comments,
          CommentCategory.received, 'desktop:9007199254740993');
      expect(jsonDecode(resumed.nextCursor!.substring('comments:'.length)),
          {'category': 'received', 'desktop': '9007199254740992'});
    });

    test('fetchLikesPage rejects bad cursor and merges duplicate entries', () async {
      final ctx = MessagesApiContext(
        expectedUid: () => '1',
        getJson: (_) async => {
          'ok': 1,
          'data': {
            'data': [
              {'idstr': '50', 'text': '', 'user': {'idstr': '8', 'screen_name': '用户'}},
              {
                'idstr': '50',
                'text': '',
                'user': {'idstr': '8', 'screen_name': '用户'},
                'status': {'idstr': '900', 'text': '完整原帖'},
              },
            ],
            'maxPage': 1,
          },
        },
        getDesktopJson: (_) async => {'ok': 1, 'data': false},
      );
      await expectLater(fetchLikesPage(ctx, 'bad-cursor'), throwsA(isA<FeedException>()));
      final page = await fetchLikesPage(ctx, null);
      expect(page.items.single.post?.id, '900');
      expect(page.hasMore, isFalse);
    });

    test('message_clear, message_deleted & messageResponseShape', () async {
      var uid = '1';
      final ctx = MessagesApiContext(
        expectedUid: () => uid,
        getJson: (uri) async => uri.path == '/statuses/show'
            ? {'ok': 0, 'msg': '该微博已被删除！'}
            : {'ok': 1, 'data': []},
        getDesktopJson: (_) async => {'ok': 1, 'data': {}},
      );
      final clearedTypes = <Object?>[];
      await clearMessageNotificationReminders(
        ctx,
        (uri, fields) async {
          clearedTypes.add(fields['type']);
          return {'ok': 1, 'data': {'result': true}};
        },
        current: const UnreadCounts(
            comments: 0, likes: 1, mentions: 0, mentionPosts: 0, mentionComments: 0, completeMentions: true),
      );
      expect(clearedTypes, ['attitude']);

      await expectLater(
        clearMessageNotificationReminders(
          ctx,
          (_, __) async {
            uid = '2';
            return {'ok': 1, 'data': {'result': true}};
          },
          current: const UnreadCounts(
              comments: 0, likes: 1, mentions: 0, mentionPosts: 0, mentionComments: 0, completeMentions: true),
        ),
        throwsA(isA<FeedException>().having((e) => e.kind, 'kind', FeedErrorKind.accountChanged)),
      );
      uid = '1';

      final paths = <String>[];
      await clearMessageUnreadCategories(
        ctx,
        const UnreadCounts(
            comments: 1, likes: 0, mentions: 0, mentionPosts: 0, mentionComments: 0, completeMentions: true),
        getMobile: (uri) async {
          paths.add('m:${uri.path}');
          return {'ok': 1, 'data': []};
        },
        getDesktop: (uri) async {
          paths.add('d:${uri.path}');
          return {'ok': 1, 'data': {}};
        },
      );
      expect(paths, ['m:/message/cmt', 'd:/ajax/message/cmt']);

      recordDeletedMessagePost('999001');
      expect(await knownDeletedMessagePost('999001'), isTrue);
      expect(await checkMessagePostDeleted(ctx, '999002'), isTrue);
      expect(await checkMessagePostDeleted(ctx, '0'), isNull);
      expect(messageResponseShape({'data': {'comments': []}}), contains('list(0)'));
    });
  });
}
