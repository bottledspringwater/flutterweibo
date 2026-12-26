import 'package:material_ui/material_ui.dart';

import '../../feed/feed_data.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../follow_groups.dart';

/// Formats a follow-group read or write failure into concise user-facing text.
String followGroupErrorMessage(BuildContext context, Object error) {
  final strings = AppLocalizations.of(context)!;
  if (error is FollowGroupBatchPartialFailure) {
    return followGroupErrorMessage(context, error.cause);
  }
  return switch (error) {
    FollowGroupsSessionUnavailable() => strings.followGroupsMembersUnavailable,
    FeedException(:final displayMessage) => ui(context, displayMessage),
    _ => strings.followGroupsActionFailed,
  };
}
