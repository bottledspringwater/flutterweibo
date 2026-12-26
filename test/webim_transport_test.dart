import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/messages/chat_remote_api.dart';
import 'package:flutterweibo/messages/webim_transport.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/settings/photo_exif_settings.dart';

class _DisposeProbe extends StatefulWidget {
  const _DisposeProbe(this.onDispose);
  final VoidCallback onDispose;

  @override
  State<_DisposeProbe> createState() => _DisposeProbeState();
}

class _DisposeProbeState extends State<_DisposeProbe> {
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }
}

class _Store extends SessionCookieStore {
  final restored = <String>[];
  @override
  Future<void> restoreCookie(Cookie cookie) async {
    restored.add(cookie.name);
  }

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

class _Headers implements io.HttpHeaders {
  final values = <String, Object>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      values[name] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Response extends Stream<List<int>> implements io.HttpClientResponse {
  _Response(this.body, {this.statusCode = 200, this.beforeBody});
  final String body;
  final void Function()? beforeBody;
  @override
  final int statusCode;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
      {Function? onError, void Function()? onDone, bool? cancelOnError}) {
    beforeBody?.call();
    return Stream.value(utf8.encode(body)).listen(onData,
        onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request implements io.HttpClientRequest {
  _Request(this.response);
  final _Response response;
  final body = StringBuffer();
  final bytes = <int>[];
  @override
  int contentLength = -1;
  @override
  void add(List<int> value) => bytes.addAll(value);
  bool aborted = false, closed = false, failWriting = false;
  @override
  final _Headers headers = _Headers();
  @override
  bool followRedirects = true;
  @override
  void write(Object? object) {
    body.write(object);
    if (failWriting) throw const io.SocketException('synthetic write failure');
  }

  @override
  void abort([Object? exception, StackTrace? stackTrace]) => aborted = true;
  @override
  Future<io.HttpClientResponse> close() async {
    closed = true;
    return response;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client implements io.HttpClient {
  final requests = <(String, Uri, _Request)>[];
  final responses = <_Response>[];
  Future<void> Function(String method, Uri uri)? connecting;
  @override
  Duration? connectionTimeout;
  Future<io.HttpClientRequest> _open(String method, Uri uri) async {
    final request = _Request(responses.removeAt(0));
    requests.add((method, uri, request));
    await connecting?.call(method, uri);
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

void main() {
  const search = '/webim/2/direct_messages/messageboxsearch.json';
  const send = '/webim/2/direct_messages/new.json';
  late _Store store;
  late WebSession session;
  late _Client client;
  late WebImTransport transport;
  var owner = '1', apiCookie = 'api-only';
  setUp(() {
    owner = '1';
    apiCookie = 'api-only';
    session = WebSession(site: WeiboSite.desktop, store: store = _Store());
    client = _Client();
    transport = WebImTransport(
        session: session,
        owner: () => owner,
        cookiesFor: (uri) async {
          expect(uri.scheme, 'https');
          expect(uri.host, 'api.weibo.com');
          return [
            Cookie(
                name: 'SUB', value: apiCookie, domain: '.weibo.com', path: '/')
          ];
        },
        client: () => client);
  });
  tearDown(() {
    transport.dispose();
    session.dispose();
  });
  void identity([String uid = '1']) =>
      client.responses.add(_Response('{"profile":{"id":"$uid"}}'));
  for (final (body, auth) in [
    ('{"error_code":21332}', true),
    ('{}', false),
    ('<html>challenge</html>', false),
  ]) {
    test('WebIM write 403 classifies $body before pausing', () async {
      var rejected = 0;
      session.onAuthenticationRejected = () => rejected++;
      identity();
      client.responses.add(_Response(body, statusCode: 403));
      final kind =
          auth ? FeedErrorKind.sessionExpired : FeedErrorKind.wafChallenge;
      await expectLater(
          transport.post(send, {'uid': '9', 'text': 'x'}, '1'),
          throwsA(isA<FeedException>()
              .having((e) => e.displayMessage, 'message',
                  Copy.deliveryCouldNotBeConfirmedRefreshThe)
              .having((e) => e.httpStatus, 'status', 403)
              .having((e) => e.needsSession, 'needsSession', true)
              .having((e) => e.weiboCode, 'code', auth ? 21332 : null)
              .having((e) => e.rateLimited, 'limited', !auth)
              .having((e) => e.kind, 'kind', kind)));
      expect(rejected, auth ? 1 : 0);
      expect(session.requests.isRateLimited, !auth);
    });
  }
  for (final status in [400, 404, 408, 410, 412, 413, 422]) {
    test('WebIM $status keeps the login intact', () async {
      var rejected = 0;
      session.onAuthenticationRejected = () => rejected++;
      client.responses.add(_Response('', statusCode: status));
      await expectLater(
          transport.verifyAccount('1'),
          throwsA(isA<FeedException>()
              .having((e) => e.kind, 'kind', FeedErrorKind.invalidResponse)
              .having((e) => e.needsSession, 'auth', false)
              .having((e) => e.httpStatus, 'status', status)));
      expect(rejected, 0);
      expect(session.requests.isRateLimited, isFalse);
    });
  }
  for (final status in [401, 403, 302, 200]) {
    test('WebIM GET rejects expired auth without a pause ($status)', () async {
      var rejected = 0;
      session.onAuthenticationRejected = () => rejected++;
      client.responses.add(_Response(
          status == 200 ? '{"error_code":21332}' : '',
          statusCode: status));
      await expectLater(
          transport.verifyAccount('1'),
          throwsA(isA<FeedException>()
              .having((e) => e.needsSession, 'needsSession', true)
              .having(
                  (e) => e.effectiveKind, 'kind', FeedErrorKind.sessionExpired)
              .having((e) => e.rateLimited, 'limited', false)));
      expect(rejected, 1);
      expect(session.requests.isRateLimited, isFalse);
    });
  }
  test('missing API SUB reasserts desktop cookies before rejection', () async {
    apiCookie = '';
    var rejected = false;
    session.onAuthenticationRejected = () => rejected = true;
    await expectLater(
        transport.verifyAccount('1'),
        throwsA(
            isA<FeedException>().having((e) => e.needsSession, 'auth', true)));
    expect(store.restored, contains('SUB'));
    expect(rejected, isTrue);
    expect(client.requests, isEmpty);
  });

  test('overlapping WebIM reads ignore distinct cache busters', () async {
    identity();
    client.responses.add(_Response('{"direct_messages":[]}'));
    final started = Completer<void>(), release = Completer<void>();
    const path = '/webim/2/direct_messages/conversation.json';
    client.connecting = (_, uri) async {
      if (uri.path == path) {
        started.complete();
        await release.future;
      }
    };
    final first = transport.get(path, {'uid': '2'}, '1');
    await started.future;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final second = transport.get(path, {'uid': '2'}, '1');
    await Future<void>.delayed(Duration.zero);
    release.complete();
    expect(await first, await second);
    expect(client.requests, hasLength(2));
  });
  test('allows WebIM direct conversation reads', () async {
    const path = '/webim/2/direct_messages/conversation.json';
    identity();
    client.responses.add(_Response('{"direct_messages":[]}'));
    expect(
        await transport.get(path, {'uid': '2'}, '1'), {'direct_messages': []});
    expect(client.requests.last.$1, 'GET');
    expect(client.requests.last.$2.path, path);
  });
  test('rejects unlisted paths and alternate hosts before reading credentials',
      () async {
    for (final path in [
      'https://evil.test$search',
      '//api.weibo.com$search',
      '$search?x=1',
      '/webim/groupchat/../query.json',
      '/webim/unknown.json'
    ]) {
      await expectLater(
          transport.get(path, {}, '1'), throwsA(isA<FeedException>()));
    }
    await expectLater(
        transport.post(search, {}, '1'), throwsA(isA<FeedException>()));
    expect(client.requests, isEmpty);
  });
  test('allowlists only the exact message action write paths', () async {
    const paths = {
      '/webim/2/direct_messages/recall.json',
      '/webim/2/direct_messages/destroy.json',
      '/webim/groupchat/recall.json',
      '/webim/groupchat/delete_message.json',
      '/webim/groupchat/attitude.json',
    };
    for (final path in paths) {
      await expectLater(transport.post('$path?extra=1', {}, '1'),
          throwsA(isA<FeedException>()));
      identity();
      client.responses.add(_Response('{"result":true}'));
      final response = await transport.post(path, {'mid': '500'}, '1');
      expect(response['result'], true);
      final (method, uri, request) = client.requests.last;
      expect(method, 'POST');
      expect(uri.path, path);
      expect(Uri.splitQueryString(request.body.toString())['mid'], '500');
    }
    expect(client.requests, hasLength(2 * paths.length));
  });

  test('message action rejections retain the response for typed failures',
      () async {
    final api = ChatRemoteApi(
      uid: '1',
      get: (path, args) => transport.get(path, args, '1'),
      post: (path, args) => transport.post(path, args, '1'),
    );
    identity();
    client.responses
        .add(_Response('{"error_code":100,"error_msg":"只能撤回三分钟之内的消息"}'));
    await expectLater(
      api.recallMessage(group: false, chatId: '2', messageId: '501'),
      throwsA(isA<ChatRemoteException>().having(
          (error) => error.messageKey, 'messageKey', Copy.chatRecallExpired)),
    );
    identity();
    client.responses.add(_Response('{"result":false}'));
    await expectLater(
      api.setGroupMessageAttitude(
          gid: '90', mid: '501', attitude: '赞', remove: false),
      throwsA(isA<ChatRemoteException>().having(
          (error) => error.messageKey, 'messageKey', Copy.chatReactFailed)),
    );
  });

  test('requires API profile identity and sends only exact API cookies',
      () async {
    identity();
    client.responses.add(_Response('{"contacts":{"contact_result_list":[]}}'));
    await transport.get(search, {'q': 'a & b'}, '1');
    expect(client.requests, hasLength(2));
    expect(client.requests.first.$2.path, '/webim/query_primary_info.json');
    for (final item in client.requests) {
      final headers = item.$3.headers.values;
      expect(
          headers[io.HttpHeaders.refererHeader], 'https://api.weibo.com/chat/');
      expect(headers['Sec-Fetch-Site'], 'same-origin');
      expect(headers.containsKey('Origin'), isFalse);
      expect(item.$2.queryParameters['source'], '209678993');
      expect(item.$3.followRedirects, isFalse);
      expect(
          item.$3.headers.values[io.HttpHeaders.cookieHeader], 'SUB=api-only');
    }
  });
  test('profile mismatch prevents the requested read or write', () async {
    identity('2');
    await expectLater(transport.post(send, {'uid': '9', 'text': 'hello'}, '1'),
        throwsA(isA<FeedException>()));
    expect(client.requests, hasLength(1));
  });
  test('changed native jar after identity prevents subsequent request',
      () async {
    client.responses.add(_Response('{"profile":{"id":"1"}}',
        beforeBody: () => apiCookie = 'replaced'));
    await expectLater(
        transport.get(search, {}, '1'), throwsA(isA<FeedException>()));
    expect(client.requests, hasLength(1));
  });
  test('owner change during connection aborts POST before credentials or body',
      () async {
    identity();
    client.responses.add(_Response('{"id":"77"}'));
    client.connecting = (method, uri) async {
      if (method == 'POST') owner = '2';
    };
    await expectLater(
        transport.post(send, {'uid': '9', 'text': 'private'}, '1'),
        throwsA(isA<FeedException>()));
    final request = client.requests.last.$3;
    expect(request.aborted, isTrue);
    expect(request.closed, isFalse);
    expect(request.body.isEmpty, isTrue);
    expect(request.headers.values, isEmpty);
  });
  test('generation change while body arrives discards a read', () async {
    identity();
    client.responses.add(_Response('{"contacts":{}}'));
    // A web flow increments generation even before its asynchronous restore ends.
    client.responses.last = _Response('{"contacts":{}}', beforeBody: () {
      unawaited(session.beginWebFlow());
    });
    await expectLater(
        transport.get(search, {}, '1'), throwsA(isA<FeedException>()));
  });
  test('redirect and HTML identity responses never advance to operation',
      () async {
    for (final response in [
      _Response('', statusCode: 302),
      _Response('<html>login</html>')
    ]) {
      client.responses.add(response);
      await expectLater(
          transport.get(search, {}, '1'), throwsA(isA<FeedException>()));
    }
    expect(client.requests, hasLength(2));
  });
  test('POST form encodes fields and requires an explicit acknowledgment',
      () async {
    identity();
    client.responses.add(_Response('{"id":"77"}'));
    await transport.post(send, {'uid': '9', 'text': 'a & b=中'}, '1');
    final headers = client.requests.last.$3.headers.values;
    expect(
        headers[io.HttpHeaders.refererHeader], 'https://api.weibo.com/chat/');
    expect(headers['Sec-Fetch-Site'], 'same-origin');
    expect(headers['Origin'], 'https://api.weibo.com');
    final form = Uri.splitQueryString(client.requests.last.$3.body.toString());
    expect(form, {'uid': '9', 'text': 'a & b=中', 'source': '209678993'});
    for (final body in ['{}', '{"unexpected":"value"}', '<html>login</html>']) {
      identity();
      client.responses.add(_Response(body));
      await expectLater(
          transport.post(send, {'uid': '9', 'text': 'x'}, '1'),
          throwsA(isA<FeedException>().having((e) => e.displayMessage,
              'unconfirmed', Copy.deliveryCouldNotBeConfirmedRefreshThe)));
    }
    expect(client.requests.where((r) => r.$1 == 'POST'), hasLength(4));
  });
  test(
      'missing exact API cookie rejects without falling back to desktop header',
      () async {
    apiCookie = '';
    await expectLater(
        transport.get(search, {}, '1'), throwsA(isA<FeedException>()));
    expect(client.requests, isEmpty);
  });
  test('private upload uses verified init and plupload multipart slices',
      () async {
    final dir = await io.Directory.systemTemp.createTemp('webim-file-');
    addTearDown(() => dir.delete(recursive: true));
    final file = await io.File('${dir.path}/private.txt')
        .writeAsBytes(List.filled(1500, 65));
    identity();
    client.responses.addAll([
      _Response('{"fileToken":"private-token","length":1}'),
      _Response('{}'),
      _Response('{"fid":"private-fid"}')
    ]);
    expect(await transport.uploadFile(file, '1', target: '9', group: false),
        'private-fid');
    expect(client.requests, hasLength(4));
    final init = Uri.splitQueryString(client.requests[1].$3.body.toString());
    expect(init['name'], 'private.txt');
    expect(init['length'], '1500');
    expect(init['type'], 'dm_attachment_default');
    expect(
        jsonDecode(init['extprops']!), {'uploadType': 1, 'recipientId': '9'});
    for (var i = 0; i < 2; i++) {
      final request = client.requests[i + 2].$3;
      expect(client.requests[i + 2].$2.queryParameters,
          {'source': '209678993', 'is_chunk': '1'});
      final multipart = latin1.decode(request.bytes);
      expect(multipart, contains('name="file"; filename="private.txt"'));
      expect(multipart, contains('name="filetoken"\r\n\r\nprivate-token'));
      expect(multipart, contains('name="chunk"\r\n\r\n$i'));
      expect(multipart, contains('name="chunks"\r\n\r\n2'));
      expect(multipart, contains('name="startloc"\r\n\r\n${i * 1024}'));
      expect(request.contentLength, request.bytes.length);
    }
  });
  test('zero byte and oversized files never create a remote upload', () async {
    final dir = await io.Directory.systemTemp.createTemp('webim-file-');
    addTearDown(() => dir.delete(recursive: true));
    final file = await io.File('${dir.path}/empty').writeAsBytes([]);
    await expectLater(
        transport.uploadFile(file, '1', target: '9', group: false),
        throwsA(isA<FeedException>()));
    final handle = await file.open(mode: io.FileMode.write);
    await handle.truncate(104857601);
    await handle.close();
    await expectLater(
        transport.uploadFile(file, '1', target: '9', group: false),
        throwsA(isA<FeedException>()));
    expect(client.requests, isEmpty);
  });
  test('upload requires fid from final response and never retries', () async {
    final dir = await io.Directory.systemTemp.createTemp('webim-file-');
    addTearDown(() => dir.delete(recursive: true));
    final file =
        await io.File('${dir.path}/private.txt').writeAsString('private');
    identity();
    client.responses
        .addAll([_Response('{"fileToken":"t","length":256}'), _Response('{}')]);
    await expectLater(transport.uploadFile(file, '1', target: '9', group: true),
        throwsA(isA<FeedException>()));
    expect(client.requests, hasLength(3));
    expect(
        jsonDecode(Uri.splitQueryString(
            client.requests[1].$3.body.toString())['extprops']!)['uploadType'],
        3);
    final multipart = latin1.decode(client.requests.last.$3.bytes);
    expect(multipart, contains('name="chunk"\r\n\r\n0'));
    expect(multipart, contains('name="chunks"\r\n\r\n1'));
  });
  test('changed jar after a submitted write reports uncertain delivery',
      () async {
    identity();
    client.responses
        .add(_Response('{"id":"77"}', beforeBody: () => apiCookie = 'changed'));
    await expectLater(
        transport.post(send, {'uid': '9', 'text': 'x'}, '1'),
        throwsA(isA<FeedException>().having((e) => e.displayMessage,
            'unconfirmed', Copy.deliveryCouldNotBeConfirmedRefreshThe)));
    expect(client.requests.where((r) => r.$1 == 'POST'), hasLength(1));
  });
  test('negative response flags override an otherwise plausible message id',
      () async {
    for (final body in ['{"id":"77","ok":0}', '{"id":"77","result":false}']) {
      identity();
      client.responses.add(_Response(body));
      await expectLater(transport.post(send, {'uid': '9', 'text': 'x'}, '1'),
          throwsA(isA<FeedException>()));
    }
  });
  test('jar change during private upload connection aborts the chunk',
      () async {
    final dir = await io.Directory.systemTemp.createTemp('webim-file-');
    addTearDown(() => dir.delete(recursive: true));
    final file =
        await io.File('${dir.path}/private.txt').writeAsString('private');
    identity();
    client.responses.addAll([
      _Response('{"fileToken":"t","length":256}'),
      _Response('{"fid":"f"}')
    ]);
    client.connecting = (method, uri) async {
      if (uri.path.endsWith('uploadx.json')) apiCookie = 'changed';
    };
    await expectLater(
        transport.uploadFile(file, '1', target: '9', group: false),
        throwsA(isA<FeedException>()));
    final chunk = client.requests.last.$3;
    expect(chunk.aborted, isTrue);
    expect(chunk.closed, isFalse);
    expect(chunk.bytes, isEmpty);
  });
  test('foreign-domain native cookies cannot authorize the API', () async {
    transport.dispose();
    transport = WebImTransport(
        session: session,
        owner: () => owner,
        client: () => client,
        cookiesFor: (uri) async =>
            [Cookie(name: 'SUB', value: 'foreign', domain: '.evil.test')]);
    await expectLater(
        transport.get(search, {}, '1'), throwsA(isA<FeedException>()));
    expect(client.requests, isEmpty);
  });
  test('a body write failure is unconfirmed because bytes may already be sent',
      () async {
    identity();
    client.responses.add(_Response('{"id":"77"}'));
    client.connecting = (method, uri) async {
      if (method == 'POST') client.requests.last.$3.failWriting = true;
    };
    await expectLater(
        transport.post(send, {'uid': '9', 'text': 'x'}, '1'),
        throwsA(isA<FeedException>().having((e) => e.displayMessage,
            'unconfirmed', Copy.deliveryCouldNotBeConfirmedRefreshThe)));
    expect(client.requests.last.$3.closed, isFalse);
  });

  test(
      'source confirmed group creation and pending invitations require typed acknowledgments',
      () async {
    identity();
    client.responses.add(_Response('{"friends":[]}'));
    await transport.get('/webim/query_bilateral_friends.json', {}, '1');
    identity();
    client.responses.add(_Response('{"id":"888"}'));
    await transport.post(
        '/webim/groupchat/create.json', {'name': 'group', 'uids': '9,10'}, '1');
    for (final pending in ['["9",10]', '"9,10"']) {
      identity();
      client.responses.add(_Response('{"need_validate_invite_uids":$pending}'));
      await transport.post(
          '/webim/groupchat/join.json', {'id': '888', 'uids': '9,10'}, '1');
    }
    identity();
    client.responses.add(_Response('{"need_validate_invite_uids":{"9":true}}'));
    await expectLater(
        transport.post(
            '/webim/groupchat/join.json', {'id': '888', 'uids': '9'}, '1'),
        throwsA(isA<FeedException>()));
  });

  test('private download identity verification requires the API profile owner',
      () async {
    identity();
    await transport.verifyAccount('1');
    identity('2');
    await expectLater(
        transport.verifyAccount('1'), throwsA(isA<FeedException>()));
    expect(client.requests, hasLength(2));
    expect(
        client.requests
            .every((r) => r.$2.path == '/webim/query_primary_info.json'),
        isTrue);
  });
  test(
      'native API jar read failure preserves login and gives a recoverable error',
      () async {
    transport.dispose();
    transport = WebImTransport(
        session: session,
        owner: () => owner,
        client: () => client,
        cookiesFor: (uri) async =>
            throw StateError('synthetic native failure'));
    await expectLater(
        transport.get(search, {}, '1'), throwsA(isA<FeedException>()));
    expect(session.hasCookies, isTrue);
    expect(client.requests, isEmpty);
  });

  test(
      'unread-clearing paths accept cached identity only when explicitly requested and accept official acknowledgments',
      () async {
    identity();
    client.responses.addAll([
      _Response('{"result":true}'),
      _Response('{"ok":1}'),
      _Response('{"code":0}'),
      _Response('{"data":{}}'),
      _Response('{"result":1}'),
    ]);
    await transport.post(
      '/webim/2/direct_messages/set_unread_count.json',
      {'is_include_group': '0', 'type': '2', 'uid': '2'},
      '1',
      allowCachedIdentity: true,
    );
    await transport.post(
      '/webim/2/direct_messages/public/set_unread_count.json',
      {'is_include_group': '0', 'type': '2', 'uid': '3'},
      '1',
      allowCachedIdentity: true,
    );
    await transport.post(
      '/webim/2/direct_messages/public/reset_unread_count.json',
      const {},
      '1',
      allowCachedIdentity: true,
    );
    await transport.post(
      '/webim/groupchat/clear_unread.json',
      {'id': '90', 'is_clear_significant': '1'},
      '1',
      allowCachedIdentity: true,
    );
    await transport.post(
      '/webim/groupchat/clear_sys_unread.json',
      const {},
      '1',
      allowCachedIdentity: true,
    );
    // Only 1 /webim/query_primary_info.json call across all 5 unread writes.
    expect(
      client.requests
          .where((r) => r.$2.path == '/webim/query_primary_info.json'),
      hasLength(1),
    );

    // Non-unread writes like new.json must still verify identity freshly even if allowCachedIdentity is true.
    identity();
    client.responses.add(_Response('{"id":"555"}'));
    await transport.post(
      send,
      {'uid': '2', 'text': 'hi'},
      '1',
      allowCachedIdentity: true,
    );
    expect(
      client.requests
          .where((r) => r.$2.path == '/webim/query_primary_info.json'),
      hasLength(2),
    );

    // Explicit error JSON on an unread path is rejected.
    client.responses.add(_Response('{"error":"denied"}'));
    await expectLater(
      transport.post(
        '/webim/groupchat/clear_sys_unread.json',
        const {},
        '1',
        allowCachedIdentity: true,
      ),
      throwsA(isA<FeedException>()),
    );
  });

  test(
      'uploadFile strips EXIF and Motion Photo trailers across chunks when PhotoExifSettings is enabled',
      () async {
    PhotoExifSettings.resetForTest(enabled: true);
    addTearDown(() => PhotoExifSettings.resetForTest());

    final dir = await io.Directory.systemTemp.createTemp('webim-exif-');
    addTearDown(() => dir.delete(recursive: true));

    final app1Gps = [
      0xFF,
      0xE1,
      0,
      20,
      ...ascii.encode('Exif\x00\x00GPS_SECRET!!'),
    ];
    final payload = List.filled(1400, 0x33);
    final rawJpeg = Uint8List.fromList([
      0xFF,
      0xD8,
      ...app1Gps,
      0xFF,
      0xDA,
      0x00,
      0x08,
      1,
      1,
      0,
      0,
      0,
      0,
      ...payload,
      0xFF,
      0xD9,
      0,
      0,
      0,
      16,
      ...ascii.encode('ftypmp42'),
      0,
      0,
      0,
      0,
    ]);
    final expectedStripped = Uint8List.fromList([
      0xFF,
      0xD8,
      0xFF,
      0xDA,
      0x00,
      0x08,
      1,
      1,
      0,
      0,
      0,
      0,
      ...payload,
      0xFF,
      0xD9,
    ]);

    // Also test detection via magic bytes when extension is .bin.
    final jpegFile =
        await io.File('${dir.path}/photo.bin').writeAsBytes(rawJpeg);
    identity();
    client.responses.addAll([
      _Response('{"fileToken":"exif-token","length":1}'),
      _Response('{}'),
      _Response('{"fid":"exif-fid"}'),
    ]);

    expect(
      await transport.uploadFile(jpegFile, '1',
          target: '9', group: false, displayName: 'photo.bin'),
      'exif-fid',
    );
    final init = Uri.splitQueryString(client.requests[1].$3.body.toString());
    expect(init['length'], '${expectedStripped.length}');
    final chunk0 = latin1.decode(client.requests[2].$3.bytes);
    final chunk1 = latin1.decode(client.requests[3].$3.bytes);
    expect(chunk0, contains('name="chunks"\r\n\r\n2'));
    expect(chunk0, isNot(contains('GPS_SECRET')));
    expect(chunk1, isNot(contains('ftyp')));
    expect('$chunk0$chunk1',
        contains(latin1.decode(expectedStripped.sublist(0, 1024))));
    expect('$chunk0$chunk1',
        contains(latin1.decode(expectedStripped.sublist(1024))));
  });

  test(
      'uploadFile fails closed on unsupported or malformed images when PhotoExifSettings is enabled while leaving text files untouched',
      () async {
    PhotoExifSettings.resetForTest(enabled: true);
    addTearDown(() => PhotoExifSettings.resetForTest());

    final dir = await io.Directory.systemTemp.createTemp('webim-fail-closed-');
    addTearDown(() => dir.delete(recursive: true));

    final heicByMagic = await io.File('${dir.path}/shot.dat').writeAsBytes([
      0,
      0,
      0,
      20,
      ...ascii.encode('ftypheic'),
      0,
      0,
      0,
      0,
      ...ascii.encode('mif1'),
    ]);
    final tiffByMagic = await io.File('${dir.path}/scan.bin')
        .writeAsBytes([0x49, 0x49, 0x2A, 0x00, 8, 0, 0, 0]);
    final badJpgByExt = await io.File('${dir.path}/corrupt.jpg')
        .writeAsBytes([0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x20]);

    for (final file in [heicByMagic, tiffByMagic, badJpgByExt]) {
      await expectLater(
        transport.uploadFile(file, '1', target: '9', group: false),
        throwsA(isA<FeedException>()),
      );
    }
    expect(client.requests, isEmpty);

    // Non-image files (including text starting with "BM") stream untouched.
    final textFile = await io.File('${dir.path}/notes.txt')
        .writeAsString('BMO statement line 1');
    identity();
    client.responses.addAll([
      _Response('{"fileToken":"txt-token","length":256}'),
      _Response('{"fid":"txt-fid"}'),
    ]);
    expect(
      await transport.uploadFile(textFile, '1', target: '9', group: false),
      'txt-fid',
    );
    final init = Uri.splitQueryString(client.requests[1].$3.body.toString());
    expect(init['length'], '${await textFile.length()}');
    expect(
      latin1.decode(client.requests[2].$3.bytes),
      contains('BMO statement line 1'),
    );
  });

  group('WebImTransport.readCookiesWithRetry', () {
    testWidgets('disposes a native transport during widget teardown',
        (tester) async {
      await tester.pumpWidget(_DisposeProbe(() {
        WebImTransport(session: session, owner: () => owner).dispose();
      }));
    });

    testWidgets('reads cookies in the next FakeAsync zone', (tester) async {
      final cookies = await WebImTransport.readCookiesWithRetry(
        () async => [Cookie(name: 'SUB', value: 'ok')],
      );
      expect(cookies.single.value, 'ok');
    });

    test('awaits preparation and timeout recovery before retrying', () async {
      final events = <String>[];
      var reads = 0;
      final cookies = await WebImTransport.readCookiesWithRetry(
        () async {
          events.add('read');
          if (++reads == 1) return Completer<List<Cookie>>().future;
          return [Cookie(name: 'SUB', value: 'fresh')];
        },
        attemptTimeout: const Duration(milliseconds: 20),
        maxAttempts: 2,
        beforeAttempt: () async {
          await Future<void>.value();
          events.add('prepare');
        },
        onTimeout: () async {
          await Future<void>.value();
          events.add('recover');
        },
      );
      expect(events, ['prepare', 'read', 'recover', 'prepare', 'read']);
      expect(cookies.single.value, 'fresh');
    });

    test('skips recovery after the final timeout', () async {
      var recoveries = 0;
      await expectLater(
        WebImTransport.readCookiesWithRetry(
          () => Completer<List<Cookie>>().future,
          attemptTimeout: const Duration(milliseconds: 15),
          maxAttempts: 2,
          onTimeout: () async {
            recoveries++;
          },
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(recoveries, 1);
    });

    test('hook failures do not prevent reading or retrying', () async {
      var reads = 0;
      final cookies = await WebImTransport.readCookiesWithRetry(
        () async {
          if (++reads == 1) throw TimeoutException('read');
          return [Cookie(name: 'SUB', value: 'fresh')];
        },
        maxAttempts: 2,
        beforeAttempt: () => throw StateError('prepare'),
        onTimeout: () async => throw StateError('recover'),
      );
      expect(reads, 2);
      expect(cookies.single.value, 'fresh');
    });

    test('default transport can be disposed twice without plugins', () async {
      final native = WebImTransport(session: session, owner: () => owner);
      native.dispose();
      native.dispose();
      await WebImTransport.readCookiesWithRetry(() async => <Cookie>[]);
    });

    test('retries after a timed-out native cookie read and succeeds', () async {
      var calls = 0;
      final cookies = await WebImTransport.readCookiesWithRetry(
        () async {
          calls++;
          if (calls == 1) {
            return Completer<List<Cookie>>().future;
          }
          return [Cookie(name: 'SUB', value: 'ok', domain: '.weibo.com')];
        },
        attemptTimeout: const Duration(milliseconds: 20),
        maxAttempts: 3,
      );
      expect(calls, 2);
      expect(cookies.single.value, 'ok');
    });

    test('serializes concurrent cookie reads without overlap', () async {
      var inFlight = 0, maxInFlight = 0;
      Future<List<Cookie>> read(String val) => WebImTransport.readCookiesWithRetry(
            () async {
              inFlight++;
              if (inFlight > maxInFlight) maxInFlight = inFlight;
              await Future<void>.delayed(const Duration(milliseconds: 10));
              inFlight--;
              return [Cookie(name: 'SUB', value: val, domain: '.weibo.com')];
            },
          );
      final results = await Future.wait([read('a'), read('b'), read('c')]);
      expect(maxInFlight, 1);
      expect(results.map((list) => list.single.value), ['a', 'b', 'c']);
    });

    test('fails closed with TimeoutException when all attempts hang', () async {
      var calls = 0;
      await expectLater(
        WebImTransport.readCookiesWithRetry(
          () {
            calls++;
            return Completer<List<Cookie>>().future;
          },
          attemptTimeout: const Duration(milliseconds: 15),
          maxAttempts: 2,
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(calls, 2);
    });

    test('enforces totalBudget across queued retries without exceeding caller budget',
        () async {
      var calls = 0;
      await expectLater(
        WebImTransport.readCookiesWithRetry(
          () {
            calls++;
            return Completer<List<Cookie>>().future;
          },
          attemptTimeout: const Duration(milliseconds: 40),
          maxAttempts: 5,
          totalBudget: const Duration(milliseconds: 65),
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(calls, lessThanOrEqualTo(2));
    });
  });
}
