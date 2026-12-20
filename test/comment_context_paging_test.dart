import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/detail/comment_images.dart';
import 'dart:async';
import 'package:flutterweibo/messages/messages_controller.dart';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';

Map<String, dynamic> row(String id,
        {bool context = false, bool photo = false}) =>
    {
      'idstr': id,
      'text': 'comment $id',
      'user': {'idstr': '2', 'screen_name': 'reader'},
      'status': {'idstr': '100', 'text': 'post'},
      if (context)
        'reply_comment': {
          'idstr': '5',
          'text': 'previous comment',
          'user': {'screen_name': 'previous author'}
        },
      if (photo)
        'pic': {
          'url': 'https://wx1.sinaimg.cn/orj360/example.jpg',
          'large': {'url': 'https://wx1.sinaimg.cn/large/example.jpg'}
        },
    };
Map<String, dynamic> desktop(List<Map<String, dynamic>> rows,
        [String? cursor]) =>
    {
      'ok': 1,
      'data': {'comments': rows, 'next_cursor': cursor ?? 0}
    };
Map<String, dynamic> mobile(List<Map<String, dynamic>> rows,
        {int maxPage = 1}) =>
    {
      'ok': 1,
      'data': {'data': rows, 'maxPage': maxPage}
    };
Map<String, dynamic> positions(MessagePage page) => Map<String, dynamic>.from(
    jsonDecode(page.nextCursor!.substring('comments:'.length)));

