import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart' show PostDetailCache;
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> vote({String selected = '', bool multi = false}) => {
      'id': 81,
      'content': 'Question 1',
      'state': 1,
      'vote_type': 4,
      'is_multi_select': multi,
      'minimum': multi ? 2 : 1,
      'maximum': multi ? 2 : 1,
      'vote_list': [
        for (var i = 1; i <= 5; i++)
          {
            'id': i,
            'content': 'Option $i',
            'selected': selected.split(',').contains('$i') ? '1' : 0
          }
      ],
    };

class FakePollServer {
  int desktop = 8;
  String owner = '42';
  bool switchAfterWrite = false;
  String? error;
  final writes = <(String, Map<String, dynamic>)>[];
  late final api = PostActionsApi(
      generation: () => 3,
      desktopGeneration: () => desktop,
      getJson: (uri) async => {
            'ok': 1,
            'data': {'uid': 42, 'login': true, 'st': 'token'}
          },
      postForm: (_, __) => throw StateError('unexpected form'),
      desktopGetJson: (uri) async {
        expect(
            uri.toString(), 'https://weibo.com/ajax/statuses/config?type=uid');
        return {'ok': 1, 'data': owner};
      },
      desktopPostJson: (uri, fields) async {
        writes.add((uri.toString(), fields));
        if (switchAfterWrite) desktop++;
        return {
          'ok': 1,
          'vote_object': {
            ...vote(selected: fields['vote_items'] as String? ?? ''),
            'error_msg': error
          }
        };
      });
}

Future<void> mount(WidgetTester tester, FakePollServer server,
    {bool multi = false, int copies = 1}) async {
  final poll = PostPoll.fromVoteObject(vote(multi: multi))!;
  await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
          body: PostActions(
              api: server.api,
              child: SingleChildScrollView(
                  child: Column(children: [
                for (var i = 0; i < copies; i++)
                  PostPollCard(poll: poll, postId: '91')
              ]))))));
}

