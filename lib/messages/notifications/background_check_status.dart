import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import 'background_check_record.dart';

String backgroundCheckStatus(AppLocalizations s, BackgroundCheckRecord record,
    {DateTime? now}) {
  if (record.state == BackgroundCheckState.running &&
      (now ?? DateTime.now()).millisecondsSinceEpoch - record.startedAtMs >=
          const Duration(seconds: 30).inMilliseconds) {
    return s.backgroundCheckIncomplete;
  }
  final state = switch (record.state) {
    BackgroundCheckState.running => s.backgroundCheckRunning,
    BackgroundCheckState.checked => s.backgroundCheckChecked,
    BackgroundCheckState.skipped => s.backgroundCheckSkipped,
    BackgroundCheckState.failed => s.backgroundCheckFailed,
    BackgroundCheckState.timedOut => s.backgroundCheckTimedOut,
    BackgroundCheckState.cancelled => s.backgroundCheckCancelled,
  };
  final reason = switch (record.reason) {
    BackgroundCheckReason.none => '',
    BackgroundCheckReason.disabled => s.backgroundCheckDisabled,
    BackgroundCheckReason.signedOut => s.backgroundCheckSignedOut,
    BackgroundCheckReason.noCategories => s.backgroundCheckNoCategories,
    BackgroundCheckReason.wifiRequired => s.backgroundCheckWifiRequired,
    BackgroundCheckReason.busy => s.backgroundCheckBusy,
    BackgroundCheckReason.foreground => s.backgroundCheckForeground,
    BackgroundCheckReason.sessionChanged => s.backgroundCheckSessionChanged,
    BackgroundCheckReason.sessionExpired => s.backgroundCheckSessionExpired,
    BackgroundCheckReason.noData => s.backgroundCheckNoData,
    BackgroundCheckReason.network => s.backgroundCheckNetwork,
    BackgroundCheckReason.unavailable => s.backgroundCheckServiceUnavailable,
    BackgroundCheckReason.permissionOff => s.backgroundCheckPermissionOff,
    BackgroundCheckReason.deliveryFailed => s.backgroundCheckDeliveryFailed,
  };
  return reason.isEmpty ? state : '$state · $reason';
}

String backgroundCheckSummary(
    AppLocalizations s, BackgroundCheckRecord record) {
  if (record.state == BackgroundCheckState.checked &&
      record.reason == BackgroundCheckReason.none &&
      record.notificationsSubmitted == 0) {
    return s.backgroundCheckNoNewAlerts;
  }
  if (record.state == BackgroundCheckState.skipped) {
    switch (record.reason) {
      case BackgroundCheckReason.wifiRequired:
        return s.backgroundCheckSkippedWifi;
      case BackgroundCheckReason.foreground:
        return s.backgroundCheckSkippedForeground;
      default:
        break;
    }
  }
  return backgroundCheckStatus(s, record);
}

String backgroundCheckTime(BuildContext context, BackgroundCheckRecord record) {
  final time =
      DateTime.fromMillisecondsSinceEpoch(record.startedAtMs).toLocal();
  final localizations = MaterialLocalizations.of(context);
  return '${localizations.formatShortDate(time)} '
      '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(time), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
}
