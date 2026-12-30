import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show Cookie, InAppWebViewController;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/diagnostics/diagnostic_log.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_attachment_loader.dart';
import 'package:flutterweibo/messages/chat_attachment_viewer.dart';
import 'package:flutterweibo/messages/chat_draft_store.dart';
import 'package:flutterweibo/messages/chat_file_attachment.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/messages/chat_remote_api.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/webim_transport.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/ui/app_ui.dart' show AppPillButton;

import 'web_session_test.dart' show MemoryCookieStore;

// ---------------------------------------------------------------------------
// Shared helpers
// ---------------------------------------------------------------------------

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

ChatConversation _conv(String id,
        {bool group = false, bool request = false, int unread = 2}) =>
    (
      id: id,
      group: group,
      request: request,
      title: 't$id',
      preview: 'p',
      unread: unread,
      avatar: null,
      ext: null,
    );

Widget _app(Widget child) => MaterialApp(
    locale: const Locale('zh'),
    localizationsDelegates: [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: child);

Future<void> _settle(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  expect(done(), isTrue, reason: 'condition was not reached');
}

Future<T> _awaitIo<T>(WidgetTester tester, Future<T> future) async {
  var done = false;
  T? value;
  Object? error;
  StackTrace? stack;
  unawaited(future.then((v) {
    value = v;
    done = true;
  }, onError: (Object e, StackTrace st) {
    error = e;
    stack = st;
    done = true;
  }));
  await _settle(tester, () => done);
  if (error != null) Error.throwWithStackTrace(error!, stack!);
  return value as T;
}

// ---------------------------------------------------------------------------
// WebIM transport fakes
// ---------------------------------------------------------------------------

class _WebSessionStore extends SessionCookieStore {
  @override
  Future<List<Cookie>> read(InAppWebViewController? controller) async =>
      [Cookie(name: 'SUB', value: 'desktop-only', domain: '.weibo.com')];
  @override
  Future<String> userAgent() async => 'synthetic-agent';
  @override
  Future<void> write(io.Cookie cookie) async {}
  @override
  Future<bool> clear() async => true;
}

class _WHeaders implements io.HttpHeaders {
  final values = <String, Object>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      values[name] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WResponse extends Stream<List<int>> implements io.HttpClientResponse {
  _WResponse(this.body, {this.statusCode = 200});
  final String body;
  @override
  final int statusCode;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(utf8.encode(body)).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WRequest implements io.HttpClientRequest {
  _WRequest(this.response);
  final _WResponse response;
  final body = StringBuffer();
  bool aborted = false, failWriting = false;
  @override
  int contentLength = -1;
  @override
  final _WHeaders headers = _WHeaders();
  @override
  bool followRedirects = true;
  @override
  void add(List<int> value) {}
  @override
  void write(Object? object) {
    body.write(object);
    if (failWriting) throw const io.SocketException('synthetic write failure');
  }

  @override
  void abort([Object? exception, StackTrace? stackTrace]) => aborted = true;
  @override
  Future<io.HttpClientResponse> close() async => response;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WClient implements io.HttpClient {
  final requests = <(String, Uri, _WRequest)>[];
  final queue = <_WResponse>[];
  _WResponse Function(String method, Uri uri)? route;
  void Function(String method, _WRequest request)? onOpen;
  @override
  Duration? connectionTimeout;
  Future<io.HttpClientRequest> _open(String method, Uri uri) async {
    final response = route != null ? route!(method, uri) : queue.removeAt(0);
    final request = _WRequest(response);
    requests.add((method, uri, request));
    onOpen?.call(method, request);
    return request;
  }

  @override
  Future<io.HttpClientRequest> getUrl(Uri uri) => _open('GET', uri);
  @override
  Future<io.HttpClientRequest> postUrl(Uri uri) => _open('POST', uri);
  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void _expectEverySpanFinished(DiagnosticLog log) {
  final started = <int>{}, finished = <int>{};
  for (final event in log.snapshot()) {
    final op = event['op'] as int?;
    if (op == null) continue;
    (event['outcome'] == DiagnosticOutcome.started.name ? started : finished)
        .add(op);
  }
  expect(started, isNotEmpty);
  expect(finished, containsAll(started),
      reason: 'every started http span must be finished before rethrow');
}

void main() {
  // -------------------------------------------------------------------------
  // [P1 #28] WebImTransport._request: spans + unconfirmed error fidelity
  // -------------------------------------------------------------------------
  group('WebImTransport write failures', () {
    const send = '/webim/2/direct_messages/new.json';
    const unread = '/webim/2/direct_messages/set_unread_count.json';
    late WebSession session;
    late _WClient client;
    late WebImTransport transport;
    late DiagnosticLog log;

    setUp(() {
      session = WebSession(site: WeiboSite.desktop, store: _WebSessionStore());
      client = _WClient();
      log = DiagnosticLog();
      transport = WebImTransport(
          session: session,
          owner: () => '1',
          cookiesFor: (_) async => [
                Cookie(
                    name: 'SUB',
                    value: 'api-only',
                    domain: '.weibo.com',
                    path: '/')
              ],
          client: () => client,
          diagnostics: log);
    });
    tearDown(() {
      transport.dispose();
      session.dispose();
    });
    void identity() => client.queue.add(_WResponse('{"profile":{"id":"1"}}'));

    Future<FeedException> failedSend(String body, int status) async {
      identity();
      client.queue.add(_WResponse(body, statusCode: status));
      try {
        await transport.post(send, {'uid': '9', 'text': 'x'}, '1');
      } on FeedException catch (error) {
        return error;
      }
      fail('write must fail');
    }

    test('WebIM repairs a missing scoped SUB once before verification',
        () async {
      await session.restore();
      var restores = 0;
      session.addListener(() => restores++);
      transport.dispose();
      transport = WebImTransport(
          session: session,
          owner: () => '1',
          cookiesFor: (_) async => [
                Cookie(
                    name: 'SUB', value: restores == 0 ? 'deleted' : 'api-only')
              ],
          client: () => client,
          diagnostics: log);
      identity();
      await transport.verifyAccount('1');
      expect(restores, 1);
    });

    test('WebIM stops before rereading cookies if restore changes owner',
        () async {
      await session.restore();
      var owner = '1';
      var reads = 0;
      session.addListener(() => owner = '2');
      transport.dispose();
      transport = WebImTransport(
          session: session,
          owner: () => owner,
          cookiesFor: (_) async {
            reads++;
            return [];
          },
          client: () => client,
          diagnostics: log);
      await expectLater(
          transport.verifyAccount('1'), throwsA(isA<FeedException>()));
      expect(owner, '2');
      expect(reads, 1);
    });

    test('429 stays unconfirmed but keeps rateLimited and its context',
        () async {
      final error = await failedSend('{}', 429);
      expect(error.displayMessage, Copy.deliveryCouldNotBeConfirmedRefreshThe);
      expect(error.rateLimited, isTrue);
      expect(error.kind, FeedErrorKind.rateLimited);
      await session.requests.clearAuthRateLimit();
      expect(session.requests.isRateLimited, isTrue);
      expect(error.httpStatus, 429);
      expect(error.endpoint, send);
      expect(error.source, 'webim');
      _expectEverySpanFinished(log);
      expect(
          log.snapshot().any((e) =>
              e['event'] == DiagnosticEvent.http.name &&
              e['outcome'] == DiagnosticOutcome.rateLimited.name &&
              e['http'] == 429),
          isTrue);
    });

    test('403 and 401 keep needsSession, kind, and status', () async {
      final waf = await failedSend('{}', 403);
      expect(waf.displayMessage, Copy.deliveryCouldNotBeConfirmedRefreshThe);
      expect(waf.needsSession, isTrue);
      expect(waf.rateLimited, isTrue);
      expect(waf.kind, FeedErrorKind.wafChallenge);
      expect(waf.httpStatus, 403);
      _expectEverySpanFinished(log);

      // Recreating a transport must not erase a session-level pause.
      transport.dispose();
      expect(session.requests.isRateLimited, isTrue);
      session.dispose();
      session = WebSession(site: WeiboSite.desktop, store: _WebSessionStore());
      client = _WClient();
      transport = WebImTransport(
          session: session,
          owner: () => '1',
          cookiesFor: (_) async => [
                Cookie(
                    name: 'SUB',
                    value: 'api-only',
                    domain: '.weibo.com',
                    path: '/')
              ],
          client: () => client,
          diagnostics: log);
      final expired = await failedSend('{}', 401);
      expect(expired.needsSession, isTrue);
      expect(expired.rateLimited, isFalse);
      expect(expired.kind, FeedErrorKind.sessionExpired);
      expect(expired.httpStatus, 401);
      expect(
          expired.displayMessage, Copy.deliveryCouldNotBeConfirmedRefreshThe);
      _expectEverySpanFinished(log);
    });

    test('server errors and weibo error codes keep their classification',
        () async {
      final server = await failedSend('{}', 503);
      expect(server.kind, FeedErrorKind.serverError);
      expect(server.httpStatus, 503);
      expect(server.displayMessage, Copy.deliveryCouldNotBeConfirmedRefreshThe);
      final coded = await failedSend('{"error_code":20003}', 200);
      expect(coded.weiboCode, 20003);
      expect(coded.kind, FeedErrorKind.invalidResponse);
      expect(coded.endpoint, send);
      expect(coded.displayMessage, Copy.deliveryCouldNotBeConfirmedRefreshThe);
      _expectEverySpanFinished(log);
    });

    test('parse and connection failures finish their span and stay unconfirmed',
        () async {
      final parse = await failedSend('<html>login</html>', 200);
      expect(parse.kind, FeedErrorKind.parseError);
      expect(parse.displayMessage, Copy.deliveryCouldNotBeConfirmedRefreshThe);
      expect(parse.endpoint, send);

      identity();
      client.queue.add(_WResponse('{"id":"77"}'));
      client.onOpen = (method, request) {
        if (method == 'POST') request.failWriting = true;
      };
      FeedException? network;
      try {
        await transport.post(send, {'uid': '9', 'text': 'x'}, '1');
      } on FeedException catch (error) {
        network = error;
      }
      expect(network?.kind, FeedErrorKind.network);
      expect(
          network?.displayMessage, Copy.deliveryCouldNotBeConfirmedRefreshThe);
      expect(client.requests.last.$3.aborted, isTrue);
      _expectEverySpanFinished(log);
      expect(
          log.snapshot().any((e) =>
              e['event'] == DiagnosticEvent.http.name &&
              e['outcome'] == DiagnosticOutcome.failed.name &&
              e['reason'] == DiagnosticReason.network.name),
          isTrue);
    });

    test('reads are not converted to unconfirmed', () async {
      identity();
      client.queue.add(_WResponse('{}', statusCode: 429));
      await expectLater(
          transport.get(
              '/webim/2/direct_messages/messageboxsearch.json', {}, '1'),
          throwsA(isA<FeedException>()
              .having((e) => e.displayMessage, 'message',
                  Copy.weiboRateLimitedTryAgainLater)
              .having((e) => e.rateLimited, 'rateLimited', isTrue)));
      _expectEverySpanFinished(log);
    });

    test('unread batch clearing stops after a rate limited write', () async {
      client.route = (method, uri) {
        if (uri.path == '/webim/query_primary_info.json') {
          return _WResponse('{"profile":{"id":"1"}}');
        }
        return _WResponse('{}', statusCode: 429);
      };
      final api = ChatRemoteApi(
        uid: '1',
        get: (path, args) => transport.get(path, args, '1'),
        post: (path, args) =>
            transport.post(path, args, '1', allowCachedIdentity: true),
      );
      final outcome = await api.clearUnreadConversations(
        conversations: [for (var i = 10; i < 18; i++) _conv('$i')],
      );
      expect(outcome.rateLimited, isTrue);
      expect(outcome.cleared, 0);
      final writes = client.requests.where((r) => r.$2.path == unread);
      expect(writes, hasLength(1));
    }, timeout: const Timeout(Duration(seconds: 40)));
  });

  // -------------------------------------------------------------------------
  // [P2 #21] clearUnreadConversations budget
  // -------------------------------------------------------------------------
  test('skipped request chats do not consume the maxConversations budget',
      () async {
    final writes = <(String, Map<String, String>)>[];
    final api = ChatRemoteApi(
      uid: '1',
      get: (_, __) async => throw StateError('unused'),
      post: (path, args) async {
        writes.add((path, args));
        return {'result': true};
      },
    );
    final outcome = await api.clearUnreadConversations(
      conversations: [
        _conv('30', request: true),
        _conv('31', request: true),
        _conv('10'),
        _conv('11'),
        _conv('12'),
      ],
      clearRequests: true,
      maxConversations: 2,
    );
    expect(outcome.attempted, 3, reason: 'reset + two direct chats');
    expect(writes.map((w) => w.$1), [
      '/webim/2/direct_messages/public/reset_unread_count.json',
      '/webim/2/direct_messages/set_unread_count.json',
      '/webim/2/direct_messages/set_unread_count.json',
    ]);
    expect(writes.skip(1).map((w) => w.$2['uid']), ['10', '11']);

    // Without clearRequests, a request chat is cleared individually and does
    // count against the budget.
    writes.clear();
    await api.clearUnreadConversations(
      conversations: [_conv('30', request: true), _conv('10'), _conv('11')],
      maxConversations: 2,
    );
    expect(writes.map((w) => w.$2['uid']), ['30', '10']);
  });

  // -------------------------------------------------------------------------
  // [P1 #29] Thread draft cleanup
  // -------------------------------------------------------------------------
  group('chat thread drafts', () {
    Future<io.Directory> prepare(WidgetTester tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final dir = (await tester
          .runAsync(() => io.Directory.systemTemp.createTemp('audit-chat-')))!;
      addTearDown(() => dir.delete(recursive: true));
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(paths, (_) async => dir.path);
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(paths, null));
      return dir;
    }

    Future<void> tapSend(WidgetTester tester) => _awaitIo(
          tester,
          (tester
                  .widget<IconButton>(find.byKey(const Key('chat-send')))
                  .onPressed! as Future<void> Function())(),
        );

    testWidgets('popping the route during a send still clears the sent draft',
        (tester) async {
      await prepare(tester);
      final store = _Drafts(_Storage());
      await _awaitIo(
          tester, store.save(const OriginalPostDraft(text: '这条已发送')));
      final gate = Completer<void>(), started = Completer<void>();
      final api = ChatApi(
          uid: '1',
          getJson: (_) async => {
                'ok': 1,
                'data': {'msgs': []}
              },
          sendText: (_, __) {
            started.complete();
            return gate.future;
          });
      await tester.pumpWidget(_app(ChatThread(api: api, chat: _chat, drafts: store)));
      await _settle(tester, () => store.ready.isCompleted);
      await tester.pumpAndSettle();
      final pending = (tester
          .widget<IconButton>(find.byKey(const Key('chat-send')))
          .onPressed! as Future<void> Function())();
      await _settle(tester, () => started.isCompleted);
      await tester.pumpWidget(const SizedBox());
      gate.complete();
      await _awaitIo(tester, pending);
      final saved = await _awaitIo(tester, store.load());
      expect(saved.text, isEmpty,
          reason: 'a delivered message must not return as a draft');
    });

    testWidgets('leaving after a confirmed send cannot resurrect its text',
        (tester) async {
      await prepare(tester);
      final store = _Drafts(_Storage());
      await _awaitIo(
          tester, store.save(const OriginalPostDraft(text: '已发送文本')));
      var sent = 0;
      final api = ChatApi(
          uid: '1',
          getJson: (_) async => {
                'ok': 1,
                'data': {'msgs': []}
              },
          sendText: (_, __) async => sent++);
      await tester.pumpWidget(_app(ChatThread(api: api, chat: _chat, drafts: store)));
      await _settle(tester, () => store.ready.isCompleted);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
          '已发送文本');
      await tapSend(tester);
      await tester.pumpAndSettle();
      expect(sent, 1);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)));
      final saved = await _awaitIo(tester, store.load());
      expect(saved.text, isEmpty);
    });

    testWidgets('an unchanged thread whose restore failed does not save',
        (tester) async {
      final store = _FailingRestoreDrafts(const FlutterSecureStorage());
      final api = ChatApi(
          uid: '1',
          getJson: (_) async => {
                'ok': 1,
                'data': {'msgs': []}
              },
          sendText: (_, __) async {});
      await tester
          .pumpWidget(_app(ChatThread(api: api, chat: _chat, drafts: store)));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      expect(store.saves, isEmpty,
          reason: 'saving would wipe the draft that failed to load');
    });
  });

  // -------------------------------------------------------------------------
  // [P1 #30] Inbox sync requested while loading / occluded
  // -------------------------------------------------------------------------
  group('chat inbox sync', () {
    Map<String, dynamic> page(String title) => {
          'ok': 1,
          'data': {
            'maxPage': 1,
            'data': [
              {'scheme': '/message/chat?uid=2', 'title': title}
            ]
          }
        };

    testWidgets('a sync revision during a healthy load reloads afterwards',
        (tester) async {
      final first = Completer<Map<String, dynamic>>();
      var reads = 0;
      final api = ChatApi(
          uid: '1',
          sendText: (_, __) async {},
          getJson: (_) {
            reads++;
            return reads == 1
                ? first.future
                : Future.value(page('Alice $reads'));
          });
      final revision = ValueNotifier(0);
      addTearDown(revision.dispose);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ValueListenableBuilder<int>(
                  valueListenable: revision,
                  builder: (_, value, __) =>
                      ChatInbox(api: api, syncRevision: value)))));
      await tester.pump();
      expect(reads, 1);
      revision.value = 1;
      await tester.pump();
      expect(reads, 1, reason: 'no overlapping load');
      first.complete(page('Alice 1'));
      await tester.pumpAndSettle();
      expect(reads, 2,
          reason: 'the fresh data requested mid-load must not be dropped');
      expect(find.text('Alice 2'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a sync deferred behind a covering route runs when it pops',
        (tester) async {
      final first = Completer<Map<String, dynamic>>();
      final navigator = GlobalKey<NavigatorState>();
      var reads = 0;
      final api = ChatApi(
          uid: '1',
          sendText: (_, __) async {},
          getJson: (_) {
            reads++;
            return reads == 1
                ? first.future
                : Future.value(page('Alice $reads'));
          });
      final revision = ValueNotifier(0);
      addTearDown(revision.dispose);
      await tester.pumpWidget(MaterialApp(
          navigatorKey: navigator,
          home: Scaffold(
              body: ValueListenableBuilder<int>(
                  valueListenable: revision,
                  builder: (_, value, __) =>
                      ChatInbox(api: api, syncRevision: value)))));
      await tester.pump();
      expect(reads, 1);
      unawaited(navigator.currentState!.push(MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('covered')))));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      revision.value = 1;
      await tester.pump();
      first.complete(page('Alice 1'));
      await tester.pumpAndSettle();
      expect(reads, 1, reason: 'a covered inbox does not sync');
      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(reads, 2, reason: 'the retained sync runs once visible again');
      await tester.pumpAndSettle();
      expect(reads, 2, reason: 'the retained sync runs only once');
      await tester.pumpWidget(const SizedBox());
    });
  });

  // -------------------------------------------------------------------------
  // [P1 #31] ChatAttachmentLoader sockets and cookies
  // -------------------------------------------------------------------------
  group('ChatAttachmentLoader', () {
    const url =
        'https://attachment.api.weibo.com/2/mss/msget?fid=fixture&source=fixture';
    late WebSession session;
    late ChatAttachmentLoader loader;
    var owner = '1';
    var cookies = <Cookie>[];
    final client = _LClient();

    setUp(() async {
      owner = '1';
      client.reset();
      cookies = [Cookie(name: 'SUB', value: 'private-cookie')];
      session = WebSession(site: WeiboSite.desktop, store: MemoryCookieStore());
      await session.restore();
      loader = ChatAttachmentLoader(
          session: session,
          owner: () => owner,
          getJson: (_) async => {'ok': 1, 'data': '1'},
          cookiesFor: (_) async => cookies);
    });
    tearDown(() => session.dispose());

    Future<MediaResponse> fetch() =>
        io.HttpOverrides.runZoned(() => loader.fetch(Uri.parse(url), '1'),
            createHttpClient: (_) => client);

    test('attachment retries scoped cookies once after restore', () async {
      cookies = [Cookie(name: 'SUB', value: 'DELETED')];
      var restores = 0;
      session.addListener(() {
        restores++;
        cookies = [Cookie(name: 'SUB', value: 'repaired')];
      });
      final response = await fetch();
      response.close!();
      expect(restores, 1);
      expect(client.requests.single.headers.values['cookie'], 'SUB=repaired');
    });

    test('attachment cancels if restore changes owner', () async {
      cookies = [];
      session.addListener(() => owner = '2');
      await expectLater(fetch(), throwsA(isA<MediaCacheCancelled>()));
      expect(client.requests, isEmpty);
    });

    test('aborts the request when the account changes after getUrl', () async {
      client.onOpen = (_) => owner = '2';
      await expectLater(fetch(), throwsA(isA<MediaCacheCancelled>()));
      expect(client.requests.single.aborted, isTrue);
    });

    test('aborts the request when the account changes after close()', () async {
      client.onClose = () => owner = '2';
      await expectLater(fetch(), throwsA(isA<MediaCacheCancelled>()));
      expect(client.requests.single.aborted, isTrue);
    });

    test('aborts rejected responses', () async {
      client.status = 404;
      await expectLater(fetch(), throwsA(isA<io.HttpException>()));
      expect(client.requests.single.aborted, isTrue);
    });

    test('closing an unconsumed response aborts, a consumed one does not',
        () async {
      final unread = await fetch();
      expect(client.requests.single.aborted, isFalse);
      unread.close!();
      expect(client.requests.single.aborted, isTrue);

      client.reset();
      final read = await fetch();
      expect(await read.bytes.expand((chunk) => chunk).toList(), [1, 2, 3]);
      read.close!();
      expect(client.requests.single.aborted, isFalse);
    });

    test('expired and malformed cookies are never sent', () async {
      final past = DateTime.now()
          .subtract(const Duration(hours: 1))
          .millisecondsSinceEpoch;
      final future =
          DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch;
      cookies = [
        Cookie(name: 'OLD', value: 'expired', expiresDate: past),
        Cookie(name: 'BAD;NAME', value: 'x'),
        Cookie(name: 'EVIL', value: 'a; injected=1'),
        Cookie(name: 'NEWLINE', value: 'a\r\nb'),
        Cookie(name: 'SUB', value: 'good', expiresDate: future),
        Cookie(name: 'SESSION', value: 'kept'),
      ];
      final response = await fetch();
      response.close!();
      expect(client.requests.single.headers.values['cookie'],
          'SUB=good; SESSION=kept');
    });

    test('no usable cookie means no request at all', () async {
      cookies = [
        Cookie(name: 'OLD', value: 'expired', expiresDate: 1),
        Cookie(name: 'EVIL', value: 'a;b'),
      ];
      await expectLater(fetch(), throwsA(isA<io.HttpException>()));
      expect(client.requests, isEmpty);
    });
  });

  // -------------------------------------------------------------------------
  // [P1 #32] ChatAttachmentViewer leases and reloads
  // -------------------------------------------------------------------------
  group('ChatAttachmentViewer', () {
    const fileUrl = 'https://attachment.api.weibo.com/2/mss/msget?fid=viewer';
    const attachment = ChatFileAttachment(
        url: fileUrl,
        name: 'notes.pdf',
        extension: 'pdf',
        kind: ChatAttachmentKind.file);
    late io.Directory dir;
    late ReadingStore store;
    var fetches = 0;
    var failFirst = false;

    Future<void> open(WidgetTester tester) async {
      dir = (await tester.runAsync(
          () => io.Directory.systemTemp.createTemp('audit-viewer-')))!;
      fetches = 0;
      store = ReadingStore(
          directory: () async => dir,
          attachmentFetch: (uri, uid) async {
            fetches++;
            if (failFirst && fetches == 1) {
              throw const io.HttpException('offline');
            }
            return MediaResponse(
                bytes: Stream.value([1, 2, 3, 4]),
                contentType: 'application/pdf',
                length: 4);
          })
        ..owner.value = '1';
      await _awaitIo(tester, store.initializeStorage());
      await tester.pumpWidget(ReadingScope(
          store: store,
          child: _app(const ChatAttachmentViewer(
              attachment: attachment, uid: '1', preview: false))));
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await _awaitIo(tester, store.close());
      await tester.runAsync(() async {
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      });
    }

    final exportButton = find.byIcon(Icons.save_outlined);

    testWidgets('keeps the cache file leased until it is disposed',
        (tester) async {
      failFirst = false;
      await open(tester);
      await _settle(tester, () => exportButton.evaluate().isNotEmpty);
      final file = (await _awaitIo(tester, store.media.cached('1', fileUrl)))!;
      await _awaitIo(tester, store.clearAccount('1'));
      expect(file.existsSync(), isTrue,
          reason: 'eviction must wait for the viewer to release its lease');
      await tester.pumpWidget(const SizedBox());
      await _settle(tester, () => !file.existsSync());
      await close(tester);
    });

    testWidgets('an owner change releases the lease and hides Retry',
        (tester) async {
      failFirst = false;
      await open(tester);
      await _settle(tester, () => exportButton.evaluate().isNotEmpty);
      final file = (await _awaitIo(tester, store.media.cached('1', fileUrl)))!;
      store.owner.value = '2';
      await tester.pump();
      expect(exportButton, findsNothing);
      expect(find.byType(AppPillButton), findsNothing,
          reason: 'Retry cannot work for another account');
      await _awaitIo(tester, store.clearAccount('1'));
      await _settle(tester, () => !file.existsSync());
      await close(tester);
    });

    testWidgets('Retry reloads after a failure and re-acquires the file',
        (tester) async {
      failFirst = true;
      await open(tester);
      await _settle(
          tester, () => find.byType(AppPillButton).evaluate().isNotEmpty);
      expect(exportButton, findsNothing);
      await tester.tap(find.byType(AppPillButton));
      await tester.pump();
      await _settle(tester, () => exportButton.evaluate().isNotEmpty);
      expect(fetches, 2);
      expect(find.byType(AppPillButton), findsNothing);
      await close(tester);
    });
  });

  // -------------------------------------------------------------------------
  // [P1 #33] MessagesApi._fetchComplement unavailable mobile feed
  // -------------------------------------------------------------------------
  test('an unavailable first-page mobile feed does not leave a mobile cursor',
      () async {
    final mobileCalls = <String?>[];
    final desktopCursors = <String?>[];
    final api = MessagesApi(getJson: (uri) async {
      mobileCalls.add(uri.queryParameters['page']);
      return {'ok': 1, 'data': false};
    }, getDesktopJson: (uri) async {
      if (uri.path.endsWith('/config')) return {'ok': 1, 'data': '1'};
      final cursor = uri.queryParameters['max_id'];
      desktopCursors.add(cursor);
      return {
        'ok': 1,
        'data': {
          'comments': [_desktopComment(cursor == null ? '10' : '11')],
          'next_cursor_str': cursor == null ? '9007199254740993' : 0,
        }
      };
    });
    Future<MessagePage> read(int page, [String? cursor]) =>
        api.fetch(MessageKind.reposts, page,
            cursor: cursor, mentionCategory: MentionCategory.comments);
    final first = await read(1);
    expect(first.items, hasLength(1));
    expect(first.hasMore, isTrue);
    final positions = jsonDecode(first.nextCursor!.split(':').skip(1).join(':'))
        as Map<String, dynamic>;
    expect(positions, containsPair('desktop', '9007199254740993'));
    expect(positions, isNot(contains('mobile')),
        reason: 'a missing mobile feed must not create a trailing page');
    final second = await read(2, first.nextCursor);
    expect(second.items, hasLength(1));
    expect(second.hasMore, isFalse);
    expect(second.nextCursor, isNull);
    expect(mobileCalls, isEmpty,
        reason: 'desktop is the single primary site; mobile is never read');
    expect(desktopCursors, [null, '9007199254740993']);
  });
}

