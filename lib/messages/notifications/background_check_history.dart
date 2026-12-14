import 'background_check_record.dart';
import 'notification_store.dart';

Future<BackgroundCheckHistory> loadBackgroundCheckHistory() async {
  final store = NotificationStore();
  try {
    return BackgroundCheckHistory(
        available: true, records: await store.backgroundChecks());
  } catch (_) {
    return const BackgroundCheckHistory(available: false);
  } finally {
    try {
      await store.close();
    } catch (_) {}
  }
}
