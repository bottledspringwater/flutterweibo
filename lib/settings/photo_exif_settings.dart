import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'app_preferences_store.dart';

/// Privacy preference controlling whether EXIF/XMP/IPTC metadata is stripped
/// from photos before uploading to Weibo.
abstract final class PhotoExifSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.privacy.strip_photo_exif';
  static final _enabled = ValueNotifier(false);

  static ValueListenable<bool> get enabled => _enabled;

  static Future<void> load() async {
    try {
      _enabled.value =
          await AppPreferencesStore.instance.read(_key, legacy: _storage) ==
              'true';
    } catch (_) {
      _enabled.value = false;
    }
  }

  static Future<void> setEnabled(bool enabled) async {
    await AppPreferencesStore.instance.write(_key, '$enabled', legacy: _storage);
    _enabled.value = enabled;
  }

  @visibleForTesting
  static void resetForTest({bool enabled = false}) {
    _enabled.value = enabled;
  }
}

/// Losslessly removes EXIF, XMP, IPTC, comment, and ancillary metadata segments
/// from JPEG, PNG, and WebP images while preserving pixel data and ICC profiles.
///
/// Returns [bytes] unchanged for unsupported formats or malformed inputs.
Uint8List stripImageExif(Uint8List bytes) {
  if (_isJpeg(bytes)) return _stripJpeg(bytes);
  if (_isPng(bytes)) return _stripPng(bytes);
  if (_isWebp(bytes)) return _stripWebp(bytes);
  return bytes;
}

bool _isJpeg(Uint8List bytes) =>
    bytes.length >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8;

bool _isPng(Uint8List bytes) =>
    bytes.length >= 8 &&
    bytes[0] == 0x89 &&
    bytes[1] == 0x50 &&
    bytes[2] == 0x4E &&
    bytes[3] == 0x47 &&
    bytes[4] == 0x0D &&
    bytes[5] == 0x0A &&
    bytes[6] == 0x1A &&
    bytes[7] == 0x0A;

bool _isWebp(Uint8List bytes) =>
    bytes.length >= 12 &&
    bytes[0] == 0x52 && // R
    bytes[1] == 0x49 && // I
    bytes[2] == 0x46 && // F
    bytes[3] == 0x46 && // F
    bytes[8] == 0x57 && // W
    bytes[9] == 0x45 && // E
    bytes[10] == 0x42 && // B
    bytes[11] == 0x50; // P

Uint8List _stripJpeg(Uint8List bytes) {
  final out = BytesBuilder(copy: false)..add(bytes.sublist(0, 2));
  var offset = 2;
  var strippedAny = false;

  while (offset < bytes.length) {
    if (bytes[offset] != 0xFF) return bytes;
    while (offset < bytes.length && bytes[offset] == 0xFF) {
      offset++;
    }
    if (offset >= bytes.length) return bytes;
    final marker = bytes[offset++];
    final segmentStart = offset - 2;

    // Standalone markers with no length field.
    if (marker == 0x00 || (marker >= 0xD0 && marker <= 0xD9)) {
      if (marker == 0xD9) {
        out.add(bytes.sublist(segmentStart, offset));
        if (offset < bytes.length) out.add(bytes.sublist(offset));
        return strippedAny ? out.takeBytes() : bytes;
      }
      out.add(bytes.sublist(segmentStart, offset));
      continue;
    }

    // Start Of Scan: copy SOS header and all trailing entropy-coded image data.
    if (marker == 0xDA) {
      out.add(bytes.sublist(segmentStart));
      return strippedAny ? out.takeBytes() : bytes;
    }

    if (offset + 2 > bytes.length) return bytes;
    final segLength = (bytes[offset] << 8) | bytes[offset + 1];
    if (segLength < 2 || offset + segLength > bytes.length) return bytes;
    final segmentEnd = offset + segLength;

    final isApp1 = marker == 0xE1;
    final isApp3To15 = marker >= 0xE3 && marker <= 0xEF;
    final isComment = marker == 0xFE;
    var isNonIccApp2 = false;
    if (marker == 0xE2) {
      const iccHeader = 'ICC_PROFILE\x00';
      final payloadStart = offset + 2;
      if (segmentEnd - payloadStart < iccHeader.length) {
        isNonIccApp2 = true;
      } else {
        for (var i = 0; i < iccHeader.length; i++) {
          if (bytes[payloadStart + i] != iccHeader.codeUnitAt(i)) {
            isNonIccApp2 = true;
            break;
          }
        }
      }
    }

    if (isApp1 || isApp3To15 || isComment || isNonIccApp2) {
      strippedAny = true;
    } else {
      out.add(bytes.sublist(segmentStart, segmentEnd));
    }
    offset = segmentEnd;
  }

  return strippedAny ? out.takeBytes() : bytes;
}

Uint8List _stripPng(Uint8List bytes) {
  const metadataChunks = {'eXIf', 'tEXt', 'iTXt', 'zTXt', 'tIME'};
  final out = BytesBuilder(copy: false)..add(bytes.sublist(0, 8));
  final data = ByteData.sublistView(bytes);
  var offset = 8;
  var strippedAny = false;

  while (offset < bytes.length) {
    if (offset + 12 > bytes.length) return bytes;
    final length = data.getUint32(offset, Endian.big);
    final total = 12 + length;
    if (length > bytes.length || offset + total > bytes.length) return bytes;
    final type = String.fromCharCodes(bytes, offset + 4, offset + 8);
    if (metadataChunks.contains(type)) {
      strippedAny = true;
    } else {
      out.add(bytes.sublist(offset, offset + total));
    }
    offset += total;
    if (type == 'IEND') {
      if (offset < bytes.length) out.add(bytes.sublist(offset));
      break;
    }
  }

  return strippedAny ? out.takeBytes() : bytes;
}

Uint8List _stripWebp(Uint8List bytes) {
  final out = BytesBuilder(copy: false)..add(bytes.sublist(0, 12));
  final data = ByteData.sublistView(bytes);
  var offset = 12;
  var strippedAny = false;

  while (offset < bytes.length) {
    if (offset + 8 > bytes.length) return bytes;
    final fourCc = String.fromCharCodes(bytes, offset, offset + 4);
    final payloadSize = data.getUint32(offset + 4, Endian.little);
    final paddedSize = payloadSize + (payloadSize.isOdd ? 1 : 0);
    final chunkEnd = offset + 8 + paddedSize;
    if (payloadSize > bytes.length || chunkEnd > bytes.length) return bytes;

    if (fourCc == 'EXIF' || fourCc == 'XMP ') {
      strippedAny = true;
    } else if (fourCc == 'VP8X' && payloadSize >= 10) {
      final chunk = Uint8List.fromList(bytes.sublist(offset, chunkEnd));
      final clearedFlags = chunk[8] & ~0x0C; // Clear EXIF (0x08) and XMP (0x04).
      if (clearedFlags != chunk[8]) {
        chunk[8] = clearedFlags;
        strippedAny = true;
      }
      out.add(chunk);
    } else {
      out.add(bytes.sublist(offset, chunkEnd));
    }
    offset = chunkEnd;
  }

  if (!strippedAny) return bytes;
  final result = out.takeBytes();
  ByteData.sublistView(result).setUint32(4, result.length - 8, Endian.little);
  return result;
}
