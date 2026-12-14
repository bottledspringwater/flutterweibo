import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/settings/official_profile.dart';
import 'package:flutterweibo/settings/official_profile_settings.dart';

Map<String, dynamic> profileFixture() => {
      'ok': 1,
      'data': {
        'screen_name': 'Original',
        'description': 'Before',
        'gender': 'f',
        'birthday': '2000-02-29',
        'birthday_visible': 2,
        'single': '0',
        'province': '11',
        'city': '1',
        'hometown_province': '11',
        'hometown_city': '1',
        'future': 97
      },
      'province': {'11': '北京', '31': '上海'},
      'city': {
        '北京': {'1': '东城', '2': '西城'},
        '上海': {'1': '黄浦'}
      },
      'verify': {
        'education': {'status': 1}
      },
    };

void main() {
  test('region choices use province labels to select the supplied city catalog',
      () {
    final profile = OfficialProfile.fromJson(profileFixture());
    expect(profile.citiesFor('11'), {'1': '东城', '2': '西城'});
    expect(profile.citiesFor('unknown'), isEmpty);
    expect(profile.toJson()['data']['future'], 97);
  });

  test('description clear sends desc_empty and confirms by rereading',
      () async {
    final json = profileFixture();
    final calls = <(String, Map<String, dynamic>)>[];
    final settings = OfficialProfileSettings(
        owner: () => ('1', 1, 2),
        getJson: (uri) async =>
            uri.path == '/ajax/statuses/config' ? {'ok': 1, 'data': '1'} : json,
        guardedPostJson: (uri, body, beforeSend) async {
          beforeSend();
          calls.add((uri.path, body));
          (json['data'] as Map)['description'] = '';
          return {'ok': 1};
        });
    addTearDown(settings.dispose);
    await settings.refresh();
    expect(await settings.save({'description': ''}), isTrue);
    expect(calls, hasLength(1));
    expect(calls.single.$1, '/ajax/setting/updateProfileBasic');
    expect(calls.single.$2, {'description': '', 'desc_empty': true});
    expect(settings.profile!.text('description'), '');
    expect(settings.writeUnconfirmed, false);
  });

  test('forced nickname branch checks nested success and rereads', () async {
    final json = profileFixture();
    final calls = <String>[];
    final settings = OfficialProfileSettings(
        owner: () => ('1', 1, 2),
        now: () => DateTime.utc(2026),
        getJson: (uri) async => switch (uri.path) {
              '/ajax/statuses/config' => {'ok': 1, 'data': '1'},
              '/ajax/setting/checkNickNameVaild' => {
                  'ok': 1,
                  'data': {
                    'code': '10000',
                    'data': {'valid_time': '2027-01-01', 'is_modify': 'no'}
                  }
                },
              _ => json,
            },
        guardedPostJson: (uri, body, beforeSend) async {
          beforeSend();
          calls.add(uri.path);
          expect(body, {'nickname': 'Updated'});
          (json['data'] as Map)['screen_name'] = 'Updated';
          return {
            'ok': 1,
            'data': {'code': '10000', 'data': {}}
          };
        });
    addTearDown(settings.dispose);
    await settings.refresh();
    expect(await settings.save({'screen_name': 'Updated'}), true);
    expect(calls, ['/ajax/setting/updateNickNameVaild']);
  });

  test('nickname nested errors cannot be reported as saved', () async {
    final settings = OfficialProfileSettings(
        owner: () => ('1', 1, 2),
        now: () => DateTime.utc(2026),
        getJson: (uri) async => switch (uri.path) {
              '/ajax/statuses/config' => {'ok': 1, 'data': '1'},
              '/ajax/setting/checkNickNameVaild' => {
                  'ok': 1,
                  'data': {
                    'code': '10000',
                    'data': {'valid_time': '2027-01-01', 'is_modify': 'no'}
                  }
                },
              _ => profileFixture(),
            },
        guardedPostJson: (_, __, beforeSend) async {
          beforeSend();
          return {
            'ok': 1,
            'data': {
              'code': '10000',
              'data': {'error': 'Rejected'}
            }
          };
        });
    addTearDown(settings.dispose);
    await settings.refresh();
    expect(await settings.save({'screen_name': 'Updated'}), false);
    expect(settings.saveFailed, true);
    expect(settings.profile!.text('screen_name'), 'Original');
  });

  test('readback mismatch locks writes until an explicit refresh', () async {
    var writes = 0;
    final settings = OfficialProfileSettings(
        owner: () => ('1', 1, 2),
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : profileFixture(),
        guardedPostJson: (_, __, beforeSend) async {
          beforeSend();
          writes++;
          return {'ok': 1};
        });
    addTearDown(settings.dispose);
    await settings.refresh();
    expect(await settings.save({'description': 'New'}), false);
    expect(settings.writeUnconfirmed, true);
    expect(await settings.save({'description': 'New'}), false);
    expect(writes, 1);
    await settings.refresh();
    expect(settings.writeUnconfirmed, false);
  });

  test('region mismatch and invalid calendar days never dispatch writes',
      () async {
    var writes = 0;
    final settings = OfficialProfileSettings(
        owner: () => ('1', 1, 2),
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : profileFixture(),
        guardedPostJson: (_, __, beforeSend) async {
          beforeSend();
          writes++;
          return {'ok': 1};
        });
    addTearDown(settings.dispose);
    await settings.refresh();
    expect(await settings.save({'province': '31', 'city': '2'}), false);
    expect(await settings.save({'birthday': '2001-02-29'}), false);
    expect(writes, 0);
  });

  test('desktop identity is checked again immediately before writing',
      () async {
    var uid = '1';
    var writes = 0;
    final settings = OfficialProfileSettings(
        owner: () => ('1', 1, 2),
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': uid}
            : profileFixture(),
        guardedPostJson: (_, __, beforeSend) async {
          beforeSend();
          writes++;
          return {'ok': 1};
        });
    addTearDown(settings.dispose);
    await settings.refresh();
    uid = 'other';
    expect(await settings.save({'gender': 'm'}), false);
    expect(writes, 0);
  });

  test('account switch discards a late profile read', () async {
    (String, int, int)? owner = ('1', 1, 2);
    final response = Completer<Map<String, dynamic>>();
    final settings = OfficialProfileSettings(
        owner: () => owner,
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : response.future,
        guardedPostJson: (_, __, beforeSend) async {
          beforeSend();
          return {'ok': 1};
        });
    addTearDown(settings.dispose);
    final pending = settings.refresh();
    await Future<void>.delayed(Duration.zero);
    owner = ('2', 3, 4);
    settings.accountChanged();
    response.complete(profileFixture());
    await pending;
    expect(settings.profile, isNull);
  });
  test(
      'unknown write responses stay unconfirmed and are never retried automatically',
      () async {
    var writes = 0;
    final settings = OfficialProfileSettings(
        owner: () => ('1', 1, 2),
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : profileFixture(),
        guardedPostJson: (_, __, beforeSend) async {
          beforeSend();
          writes++;
          return {'unexpected': 1};
        });
    addTearDown(settings.dispose);
    await settings.refresh();
    expect(await settings.save({'description': 'New'}), false);
    expect(settings.writeUnconfirmed, true);
    expect(await settings.save({'description': 'New'}), false);
    expect(writes, 1);
  });

  test(
      'transport guard prevents a write after a session changes while preparing it',
      () async {
    (String, int, int)? owner = ('1', 1, 2);
    var writes = 0;
    final settings = OfficialProfileSettings(
        owner: () => owner,
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : profileFixture(),
        guardedPostJson: (_, __, beforeSend) async {
          owner = ('1', 1, 3);
          beforeSend();
          writes++;
          return {'ok': 1};
        });
    addTearDown(settings.dispose);
    await settings.refresh();
    expect(await settings.save({'description': 'New'}), false);
    expect(settings.profile, isNull);
    expect(writes, 0);
  });

  test('birthday save preserves visibility and sends only its changed value',
      () async {
    final json = profileFixture();
    final writes = <Map<String, dynamic>>[];
    final settings = OfficialProfileSettings(
        owner: () => ('1', 1, 2),
        getJson: (uri) async =>
            uri.path == '/ajax/statuses/config' ? {'ok': 1, 'data': '1'} : json,
        guardedPostJson: (_, body, beforeSend) async {
          beforeSend();
          writes.add(Map.of(body));
          (json['data'] as Map)['birthday'] = body['birthday'];
          return {'ok': 1};
        });
    addTearDown(settings.dispose);
    await settings.refresh();
    expect(await settings.save({'birthday': '2004-02-29'}), true);
    expect(writes, [
      {'birthday': '2004-02-29'}
    ]);
    expect(settings.profile!.value('birthday_visible'), 2);
  });

  test('a province without a city catalog accepts only the province field',
      () async {
    final json = profileFixture();
    (json['province'] as Map)['400'] = '海外';
    final writes = <Map<String, dynamic>>[];
    final settings = OfficialProfileSettings(
        owner: () => ('1', 1, 2),
        getJson: (uri) async =>
            uri.path == '/ajax/statuses/config' ? {'ok': 1, 'data': '1'} : json,
        guardedPostJson: (_, body, beforeSend) async {
          beforeSend();
          writes.add(Map.of(body));
          (json['data'] as Map)['province'] = body['province'];
          return {'ok': 1};
        });
    addTearDown(settings.dispose);
    await settings.refresh();
    expect(await settings.save({'province': '400', 'gender': 'm'}), false);
    expect(await settings.save({'province': '400'}), true);
    expect(writes, [
      {'province': '400'}
    ]);
  });
  test('server editing restrictions remain available to the user', () async {
    final settings = OfficialProfileSettings(
        owner: () => ('1', 1, 2),
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : profileFixture(),
        guardedPostJson: (_, __, beforeSend) async {
          beforeSend();
          return {'ok': 0, 'msg': '本月修改次数已用完'};
        });
    addTearDown(settings.dispose);
    await settings.refresh();
    expect(await settings.save({'description': 'New'}), false);
    expect(settings.saveMessage, '本月修改次数已用完');
    expect(settings.writeUnconfirmed, false);
  });
}
