import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/messages/notifications/notification_runtime.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'notification_runtime_test.dart' show TestDelivery, TestScheduler;

void main() {
  testWidgets(
      'cold tap waits for identity and second warm tap opens while first route remains',
      (tester) async {
    late Directory dir;
    late NotificationRuntime runtime;
    late NotificationStore store;
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('notification-routes-');
      store = NotificationStore(path: '${dir.path}/state.db');
      runtime = NotificationRuntime(
          store: store, delivery: TestDelivery(), scheduler: TestScheduler());
      await runtime.initialize();
      await runtime.settings.setEnabled(true);
    });
    final nav = GlobalKey<NavigatorState>();
    await tester
        .pumpWidget(MaterialApp(navigatorKey: nav, home: const Text('Home')));
    var verified = false;
    void open(NotificationKind kind) {
      nav.currentState!.push(MaterialPageRoute<void>(
          builder: (_) => Scaffold(body: Text(kind.name))));
    }

    await tester.runAsync(() async {
      var prefs = await store.read();
      runtime.queueTap(
          NotificationTap(prefs.epoch, NotificationKind.comments, version: 1));
      if (verified)
        await runtime.dispatchTap(
            verifiedUid: '1',
            verifiedFingerprint: 'fp',
            current: () => verified,
            open: open);
      expect(runtime.pendingTap.value, isNotNull);
      await runtime.bindVerifiedOwner(const NotificationIdentity(
          uid: '1', fingerprint: 'fp', userAgent: 'a'));
      verified = true;
      prefs = await store.read();
      runtime.queueTap(
          NotificationTap(prefs.epoch, NotificationKind.comments, version: 2));
      await runtime.dispatchTap(
          verifiedUid: '1',
          verifiedFingerprint: 'fp',
          current: () => verified,
          open: open);
    });
    await tester.pumpAndSettle();
    expect(find.text('comments'), findsOneWidget);
    await tester.runAsync(() async {
      final prefs = await store.read();
      runtime.queueTap(
          NotificationTap(prefs.epoch, NotificationKind.likes, version: 3));
      await runtime.dispatchTap(
          verifiedUid: '1',
          verifiedFingerprint: 'fp',
          current: () => verified,
          open: open);
    });
    await tester.pumpAndSettle();
    expect(find.text('likes'), findsOneWidget);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('comments'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await runtime.dispose();
      await dir.delete(recursive: true);
    });
  });
}
