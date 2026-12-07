import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/profile/weibo_official_settings.dart';
import 'package:flutterweibo/profile/weibo_official_settings_page.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

final audit = jsonDecode(
  File('docs/interfaces/weibo-settings-sync-audit-2026-11-29.json')
      .readAsStringSync(),
) as Map<String, dynamic>;

class Fixture {
  final cache = <String, String>{};
  final requests = <Uri>[];
  OfficialSettingsOwner? owner = ('11', 1, 1);
  bool credential = true, offline = false;
  String uid = '11', nickname = 'Test account';
  String? postflightUid;
  Completer<void>? pause;
  late final controller = WeiboOfficialSettings(
    owner: () => owner,
    hasDesktopCredential: () => credential,
    getJson: fetch,
    readCache: (uid) async => cache[uid],
    writeCache: (uid, data) async => cache[uid] = data,
    deleteCache: (uid) async => cache.remove(uid),
  );

  Future<Map<String, dynamic>> fetch(Uri uri) async {
    requests.add(uri);
    if (offline) throw const SocketException('offline');
    switch (uri.path) {
      case '/ajax/statuses/config':
        expect(uri.queryParameters, {'type': 'uid'});
        return {
          'ok': 1,
          'data':
              postflightUid != null && requests.length > 1 ? postflightUid : uid
        };
      case '/ajax/setting/getPrivacy':
        await pause?.future;
        final observed = audit['privacy'] as Map;
        return {
          'data': {
            'privacy': {
              'status_visible': 0,
              'liked': 2,
              'comments': 2,
              'comment': 0,
              'privacy_type': -1
            },
            'mention': {'cloud_blacklist': 0, 'comment_images': 1},
            'city': {'show': 0},
          },
          'config': [
            {
              'children': [
                {'keyName': 'privacy.status_visible'},
                {
                  'keyName': 'privacy.liked',
                  'title': '主页点赞可见范围',
                  'type': 'select',
                  'options': [
                    {'value': 2, 'label': observed['profileLikes']['selected']}
                  ]
                },
                {
                  'keyName': 'privacy.comments',
                  'title': '主页评论可见范围',
                  'type': 'select',
                  'options': [
                    {
                      'value': 2,
                      'label': observed['profileComments']['selected']
                    }
                  ]
                },
                {
                  'keyName': 'privacy.comment',
                  'type': 'select',
                  'options': [
                    {
                      'value': 0,
                      'label': observed['allowedCommenters']['selected']
                    }
                  ]
                },
                {'keyName': 'mention.cloud_blacklist', 'type': 'switch'},
                {
                  'keyName': 'mention.comment_images',
                  'title': '允许评论带图',
                  'type': 'switch'
                },
                {
                  'keyName': 'city.show',
                  'title': '限制同城展示',
                  'type': 'switch',
                  'reverseValue': true
                },
              ]
            },
          ],
        };
      case '/ajax/setting/getWatermark':
        return {
          'ok': 1,
          'nickname': 1,
          'logo': 0,
          'domain': 0,
          'position': '1',
          'videoWatermark': 0,
          'experience': {'dash': true}
        };
      case '/ajax/setting/getBasicInfo':
        return {
          'ok': 1,
          'data': {
            'screen_name': nickname,
            'description': 'Example',
            'gender': 'm',
            'province': 31,
            'city': 1,
            'birthday': '1999-10-01',
            'mobile': '12345678901',
            'auth_realname': 'private'
          },
          'province': {'31': 'Shanghai'},
          'city': {
            'Shanghai': {'1': 'Huangpu'}
          }
        };
    }
    throw StateError('Unexpected read');
  }
}

