// Explicitly authorized customer-service diagnostic. Run with --no-uninstall
// and --dart-define=ALLOW_CUSTOMER_SERVICE_HISTORY_PROBE=true. Disabled in
// ordinary integration runs because even a history GET can start the bot.
// No uploads, human messages, enter-session calls, read receipts or cookie clears.
// A history GET can itself trigger a bot; that is the behavior being measured.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/message_cache.dart';
import 'package:flutterweibo/messages/webim_transport.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'inbox_identity_diagnostic_test.dart' as probe;

const _historyPath = '/webim/2/direct_messages/conversation.json';
const _publicHistoryPath = '/webim/2/direct_messages/public/conversation.json';
String _hash(Object? value) =>
    sha256.convert(utf8.encode('$value')).toString().substring(0, 12);
String _kind(String value) {
  if (value.contains('欢迎咨询微博客服')) return 'welcome';
  if ((value.contains('结束') || value.contains('关闭')) &&
      (value.contains('会话') || value.contains('回应') || value.contains('咨询'))) {
    return 'end';
  }
  return 'other';
}

DateTime? _date(Object? value) {
  if (value is num) {
    return DateTime.fromMillisecondsSinceEpoch(
        (value > 100000000000 ? value : value * 1000).toInt(),
        isUtc: true);
  }
  if (value is! String) return null;
  final iso = DateTime.tryParse(value);
  if (iso != null) return iso.toUtc();
  final m = RegExp(
          r'^\w{3} (\w{3})\s+(\d+) (\d+):(\d+):(\d+) ([+-])(\d{2})(\d{2}) (\d{4})$')
      .firstMatch(value);
  if (m == null) return null;
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec'
  ];
  final month = months.indexOf(m[1]!) + 1;
  if (month == 0) return null;
  final zone =
      (int.parse(m[7]!) * 60 + int.parse(m[8]!)) * (m[6] == '-' ? -1 : 1);
  return DateTime.utc(int.parse(m[9]!), month, int.parse(m[2]!),
          int.parse(m[3]!), int.parse(m[4]!), int.parse(m[5]!))
      .subtract(Duration(minutes: zone));
}

