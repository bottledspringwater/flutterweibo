import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/settings/official_preferences.dart';
import 'package:flutterweibo/settings/official_preferences_settings.dart';

Map<String, dynamic> privacyFixture() => {
      'ok': 1,
      'data': {
        'privacy': {'comment': 0, 'privacy_type': -1, 'status_visible': 0},
        'mention': {'green_mode': 0},
        'extra': {'future': 9},
      },
      'config': [
        {
          'title': '隐私',
          'children': [
            {
              'type': 'select',
              'keyName': 'privacy.comment',
              'title': '谁能评论',
              'options': [
                {'value': 0, 'label': '所有人'},
                {'value': 1, 'label': '我关注的人'}
              ],
            },
            {'type': 'switch', 'keyName': 'mention.unknown', 'title': '未知设置'},
          ],
        },
      ],
    };
Map<String, dynamic> watermarkFixture() => {
      'ok': 1,
      'nickname': 1,
      'logo': 1,
      'domain': 1,
      'position': 1,
      'videoWatermark': 0,
      'future': 7,
    };

void main() {
  test('privacy uses returned options and preserves unknown values', () {
    final prefs = OfficialPrivacyPreferences.fromJson(privacyFixture());
    final comment = prefs.items.first;
    expect(comment.currentLabel, '所有人');
    expect(comment.options.map((o) => o.label), ['所有人', '我关注的人', '我的粉丝']);
    expect(prefs.items.last.switchValue, isNull);
    expect(prefs.toJson()['data']['extra']['future'], 9);
    final fixture = privacyFixture();
    (fixture['data'] as Map)['privacy']['comment'] = 97;
    expect(
        OfficialPrivacyPreferences.fromJson(fixture).items.first.currentLabel,
        isNull);
  });

  test('watermark never treats missing or future flags as disabled', () {
    final known = OfficialWatermarkPreferences.fromJson(watermarkFixture());
    expect(known.imageEnabled, true);
    expect(known.videoEnabled, false);
    expect(known.position, 1);
    expect(known.toJson()['future'], 7);
    expect(
        OfficialWatermarkPreferences.fromJson({'ok': 1, 'nickname': 0})
            .imageEnabled,
        isNull);
    final unknown = OfficialWatermarkPreferences.fromJson({
      'ok': 1,
      'nickname': 0,
      'logo': 0,
      'domain': 9,
      'videoWatermark': 2,
    });
    expect(unknown.imageEnabled, isNull);
    expect(unknown.videoEnabled, isNull);
  });

  test('wrong desktop identity prevents all settings reads', () async {
    final paths = <String>[];
    final api = OfficialPreferencesApi((uri) async {
      paths.add(uri.path);
      return {'ok': 1, 'data': 'other'};
    });
    await expectLater(api.fetch('1'), throwsException);
    expect(paths, ['/ajax/statuses/config']);
  });

  test('malformed privacy cannot be accepted as empty official choices', () {
    expect(
        () => OfficialPrivacyPreferences.fromJson(
            {'ok': 1, 'data': {}, 'config': []}),
        throwsFormatException);
  });

  test('cached snapshot retains checked time and becomes stale offline',
      () async {
    String? saved;
    var online = true;
    final checked = DateTime.utc(2026, 12, 2);
    Future<Map<String, dynamic>> request(Uri uri) async {
      if (!online) throw StateError('offline');
      return switch (uri.path) {
        '/ajax/statuses/config' => {'ok': 1, 'data': '1'},
        '/ajax/setting/getPrivacy' => privacyFixture(),
        '/ajax/setting/getWatermark' => watermarkFixture(),
        _ => throw StateError('Unexpected route'),
      };
    }

    final first = OfficialPreferencesSettings(
        owner: () => ('1', 1, 2),
        getJson: request,
        readCache: (_) async => saved,
        writeCache: (_, value) async => saved = value,
        now: () => checked);
    addTearDown(first.dispose);
    await first.refresh();
    expect(first.checkedAt, checked);
    expect(first.stale, false);
    online = false;
    final restored = OfficialPreferencesSettings(
        owner: () => ('1', 1, 2),
        getJson: request,
        readCache: (_) async => saved,
        writeCache: (_, __) async {});
    addTearDown(restored.dispose);
    await restored.refresh();
    expect(restored.preferences!.watermark.imageEnabled, true);
    expect(restored.checkedAt, checked);
    expect(restored.stale, true);
    expect(restored.failed, true);
  });

  test('cache from another session generation cannot become a snapshot',
      () async {
    final saved = jsonEncode({
      'uid': '1',
      'mobileGeneration': 1,
      'desktopGeneration': 2,
      'checkedAt': '2026-12-02T00:00:00.000Z',
      'privacy': privacyFixture(),
      'watermark': watermarkFixture()
    });
    final settings = OfficialPreferencesSettings(
        owner: () => ('1', 3, 4),
        getJson: (_) async => throw StateError('offline'),
        readCache: (_) async => saved,
        writeCache: (_, __) async {});
    addTearDown(settings.dispose);
    await settings.refresh();
    expect(settings.preferences, isNull);
    expect(settings.checkedAt, isNull);
  });

  test('late request cannot expose settings or save cache after account change',
      () async {
    (String, int, int)? owner = ('1', 1, 2);
    final response = Completer<Map<String, dynamic>>();
    var writes = 0;
    final settings = OfficialPreferencesSettings(
        owner: () => owner,
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : response.future,
        readCache: (_) async => null,
        writeCache: (_, __) async => writes++);
    addTearDown(settings.dispose);
    final pending = settings.refresh();
    await Future<void>.delayed(Duration.zero);
    owner = ('2', 3, 4);
    expect(settings.preferences, isNull);
    expect(settings.checkedAt, isNull);
    settings.accountChanged();
    response.complete(privacyFixture());
    await pending;
    expect(settings.preferences, isNull);
    expect(writes, 0);
  });
}