void main() {
  test('summarizes the audited options and only caches approved fields',
      () async {
    final f = Fixture();
    addTearDown(f.controller.dispose);
    await f.controller.refresh();
    final summary = f.controller.summary!;
    expect(summary.values, containsPair('history', 'all'));
    expect(summary.values, containsPair('profileLikes', 'followers'));
    expect(summary.values, containsPair('profileComments', 'followers'));
    expect(summary.values, containsPair('allowedCommenters', 'everyone'));
    expect(summary.values, containsPair('localRestriction', 'on'));
    expect(summary.values, containsPair('commentFirewall', 'off'));
    expect(summary.values, containsPair('commentImages', 'on'));
    expect(summary.values, containsPair('imageWatermark', 'on'));
    expect(summary.values, containsPair('videoWatermark', 'off'));
    expect(summary.values, containsPair('watermarkPosition', 'bottomRight'));
    expect(summary.values, containsPair('location', 'Shanghai · Huangpu'));
    expect(summary.values, containsPair('nickname', 'Test account'));
    expect(f.cache['11'],
        isNot(contains(RegExp('12345678901|private|1999|dash'))));
    expect(
        f.requests.every((uri) => isWeiboApiUri(uri, site: WeiboSite.desktop)),
        isTrue);
    expect(f.requests.map((request) => request.path), [
      '/ajax/statuses/config',
      '/ajax/setting/getPrivacy',
      '/ajax/setting/getWatermark',
      '/ajax/setting/getBasicInfo',
      '/ajax/statuses/config',
    ]);
  });

  test('unknown options and hidden controls never imply a setting', () {
    final summary = OfficialSettingsSummary.fromResponses(
      privacy: {
        'data': {
          'privacy': {'status_visible': 99},
          'omit': 1
        },
        'config': [
          {
            'children': [
              {
                'keyName': 'omit',
                'title': '允许评论带图',
                'type': 'switch',
                'hidden': 1
              }
            ]
          }
        ]
      },
      watermark: {
        'ok': 1,
        'nickname': 0,
        'logo': 99,
        'position': 900,
        'videoWatermark': 'other'
      },
      profile: {
        'ok': 1,
        'data': {'gender': 'unknown', 'screen_name': 'Verified'}
      },
    );
    expect(summary.values, {'nickname': 'Verified'});
  });

  test('missing credentials retain local data without requesting Weibo',
      () async {
    final f = Fixture();
    addTearDown(f.controller.dispose);
    await f.controller.refresh();
    f.requests.clear();
    f.credential = false;
    f.owner = ('11', 1, 2);
    f.controller.accountChanged();
    await f.controller.refresh();
    expect(f.controller.summary!.values['nickname'], 'Test account');
    expect(f.controller.failed, isTrue);
    expect(f.requests, isEmpty);
  });

  test(
      'wrong desktop uid blocks reads and a changed postflight uid blocks saving',
      () async {
    final f = Fixture()..uid = '22';
    addTearDown(f.controller.dispose);
    await f.controller.refresh();
    expect(f.requests, hasLength(1));
    expect(f.controller.summary, isNull);
    f.requests.clear();
    f.uid = '11';
    f.postflightUid = '22';
    await f.controller.refresh();
    expect(f.requests, hasLength(5));
    expect(f.cache, isEmpty);
    expect(f.controller.summary, isNull);
  });

  test('an old generation cannot publish into either account', () async {
    final f = Fixture();
    addTearDown(f.controller.dispose);
    await f.controller.refresh();
    final previous = f.cache['11'];
    f.requests.clear();
    final gate = f.pause = Completer<void>();
    f.nickname = 'Discard this';
    final refresh = f.controller.refresh();
    await Future<void>.delayed(Duration.zero);
    expect(f.requests.last.path, '/ajax/setting/getPrivacy');
    f.owner = ('22', 2, 2);
    f.controller.accountChanged();
    expect(f.controller.summary, isNull);
    f.uid = '22';
    f.nickname = 'Second account';
    f.pause = null;
    await f.controller.refresh();
    gate.complete();
    await refresh;
    expect(f.cache['11'], previous);
    expect(f.controller.summary!.values['nickname'], 'Second account');
    expect(f.cache['22'], contains('Second account'));
    f.owner = null;
    f.controller.accountChanged();
    expect(f.controller.summary, isNull);
  });

  test('restores disk cache before the network and clears the owner on logout',
      () async {
    final f = Fixture();
    addTearDown(f.controller.dispose);
    await f.controller.refresh();
    f.cache['22'] = 'other account';
    final reopened = WeiboOfficialSettings(
      owner: () => f.owner,
      hasDesktopCredential: () => f.credential,
      getJson: f.fetch,
      readCache: (uid) async => f.cache[uid],
      deleteCache: (uid) async => f.cache.remove(uid),
    );
    addTearDown(reopened.dispose);
    final gate = f.pause = Completer<void>();
    final refresh = reopened.refresh();
    await Future<void>.delayed(Duration.zero);
    expect(reopened.loading, isTrue);
    expect(reopened.stale, isTrue);
    expect(reopened.updated, isNotNull);
    expect(reopened.summary!.values['nickname'], 'Test account');
    f.owner = null;
    reopened.accountChanged();
    await reopened.clearCache('11');
    gate.complete();
    await refresh;
    expect(reopened.summary, isNull);
    expect(f.cache, {'22': 'other account'});
  });

  testWidgets(
      'read-only groups show cached data offline and manual refresh updates it',
      (tester) async {
    final f = Fixture();
    addTearDown(f.controller.dispose);
    await f.controller.refresh();
    f.owner = ('11', 2, 2);
    f.offline = true;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: WeiboOfficialSettingsPage(settings: f.controller),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Test account'), findsOneWidget);
    expect(
        find.text('Couldn’t refresh. Showing saved settings.'), findsOneWidget);
    expect(
        tester
            .widgetList<AppSection>(find.byType(AppSection))
            .map((section) => section.title),
        containsAll(['Basic profile', 'Privacy and comments']));
    await tester.scrollUntilVisible(find.text('Post watermarks'), 300);
    expect(find.widgetWithText(AppSection, 'Post watermarks'), findsOneWidget);
    expect(
        tester
            .widgetList<AppRow>(find.byType(AppRow))
            .where((row) => row.value != null)
            .every((row) => row.onTap == null),
        isTrue);
    expect(find.byType(Switch), findsNothing);
    f.offline = false;
    f.nickname = 'Updated account';
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Updated account'), -300);
    expect(find.text('Updated account'), findsOneWidget);
    expect(find.text('Test account'), findsNothing);
  });
}
