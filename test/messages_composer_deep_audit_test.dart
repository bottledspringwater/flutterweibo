import 'dart:async';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_controller.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/messages/notifications/background_check_record.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_sync.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/messages/unread_counts.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:flutterweibo/supertopics/followed_supertopics_strip.dart';
import 'package:flutterweibo/supertopics/supertopic_api.dart';

import 'notification_runtime_test.dart' show TestDelivery;

Widget _app(Widget home) => MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home);

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('publish waits behind older writes so a draft cannot return',
      (tester) async {
    final firstWrite = Completer<void>();
    final calls = <String>[];
    var durable = '';
    final composer = ActionComposer(
        title: 'New post',
        original: const OriginalPostDraft(),
        store: OriginalPostDraftStore(const FlutterSecureStorage(), '7'),
        onDraftChanged: (value) async {
          calls.add('save ${value.text}');
          if (value.text == 'first') await firstWrite.future;
          durable = value.text;
        },
        sendOriginal: (value) async {
          calls.add('publish ${value.text}');
          durable = '';
        });
    await tester.pumpWidget(_app(Scaffold(body: Builder(builder: (context) {
      return TextButton(
          onPressed: () => Navigator.of(context)
              .push<void>(MaterialPageRoute(builder: (_) => composer)),
          child: const Text('Open composer'));
    }))));
    await tester.tap(find.text('Open composer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'first');
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'latest');
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pump();
    expect(calls, ['save first']);
    firstWrite.complete();
    await tester.pumpAndSettle();
    expect(calls, ['save first', 'save latest', 'publish latest']);
    expect(durable, isEmpty);
    expect(find.byType(ActionComposer), findsNothing);
  });

  testWidgets('account change hides the composer and cancels queued saves',
      (tester) async {
    final firstWrite = Completer<void>();
    final changes = ValueNotifier(true);
    addTearDown(changes.dispose);
    final writes = <String>[];
    await tester.pumpWidget(_app(ActionComposer(
      title: 'New post',
      original: const OriginalPostDraft(),
      store: OriginalPostDraftStore(const FlutterSecureStorage(), '7'),
      isCurrent: () => changes.value,
      sessionChanges: changes,
      sendOriginal: (_) async => fail('Obsolete draft was sent'),
      onDraftChanged: (draft) async {
        writes.add(draft.text);
        await firstWrite.future;
      },
    )));
    await tester.enterText(find.byType(TextField), 'original account write');
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'queued text');
    changes.value = false;
    await tester.pump();
    firstWrite.complete();
    await tester.pumpAndSettle();
    expect(writes, ['original account write']);
    expect(find.byType(TextField), findsNothing);
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('composer-send')))
            .onPressed,
        isNull);
  });

  testWidgets('explicit discard runs after the final draft write settles',
      (tester) async {
    final save = Completer<void>();
    final events = <String>[];
    await tester.pumpWidget(_app(Scaffold(body: Builder(builder: (context) {
      return TextButton(
          onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
              builder: (_) => ActionComposer(
                  title: 'New post',
                  original: const OriginalPostDraft(),
                  store:
                      OriginalPostDraftStore(const FlutterSecureStorage(), '7'),
                  hasUnsavedOptions: true,
                  sendOriginal: (_) async {},
                  onDraftChanged: (_) async {
                    await save.future;
                    events.add('save finished');
                  },
                  onDiscardDraft: () async => events.add('discard')))),
          child: const Text('Open draft'));
    }))));
    await tester.tap(find.text('Open draft'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'draft to discard');
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Discard'), findsNothing);
    save.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(events, ['save finished', 'discard']);
    expect(find.byType(ActionComposer), findsNothing);
  });

  test('a generation change during desktop identity stops edit preflight',
      () async {
    final accountCheck = Completer<Map<String, dynamic>>();
    final started = Completer<void>();
    final endpoints = <String>[];
    var generation = 1;
    final api = PostActionsApi(
      getJson: (uri) async => {
        'ok': 1,
        'data': uri.path == '/api/config'
            ? {'uid': '7', 'login': true, 'st': 'synthetic'}
            : {
                'id': '42',
                'user': {'id': '7'},
                'text': 'A post'
              },
      },
      postForm: (_, __) async => fail('Unexpected mobile write'),
      desktopPostForm: (_, __) async => fail('Unexpected desktop write'),
      desktopGeneration: () => generation,
      desktopGetJson: (uri) {
        endpoints.add(uri.path);
        if (uri.path == '/ajax/statuses/config') {
          started.complete();
          return accountCheck.future;
        }
        fail('Obsolete edit preflight');
      },
    );
    final edit = api.prepareEdit('42', expectedUid: '7');
    final checked = expectLater(edit, throwsA(isA<FeedException>()));
    await started.future;
    generation++;
    accountCheck.complete({'ok': 1, 'data': '7'});
    await checked;
    expect(endpoints, ['/ajax/statuses/config']);
  });

  testWidgets('an obsolete inbox identity check cannot start either source',
      (tester) async {
    final verified = Completer<void>();
    var generation = 1, requests = 0;
    Future<Map<String, dynamic>> read(Uri uri) async {
      requests++;
      return {'ok': 1, 'data': uri.path.endsWith('/config') ? '7' : []};
    }

    await tester.pumpWidget(_app(MessagesPage(
      kind: MessageKind.comments,
      api: MessagesApi(
          getJson: read, getDesktopJson: read, expectedUid: () => '7'),
      sessionGeneration: () => generation,
      verifyIdentity: () => verified.future,
      onLogin: () async {},
    )));
    await tester.pump();
    generation++;
    verified.complete();
    await tester.pumpAndSettle();
    expect(requests, 0);
  });

  test('pull-to-refresh cannot overlap an active notification page request',
      () async {
    final pagination = Completer<MessagePage>();
    final pages = <int>[];
    final controller = MessagesController(load: (page, _) async {
      pages.add(page);
      if (page == 2) return pagination.future;
      return const MessagePage(
          [MessageEntry(id: '1', author: 'A', text: 'first')],
          source: 'mobile',
          sourceIds: ['1'],
          hasMore: true);
    });
    addTearDown(controller.dispose);
    await controller.refresh();
    final more = controller.more();
    await controller.refresh();
    expect(pages, [1, 2]);
    pagination.complete(const MessagePage(
        [MessageEntry(id: '2', author: 'B', text: 'second')],
        source: 'mobile',
        sourceIds: ['2'],
        hasMore: false));
    await more;
    expect(controller.items.map((entry) => entry.id), ['1', '2']);
  });

  test('a cold notification check cannot seed a replacement account', () async {
    final directory = await Directory.systemTemp.createTemp('notify-audit-');
    final store = NotificationStore(path: '${directory.path}/notification.db');
    final delivery = TestDelivery();
    final sync = NotificationSync(store: store, delivery: delivery);
    addTearDown(() async {
      await store.close();
      await directory.delete(recursive: true);
    });
    const old =
        NotificationIdentity(uid: '7', fingerprint: 'old', userAgent: 'a');
    const next =
        NotificationIdentity(uid: '9', fingerprint: 'next', userAgent: 'a');
    await store.bind(old);
    await store.setEnabled(true);
    final started = Completer<void>();
    final counter = Completer<UnreadCounts>();
    final running = sync.run(load: (identity) {
      expect(identity.uid, '7');
      started.complete();
      return counter.future;
    });
    await started.future;
    await store.bind(next);
    counter.complete(const UnreadCounts(comments: 1));
    expect((await running).reason, BackgroundCheckReason.sessionChanged);
    await sync.run(observed: const UnreadCounts(comments: 9));
    expect(delivery.shown, isEmpty);
    await sync.run(observed: const UnreadCounts(comments: 10));
    expect(delivery.shown.single.count, 10);
  });

  test('an interrupted notification transaction rolls back its baseline',
      () async {
    final directory = await Directory.systemTemp.createTemp('notify-rollback-');
    final store = NotificationStore(path: '${directory.path}/notification.db');
    final delivery = TestDelivery();
    addTearDown(() async {
      await store.close();
      await directory.delete(recursive: true);
    });
    await store.bind(const NotificationIdentity(
        uid: '7', fingerprint: 'current', userAgent: 'a'));
    await store.setEnabled(true);
    final lease = (await store.acquire())!;
    var guards = 0;
    expect(
        await store.observe(lease, {NotificationKind.comments: 1},
            notify: true, isActive: () => ++guards < 3),
        isFalse);
    await store.release(lease);
    final sync = NotificationSync(store: store, delivery: delivery);
    await sync.run(observed: const UnreadCounts(comments: 2));
    expect(delivery.shown, isEmpty);
    await sync.run(observed: const UnreadCounts(comments: 3));
    expect(delivery.shown.single.count, 3);
  });

  testWidgets('followed topics ignore an old response before the next rebuild',
      (tester) async {
    final topics = Completer<SuperTopicListPage>();
    var current = true;
    await tester.pumpWidget(_app(Scaffold(
        body: FollowedSuperTopicsStrip(
      session: const ('7', 1, 1),
      refreshRevision: 0,
      isCurrent: () => current,
      load: () => topics.future,
      onOpenSuperTopic: (_) {},
      onOpenAll: () {},
    ))));
    current = false;
    topics.complete(const SuperTopicListPage(topics: [
      SuperTopicSummary(id: '1', name: 'Previous account only'),
    ]));
    await tester.pumpAndSettle();
    expect(find.text('Previous account only'), findsNothing);
  });

  testWidgets('clearing or submitting search drops a pending suggestion',
      (tester) async {
    final suggestions = <Completer<Map<String, dynamic>>>[];
    Future<Map<String, dynamic>> read(Uri uri) async {
      if (uri.path == '/ajax/side/search') {
        final response = Completer<Map<String, dynamic>>();
        suggestions.add(response);
        return response.future;
      }
      return {
        'ok': 1,
        'data': {'cards': []}
      };
    }

    await tester.pumpWidget(_app(SearchPage(
        api: SearchApi(getJson: read),
        detailApi: PostDetailApi(getJson: read))));
    final field = find.byType(TextField);
    for (final clear in [true, false]) {
      await tester.enterText(field, clear ? 'clear me' : 'submit me');
      await tester.pump(const Duration(milliseconds: 450));
      expect(suggestions, hasLength(clear ? 1 : 2));
      if (clear) {
        await tester.tap(find.byIcon(Icons.clear));
        expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      } else {
        await tester.testTextInput.receiveAction(TextInputAction.search);
      }
      suggestions.last.complete({
        'ok': 1,
        'data': {
          'hotquery': [
            {'suggestion': 'obsolete suggestion'}
          ]
        }
      });
      await tester.pumpAndSettle();
      expect(find.text('obsolete suggestion'), findsNothing);
    }
  });
}