void main() {
  final cache = PollVoteStateCache.shared;
  final poll = PostPoll.fromVoteObject(vote())!;
  tearDown(cache.clear);
  test('parses vote metadata, clamps bounds and preserves partial results', () {
    final p = PostPoll.fromVoteObject({
      ...vote(selected: '2'),
      'minimum': 0,
      'maximum': 120,
      'part_info': '7',
      'state': 0
    }, postId: '91')!;
    expect(p.id, '81');
    expect(p.options[1].selected, isTrue);
    expect(p.parted, isTrue);
    expect(p.ended, isTrue);
    expect(p.participants, 7);
    expect(p.url, 'https://m.weibo.cn/detail/91');
    expect((p.minSelect, p.maxSelect), (1, 99));
    final partial = PostPoll.fromVoteObject({'vote_list': []}, fallback: p)!;
    expect(partial.options, same(p.options));
    expect(partial.voteType, 4);
    expect(partial.ended, isTrue);
    expect(PostPoll.fromVoteObject({}), isNull);
    expect(
        PostPoll.fromPage(
                {'type': 'vote', 'page_title': 'Page', 'vote_object': vote()})!
            .title,
        'Page');
  });
  test('postToSnapshot and postFromSnapshot preserve poll voting metadata', () {
    final rawVote = {
      ...vote(selected: '2', multi: true),
      'minimum': 2,
      'maximum': 3,
      'part_info': '17',
      'state': 0,
      'vote_list': [
        for (var i = 1; i <= 3; i++)
          {
            'id': i,
            'content': 'Option $i',
            'selected': i == 2 ? '1' : 0,
            'part_num': i * 5,
            'part_ratio': (i * 0.25).toStringAsFixed(2),
          }
      ],
    };
    final original = WeiboPost(
      id: '91',
      author: 'Author',
      text: 'Poll post',
      poll: PostPoll.fromVoteObject(rawVote, postId: '91'),
    );
    final restored = postFromSnapshot(postToSnapshot(original)).poll!;
    final source = original.poll!;
    expect(restored.id, source.id);
    expect(restored.voteType, source.voteType);
    expect(restored.multiple, source.multiple);
    expect(restored.minSelect, source.minSelect);
    expect(restored.maxSelect, source.maxSelect);
    expect(restored.parted, source.parted);
    expect(restored.ended, source.ended);
    expect(restored.participants, source.participants);
    expect(
      restored.options
          .map((o) => (o.id, o.text, o.votes, o.fraction, o.selected))
          .toList(),
      source.options
          .map((o) => (o.id, o.text, o.votes, o.fraction, o.selected))
          .toList(),
    );
  });
  test('requires supported type and complete IDs', () {
    for (final type in [null, 0, 1, 4, 5, 8]) {
      expect(
          PostPoll.fromVoteObject({...vote(), 'vote_type': type})!
              .canVoteNatively,
          type != 8);
    }
    expect(PostPoll.fromVoteObject({...vote(), 'id': ' '})!.canVoteNatively,
        isFalse);
    expect(
        PostPoll.fromVoteObject({
          ...vote(),
          'vote_list': [
            {'content': 'Unknown'}
          ]
        })!
            .canVoteNatively,
        isFalse);
  });
  test(
      'submit and withdraw once, scoped to both generations, invalidate detail',
      () async {
    final server = FakePollServer();
    final epoch = PostDetailCache.shared.epoch('91');
    final updated = await server.api.submitPollVote(
        PostPoll.fromVoteObject(vote(multi: true))!, ['1', '3'],
        postId: '91', expectedUid: '42');
    expect(updated.parted, isTrue);
    expect(PostDetailCache.shared.epoch('91'), isNot(epoch));
    expect(cache.lookup('81', mobileGeneration: 3, desktopGeneration: 8),
        same(updated));
    expect(
        cache.lookup('81', mobileGeneration: 4, desktopGeneration: 8), isNull);
    expect(
        cache.lookup('81', mobileGeneration: 3, desktopGeneration: 9), isNull);
    expect((await server.api.cancelPollVote(updated)).parted, isFalse);
    expect(server.writes.first.$1, 'https://weibo.com/ajax/statuses/setVote');
    expect(
        server.writes.first.$2, {'id': '81', 'vote_items': '1,3', 'ext': '4'});
    expect(server.writes.last.$1, 'https://weibo.com/ajax/statuses/cancelVote');
    expect(server.writes.last.$2, {'id': '81'});
    expect(server.writes, hasLength(2));
  });
  test('rejects invalid selections and mismatched accounts before POST',
      () async {
    final server = FakePollServer()..owner = '43';
    for (final ids in [
      <String>[],
      ['1', '2'],
      ['9']
    ]) {
      await expectLater(
          server.api.submitPollVote(poll, ids), throwsA(isA<FeedException>()));
    }
    await expectLater(
        server.api.submitPollVote(poll, ['1']),
        throwsA(isA<FeedException>()
            .having((e) => e.needsSession, 'needs session', true)));
    await expectLater(server.api.cancelPollVote(poll, expectedUid: '99'),
        throwsA(isA<FeedException>()));
    expect(server.writes, isEmpty);
  });
  test('server errors and session changes never retry or publish', () async {
    final server = FakePollServer()..error = '<b>Rejected</b>';
    await expectLater(
        server.api.submitPollVote(poll, ['1']),
        throwsA(isA<FeedException>()
            .having((e) => e.displayMessage, 'error', 'Rejected')));
    server
      ..error = null
      ..switchAfterWrite = true;
    await expectLater(
        server.api.submitPollVote(poll, ['1']), throwsA(isA<FeedException>()));
    expect(server.writes, hasLength(2));
    expect(
        cache.lookup('81', mobileGeneration: 3, desktopGeneration: 8), isNull);
  });
  testWidgets('ended polls keep the web link and tabular digits',
      (tester) async {
    final server = FakePollServer();
    final ended = PostPoll.fromVoteObject({
      ...vote(selected: '1'),
      'state': 0,
      'part_info': 17,
      'target_url': 'https://weibo.com/p/81',
    })!;
    Uri? opened;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
          body: PostActions(
        api: server.api,
        child: PostEmbedScope(
          onOpenWeb: (_, uri) => opened = uri,
          child: PostPollCard(poll: ended),
        ),
      )),
    ));
    expect(find.byKey(const ValueKey('poll-cancel-vote')), findsNothing);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    for (final text in tester.widgetList<Text>(find.descendant(
        of: find.byType(PostPollCard), matching: find.byType(Text)))) {
      if (RegExp(r'\d').hasMatch(text.data ?? '')) {
        expect(text.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()));
      }
    }
    await tester.tap(find.text('View poll'));
    expect(opened, Uri.parse(ended.url!));
    expect(server.writes, isEmpty);
  });

  testWidgets(
      'a rejected vote keeps the selection and shows the server message',
      (tester) async {
    final server = FakePollServer()..error = '<b>Rejected</b>';
    await mount(tester, server);
    await tester.tap(find.text('Option 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('poll-submit-vote')));
    await tester.pumpAndSettle();
    expect(find.text('Rejected'), findsOneWidget);
    expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
    expect(server.writes, hasLength(1));
  });

  testWidgets(
      'single selection replaces, cards share results and confirmed withdrawal',
      (tester) async {
    final server = FakePollServer();
    await mount(tester, server, copies: 2);
    for (final i in [1, 2]) {
      await tester.tap(find.text('Option $i').first);
      await tester.pumpAndSettle();
    }
    expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('poll-submit-vote')));
    await tester.pumpAndSettle();
    expect(server.writes.single.$2['vote_items'], '2');
    expect(find.text('Voted'), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('poll-cancel-vote')).first);
    await tester.pumpAndSettle();
    expect(server.writes, hasLength(1));
    await tester.tap(find.widgetWithText(FilledButton, 'Withdraw vote'));
    await tester.pumpAndSettle();
    expect(server.writes, hasLength(2));
    expect(find.text('Voted'), findsNothing);
  });
  testWidgets('compact expansion and multi-select bounds', (tester) async {
    final server = FakePollServer();
    await mount(tester, server, multi: true);
    expect(find.text('Option 5'), findsNothing);
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('5 options');
    await tap('Option 5');
    await tap('Vote');
    expect(find.text('Select at least 2 options'), findsOneWidget);
    expect(server.writes, isEmpty);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap('Option 2');
    await tap('Option 3');
    expect(find.text('Select at most 2 options'), findsOneWidget);
    expect(find.byIcon(Icons.check_box), findsNWidgets(2));
    await tap('Option 2');
    await tap('Option 1');
    await tap('Vote');
    expect(server.writes.single.$2['vote_items'], '5,1');
  });

  test('PollVoteStateCache lets fresher server snapshots win and enforces TTL and LRU bounds',
      () {
    final t0 = DateTime.utc(2026, 12, 26, 12);
    withClock(Clock.fixed(t0), () {
      for (var i = 0; i < PollVoteStateCache.maxEntries + 5; i++) {
        final item = PostPoll.fromVoteObject({...vote(selected: '1'), 'id': i})!;
        cache.record(item, mobileGeneration: 1, desktopGeneration: 1);
      }
      // Oldest 5 entries were evicted.
      for (var i = 0; i < 5; i++) {
        expect(cache.lookup('$i', mobileGeneration: 1, desktopGeneration: 1),
            isNull);
      }
      expect(cache.lookup('5', mobileGeneration: 1, desktopGeneration: 1),
          isNotNull);
    });

    cache.clear();
    final votedLocal = PostPoll.fromVoteObject({
      ...vote(selected: '1'),
      'part_info': 10,
      'vote_list': [
        for (var i = 1; i <= 5; i++)
          {
            'id': i,
            'content': 'Option $i',
            'selected': i == 1 ? '1' : 0,
            'part_num': i == 1 ? 10 : 0,
          }
      ],
    })!;
    final staleUnvoted = PostPoll.fromVoteObject(vote())!;
    final fresherServer = PostPoll.fromVoteObject({
      ...vote(selected: '1'),
      'part_info': 15,
      'vote_list': [
        for (var i = 1; i <= 5; i++)
          {
            'id': i,
            'content': 'Option $i',
            'selected': i == 1 ? '1' : 0,
            'part_num': i == 1 ? 12 : (i == 2 ? 3 : 0),
          }
      ],
    })!;
    final endedServer =
        PostPoll.fromVoteObject({...vote(), 'state': 0, 'part_info': 20})!;

    withClock(Clock.fixed(t0), () {
      cache.record(votedLocal, mobileGeneration: 1, desktopGeneration: 1);
      // Pre-vote card still receives the cached vote.
      expect(
          cache.resolve(staleUnvoted, mobileGeneration: 1, desktopGeneration: 1),
          same(votedLocal));
      // Fresher server snapshot with matching selection & updated totals wins and clears cache.
      expect(
          cache.resolve(fresherServer,
              mobileGeneration: 1, desktopGeneration: 1),
          same(fresherServer));
      expect(cache.lookup('81', mobileGeneration: 1, desktopGeneration: 1),
          isNull);

      // Ended poll from server supersedes local open vote cache.
      cache.record(votedLocal, mobileGeneration: 1, desktopGeneration: 1);
      expect(
          cache.resolve(endedServer, mobileGeneration: 1, desktopGeneration: 1),
          same(endedServer));
      expect(cache.lookup('81', mobileGeneration: 1, desktopGeneration: 1),
          isNull);
    });

    // TTL expires after 10 minutes.
    withClock(Clock.fixed(t0), () {
      cache.record(votedLocal, mobileGeneration: 1, desktopGeneration: 1);
    });
    withClock(Clock.fixed(t0.add(const Duration(minutes: 11))), () {
      expect(cache.lookup('81', mobileGeneration: 1, desktopGeneration: 1),
          isNull);
    });
  });
}
