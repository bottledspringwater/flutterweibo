import '../../l10n/app_localizations.dart';
import 'notification_types.dart';

String notificationKindLabel(AppLocalizations s, NotificationKind kind) =>
    switch (kind) {
      NotificationKind.comments => s.notificationComments,
      NotificationKind.likes => s.notificationLikes,
      NotificationKind.mentions => s.notificationMentions,
      NotificationKind.followers => s.notificationFollowers,
      NotificationKind.direct => s.notificationDirect,
      NotificationKind.groups => s.notificationGroups,
    };
