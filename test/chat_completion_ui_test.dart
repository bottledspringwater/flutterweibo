import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_draft_store.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/messages/chat_remote_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';

const _chat = (
  id: '2',
  group: false,
  request: false,
  title: '私信',
  preview: '',
  unread: 0,
  avatar: null,
  ext: null
);
Widget _app(Widget child) => MaterialApp(
    locale: const Locale('zh'),
    localizationsDelegates: [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: child);

class _Drafts extends ChatDraftStore {
  _Drafts(FlutterSecureStorage storage) : super(storage, '1', _chat);
  final ready = Completer<void>();
  @override
  Future<({File file, String name})?> loadFile() async {
    final value = await super.loadFile();
    if (!ready.isCompleted) ready.complete();
    return value;
  }
}

class _CleanupStorage extends FlutterSecureStorage {
  bool pauseClear = false;
  final started = Completer<void>(), release = Completer<void>();
  @override
  Future<void> write(
      {required String key,
      required String? value,
      AppleOptions? iOptions,
      AndroidOptions? aOptions,
      LinuxOptions? lOptions,
      WebOptions? webOptions,
      AppleOptions? mOptions,
      WindowsOptions? wOptions}) async {
    if (pauseClear &&
        key.endsWith('.v2') &&
        value != null &&
        jsonDecode(value)['text'] == '') {
      pauseClear = false;
      started.complete();
      await release.future;
    }
    await super.write(key: key, value: value);
  }
}

void main() {
  testWidgets(
      'leaving during successful cleanup cannot resurrect the sent draft',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('chat-cleanup-ui-')))!;
    addTearDown(() => dir.delete(recursive: true));
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(paths, (_) async => dir.path);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(paths, null));
    final storage = (await tester.runAsync(() async => _CleanupStorage()))!;
    final store = (await tester.runAsync(() async => _Drafts(storage)))!;
    await tester
        .runAsync(() => store.save(const OriginalPostDraft(text: '这条已发送')));
    final api = ChatApi(
        uid: '1',
        getJson: (_) async => {
              'ok': 1,
              'data': {'msgs': []}
            },
        sendText: (_, __) async {});
    await tester.runAsync(() async {
      await tester
          .pumpWidget(_app(ChatThread(api: api, chat: _chat, drafts: store)));
      await store.ready.future.timeout(const Duration(seconds: 5));
    });
    await tester.pumpAndSettle();
    late Future<void> pending;
    await tester.runAsync(() async {
      storage.pauseClear = true;
      pending = (tester
          .widget<IconButton>(find.byKey(const Key('chat-send')))
          .onPressed! as Future<void> Function())();
      await storage.started.future.timeout(const Duration(seconds: 5));
    });
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      storage.release.complete();
      await pending;
    });
    await tester.pump();
    await tester.runAsync(() async {
      final saved = await storage.read(key: 'weibo.drafts.chat_direct_2.1.v2');
      expect(jsonDecode(saved!)['text'], isEmpty);
    });
  });
  testWidgets(
      'restored file and text survive rejection and clear after confirmed send',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('chat-ui-draft-')))!;
    addTearDown(() => dir.delete(recursive: true));
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(paths, (_) async => dir.path);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(paths, null));
    final store = (await tester
        .runAsync(() async => _Drafts(const FlutterSecureStorage())))!;
    await tester.runAsync(() async {
      final file =
          await File('${dir.path}/document.pdf').writeAsBytes([37, 80, 68, 70]);
      await store.stageFile(file, '笔记.pdf');
      await store.save(const OriginalPostDraft(text: '配文'));
    });
    var reject = true, sends = 0;
    final api = ChatApi(
        uid: '1',
        getJson: (_) async => {
              'ok': 1,
              'data': {'msgs': []}
            },
        sendText: (_, __) async => fail('Must send attachment'),
        sendFile: (chat, file, name, text) async {
          sends++;
          expect(chat.id, '2');
          expect(name, '笔记.pdf');
          expect(text, '配文');
          expect(await file.readAsBytes(), [37, 80, 68, 70]);
          if (reject) throw const FeedException('发送失败');
        });
    await tester.runAsync(() async {
      await tester
          .pumpWidget(_app(ChatThread(api: api, chat: _chat, drafts: store)));
      await store.ready.future.timeout(const Duration(seconds: 5));
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat-file-preview')), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '配文');
    Future<void> send() async {
      await tester.runAsync(() async {
        await (tester
            .widget<IconButton>(find.byKey(const Key('chat-send')))
            .onPressed! as Future<void> Function())();
      });
      await tester.pumpAndSettle();
    }

    await send();
    expect(sends, 1);
    expect(find.text('发送失败'), findsOneWidget);
    expect(find.byKey(const Key('chat-file-preview')), findsOneWidget);
    expect((await tester.runAsync(() => store.load()))!.text, '配文');
    reject = false;
    await send();
    expect(sends, 2);
    expect(find.byKey(const Key('chat-file-preview')), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty);
    expect(await tester.runAsync(() => store.loadFile()), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => store.load());
  });

  testWidgets('online search ignores an older response after changing query',
      (tester) async {
    final pending = <String, Completer<Map<String, dynamic>>>{};
    final remote = ChatRemoteApi(
        uid: '1',
        get: (path, args) {
          final gate = Completer<Map<String, dynamic>>();
          pending[args['key']!] = gate;
          return gate.future;
        },
        post: (_, __) async => throw StateError('Read only'));
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async => {'ok': 1, 'data': []});
    await tester
        .pumpWidget(_app(Scaffold(body: ChatInbox(api: api, remote: remote))));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 180));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'old');
    await tester.pump(const Duration(milliseconds: 401));
    await tester.enterText(find.byType(TextField), 'new');
    await tester.pump(const Duration(milliseconds: 401));
    Map<String, dynamic> result(String id, String name) => {
          'contacts': {
            'contact_result_list': [
              {'uid': id, 'screen_name': name}
            ]
          },
          'groups': {'group_member_result_list': [], 'group_result_list': []}
        };
    pending['new']!.complete(result('8', '最新结果'));
    await tester.pumpAndSettle();
    pending['old']!.complete(result('9', '过期结果'));
    await tester.pumpAndSettle();
    expect(find.text('最新结果'), findsOneWidget);
    expect(find.text('过期结果'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
