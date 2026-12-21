import 'package:flutterweibo/ui/app_ui.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/notifications/background_backoff.dart';
import 'package:flutterweibo/messages/notifications/background_check_record.dart';
import 'package:flutterweibo/messages/notifications/notification_settings.dart';
import 'package:flutterweibo/messages/notifications/notification_settings_page.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/messages/notifications/weibo_notification_settings.dart';

class _Delivery implements NotificationDelivery {
  int testRequests = 0;
  bool testAllowed = true;

  @override
  Future<bool> granted() async => true;
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<void> cancel(int id) async {}
  @override
  Future<void> show(NotificationNotice notice) async {}
  @override
  Future<bool> sendTestNotification() async {
    testRequests++;
    return testAllowed;
  }
}

Widget _app(Widget home, String language) => MaterialApp(
      locale: Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    );

Future<void> _withSettings(WidgetTester tester,
    Future<void> Function(NotificationSettings settings) body) async {
  await tester.runAsync(() async {
    final dir =
        await Directory.systemTemp.createTemp('notification-settings-ui-');
    final store = NotificationStore(path: '${dir.path}/state.db');
    final settings = NotificationSettings(store: store, delivery: _Delivery());
    try {
      await settings.refresh();
      await body(settings);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      settings.dispose();
      await store.close();
      await dir.delete(recursive: true);
    }
  });
}

Future<void> _settleSettings(WidgetTester tester) async {
  for (var i = 0; i < 100; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await tester.pump();
    if (find.text('Loading...').evaluate().isEmpty &&
        find.text('正在读取…').evaluate().isEmpty) break;
  }
  await tester.pumpAndSettle();
}

BackgroundCheckRecord _record(BackgroundCheckState state,
        {BackgroundCheckReason reason = BackgroundCheckReason.none,
        bool old = false}) =>
    BackgroundCheckRecord(
      id: 'ab123',
      startedAtMs: DateTime.now()
          .subtract(Duration(seconds: old ? 60 : 1))
          .millisecondsSinceEpoch,
      finishedAtMs: state == BackgroundCheckState.running
          ? null
          : DateTime.now().millisecondsSinceEpoch,
      state: state,
      reason: reason,
      readSucceeded: state == BackgroundCheckState.checked,
      persisted: state == BackgroundCheckState.checked,
    );

