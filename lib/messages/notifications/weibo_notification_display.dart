import '../../ui/app_ui.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../../l10n/app_localizations.dart';
import 'notification_types.dart';
import 'weibo_notification_preferences.dart';
import 'weibo_notification_settings.dart';

class WeiboNotificationBadge extends StatelessWidget {
  const WeiboNotificationBadge(
      {super.key,
      required this.preferences,
      required this.kind,
      required this.count,
      required this.child,
      this.complete = true});
  final WeiboNotificationPreferences? preferences;
  final NotificationKind kind;
  final int? count;
  final Widget child;
  final bool complete;
  @override
  Widget build(BuildContext context) {
    final number = complete ? preferences?.badgeCount(kind, count) : null;
    return Badge(
        isLabelVisible: (count ?? 0) > 0,
        label: number == null
            ? null
            : Text(
                number > 99 ? '99+' : '$number',
                style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()]),
              ),
        child: child);
  }
}

class WeiboNotificationPreferencesSection extends StatelessWidget {
  const WeiboNotificationPreferencesSection(
      {super.key, required this.settings});
  final WeiboNotificationSettings settings;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final s = AppLocalizations.of(context)!;
        final p = settings.preferences;
        String mode(WeiboReminderMode value) => switch (value) {
              WeiboReminderMode.number => s.notificationRemoteNumber,
              WeiboReminderMode.dot => s.notificationRemoteDot,
              WeiboReminderMode.following => s.notificationRemoteFollowing,
              WeiboReminderMode.unknown => s.notificationRemoteUnknown,
            };
        Widget row(String title, String value) =>
            AppRow(title: title, value: value);
        return AppSection(children: [
          AppRow(
              title: s.notificationRemoteTitle,
              subtitle: settings.stale
                  ? (settings.failed
                      ? s.notificationRemoteCached
                      : s.notificationRemoteSaved)
                  : s.notificationRemoteNote,
              trailing: settings.loading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : IconButton(
                      tooltip: s.notificationRemoteRefresh,
                      onPressed: settings.owner() == null
                          ? null
                          : () => unawaited(settings.refresh(force: true)),
                      icon: const Icon(Icons.refresh))),
          if (p == null && !settings.loading)
            Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: appCardInnerHorizontal, vertical: 8),
                child: Text(settings.owner() == null
                    ? s.notificationRemoteLogin
                    : s.notificationRemoteFailed)),
          if (p != null) ...[
            row(s.notificationMentions, mode(p.mentions)),
            row(s.notificationComments, mode(p.comments)),
            row(s.notificationLikes, mode(p.likes)),
            if (p.value('block_query') case final v? when v == 0 || v == 1)
              row(
                  s.notificationRemoteUnfollow,
                  v == 1
                      ? s.notificationRemoteReceive
                      : s.notificationRemoteReject),
            if (p.value('block_query') == 1) ...[
              if (p.value('query_receiver') case final v? when v == 0 || v == 1)
                row(
                    s.notificationRemotePlacement,
                    v == 1
                        ? s.notificationRemoteInbox
                        : s.notificationRemoteSeparate),
              if (p.value('query_receiver') == 0)
                row(
                    s.notificationRemoteDmDisplay,
                    switch (p.value('query_remind_type')) {
                      0 => s.notificationRemoteNumber,
                      2 => s.notificationRemoteDot,
                      _ => s.notificationRemoteUnknown,
                    }),
            ],
            if (p.value('groupchat_notify_receive') case final v?
                when v == 1 || v == 2)
              row(
                  s.notificationRemoteGroupReceive,
                  v == 2
                      ? s.notificationRemoteReceive
                      : s.notificationRemoteReject),
            if (p.value('groupchat_notify_receive') == 2)
              row(s.notificationRemoteGroupDisplay, mode(p.groups)),
            if (p.value('green_mode') == 1)
              Padding(
                  padding: const EdgeInsets.all(appCardInnerHorizontal),
                  child: Text(s.notificationRemoteProtected)),
            if (p.hasFollowingMode)
              Padding(
                  padding: const EdgeInsets.all(appCardInnerHorizontal),
                  child: Text(s.notificationRemoteFollowingNote,
                      style: Theme.of(context).textTheme.bodySmall)),
          ],
        ]);
      });
}
