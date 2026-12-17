import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/notifications/weibo_notification_preferences.dart';
import 'package:flutterweibo/messages/notifications/weibo_notification_settings.dart';
import 'package:flutterweibo/messages/notifications/weibo_notification_display.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';

Widget host(Widget child) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: Scaffold(body: child));

void main() {
  testWidgets('badges use numbers only for confirmed numeric mode',
      (tester) async {
    final preferences = WeiboNotificationPreferences.fromJson({'in_like': 2});
    await tester.pumpWidget(host(WeiboNotificationBadge(
        preferences: preferences,
        kind: NotificationKind.likes,
        count: 12,
        child: const Icon(Icons.favorite))));
    expect(find.text('12'), findsOneWidget);
    await tester.pumpWidget(host(WeiboNotificationBadge(
        preferences: WeiboNotificationPreferences.fromJson({'in_like': 1}),
        kind: NotificationKind.likes,
        count: 12,
        child: const Icon(Icons.favorite))));
    expect(find.text('12'), findsNothing);
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);
  });

  testWidgets('official settings are read-only and explain mixed-mode fallback',
      (tester) async {
    final settings = WeiboNotificationSettings(
        owner: () => ('1', 1, 1),
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : {
                'ok': 1,
                'settings': {
                  'at_me': 2,
                  'comment': 3,
                  'in_like': 1,
                  'block_query': 1,
                  'query_receiver': 0,
                  'query_remind_type': 2,
                  'groupchat_notify_receive': 2,
                  'chat_group_notify': 2
                }
              },
        readCache: (_) async => null,
        writeCache: (_, __) async {});
    addTearDown(settings.dispose);
    await settings.refresh();
    await tester.pumpWidget(host(SingleChildScrollView(
        child: WeiboNotificationPreferencesSection(settings: settings))));
    expect(find.text('Weibo reminder display'), findsOneWidget);
    expect(find.text('Numbers for following / Dot for others'), findsOneWidget);
    expect(find.text('Numbers'), findsWidgets);
    expect(find.text('Dot'), findsWidgets);
    expect(find.byType(Switch), findsNothing);
    expect(find.text('Following-only counts are unavailable; a dot is shown.'),
        findsOneWidget);
  });

  testWidgets('partial mention totals show a dot instead of a number',
      (tester) async {
    await tester.pumpWidget(host(WeiboNotificationBadge(
        preferences: WeiboNotificationPreferences.fromJson({'at_me': 3}),
        kind: NotificationKind.mentions,
        count: 12,
        complete: false,
        child: const Icon(Icons.alternate_email))));
    expect(find.text('12'), findsNothing);
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);
  });
}