void main() {
  for (final allowed in [true, false]) {
    testWidgets('test notification is isolated when permission is $allowed',
        (tester) async {
      await _withSettings(tester, (settings) async {
        final delivery = settings.delivery as _Delivery;
        delivery.testAllowed = allowed;
        final store = settings.store;
        await store.bind(const NotificationIdentity(
            uid: '1', fingerprint: 'fp', userAgent: 'agent'));
        await store.setEnabled(true);
        final lease = (await store.acquire())!;
        await store.observe(lease, {NotificationKind.comments: 3},
            notify: false);
        await store.release(lease);
        final handle = await store.beginBackgroundCheck();
        await store.finishBackgroundCheck(
            handle,
            BackgroundCheckState.checked,
            BackgroundCheckReason.none,
            const BackgroundCheckProgress(
                readSucceeded: true, persisted: true));
        final history = (await store.backgroundChecks()).single.toJson();

        await tester.pumpWidget(
            _app(NotificationSettingsPage(settings: settings), 'zh'));
        await _settleSettings(tester);
        final action = find.text('发送测试通知');
        await tester.drag(find.byType(ListView), const Offset(0, -400));
        await tester.pumpAndSettle();
        await tester.tap(action);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(delivery.testRequests, 1);
        expect(
            find.descendant(
                of: find.byType(SnackBar),
                matching: find.text(allowed ? '测试通知已发送' : '系统通知未开启')),
            findsOneWidget);
        expect((await store.backgroundChecks()).single.toJson(), history);
        expect((await store.read()).epoch, lease.preferences.epoch);
        final next = (await store.acquire())!;
        expect(await store.pending(next), isEmpty);
        await store.observe(next, {NotificationKind.comments: 4}, notify: true);
        expect((await store.pending(next)).single.count, 4);
        await store.release(next);
      });
    });
  }

  testWidgets('resume respects the official settings refresh interval',
      (tester) async {
    var reads = 0;
    final official = WeiboNotificationSettings(
      owner: () => ('1', 1, 1),
      readCache: (_) async => null,
      writeCache: (_, __) async {},
      getJson: (uri) async {
        reads++;
        return uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : {
                'ok': 1,
                'settings': {'in_like': 2}
              };
      },
    );
    addTearDown(official.dispose);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _withSettings(tester, (settings) async {
      await official.refresh();
      final initial = reads;
      expect(initial, greaterThan(0));
      await tester.pumpWidget(_app(
          NotificationSettingsPage(settings: settings, official: official),
          'en'));
      await _settleSettings(tester);
      expect(reads, greaterThan(initial));
      final opened = reads;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _settleSettings(tester);
      expect(reads, opened);
    });
  });

  testWidgets('Android battery status opens settings and refreshes on resume',
      (tester) async {
    const settingsChannel = MethodChannel('weibo/notification_settings');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    var unrestricted = false;
    messenger.setMockMethodCallHandler(settingsChannel, (call) async {
      calls.add(call.method);
      return call.method == 'ignoringBatteryOptimizations'
          ? unrestricted
          : null;
    });
    addTearDown(
        () => messenger.setMockMethodCallHandler(settingsChannel, null));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _withSettings(tester, (settings) async {
      await tester
          .pumpWidget(_app(NotificationSettingsPage(settings: settings), 'zh'));
      await _settleSettings(tester);
      final row = find.text('后台省电限制');
      expect(row, findsOneWidget);
      expect(find.text('受省电限制'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.tap(row, warnIfMissed: true);
      await tester.pump();
      expect(calls,
          ['ignoringBatteryOptimizations', 'openBatteryOptimizationSettings']);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      unrestricted = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _settleSettings(tester);
      expect(calls.last, 'ignoringBatteryOptimizations');
      expect(find.text('不受限制'), findsOneWidget);
    });
  });

  for (final (language, title, empty) in [
    ('zh', '最近后台检查', '尚无记录'),
    ('en', 'Latest background check', 'No checks yet'),
  ]) {
    testWidgets('settings show an empty background history in $language',
        (tester) async {
      await _withSettings(tester, (settings) async {
        await tester.pumpWidget(
            _app(NotificationSettingsPage(settings: settings), language));
        for (var i = 0; i < 50; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
        expect(find.text(title), findsOneWidget);
        expect(find.text(empty), findsOneWidget);
        expect(
            find.ancestor(of: find.text(title), matching: find.byType(AppRow)),
            findsOneWidget);
      });
    });
  }

  for (final language in ['zh', 'en']) {
    testWidgets('settings distinguish background outcomes in $language',
        (tester) async {
      await _withSettings(tester, (settings) async {
        final cases = [
          (_record(BackgroundCheckState.running), '正在检查', 'Checking'),
          (
            _record(BackgroundCheckState.running, old: true),
            '未完成',
            'Incomplete'
          ),
          (_record(BackgroundCheckState.checked), '暂无新提醒', 'No new alerts'),
          (
            _record(BackgroundCheckState.skipped,
                reason: BackgroundCheckReason.wifiRequired),
            '已跳过，未连接 Wi-Fi',
            'Skipped without Wi-Fi'
          ),
          (
            _record(BackgroundCheckState.skipped,
                reason: BackgroundCheckReason.foreground),
            '已跳过，应用正在使用',
            'Skipped while app in use'
          ),
          (
            _record(BackgroundCheckState.failed,
                reason: BackgroundCheckReason.network),
            '检查失败 · 网络异常',
            'Failed · Network error'
          ),
          (_record(BackgroundCheckState.timedOut), '检查超时', 'Timed out'),
          (_record(BackgroundCheckState.cancelled), '已停止', 'Stopped'),
          (
            _record(BackgroundCheckState.checked,
                reason: BackgroundCheckReason.permissionOff),
            '已检查 · 系统通知已关闭',
            'Checked · System notifications off'
          ),
        ];
        for (var i = 0; i < cases.length; i++) {
          final (record, zh, en) = cases[i];
          await tester.pumpWidget(_app(
              NotificationSettingsPage(
                  key: ValueKey(i),
                  settings: settings,
                  loadBackgroundChecks: () async => BackgroundCheckHistory(
                      available: true, records: [record])),
              language));
          await _settleSettings(tester);
          expect(
              find.textContaining(language == 'zh' ? zh : en), findsOneWidget);
        }
      });
    });
  }

  for (final language in ['zh', 'en']) {
    testWidgets('unavailable history does not become empty in $language',
        (tester) async {
      await _withSettings(tester, (settings) async {
        await tester.pumpWidget(_app(
            NotificationSettingsPage(
                settings: settings,
                loadBackgroundChecks: () async => throw StateError('private')),
            language));
        await _settleSettings(tester);
        expect(find.text(language == 'zh' ? '记录暂不可用' : 'History unavailable'),
            findsOneWidget);
        expect(find.text(language == 'zh' ? '尚无记录' : 'No checks yet'),
            findsNothing);
        expect(find.textContaining('private'), findsNothing);
      });
    });
  }

  testWidgets('changing notification settings removes old epoch evidence',
      (tester) async {
    await _withSettings(tester, (settings) async {
      final handle = await settings.store.beginBackgroundCheck();
      await settings.store.finishBackgroundCheck(
          handle,
          BackgroundCheckState.checked,
          BackgroundCheckReason.none,
          const BackgroundCheckProgress(readSucceeded: true, persisted: true));
      await tester
          .pumpWidget(_app(NotificationSettingsPage(settings: settings), 'en'));
      for (var i = 0;
          i < 50 && find.textContaining('No new alerts').evaluate().isEmpty;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
      expect(find.textContaining('No new alerts'), findsOneWidget);
      await settings.setKind(NotificationKind.likes, false);
      for (var i = 0;
          i < 50 && find.text('No checks yet').evaluate().isEmpty;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
      expect(find.text('No checks yet'), findsOneWidget);
      expect(find.textContaining('No new alerts'), findsNothing);
    });
  });

  testWidgets('a running history row rereads its durable completion',
      (tester) async {
    await _withSettings(tester, (settings) async {
      final handle = await settings.store.beginBackgroundCheck(
          startedAtMs: DateTime.now()
              .subtract(const Duration(seconds: 29))
              .millisecondsSinceEpoch);
      await tester
          .pumpWidget(_app(NotificationSettingsPage(settings: settings), 'en'));
      await _settleSettings(tester);
      expect(find.textContaining('Checking'), findsOneWidget);
      await settings.store.finishBackgroundCheck(
          handle,
          BackgroundCheckState.checked,
          BackgroundCheckReason.none,
          const BackgroundCheckProgress(readSucceeded: true, persisted: true));
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      for (var i = 0;
          i < 50 && find.textContaining('No new alerts').evaluate().isEmpty;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
      expect(find.textContaining('No new alerts'), findsOneWidget);
      expect(find.textContaining('Incomplete'), findsNothing);
    });
  });

  testWidgets('latest check uses the current locale for local date and time',
      (tester) async {
    await _withSettings(tester, (settings) async {
      final time = DateTime(2026, 11, 28, 13, 7);
      final record = BackgroundCheckRecord(
          id: 'abc1',
          startedAtMs: time.millisecondsSinceEpoch,
          finishedAtMs: time.millisecondsSinceEpoch,
          state: BackgroundCheckState.checked,
          readSucceeded: true,
          persisted: true);
      for (final (language, date) in [
        ('en', 'Nov 28, 2026'),
        ('zh', '2026年11月28日')
      ]) {
        await tester.pumpWidget(_app(
            NotificationSettingsPage(
                key: ValueKey(language),
                settings: settings,
                loadBackgroundChecks: () async =>
                    BackgroundCheckHistory(available: true, records: [record])),
            language));
        await _settleSettings(tester);
        expect(find.textContaining(date), findsOneWidget);
      }
    });
  });

  testWidgets('an old history read cannot replace the new epoch result',
      (tester) async {
    await _withSettings(tester, (settings) async {
      final oldHistory = Completer<BackgroundCheckHistory>();
      final started = Completer<void>();
      var loads = 0;
      await tester.pumpWidget(_app(
          NotificationSettingsPage(
              settings: settings,
              loadBackgroundChecks: () {
                if (loads++ == 0) {
                  started.complete();
                  return oldHistory.future;
                }
                return Future.value(
                    const BackgroundCheckHistory(available: true));
              }),
          'en'));
      await started.future.timeout(const Duration(seconds: 1));
      await settings.setKind(NotificationKind.likes, false);
      await _settleSettings(tester);
      expect(find.text('No checks yet'), findsOneWidget);
      oldHistory.complete(BackgroundCheckHistory(
          available: true, records: [_record(BackgroundCheckState.checked)]));
      await _settleSettings(tester);
      expect(find.text('No checks yet'), findsOneWidget);
      expect(find.textContaining('No new alerts'), findsNothing);
    });
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('keep-alive availability and preference on ${platform.name}',
        (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        await _withSettings(tester, (settings) async {
          await tester.pumpWidget(
              _app(NotificationSettingsPage(settings: settings), 'zh'));
          await _settleSettings(tester);
          await tester.drag(find.byType(ListView), const Offset(0, -650));
          await tester.pumpAndSettle();

          final row = find.text('后台常驻检查');
          if (platform == TargetPlatform.iOS) {
            expect(row, findsNothing);
            return;
          }
          expect(row, findsOneWidget);
          final toggle =
              find.ancestor(of: row, matching: find.byType(AppSwitchRow));
          expect(tester.widget<AppSwitchRow>(toggle).value, isFalse);
          await tester.tap(row);
          await _settleSettings(tester);
          expect((await settings.store.read()).keepAlive, isTrue);
        });
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('quiet hours switch updates the preference', (tester) async {
    await _withSettings(tester, (settings) async {
      await tester
          .pumpWidget(_app(NotificationSettingsPage(settings: settings), 'zh'));
      await _settleSettings(tester);
      await tester.drag(find.byType(ListView), const Offset(0, -650));
      await tester.pumpAndSettle();

      final row = find.text('夜间免打扰（01:00–08:00）');
      final toggle =
          find.ancestor(of: row, matching: find.byType(AppSwitchRow));
      expect(tester.widget<AppSwitchRow>(toggle).value, isTrue);
      await tester.tap(row);
      await _settleSettings(tester);
      expect((await settings.store.read()).quietHours, isFalse);
    });
  });

  for (final hasAutoStart in [false, true]) {
    testWidgets('Android auto-start row availability is $hasAutoStart',
        (tester) async {
      const channel = MethodChannel('weibo/notification_keepalive');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'getStatus' => {'running': false, 'hasAutoStart': hasAutoStart},
          'openAutoStartSettings' => true,
          _ => throw MissingPluginException(),
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await _withSettings(tester, (settings) async {
        await tester.pumpWidget(
            _app(NotificationSettingsPage(settings: settings), 'zh'));
        await _settleSettings(tester);
        await tester.drag(find.byType(ListView), const Offset(0, -650));
        await tester.pumpAndSettle();

        final row = find.text('自启动管理');
        expect(row, hasAutoStart ? findsOneWidget : findsNothing);
        if (hasAutoStart) {
          await tester.tap(row);
          await tester.pump();
        }
        expect(calls, ['getStatus', if (hasAutoStart) 'openAutoStartSettings']);
      });
    });
  }

  testWidgets('diagnostics show cooldown and refresh after a manual check',
      (tester) async {
    const channel = MethodChannel('weibo/notification_keepalive');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var trigger = 'alarm';
    final now = DateTime.now();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'getStatus') throw MissingPluginException();
      return {
        'isRunning': true,
        'lastTrigger': trigger,
        'lastCheckAtWallMs': now.millisecondsSinceEpoch,
        'nextCheckAtWallMs':
            now.add(const Duration(minutes: 5)).millisecondsSinceEpoch,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await _withSettings(tester, (settings) async {
      final store = settings.store;
      final first = await store.beginBackgroundCheck(
          startedAtMs:
              now.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch);
      await store.finishBackgroundCheck(first, BackgroundCheckState.skipped,
          BackgroundCheckReason.rateLimited, const BackgroundCheckProgress());

      var backoff = BackgroundBackoffState(
          failures: 1,
          retryAtMs:
              now.add(const Duration(minutes: 30)).millisecondsSinceEpoch,
          rateLimited: true);
      final completeCheck = Completer<void>();
      var manualChecks = 0;
      final diagnosticsSettings = NotificationSettings(
          store: store,
          delivery: settings.delivery,
          onReadBackoff: () async => backoff,
          onManualCheck: () async {
            manualChecks++;
            await completeCheck.future;
            final handle = await store.beginBackgroundCheck();
            await store.finishBackgroundCheck(
                handle,
                BackgroundCheckState.checked,
                BackgroundCheckReason.none,
                const BackgroundCheckProgress(
                    readSucceeded: true,
                    persisted: true,
                    notificationsSubmitted: 2));
            backoff = BackgroundBackoffState.none;
            trigger = 'network_reconnect';
            return (await store.backgroundChecks()).first;
          });
      try {
        await tester.pumpWidget(_app(
            NotificationSettingsPage(settings: diagnosticsSettings), 'zh'));
        await _settleSettings(tester);
        await tester.drag(find.byType(ListView), const Offset(0, -450));
        await tester.pumpAndSettle();
        final latest = find.text('最近后台检查');
        await tester.ensureVisible(latest);
        await tester.pumpAndSettle();
        await tester.tap(latest);
        await tester.pumpAndSettle();

        final sheet = find.byType(BottomSheet);
        Finder inSheet(Finder matching) =>
            find.descendant(of: sheet, matching: matching);
        expect(inSheet(find.textContaining('恢复检查')), findsOneWidget);
        expect(inSheet(find.textContaining('已跳过 · 请求过于频繁')), findsOneWidget);
        expect(inSheet(find.textContaining('定时检查')), findsOneWidget);
        expect(inSheet(find.textContaining('下次检查')), findsOneWidget);

        final action = inSheet(find.widgetWithText(FilledButton, '立即检查一次'));
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pump();
        expect(manualChecks, 1);
        expect(tester.widget<FilledButton>(action).onPressed, isNull);
        completeCheck.complete();
        for (var i = 0;
            i < 100 && inSheet(find.text('已发送 2 条通知')).evaluate().isEmpty;
            i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(inSheet(find.text('已发送 2 条通知')), findsOneWidget);
        expect(inSheet(find.textContaining('恢复检查')), findsNothing);
        expect(inSheet(find.textContaining('网络重连')), findsOneWidget);
        Navigator.of(tester.element(action)).pop();
        await tester.pumpAndSettle();
        expect(find.textContaining(' · 已检查'), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        diagnosticsSettings.dispose();
      }
    });
  });
}
