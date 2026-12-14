import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutterweibo/diagnostics/diagnostic_log.dart';
import 'package:flutterweibo/diagnostics/diagnostic_report_page.dart';
import 'package:flutterweibo/diagnostics/native_diagnostics.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/notifications/background_check_record.dart';

Future<String> _preview(WidgetTester tester,
    {required Future<BackgroundCheckHistory> Function() history,
    String language = 'en',
    bool slow = false}) async {
  await tester.pumpWidget(MaterialApp(
      locale: Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: DiagnosticReportPage(
          log: DiagnosticLog(),
          loadBackground: (_) async {},
          loadBackgroundChecks: history,
          nativeDiagnostics: NativeDiagnostics(
              invoke: (_) async =>
                  {'schema': 1, 'capabilities': [], 'events': []}))));
  await tester.tap(find.text(language == 'zh' ? '预览报告' : 'Preview report'));
  await tester.pump();
  if (slow) await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
  return tester.widget<SelectableText>(find.byType(SelectableText)).data!;
}

void main() {
  testWidgets('previews the report before the user explicitly copies it',
      (tester) async {
    PackageInfo.setMockInitialValues(
      appName: '微博客户端',
      packageName: 'test.internal',
      version: '0.1.0',
      buildNumber: '1',
      buildSignature: 'private signature',
    );
    String? copied;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final log = DiagnosticLog()
      ..record(DiagnosticEvent.feed, DiagnosticOutcome.empty,
          target: DiagnosticTarget.hot, count: 0);
    final native = NativeDiagnostics(
        invoke: (_) async => {
              'schema': 1,
              'capabilities': ['androidExit'],
              'events': [
                {
                  'id': 'abc123',
                  'atMs': DateTime.now().millisecondsSinceEpoch,
                  'kind': 'anr',
                  'platform': 'android',
                  'source': 'androidExit',
                  'evidence': 'system',
                  'version': '0.0.9',
                  'build': '3',
                  'message': 'private native exception',
                  'cookie': 'secret',
                }
              ],
            });
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: DiagnosticReportPage(
            log: log,
            loadBackground: (_) async {},
            loadBackgroundChecks: () async =>
                const BackgroundCheckHistory(available: true),
            nativeDiagnostics: native)));
    await tester.enterText(find.byType(TextField).first, '冷启动后刷新热点');
    await tester.tap(find.text('预览报告'));
    await tester.pumpAndSettle();
    expect(copied, isNull);
    final preview =
        tester.widget<SelectableText>(find.byType(SelectableText)).data!;
    expect(preview, contains('冷启动后刷新热点'));
    expect(preview, contains('0.1.0+1'));
    expect(preview, contains('"outcome":"empty"'));
    expect(preview, contains('诊断格式：2'));
    expect(preview, contains('后台检查（'));
    expect(preview, contains('"kind":"anr"'));
    expect(preview, contains('"version":"0.0.9"'));
    expect(preview, contains('"build":"3"'));
    expect(preview, isNot(contains('private native exception')));
    expect(preview, isNot(contains('secret')));
    expect(preview, isNot(contains('private signature')));
    expect(preview, isNot(contains('test.internal')));

    await tester.tap(find.text('复制脱敏报告'));
    await tester.pumpAndSettle();
    expect(copied, preview);
  });

  testWidgets('report includes only the latest ten safe stage records',
      (tester) async {
    final start = DateTime.utc(2026, 11, 28, 5).millisecondsSinceEpoch;
    final records = List.generate(
        12,
        (i) => BackgroundCheckRecord(
            id: i.toRadixString(16),
            startedAtMs: start + i * 1000,
            finishedAtMs: start + i * 1000 + 500,
            state: BackgroundCheckState.checked,
            reason: BackgroundCheckReason.permissionOff,
            readSucceeded: true,
            persisted: true,
            notificationsSubmitted: 2,
            notificationFailures: 0,
            version: 'cookie=private-version',
            build: 'https://private-build'));
    final report = await _preview(tester,
        history: () async =>
            BackgroundCheckHistory(available: true, records: records));
    expect(report, contains('Background checks (10):'));
    expect(report, contains('Checked · System notifications off'));
    final exported = report
        .split('\n')
        .where((line) => line.startsWith('{'))
        .map((line) => jsonDecode(line) as Map<String, dynamic>)
        .where((row) => row.containsKey('startedAt'))
        .toList();
    expect(exported, hasLength(10));
    expect(exported.first, {
      'id': 'b',
      'startedAt': '2026-11-28T05:00:11.000Z',
      'finishedAt': '2026-11-28T05:00:11.500Z',
      'state': 'checked',
      'reason': 'permissionOff',
      'readSucceeded': true,
      'persisted': true,
      'notificationsSubmitted': 2,
      'notificationFailures': 0,
      'version': 'unknown',
      'build': 'unknown',
    });
    expect(exported.last['id'], '2');
    expect(report, isNot(contains('private-version')));
    expect(report, isNot(contains('private-build')));
  });

  for (final language in ['zh', 'en']) {
    for (final outcome in ['empty', 'unavailable', 'error', 'slow']) {
      testWidgets('report distinguishes $outcome history in $language',
          (tester) async {
        final pending = Completer<BackgroundCheckHistory>();
        final report = await _preview(tester,
            language: language,
            slow: outcome == 'slow',
            history: () => switch (outcome) {
                  'empty' =>
                    Future.value(const BackgroundCheckHistory(available: true)),
                  'unavailable' => Future.value(
                      const BackgroundCheckHistory(available: false)),
                  'error' => Future.error(StateError('private details')),
                  _ => pending.future,
                });
        expect(
            report,
            contains(
                language == 'zh' ? '后台检查（0 条）：' : 'Background checks (0):'));
        final empty = language == 'zh' ? '尚无记录' : 'No checks yet';
        final unavailable = language == 'zh' ? '记录暂不可用' : 'History unavailable';
        expect(report, contains(outcome == 'empty' ? empty : unavailable));
        expect(
            report, isNot(contains(outcome == 'empty' ? unavailable : empty)));
        expect(report, isNot(contains('private details')));
      });
    }
  }
}