void main() {
  test('desktop-first read keeps reply context and never touches mobile',
      () async {
    var mobileCalls = 0;
    final api = MessagesApi(
        getJson: (_) async {
          mobileCalls++;
          return mobile([row('10', photo: true)]);
        },
        getDesktopJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : desktop([row('10', context: true)]));
    final result = await api.fetch(MessageKind.comments, 1);
    final entry = result.items.single;
    expect(entry.reply, 'previous comment');
    expect(entry.replyId, '5');
    expect(entry.replyAuthor, 'previous author');
    expect(mobileCalls, 0);
    final restored = MessageEntry.fromCache(entry.toCache());
    expect(restored.replyId, '5');
    expect(restored.replyAuthor, 'previous author');
  });

  test('mobile fallback keeps reply context and image when desktop fails',
      () async {
    final api = MessagesApi(
        getJson: (_) async => mobile([row('10', context: true, photo: true)]),
        getDesktopJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : throw const FeedException('desktop unavailable'));
    final entry = (await api.fetch(MessageKind.comments, 1)).items.single;
    expect(entry.reply, 'previous comment');
    expect(entry.replyId, '5');
    expect(entry.replyAuthor, 'previous author');
    expect(entry.images.single.fullUrl,
        'https://wx1.sinaimg.cn/large/example.jpg');
    final restored = MessageEntry.fromCache(entry.toCache());
    expect(restored.images.single.fullUrl, entry.images.single.fullUrl);
  });

  test('cursor pages only the active desktop source; failed page is retryable',
      () async {
    var fail = false;
    var mobileCalls = 0;
    final desktopPages = <String?>[];
    final api = MessagesApi(getJson: (uri) async {
      mobileCalls++;
      return mobile([row('1')]);
    }, getDesktopJson: (uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '1'};
      final cursor = uri.queryParameters['max_id'];
      desktopPages.add(cursor);
      if (cursor != null && fail) {
        throw const FeedException('temporary failure');
      }
      return desktop([row(cursor == null ? '10' : '8', context: true)],
          cursor == null ? 'opaque' : null);
    });
    final first = await api.fetch(MessageKind.comments, 1);
    expect(positions(first)['desktop'], 'opaque');
    fail = true;
    await expectLater(
        api.fetch(MessageKind.comments, 2, cursor: first.nextCursor),
        throwsA(isA<FeedException>()));
    fail = false;
    final second =
        await api.fetch(MessageKind.comments, 2, cursor: first.nextCursor);
    expect(second.items.single.targetEntryId, '8');
    expect(second.hasMore, false);
    expect(desktopPages, [null, 'opaque', 'opaque']);
    expect(mobileCalls, 0);
  });

  test('mobile fallback pages with its own cursor when desktop is down',
      () async {
    final mobilePages = <String>[];
    final api = MessagesApi(getJson: (uri) async {
      final page = uri.queryParameters['page']!;
      mobilePages.add(page);
      return mobile([row(page == '1' ? '10' : '9')], maxPage: 2);
    }, getDesktopJson: (uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '1'};
      throw const FeedException('desktop unavailable');
    });
    final first = await api.fetch(MessageKind.comments, 1);
    expect(first.items.single.targetEntryId, '10');
    expect(first.hasMore, true);
    final second =
        await api.fetch(MessageKind.comments, 2, cursor: first.nextCursor);
    expect(second.items.single.targetEntryId, '9');
    expect(positions(second).containsKey('mobile'), false);
    expect(mobilePages, ['1', '2']);
  });

  test(
      'unusable mobile fallback cannot hide an unavailable desktop or end paging',
      () async {
    var mobileCalls = 0;
    final api = MessagesApi(
        getJson: (_) async {
          mobileCalls++;
          return mobile([]);
        },
        getDesktopJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : desktop([row('10')], 'next'));
    final first = await api.fetch(MessageKind.comments, 1);
    expect(first.items, hasLength(1));
    expect(first.hasMore, true);
    expect(mobileCalls, 0, reason: 'desktop answered, so mobile is skipped');

    // Desktop-only mode (mobile unavailable) terminates cleanly.
    final unavailable = MessagesApi(
        getJson: (_) async => {'ok': 1, 'data': false},
        getDesktopJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : desktop([row('10')]));
    final clean = await unavailable.fetch(MessageKind.comments, 1);
    expect(clean.items, hasLength(1));
    expect(clean.hasMore, false);
    expect(clean.nextCursor, isNull);
  });

  test('comment cursor is bound to its category', () async {
    final api = MessagesApi(
        getJson: (_) async => mobile([row('10')], maxPage: 2),
        getDesktopJson: (_) async => throw const FeedException('unavailable'));
    final first = await api.fetch(MessageKind.comments, 1);
    await expectLater(
        api.fetch(MessageKind.comments, 2,
            cursor: first.nextCursor, commentCategory: CommentCategory.sent),
        throwsA(isA<FeedException>()));
  });
  test(
      'overlapping comment pages retain missing reply context but edits replace text',
      () async {
    var calls = 0;
    final controller = MessagesController(load: (_, __) async {
      calls++;
      return MessagePage([
        MessageEntry(
            id: '10:2',
            author: 'reader',
            text: calls == 3 ? 'edited comment' : 'same comment',
            reply: calls == 1 ? 'previous comment' : '',
            replyId: calls == 1 ? '5' : null)
      ], sourceIds: const [
        '10:2'
      ], hasMore: calls == 1, nextCursor: calls == 1 ? 'next' : null);
    });
    addTearDown(controller.dispose);
    await controller.open();
    await controller.more();
    expect(controller.items.single.reply, 'previous comment');
    expect(controller.items.single.replyId, '5');
    await controller.refresh();
    expect(controller.items.single.text, 'edited comment');
    expect(controller.items.single.reply, isEmpty);
  });
  test(
      'missing media fields preserve cached images and an explicit empty list clears them',
      () {
    const old = MessageEntry(
        id: '10:2',
        author: 'reader',
        text: 'same comment',
        images: [
          PostImage(
              thumbnailUrl: 'https://example.invalid/p.jpg',
              fullUrl: 'https://example.invalid/f.jpg')
        ]);
    const missing =
        MessageEntry(id: '10:2', author: 'reader', text: 'same comment');
    const cleared = MessageEntry(
        id: '10:2',
        author: 'reader',
        text: 'same comment',
        imageDataKnown: true);
    expect(missing.retainingDeletedContent(old).images, hasLength(1));
    expect(cleared.retainingDeletedContent(old).images, isEmpty);
  });
  test('a timed-out desktop falls back to mobile and cannot overwrite it later',
      () async {
    final delayed = Completer<Map<String, dynamic>>();
    final api = MessagesApi(
        commentSourceTimeout: const Duration(milliseconds: 10),
        getJson: (_) async => mobile([row('10', photo: true)]),
        getDesktopJson: (uri) => uri.path == '/ajax/statuses/config'
            ? Future.value({'ok': 1, 'data': '1'})
            : delayed.future);
    final result = await api.fetch(MessageKind.comments, 1);
    expect(result.items.single.targetEntryId, '10');
    expect(result.items.single.images, hasLength(1));
    delayed.complete(desktop([row('9', context: true)]));
    await Future<void>.delayed(Duration.zero);
    expect(result.items.single.targetEntryId, '10');
  });

  test('explicit deletion is read from whichever single site answered',
      () async {
    final deletedRow = {'idstr': '10', 'deleted': 1};
    final fallback = MessagesApi(
        getJson: (_) async => mobile([deletedRow]),
        getDesktopJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : throw const FeedException('desktop unavailable'));
    final result = await fallback.fetch(MessageKind.comments, 1);
    expect(result.items, hasLength(1));
    expect(result.items.single.deleted, true);
    expect(result.items.single.id, startsWith('10:'));

    final primary = MessagesApi(
        getJson: (_) async => throw StateError('mobile must not be read'),
        getDesktopJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : desktop([deletedRow]));
    final desktopResult = await primary.fetch(MessageKind.comments, 1);
    expect(desktopResult.items.single.deleted, true);
  });

  test('old cached notifications decode without the added context fields', () {
    final old =
        const MessageEntry(id: '10:2', author: 'reader', text: 'comment')
            .toCache()
          ..remove('images')
          ..remove('imageDataKnown')
          ..remove('replyId')
          ..remove('replyAuthor');
    final entry = MessageEntry.fromCache(old);
    expect(entry.images, isEmpty);
    expect(entry.replyId, isNull);
    expect(entry.replyAuthor, isNull);
  });
  testWidgets(
      'comment notifications show the replied author, context and image',
      (tester) async {
    final api = MessagesApi(
        getJson: (_) async => mobile([row('10', context: true, photo: true)]),
        getDesktopJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : throw const FeedException('desktop unavailable'));
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: MessagesPage(
            kind: MessageKind.comments,
            api: api,
            onLogin: () async {},
            sessionGeneration: () => 0)));
    await tester.pumpAndSettle();
    expect(
        find.textContaining('previous author：previous comment',
            findRichText: true),
        findsOneWidget);
    expect(find.byType(CommentImages), findsOneWidget);
  });
  test('changed reply target never borrows the previous targets text', () {
    const old = MessageEntry(
        id: '10:2',
        author: 'reader',
        text: 'same comment',
        replyId: '5',
        reply: 'old reply');
    const updated = MessageEntry(
        id: '10:2', author: 'reader', text: 'same comment', replyId: '6');
    final result = updated.retainingDeletedContent(old);
    expect(result.replyId, '6');
    expect(result.reply, isEmpty);
  });
  test('partial reply context is supplemented field by field', () async {
    final partial = row('10', context: true);
    (partial['reply_comment'] as Map)
      ..remove('user')
      ..remove('idstr');
    final api = MessagesApi(
        getJson: (_) async => mobile([partial]),
        getDesktopJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : desktop([row('10', context: true)]));
    final entry = (await api.fetch(MessageKind.comments, 1)).items.single;
    expect(entry.reply, 'previous comment');
    expect(entry.replyId, '5');
    expect(entry.replyAuthor, 'previous author');
    final next = MessageEntry(
            id: entry.id,
            author: entry.author,
            text: entry.text,
            replyId: '5',
            reply: entry.reply)
        .retainingDeletedContent(entry);
    expect(next.replyAuthor, 'previous author');
  });
}