Future<Map<String, dynamic>> _candidate(
    WebSession desktop, WebImTransport transport, String owner, String target,
    {bool publicHistory = false}) async {
  // Keep this experimental path out of the production transport allowlist.
  // The request is fixed to the one source-confirmed candidate and target found
  // by exact official service name in the current account's own inbox.
  await transport.verifyAccount(owner);
  final generation = desktop.generation;
  final snapshot = desktop.snapshot;
  final uri = Uri.https(
      'api.weibo.com', publicHistory ? _publicHistoryPath : _historyPath, {
    'source': '209678993',
    't': '${DateTime.now().millisecondsSinceEpoch}',
    'uid': target,
    'count': '15',
    'max_id': '0',
    'convert_emoji': '1',
    'is_include_group': '0',
    'from_contacts': '1',
  });
  final cookies = await web.CookieManager.instance()
      .getCookies(url: web.WebUri(uri.toString()));
  final now = DateTime.now().millisecondsSinceEpoch;
  final scoped = cookies.where((c) {
    final domain = c.domain?.replaceFirst(RegExp(r'^\.'), '').toLowerCase();
    final path = c.path ?? '/';
    return (domain == 'weibo.com' || domain == 'api.weibo.com') &&
        (c.expiresDate == null || c.expiresDate! > now) &&
        (uri.path == path ||
            (uri.path.startsWith(path) &&
                (path.endsWith('/') ||
                    uri.path.substring(path.length).startsWith('/'))));
  }).toList();
  expect(scoped.any((c) => c.name == 'SUB' && '${c.value}'.isNotEmpty), isTrue);
  for (final c in scoped) {
    expect(RegExp(r'[\x00-\x20\x7f;]').hasMatch('${c.value}'), isFalse);
    expect(
        RegExp(r'^[!#$%&\x27*+\-.^_`|~0-9a-zA-Z]+$').hasMatch(c.name), isTrue);
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    expect(desktop.generation, generation);
    final request =
        await client.getUrl(uri).timeout(const Duration(seconds: 20));
    request.followRedirects = false;
    request.headers.set(HttpHeaders.cookieHeader,
        scoped.map((c) => '${c.name}=${c.value}').join('; '));
    request.headers.set(HttpHeaders.userAgentHeader, snapshot.userAgent);
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    request.headers
        .set(HttpHeaders.refererHeader, 'https://api.weibo.com/chat/');
    request.headers.set('X-Requested-With', 'XMLHttpRequest');
    expect(desktop.generation, generation);
    final started = DateTime.now().toUtc();
    final response = await request.close().timeout(const Duration(seconds: 20));
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 20))) {
      if (bytes.length + chunk.length > 4 * 1024 * 1024)
        throw const FormatException('Oversized response');
      bytes.addAll(chunk);
    }
    final result = <String, dynamic>{
      'requestedAt': started.toIso8601String(),
      'finishedAt': DateTime.now().toUtc().toIso8601String(),
      'http': response.statusCode,
    };
    if (response.statusCode != 200) return result;
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map) return {...result, 'map': false};
    final keys = decoded.keys.map((k) => '$k').toList()..sort();
    result['keys'] = keys;
    for (final key in ['total_number', 'following', 'toast_code']) {
      final value = decoded[key];
      if (value is num || value is bool) result[key] = value;
    }
    if (decoded['error_code'] is num)
      result['errorCode'] = decoded['error_code'];
    final messages = decoded['direct_messages'];
    if (messages is! List) return {...result, 'messagesList': false};
    result['count'] = messages.length;
    result['rows'] = [
      for (final row in messages.whereType<Map>())
        {
          'idHash': _hash(row['idstr'] ?? row['id'] ?? row['mid']),
          'kind': _kind('${row['text'] ?? ''}'),
          'createdAt': _date(row['created_at'])?.toIso8601String(),
          'mine': '${row['sender_id']}' == owner,
          'type': row['type'] is num ? row['type'] : null,
          'subType': row['sub_type'] is num ? row['sub_type'] : null,
        }
    ];
    result['rowKeys'] = messages.isNotEmpty && messages.first is Map
        ? ((messages.first as Map).keys.map((k) => '$k').toList()..sort())
        : [];
    // Do not retain notice payloads, message text, IDs, file URLs or recipients.
    result['noticeMessagesPresent'] = decoded['notice_messages'] != null;
    return result;
  } finally {
    client.close(force: true);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('isolate customer-service history GET using existing iOS login',
      (tester) async {
    web.PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    await tester.runAsync(() async {
      final mobile = WebSession(),
          desktop = WebSession(site: WeiboSite.desktop);
      WebImTransport? transport;
      ReadingStore? reading;
      try {
        await mobile.restore();
        await desktop.restore();
        final config = await probe.read(mobile, '/api/config');
        expect(config?['data']?['login'], isTrue);
        final owner = '${config!['data']['uid']}';
        final phase = const String.fromEnvironment('SERVICE_PROBE_PHASE',
            defaultValue: 'candidate');
        expect(
            const {'candidate', 'public', 'observer'}.contains(phase), isTrue);
        final api = ChatApi(
            uid: owner,
            getJson: (uri) async => (await probe.read(mobile, uri.path,
                query: uri.queryParameters))!,
            sendText: (_, __) async => throw StateError('No sends'));
        reading = ReadingStore()..owner.value = owner;
        final cache = MessageCache(reading: reading);
        final savedChats = await cache.conversations(owner, false).read();
        final candidates = <String, ChatConversation>{
          for (final c in savedChats)
            if (!c.group && c.title == '微博客服') c.id: c,
        };
        final pages = <String>{};
        var foundLive = false;
        for (var page = 1; page <= 5; page++) {
          final chats = await api.conversations(page);
          final signature =
              chats.items.map((c) => '${c.group}:${c.id}').join(',');
          debugPrint(
              'SERVICE_PROBE_DIRECTORY page=$page count=${chats.items.length} cached=${savedChats.length} owner=${_hash(owner)}');
          if (!pages.add(signature)) break;
          for (final c in chats.items) {
            if (!c.group && c.title == '微博客服') {
              candidates[c.id] = c;
              foundLive = true;
            }
          }
          if (foundLive || !chats.more) break;
        }
        final matches = candidates.values.toList();
        expect(matches.length, 1);
        final service = matches.single;
        final cached = await cache.thread(owner, service).read();
        final baseline = <String, dynamic>{
          'at': DateTime.now().toUtc().toIso8601String(),
          'cachedCount': cached.length,
          'cachedRows': [
            for (final m in cached.take(30))
              {
                'idHash': _hash(m.id),
                'kind': _kind(m.text),
                'mine': m.mine,
              }
          ],
          'inboxPreviewKind': _kind(service.preview),
          'inboxUnread': service.unread,
          'serviceFoundInLiveDirectory': foundLive,
        };
        debugPrint('SERVICE_PROBE_BASELINE ${jsonEncode(baseline)}');
        transport = WebImTransport(session: desktop, owner: () => owner);
        final file = File(
            '${(await getApplicationSupportDirectory()).path}/customer-service-history-probe-v1.json');
        var saved = <String, dynamic>{};
        if (await file.exists())
          saved = Map<String, dynamic>.from(
              jsonDecode(await file.readAsString()) as Map);
        if (phase == 'observer') {
          // Only the inbox directory is polled. No target history, WebIM
          // account verification, normal app or chat page runs in this phase.
          final observations = <dynamic>[];
          for (var index = 0; index <= 12; index++) {
            final current = (await api.conversations(1))
                .items
                .where((c) => !c.group && c.id == service.id)
                .firstOrNull;
            final observation = {
              'at': DateTime.now().toUtc().toIso8601String(),
              'stage': 'inbox-only',
              'index': index,
              'serviceInFirstPage': current != null,
              'kind': current == null ? 'not-visible' : _kind(current.preview),
              'previewHash': current == null ? null : _hash(current.preview),
              'unread': current?.unread,
            };
            observations.add(observation);
            saved['observations'] = observations;
            await file.writeAsString(jsonEncode(saved), flush: true);
            debugPrint('SERVICE_PROBE_OBSERVATION ${jsonEncode(observation)}');
            if (observation['kind'] == 'end') break;
            if (index < 12)
              await Future<void>.delayed(const Duration(minutes: 1));
          }
          expect(observations, isNotEmpty);
          return;
        }
        final result = await _candidate(desktop, transport, owner, service.id,
            publicHistory: phase == 'public');
        if (phase == 'candidate')
          saved = {'baseline': baseline, 'attempts': <dynamic>[]};
        final attempts = saved['attempts'] as List? ?? [];
        attempts.add({'phase': phase, ...result});
        saved['attempts'] = attempts;
        await file.writeAsString(jsonEncode(saved), flush: true);
        debugPrint(
            'SERVICE_PROBE_RESULT ${jsonEncode({'phase': phase, ...result})}');
        expect(result['http'], 200);
        expect(result['messagesList'] != false, true);
        expect(result['count'], isA<int>());
      } finally {
        reading?.dispose();
        transport?.dispose();
        mobile.dispose();
        desktop.dispose();
      }
    });
  },
      timeout: const Timeout(Duration(minutes: 16)),
      skip:
          !const bool.fromEnvironment('ALLOW_CUSTOMER_SERVICE_HISTORY_PROBE'));
}