Map<String, dynamic> _desktopComment(String id) => {
      'idstr': id,
      'text': '桌面评论',
      'user': {'idstr': '2', 'screen_name': '读者', 'verified': true},
      'rootidstr': '30',
      'status': {'idstr': '20', 'text': '桌面原帖正文'},
    };

// ---------------------------------------------------------------------------
// Fakes used by the thread / loader groups
// ---------------------------------------------------------------------------

class _Storage extends FlutterSecureStorage {
  _Storage();
}

class _Drafts extends ChatDraftStore {
  _Drafts(FlutterSecureStorage storage) : super(storage, '1', _chat);
  final ready = Completer<void>();
  @override
  Future<({io.File file, String name})?> loadFile() async {
    final value = await super.loadFile();
    if (!ready.isCompleted) ready.complete();
    return value;
  }
}

class _FailingRestoreDrafts extends ChatDraftStore {
  _FailingRestoreDrafts(FlutterSecureStorage storage)
      : super(storage, '1', _chat);
  final saves = <OriginalPostDraft>[];
  @override
  Future<OriginalPostDraft> load() async =>
      throw StateError('transient storage failure');
  @override
  Future<void> save(OriginalPostDraft draft) async => saves.add(draft);
}

class _LHeaders implements io.HttpHeaders {
  final values = <String, Object>{};
  @override
  io.ContentType? get contentType => io.ContentType('image', 'jpeg');
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      values[name.toLowerCase()] = value;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _LResponse extends Stream<List<int>> implements io.HttpClientResponse {
  _LResponse(this.statusCode);
  @override
  final int statusCode;
  @override
  int get contentLength => 3;
  @override
  final _LHeaders headers = _LHeaders();
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value([1, 2, 3]).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _LRequest implements io.HttpClientRequest {
  _LRequest(this.response, this.onClose);
  final _LResponse response;
  final void Function()? onClose;
  bool aborted = false;
  @override
  final _LHeaders headers = _LHeaders();
  @override
  bool followRedirects = true;
  @override
  void abort([Object? exception, StackTrace? stackTrace]) => aborted = true;
  @override
  Future<io.HttpClientResponse> close() async {
    onClose?.call();
    return response;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// One instance serves the whole file: the loader caches its first client in a
/// static field.
class _LClient implements io.HttpClient {
  final requests = <_LRequest>[];
  int status = 200;
  void Function(_LRequest request)? onOpen;
  void Function()? onClose;
  void reset() {
    requests.clear();
    status = 200;
    onOpen = null;
    onClose = null;
  }

  @override
  Duration? connectionTimeout;
  @override
  int? maxConnectionsPerHost;
  @override
  Future<io.HttpClientRequest> getUrl(Uri uri) async {
    final request = _LRequest(_LResponse(status), onClose);
    requests.add(request);
    onOpen?.call(request);
    return request;
  }

  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
