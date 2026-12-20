import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/chat_pages.dart';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_remote_api.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/unread_counts.dart';
import 'package:flutterweibo/messages/unread_freshness.dart';

Map<String, dynamic> _comment(String id) => {
      'idstr': id,
      'text': 'c',
      'user': {'idstr': '2', 'screen_name': 'u'},
      'rootidstr': '30',
      'status': {'idstr': '20', 'text': 'p'},
    };

void main() {
  group('single-site notification read', () {
    test('desktop only; mobile untouched on success', () async {
      var mobile = 0;
      final api = MessagesApi(getJson: (uri) async {
        mobile++;
        return {'ok': 1, 'data': false};
      }, getDesktopJson: (uri) async {
        if (uri.path.endsWith('/config')) return {'ok': 1, 'data': '1'};
        return {
          'ok': 1,
          'data': {'comments': [_comment('10')], 'next_cursor_str': 0}
        };
      });
      final page = await api.fetch(MessageKind.reposts, 1,
          mentionCategory: MentionCategory.comments);
      expect(page.items, hasLength(1));
      expect(mobile, 0);
    });

    test('falls back to mobile on non-rate-limit error', () async {
      var mobile = 0;
      final api = MessagesApi(getJson: (uri) async {
        mobile++;
        return {'ok': 1, 'data': false};
      }, getDesktopJson: (uri) async => throw const FeedException('boom'));
      try {
        await api.fetch(MessageKind.reposts, 1,
            mentionCategory: MentionCategory.comments);
      } catch (_) {}
      expect(mobile, greaterThan(0));
    });

    test('no fallback on rate limit', () async {
      var mobile = 0;
      final api = MessagesApi(
          getJson: (uri) async {
            mobile++;
            return {'ok': 1, 'data': false};
          },
          getDesktopJson: (uri) async => throw const FeedException('limited',
              rateLimited: true, kind: FeedErrorKind.rateLimited));
      await expectLater(
          api.fetch(MessageKind.reposts, 1,
              mentionCategory: MentionCategory.comments),
          throwsA(isA<FeedException>()));
      expect(mobile, 0);
    });
  });

  test('UnreadFreshness backs off with constant unread and resets on change',
      () {
    var now = DateTime(2026, 1, 1);
    withClock(Clock(() => now), () {
      final f = UnreadFreshness();
      var polls = 0;
      final end = now.add(const Duration(minutes: 15));
      var counts = const UnreadCounts(direct: 1);
      while (now.isBefore(end)) {
        if (f.recent('1', 1, 1, polling: true) == null) {
          polls++;
          f.observe('1', 1, 1, counts);
        }
        now = now.add(const Duration(seconds: 30));
      }
      expect(polls, lessThanOrEqualTo(7));
      f.observe('1', 1, 1, const UnreadCounts(direct: 2));
      expect(f.recent('1', 1, 1, polling: true), isNotNull);
      now = now.add(const Duration(minutes: 1, seconds: 1));
      expect(f.recent('1', 1, 1, polling: true), isNull,
          reason: 'increase resets the idle window to 1 minute');
    });
  });

  test('batch DM clear stops after first failing batch when offline',
      () async {
    final paths = <String>[];
    final api = ChatRemoteApi(
      uid: '1',
      get: (_, __) async => throw StateError('unused'),
      post: (path, args) async {
        paths.add(path);
        throw const SocketException('offline');
      },
    );
    final outcome = await api.clearUnreadConversations(conversations: [
      for (var i = 10; i < 18; i++)
        (
          id: '$i',
          group: false,
          request: false,
          title: 't$i',
          preview: 'p',
          unread: 1,
          avatar: null,
          ext: null,
        )
    ]);
    expect(outcome.attempted, 8);
    expect(paths, hasLength(2));
    expect(outcome.cleared, 0);
  });

  testWidgets('chat shared-post previews are capped at 3 auto fetches',
      (tester) async {
    const chat = (
      id: '2',
      group: true,
      request: false,
      title: '群聊',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null
    );
    final shown = <String>[];
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (uri) async {
          if (uri.path == '/statuses/show') {
            shown.add(uri.queryParameters['id']!);
            return {'ok': 0, 'msg': 'unavailable'};
          }
          if (uri.path == '/api/groupchat/list') {
            return {
              'ok': 1,
              'data': {
                'msgs': [
                  for (var i = 1; i <= 10; i++)
                    {
                      'id': '$i',
                      'text':
                          '<a href="https://m.weibo.cn/detail/53695435694446${90 + i}">link $i</a>'
                    }
                ]
              }
            };
          }
          return {
            'ok': 1,
            'data': {'data': [], 'max_id': 0}
          };
        });
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: ChatThread(api: api, chat: chat)));
    await tester.pumpAndSettle();
    expect(shown.toSet().length, lessThanOrEqualTo(3));
  });
}
