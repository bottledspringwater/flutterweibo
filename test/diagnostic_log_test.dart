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
      getJson: (_) async => {'ok': 1, 'data': false},
      getDesktopJson: (uri) async => uri.path == '/ajax/statuses/config'
          ? {'ok': 1, 'data': '123456789'}
          : {
              'ok': 1,
              'data': {
                'comments': [
                  {
                    'idstr': '987654321',
                    'text': 'private message',
                    'user': {'idstr': '555', 'screen_name': 'private name'},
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
          containsPair('source', 'mobile'),
          containsPair('outcome', 'invalidResponse'),
        )));
    expect(
        events.last,
        allOf(
          containsPair('event', 'messages'),
          containsPair('source', 'desktop'),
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
}
