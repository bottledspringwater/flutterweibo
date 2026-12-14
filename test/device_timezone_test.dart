import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/supertopics/device_timezone.dart';
import 'package:flutterweibo/supertopics/supertopic_actions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('weibo/device_info');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('reads device timezone from native channel without arguments', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'timezone');
      expect(call.arguments, isNull);
      return 'Asia/Shanghai';
    });
    expect(await deviceTimezone(), 'Asia/Shanghai');
  });
  test('accepts region subregions and UTC identifiers', () {
    for (final zone in [
      'Asia/Shanghai',
      'America/Argentina/Buenos_Aires',
      'America/Port-au-Prince',
      'Etc/GMT+8',
      'Etc/UTC',
      'UTC',
      'GMT'
    ]) {
      expect(isValidDeviceTimezone(zone), true, reason: zone);
    }
  });
  test(
      'rejects offset names ambiguous abbreviations malformed and empty values',
      () {
    for (final zone in [
      '',
      ' ',
      'CST',
      'GMT+08:00',
      '+08:00',
      'Asia',
      'Asia/',
      '/Shanghai',
      'Asia//Shanghai',
      'Mars/Olympus',
      'Asia/../Shanghai',
      'Asia/Shanghai\n',
      'Etc/Unknown',
      'Asia/Shanghai?x=1'
    ]) {
      expect(isValidDeviceTimezone(zone), false, reason: zone);
    }
  });
  test('missing platform implementation fails safely', () async {
    expect(await deviceTimezone(), '');
  });
  test('platform failure and malformed response fail safely', () async {
    messenger.setMockMethodCallHandler(
        channel, (_) async => throw PlatformException(code: 'unavailable'));
    expect(await deviceTimezone(), '');
    for (final result in [null, 8, {}, 'CST', 'GMT+08:00', 'Asia/Shanghai\n']) {
      messenger.setMockMethodCallHandler(channel, (_) async => result);
      expect(await deviceTimezone(), '');
    }
  });
  test('timezone is read afresh after the device timezone changes', () async {
    var zone = 'Asia/Shanghai';
    messenger.setMockMethodCallHandler(channel, (_) async => zone);
    expect(await deviceTimezone(), zone);
    zone = 'Europe/London';
    expect(await deviceTimezone(), zone);
  });
  test('unavailable timezone disables only check-in capability', () async {
    const topic = '1008080123456789abcdef0123456789abcdef';
    final posts = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'uid': '7', 'login': true, 'st': 'test'}
      },
      postForm: (uri, fields) async => throw StateError('No real writes'),
      desktopGetJson: (uri) async {
        if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '7'};
        if (uri.path.endsWith('/extend'))
          return {
            'is_followed': true,
            'is_checked': false,
            'follow_btn_text': '已关注'
          };
        return {
          'header': {
            'data': {'oid': '1022:$topic', 'nick': 'Topic'}
          },
          'items': []
        };
      },
      desktopPostForm: (uri, fields) async =>
          throw StateError('No real writes'),
    );
    for (final zone in ['', 'CST', 'GMT+08:00']) {
      final api = SuperTopicActionsApi(
          postActions: posts,
          timezone: zone,
          platform: 'Android',
          userAgent: 'test');
      final state = await api.readState(topic, expectedUid: '7');
      expect(state.canCheckIn, false);
      expect(state.canFollow, true);
      expect(state.canPublish, true);
    }
    final api = SuperTopicActionsApi(
        postActions: posts,
        timezone: 'Asia/Shanghai',
        platform: 'Android',
        userAgent: 'test');
    expect((await api.readState(topic, expectedUid: '7')).canCheckIn, true);
  });
}
