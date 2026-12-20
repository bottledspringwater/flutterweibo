import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/diagnostics/diagnostic_log.dart';
import 'package:flutterweibo/messages/messages_api.dart';

void main() {
  test(
      'background records merge once with privacy filtering and chronological order',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('background-report-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/background.json');
    final now = DateTime.now();
    await file.writeAsString(jsonEncode([
      {
        'atMs': now.millisecondsSinceEpoch - 1000,
        'event': 'notificationCheck',
        'outcome': 'succeeded',
        'target': 'background',
        'cookie': 'secret',
        'body': 'private'
      }
    ]));
    final log = DiagnosticLog(now: () => now);
    log.record(DiagnosticEvent.startup, DiagnosticOutcome.started);
    await log.importFile(file);
    await log.importFile(file);
    expect(log.snapshot(), hasLength(2));
    expect(log.snapshot().first['event'], 'notificationCheck');
    expect(jsonEncode(log.snapshot()), isNot(contains('secret')));
    await log.flush();
  });

  test('restores only allowed fields and bounds retained events', () async {
    final directory = await Directory.systemTemp.createTemp('weibo-report-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/events.json');
    final now = DateTime.utc(2026, 11, 12, 12);
    await file.writeAsString(jsonEncode([
      {
        'atMs': now.subtract(const Duration(days: 2)).millisecondsSinceEpoch,
        'event': 'startup',
        'outcome': 'started',
      },
      {
        'atMs': now.millisecondsSinceEpoch,
        'event': 'http',
        'outcome': 'succeeded',
        'http': 200,
        'target': 'user-input-must-not-survive',
        'url': 'https://example.invalid/?token=secret',
        'body': 'private response',
      },
    ]));

    final log = DiagnosticLog(capacity: 2, now: () => now);
    await log.attach(file);
    expect(log.snapshot().single, containsPair('http', 200));
    expect(log.snapshot().single, isNot(contains('target')));
    expect(log.snapshot().single, isNot(contains('url')));
    log.record(DiagnosticEvent.feed, DiagnosticOutcome.empty,
        target: DiagnosticTarget.hot, count: 0);
    log.record(DiagnosticEvent.messages, DiagnosticOutcome.needsSession,
        target: DiagnosticTarget.receivedComments,
        source: DiagnosticSource.desktop);
    await log.flush();

    final restored = DiagnosticLog(capacity: 2, now: () => now);
    await restored.attach(file);
    expect(restored.snapshot().map((event) => event['event']),
        ['feed', 'messages']);
    expect(restored.snapshot().first, containsPair('count', 0));
    expect(restored.snapshot().last, containsPair('source', 'desktop'));
    final contents = await file.readAsString();
    expect(contents, isNot(contains('secret')));
    expect(contents, isNot(contains('private response')));
  });

  test('records an unusable inbox source separately from the displayed result',
      () async {
    final log = DiagnosticLog();
    final api = MessagesApi(
      diagnostics: log,
      expectedUid: () => '123456789',
      getDesktopJson: (uri) async => uri.path == '/ajax/statuses/config'
          ? {'ok': 1, 'data': '123456789'}
          : {'ok': 1, 'data': false},
      getJson: (_) async => {
        'ok': 1,
        'data': {
          'maxPage': 1,
          'data': [
            {
              'id': '987654321',
              'text': 'private message',
              'user': {'id': '555', 'screen_name': 'private name'},
            },
          ],
        },
      },
    );

    final page = await api.fetch(MessageKind.comments, 1);
    expect(page.items, hasLength(1));
    final events = log.snapshot();
    expect(
        events,
        contains(allOf(
          containsPair('event', 'messageSource'),
          containsPair('source', 'desktop'),
          containsPair('outcome', 'invalidResponse'),
        )));
    expect(
        events.last,
        allOf(
          containsPair('event', 'messages'),
          containsPair('source', 'mobile'),
          containsPair('outcome', 'succeeded'),
          containsPair('count', 1),
        ));
    final serialized = jsonEncode(events);
    for (final secret in [
      'private message',
      'private name',
      '123456789',
      '987654321'
    ]) {
      expect(serialized, isNot(contains(secret)));
    }
  });

  test(
      'sanitizes paths and errorType, validates reason/stage, and never leaks UID or queries',
      () async {
    expect(
        DiagnosticLog.sanitizePath(
            '/api/container/getIndex?containerid=100808'),
        '/api/container/getIndex');
    expect(
        DiagnosticLog.sanitizePath('https://weibo.com/u/1234567890?from=home'),
        '/u/:id');
    expect(DiagnosticLog.sanitizePath('/ajax/profile/0123456789abcdef0123/tab'),
        '/ajax/profile/:id/tab');
    expect(DiagnosticLog.sanitizePath('not-a-path'), isNull);
    expect(
        DiagnosticLog.sanitizeErrorType('SocketException'), 'SocketException');
    expect(DiagnosticLog.sanitizeErrorType('Bad exception with secret body'),
        isNull);

    final directory =
        await Directory.systemTemp.createTemp('weibo-sanitize-report-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/events.json');
    final now = DateTime.utc(2026, 12, 10, 8);
    final log = DiagnosticLog(now: () => now);
    await log.attach(file);
    final span = log.begin(
      DiagnosticEvent.http,
      source: DiagnosticSource.desktop,
      path: 'https://weibo.com/ajax/profile/987654321?secret=token123',
    );
    span.finish(
      DiagnosticOutcome.rateLimited,
      http: 432,
      code: 100005,
      reason: DiagnosticReason.rateLimited,
      stage: DiagnosticStage.response,
      errorType: 'FeedException',
    );
    await log.flush();

    final restored = DiagnosticLog(now: () => now);
    await restored.attach(file);
    final entry = restored.snapshot().last;
    expect(entry['path'], '/ajax/profile/:id');
    expect(entry['reason'], 'rateLimited');
    expect(entry['stage'], 'response');
    expect(entry['errorType'], 'FeedException');
    final snippet =
        restored.formatRecentFailureSnippet(tag: '[desktop] HTTP 432');
    expect(snippet, contains('/ajax/profile/:id'));
    expect(snippet, isNot(contains('987654321')));
    expect(snippet, isNot(contains('token123')));
  });
}
