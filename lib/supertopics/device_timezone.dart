import 'dart:async';

import 'package:flutter/services.dart';

const _deviceInfo = MethodChannel('weibo/device_info');
final _timezonePath = RegExp(r'^[A-Za-z][A-Za-z0-9_+-]*(/[A-Za-z0-9_+-]+)+$');
const _timezoneRegions = {
  'Africa',
  'America',
  'Antarctica',
  'Arctic',
  'Asia',
  'Atlantic',
  'Australia',
  'Europe',
  'Indian',
  'Pacific',
  'Etc',
  'US',
  'Canada',
  'Brazil',
  'Chile',
  'Mexico',
};

/// Native code checks membership in the OS timezone database. This extra shape
/// check rejects offsets, local abbreviations, sentinels and malformed responses.
bool isValidDeviceTimezone(String value) =>
    value == 'UTC' ||
    value == 'GMT' ||
    (value.length <= 128 &&
        value.trim() == value &&
        value != 'Etc/Unknown' &&
        _timezonePath.hasMatch(value) &&
        _timezoneRegions.contains(value.split('/').first));

/// Reads afresh because the device timezone can change while the app is running.
/// Missing native support never substitutes an ambiguous DateTime timezoneName.
Future<String> deviceTimezone() async {
  try {
    final value = await _deviceInfo
        .invokeMethod<Object?>('timezone')
        .timeout(const Duration(seconds: 2));
    return value is String && isValidDeviceTimezone(value) ? value : '';
  } on MissingPluginException {
    return '';
  } on PlatformException {
    return '';
  } on TimeoutException {
    return '';
  }
}
