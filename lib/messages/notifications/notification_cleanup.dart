import 'notification_store.dart';
import 'notification_types.dart';

/// Failed native cleanup survives account/epoch rotation and app restarts.
Future<void> cancelRetiredNotifications(
    NotificationStore store, NotificationDelivery delivery) async {
  final ids = await store.pendingCancellations();
  await Future.wait(ids.map((id) async {
    try {
      await delivery.cancel(id).timeout(const Duration(seconds: 2));
      await store.cancelled(id);
    } catch (_) {/* Keep the durable id for the next reconciliation. */}
  }));
}
