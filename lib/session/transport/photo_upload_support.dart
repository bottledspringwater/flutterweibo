/// Pure helpers for photo uploads: MIME mapping, size/format validation, and
/// parsing of the desktop picupload responses.
library;

import 'dart:convert';
import 'dart:math' show Random;
import 'dart:typed_data' show Uint8List;

import 'package:crypto/crypto.dart' show md5;
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../detail/photo_upload_processor.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';

const photoUploadMime = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'bmp': 'image/bmp',
};

/// Formats the mobile chat upload endpoint accepts.
const chatPhotoFormats = {'jpg', 'jpeg', 'png', 'gif'};

final _desktopPhotoPid = RegExp(r'^[A-Za-z0-9_-]+$');

/// A picupload body that is really a login redirect or login page.
final desktopPhotoLoginResponse = RegExp(
  r'\bA00006\b|(?:https?:)?//(?:passport\.weibo\.com|login\.sina\.com\.cn)(?:[/:?]|\b)|(?:https?:)?//weibo\.com/login\b',
  caseSensitive: false,
);

final _multipartRandom = Random.secure();

String nextMultipartBoundary() =>
    'weibo-${_multipartRandom.nextInt(1 << 32)}-${_multipartRandom.nextInt(1 << 32)}';

bool _startsWithJsonValue(String trimmed) {
  final first = trimmed.codeUnitAt(0);
  return first == 0x7b /* { */ ||
      first == 0x5b /* [ */ ||
      first == 0x22 /* " */ ||
      first == 0x2d /* - */ ||
      (first >= 0x30 && first <= 0x39) /* 0-9 */ ||
      first == 0x74 /* t */ ||
      first == 0x66 /* f */ ||
      first == 0x6e /* n */;
}

Map<String, dynamic>? desktopPhotoUploadJson(String body) {
  final trimmed = body.trim();
  if (trimmed.isEmpty) return null;
  if (_startsWithJsonValue(trimmed)) {
    try {
      final decoded = jsonDecode(trimmed);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      // Unwrap JSONP/HTML callbacks or trailing noise around a JSON object.
    }
  }
  final start = trimmed.indexOf('{');
  final end = trimmed.lastIndexOf('}');
  if (start < 0 || end <= start || (start == 0 && end == trimmed.length - 1)) {
    return null;
  }
  try {
    final decoded = jsonDecode(trimmed.substring(start, end + 1));
    return decoded is Map<String, dynamic> ? decoded : null;
  } on FormatException {
    return null;
  }
}

@visibleForTesting
String? parseDesktopPicUploadPid(String body) =>
    desktopPhotoUploadPid(desktopPhotoUploadJson(body));

String? _validDesktopPhotoPid(Object? candidate) =>
    candidate is String && _desktopPhotoPid.hasMatch(candidate)
        ? candidate
        : null;

String? desktopPhotoUploadPid(Map<String, dynamic>? json) {
  if (json == null ||
      json['ret'] == false ||
      json['ok'] == 0 ||
      json['ok'] == '0' ||
      json['ok'] == false) {
    return null;
  }
  Object? field(Object? map, String key) => map is Map ? map[key] : null;
  final data = json['data'];
  final pics = field(data, 'pics');
  final pic1Pid = _validDesktopPhotoPid(field(field(pics, 'pic_1'), 'pid'));
  if (pic1Pid != null) return pic1Pid;
  if (pics is Map) {
    for (final pic in pics.values) {
      final pid = _validDesktopPhotoPid(field(pic, 'pid'));
      if (pid != null) return pid;
    }
  }
  return _validDesktopPhotoPid(field(json['pic'], 'pid')) ??
      _validDesktopPhotoPid(field(data, 'pid')) ??
      _validDesktopPhotoPid(json['pid']) ??
      _validDesktopPhotoPid(json['pic_id']);
}

/// Isolate entry point computing the CRC32 and MD5 picupload requires.
(int, String) desktopPhotoDigests(Uint8List bytes) =>
    (photoUploadCrc32(bytes), md5.convert(bytes).toString());

String uploadPhotoType(
  Uint8List bytes,
  String? format, {
  required int maxBytes,
}) {
  if (bytes.isEmpty || bytes.length >= maxBytes) {
    throw const FeedException(Copy.composerPhotoTooLarge);
  }
  final extension = format ?? detectUploadPhotoFormat(bytes);
  if (extension == null || !photoUploadMime.containsKey(extension)) {
    throw const FeedException(Copy.composerUnsupportedPhoto);
  }
  return extension;
}
