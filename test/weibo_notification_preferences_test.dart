import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/notifications/weibo_notification_preferences.dart';
import 'package:flutterweibo/messages/notifications/weibo_notification_settings.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/session/weibo_transport.dart';
import 'package:flutterweibo/session/weibo_site.dart';

void main() {
  test('official audience and display modes never invent followed-only counts',
      () {
    final prefs = WeiboNotificationPreferences.fromJson({
      'at_me': 2,
      'comment': '3',
      'in_like': 1,
      'new_field': 7,
    });
    expect(prefs.mentions, WeiboReminderMode.following);
    expect(prefs.comments, WeiboReminderMode.number);
    expect(prefs.likes, WeiboReminderMode.dot);
    expect(prefs.badgeCount(NotificationKind.comments, 12), 12);
    expect(prefs.badgeCount(NotificationKind.mentions, 12), isNull);
    expect(prefs.badgeCount(NotificationKind.likes, 12), isNull);
    expect(prefs.badgeCount(NotificationKind.comments, 0), isNull);
    expect(prefs.toJson()['new_field'], 7);
    final unknown = WeiboNotificationPreferences.fromJson({
      'at_me': 5,
      'comment': 2.5,
      'in_like': true,
    });
    expect(unknown.mentions, WeiboReminderMode.unknown);
    expect(unknown.comments, WeiboReminderMode.unknown);
    expect(unknown.likes, WeiboReminderMode.unknown);
  });

  test('only the settings read route is allowed for desktop credentials', () {
    expect(
        isWeiboApiUri(Uri.https('weibo.com', '/ajax/setting/getSettings'),
            site: WeiboSite.desktop),
        isTrue);
    expect(
        isWeiboApiUri(Uri.https('weibo.com', '/ajax/setting/setBatch'),
            site: WeiboSite.desktop),
        isFalse);
  });

  test('verify the desktop account before reading settings', () async {
    final api = WeiboNotificationPreferencesApi((uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '2'};
      fail('Wrong account must not fetch preferences');
    });
    await expectLater(api.fetch('1'), throwsException);
    final valid = WeiboNotificationPreferencesApi((uri) async {
      if (uri.path == '/ajax/statuses/config') {
        expect(uri.queryParameters['type'], 'uid');
        return {'ok': 1, 'data': '1'};
      }
      expect(uri.path, '/ajax/setting/getSettings');
      return {
        'ok': 1,
        'settings': {'in_like': 2}
      };
    });
    expect((await valid.fetch('1')).likes, WeiboReminderMode.number);
  });

  test('a late response cannot become another account settings', () async {
    WeiboNotificationOwner? owner = ('1', 1, 1);
    final response = Completer<Map<String, dynamic>>();
    final controller = WeiboNotificationSettings(
      owner: () => owner,
      getJson: (uri) async => uri.path == '/ajax/statuses/config'
          ? {'ok': 1, 'data': '1'}
          : response.future,
      readCache: (_) async => null,
      writeCache: (_, __) async {},
    );
    addTearDown(controller.dispose);
    final pending = controller.refresh();
    await Future<void>.delayed(Duration.zero);
    owner = ('2', 2, 2);
    controller.accountChanged();
    response.complete({
      'ok': 1,
      'settings': {'in_like': 2}
    });
    await pending;
    expect(controller.preferences, isNull);
  });

  test('cached official choices survive a failed refresh with stale state',
      () async {
    String? saved;
    var online = true;
    final controller = WeiboNotificationSettings(
      owner: () => ('1', 1, 1),
      getJson: (uri) async {
        if (!online) throw Exception('offline');
        return uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : {
                'ok': 1,
                'settings': {'in_like': 2}
              };
      },
      readCache: (_) async => saved,
      writeCache: (_, value) async => saved = value,
    );
    addTearDown(controller.dispose);
    await controller.refresh();
    expect(controller.preferences!.likes, WeiboReminderMode.number);
    expect(saved, isNotNull);
    online = false;
    await controller.refresh(force: true);
    expect(controller.preferences!.likes, WeiboReminderMode.number);
    expect(controller.stale, isTrue);
    expect(controller.failed, isTrue);
  });

  test('malformed settings are not cached as confirmed empty preferences',
      () async {
    final api = WeiboNotificationPreferencesApi((uri) async =>
        uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : {'ok': 1});
    await expectLater(api.fetch('1'), throwsException);
  });

  test(
      'another owner cannot read the previous in-memory preferences before refresh',
      () async {
    WeiboNotificationOwner? owner = ('1', 1, 1);
    final controller = WeiboNotificationSettings(
        owner: () => owner,
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : {
                'ok': 1,
                'settings': {'in_like': 2}
              },
        readCache: (_) async => null,
        writeCache: (_, __) async {});
    addTearDown(controller.dispose);
    await controller.refresh();
    owner = ('2', 2, 2);
    expect(controller.preferences, isNull);
  });

  test('offline restart restores only that account cache', () async {
    final controller = WeiboNotificationSettings(
        owner: () => ('1', 1, 1),
        getJson: (_) async => throw Exception('offline'),
        readCache: (_) async => '{"uid":"1","settings":{"at_me":3}}',
        writeCache: (_, __) async {});
    addTearDown(controller.dispose);
    await controller.refresh();
    expect(controller.preferences!.mentions, WeiboReminderMode.number);
    expect(controller.stale, isTrue);
    expect(controller.failed, isTrue);
  });
}
