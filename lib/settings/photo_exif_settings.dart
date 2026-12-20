import 'dart:math';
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
  static int _revision = 0;
  static bool _persistedEnabled = false;
  static Future<void> _writes = Future.value();

  static ValueListenable<bool> get enabled => _enabled;

  static Future<void> load() async {
    final revision = _revision;
    try {
      await _writes;
      if (revision != _revision) return;
      final saved =
          await AppPreferencesStore.instance.read(_key, legacy: _storage);
      if (revision != _revision) return;
      final value = saved == 'true';
      _persistedEnabled = value;
      _enabled.value = value;
    } catch (_) {
      if (revision != _revision) return;
      _persistedEnabled = false;
      _enabled.value = false;
    }
  }

  static Future<void> setEnabled(bool enabled) async {
    final revision = ++_revision;
    _enabled.value = enabled;
    final operation = _writes.then((_) async {
      await AppPreferencesStore.instance
          .write(_key, '$enabled', legacy: _storage);
      _persistedEnabled = enabled;
    });
    _writes = operation.catchError((Object _) {});
    try {
      await operation;
    } catch (_) {
      if (revision == _revision) {
        _enabled.value = _persistedEnabled;
      }
      rethrow;
    }
  }

  @visibleForTesting
  static void resetForTest({bool enabled = false}) {
    _revision++;
    _writes = Future.value();
    _persistedEnabled = enabled;
    _enabled.value = enabled;
  }
}

/// Losslessly removes EXIF, XMP, IPTC, comment, and ancillary metadata segments
/// from JPEG, PNG, WebP, and GIF images while preserving pixel data, ICC
/// profiles, and sanitized JPEG orientation.
///
/// Returns [bytes] unchanged for unsupported formats or malformed inputs.
Uint8List stripImageExif(Uint8List bytes) =>
    _stripImageMetadata(bytes, strict: false);

/// Like [stripImageExif], but fails closed by throwing a [FormatException] on
/// unsupported image formats or malformed/truncated inputs.
Uint8List stripImageExifStrict(Uint8List bytes) =>
    _stripImageMetadata(bytes, strict: true);

Uint8List _stripImageMetadata(Uint8List bytes, {required bool strict}) {
  if (_isJpeg(bytes)) return _stripJpeg(bytes, strict: strict);
  if (_isPng(bytes)) return _stripPng(bytes, strict: strict);
  if (_isWebp(bytes)) return _stripWebp(bytes, strict: strict);
  if (_isGif(bytes)) return _stripGif(bytes, strict: strict);
  if (strict) throw const FormatException('Unsupported image format');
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

bool _isGif(Uint8List bytes) =>
    bytes.length >= 6 &&
    bytes[0] == 0x47 && // G
    bytes[1] == 0x49 && // I
    bytes[2] == 0x46 && // F
    bytes[3] == 0x38 && // 8
    (bytes[4] == 0x37 || bytes[4] == 0x39) && // 7 or 9
    bytes[5] == 0x61; // a

bool _matchesAscii(Uint8List bytes, int start, int end, String prefix) {
  if (end - start < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (bytes[start + i] != prefix.codeUnitAt(i)) return false;
  }
  return true;
}

bool _bytesEqualRange(
  Uint8List bytes,
  int start,
  int end,
  Uint8List other,
) {
  if (end - start != other.length) return false;
  for (var i = 0; i < other.length; i++) {
    if (bytes[start + i] != other[i]) return false;
  }
  return true;
}

int? _extractJpegExifOrientation(
  Uint8List bytes,
  int payloadStart,
  int segmentEnd,
) {
  if (!_matchesAscii(bytes, payloadStart, segmentEnd, 'Exif\x00\x00')) {
    return null;
  }
  final tiffStart = payloadStart + 6;
  if (segmentEnd - tiffStart < 8) return null;
  final Endian endian;
  if (bytes[tiffStart] == 0x49 && bytes[tiffStart + 1] == 0x49) {
    endian = Endian.little;
  } else if (bytes[tiffStart] == 0x4D && bytes[tiffStart + 1] == 0x4D) {
    endian = Endian.big;
  } else {
    return null;
  }
  final data = ByteData.sublistView(bytes);
  if (data.getUint16(tiffStart + 2, endian) != 42) return null;
  final ifd0Offset = data.getUint32(tiffStart + 4, endian);
  if (ifd0Offset < 8 || ifd0Offset > segmentEnd - tiffStart - 2) return null;
  final ifd0 = tiffStart + ifd0Offset;
  final entryCount = data.getUint16(ifd0, endian);
  final maxEntries = (segmentEnd - ifd0 - 2) ~/ 12;
  final count = min(entryCount, maxEntries);
  for (var i = 0; i < count; i++) {
    final entry = ifd0 + 2 + i * 12;
    if (data.getUint16(entry, endian) != 0x0112) continue;
    final type = data.getUint16(entry + 2, endian);
    final valueCount = data.getUint32(entry + 4, endian);
    if (valueCount != 1) return null;
    final int orientation;
    if (type == 3) {
      orientation = data.getUint16(entry + 8, endian);
    } else if (type == 4) {
      orientation = data.getUint32(entry + 8, endian);
    } else {
      return null;
    }
    return orientation >= 1 && orientation <= 8 ? orientation : null;
  }
  return null;
}

Uint8List _buildOrientationApp1(int orientation) {
  // 2 (marker) + 2 (length=34) + 6 ("Exif\0\0") + 8 (TIFF header)
  // + 2 (IFD0 count=1) + 12 (Orientation tag 0x0112) + 4 (next IFD=0) = 36.
  final out = Uint8List(36);
  out[0] = 0xFF;
  out[1] = 0xE1;
  final view = ByteData.sublistView(out);
  view.setUint16(2, 34, Endian.big);
  out.setRange(4, 10, const [0x45, 0x78, 0x69, 0x66, 0x00, 0x00]);
  out[10] = 0x4D;
  out[11] = 0x4D;
  view.setUint16(12, 42, Endian.big);
  view.setUint32(14, 8, Endian.big);
  view.setUint16(18, 1, Endian.big);
  view.setUint16(20, 0x0112, Endian.big);
  view.setUint16(22, 3, Endian.big);
  view.setUint32(24, 1, Endian.big);
  view.setUint16(28, orientation, Endian.big);
  return out;
}

bool _shouldStripJpegSegment(
  Uint8List bytes,
  int marker,
  int payloadStart,
  int segmentEnd,
) {
  if (marker == 0xFE) return true;
  if (marker == 0xE2) {
    return !_matchesAscii(bytes, payloadStart, segmentEnd, 'ICC_PROFILE\x00');
  }
  if (marker == 0xEE) {
    return segmentEnd - payloadStart < 12 ||
        !_matchesAscii(bytes, payloadStart, segmentEnd, 'Adobe');
  }
  return marker >= 0xE3 && marker <= 0xEF;
}

Uint8List _stripJpeg(Uint8List bytes, {required bool strict}) {
  Uint8List fail(String message) {
    if (strict) throw FormatException(message);
    return bytes;
  }

  final out = BytesBuilder(copy: false)..add(bytes.sublist(0, 2));
  var offset = 2;
  var strippedAny = false;
  var emittedOrientationApp1 = false;
  var sawEoi = false;

  while (offset < bytes.length) {
    if (bytes[offset] != 0xFF) return fail('Malformed JPEG marker');
    final markerStart = offset;
    while (offset < bytes.length && bytes[offset] == 0xFF) {
      offset++;
    }
    if (offset >= bytes.length) return fail('Truncated JPEG marker');
    final marker = bytes[offset++];

    // Standalone markers with no length field:
    // TEM (0x01), RST0..RST7 (0xD0..0xD7), EOI (0xD9).
    if (marker == 0x01 ||
        (marker >= 0xD0 && marker <= 0xD7) ||
        marker == 0xD9) {
      out.add(bytes.sublist(markerStart, offset));
      if (marker == 0xD9) {
        sawEoi = true;
        if (offset < bytes.length) {
          // Stop at primary EOI so Motion Photo MP4 trailers and post-EOI
          // MPF/Ultra HDR secondary JPEGs are never forwarded.
          strippedAny = true;
        }
        break;
      }
      continue;
    }

    if (marker == 0x00 || marker == 0xD8) {
      return fail('Unexpected JPEG marker 0x${marker.toRadixString(16)}');
    }

    if (offset + 2 > bytes.length) return fail('Truncated JPEG segment length');
    final segLength = (bytes[offset] << 8) | bytes[offset + 1];
    if (segLength < 2 || offset + segLength > bytes.length) {
      return fail('Malformed JPEG segment length');
    }
    final segmentEnd = offset + segLength;

    if (marker == 0xDA) {
      // Copy SOS header and scan entropy-coded data until the next marker so
      // progressive inter-scan metadata is stripped and parsing stops at EOI.
      out.add(bytes.sublist(markerStart, segmentEnd));
      offset = segmentEnd;
      final ecsStart = offset;
      while (offset < bytes.length) {
        if (bytes[offset] != 0xFF) {
          offset++;
          continue;
        }
        final ecsMarkerPos = offset;
        while (offset < bytes.length && bytes[offset] == 0xFF) {
          offset++;
        }
        if (offset >= bytes.length) {
          return fail('Truncated JPEG entropy-coded scan');
        }
        final ecsMarker = bytes[offset++];
        if (ecsMarker == 0x00) {
          if (offset - ecsMarkerPos != 2) {
            return fail('Malformed JPEG byte stuffing');
          }
          continue;
        }
        if (ecsMarker >= 0xD0 && ecsMarker <= 0xD7) {
          continue;
        }
        out.add(bytes.sublist(ecsStart, ecsMarkerPos));
        offset = ecsMarkerPos;
        break;
      }
      if (offset >= bytes.length) {
        return fail('Truncated JPEG scan missing EOI');
      }
      continue;
    }

    final payloadStart = offset + 2;
    if (marker == 0xE1) {
      final orientation =
          _extractJpegExifOrientation(bytes, payloadStart, segmentEnd);
      if (orientation != null &&
          orientation >= 2 &&
          orientation <= 8 &&
          !emittedOrientationApp1) {
        emittedOrientationApp1 = true;
        final minimal = _buildOrientationApp1(orientation);
        if (!_bytesEqualRange(bytes, markerStart, segmentEnd, minimal)) {
          strippedAny = true;
        }
        out.add(minimal);
      } else {
        strippedAny = true;
      }
    } else if (_shouldStripJpegSegment(
        bytes, marker, payloadStart, segmentEnd)) {
      strippedAny = true;
    } else {
      out.add(bytes.sublist(markerStart, segmentEnd));
    }
    offset = segmentEnd;
  }

  if (!sawEoi) return fail('Truncated JPEG missing EOI');
  return strippedAny ? out.takeBytes() : bytes;
}

Uint8List _stripPng(Uint8List bytes, {required bool strict}) {
  Uint8List fail(String message) {
    if (strict) throw FormatException(message);
    return bytes;
  }

  const metadataChunks = {'eXIf', 'tEXt', 'iTXt', 'zTXt', 'tIME'};
  final out = BytesBuilder(copy: false)..add(bytes.sublist(0, 8));
  final data = ByteData.sublistView(bytes);
  var offset = 8;
  var strippedAny = false;
  var sawIend = false;

  while (offset < bytes.length) {
    if (offset + 12 > bytes.length) return fail('Truncated PNG chunk header');
    final length = data.getUint32(offset, Endian.big);
    if (length > bytes.length - offset - 12) {
      return fail('Truncated PNG chunk payload');
    }
    final total = 12 + length;
    final type = String.fromCharCodes(bytes, offset + 4, offset + 8);
    if (type == 'IEND') {
      if (strict && length != 0) return fail('Malformed PNG IEND chunk');
      out.add(bytes.sublist(offset, offset + total));
      offset += total;
      sawIend = true;
      if (offset < bytes.length) {
        strippedAny = true;
      }
      break;
    }
    if (metadataChunks.contains(type)) {
      strippedAny = true;
    } else {
      out.add(bytes.sublist(offset, offset + total));
    }
    offset += total;
  }

  if (!sawIend) return fail('Truncated PNG missing IEND');
  return strippedAny ? out.takeBytes() : bytes;
}

Uint8List _stripWebp(Uint8List bytes, {required bool strict}) {
  Uint8List fail(String message) {
    if (strict) throw FormatException(message);
    return bytes;
  }

  final out = BytesBuilder(copy: false)..add(bytes.sublist(0, 12));
  final data = ByteData.sublistView(bytes);
  final riffSize = data.getUint32(4, Endian.little);
  if (riffSize < 4) return fail('Malformed WebP RIFF size');
  final declaredEnd = 8 + riffSize;
  final riffEnd = min(bytes.length, declaredEnd);
  var offset = 12;
  var strippedAny = bytes.length > riffEnd;
  var sawChunk = false;
  var oddEofUnpadded = false;

  while (offset < riffEnd) {
    if (offset + 8 > riffEnd) return fail('Truncated WebP chunk header');
    final fourCc = String.fromCharCodes(bytes, offset, offset + 4);
    final payloadSize = data.getUint32(offset + 4, Endian.little);
    if (payloadSize > riffEnd - offset - 8) {
      return fail('Truncated WebP chunk payload');
    }
    final unpaddedEnd = offset + 8 + payloadSize;
    final hasPad = payloadSize.isOdd && unpaddedEnd < riffEnd;
    if (payloadSize.isOdd && !hasPad) {
      oddEofUnpadded = true;
    }
    final chunkEnd = hasPad ? unpaddedEnd + 1 : unpaddedEnd;
    sawChunk = true;

    if (fourCc == 'EXIF' || fourCc == 'XMP ') {
      strippedAny = true;
    } else if (fourCc == 'VP8X') {
      if (payloadSize < 10) return fail('Malformed WebP VP8X chunk');
      final chunk = Uint8List.fromList(bytes.sublist(offset, chunkEnd));
      final clearedFlags =
          chunk[8] & ~0x0C; // Clear EXIF (0x08) and XMP (0x04).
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

  if (!sawChunk) return fail('WebP contains no image chunks');
  if (declaredEnd > bytes.length &&
      !(oddEofUnpadded && declaredEnd == bytes.length + 1)) {
    return fail('Truncated WebP RIFF stream');
  }
  if (!strippedAny) return bytes;
  final result = out.takeBytes();
  ByteData.sublistView(result).setUint32(4, result.length - 8, Endian.little);
  return result;
}

Uint8List _stripGif(Uint8List bytes, {required bool strict}) {
  Uint8List fail(String message) {
    if (strict) throw FormatException(message);
    return bytes;
  }

  if (bytes.length < 14) return fail('Truncated GIF header');
  final hasGct = (bytes[10] & 0x80) != 0;
  final gctSize = hasGct ? 6 << (bytes[10] & 0x07) : 0;
  var offset = 13 + gctSize;
  if (offset >= bytes.length) return fail('Truncated GIF global color table');

  final out = BytesBuilder(copy: false)..add(bytes.sublist(0, offset));
  var strippedAny = false;
  var sawTrailer = false;

  while (offset < bytes.length) {
    final introducer = bytes[offset];
    if (introducer == 0x3B) {
      out.addByte(0x3B);
      offset++;
      sawTrailer = true;
      if (offset < bytes.length) {
        strippedAny = true;
      }
      break;
    }

    if (introducer == 0x2C) {
      if (offset + 10 > bytes.length) {
        return fail('Truncated GIF image descriptor');
      }
      final hasLct = (bytes[offset + 9] & 0x80) != 0;
      final lctSize = hasLct ? 6 << (bytes[offset + 9] & 0x07) : 0;
      var pos = offset + 10 + lctSize;
      if (pos >= bytes.length) return fail('Truncated GIF image data');
      pos++; // LZW minimum code size.
      final end = _skipGifSubBlocks(bytes, pos);
      if (end == null) return fail('Truncated GIF image sub-blocks');
      out.add(bytes.sublist(offset, end));
      offset = end;
      continue;
    }

    if (introducer == 0x21) {
      if (offset + 2 > bytes.length) return fail('Truncated GIF extension');
      final label = bytes[offset + 1];
      final end = _skipGifSubBlocks(bytes, offset + 2);
      if (end == null) return fail('Truncated GIF extension sub-blocks');
      final isComment = label == 0xFE;
      final isXmpApp = label == 0xFF &&
          offset + 14 <= end &&
          bytes[offset + 2] == 11 &&
          _matchesAscii(bytes, offset + 3, offset + 14, 'XMP DataXMP');
      if (isComment || isXmpApp) {
        strippedAny = true;
      } else {
        out.add(bytes.sublist(offset, end));
      }
      offset = end;
      continue;
    }

    return fail(
        'Invalid GIF block introducer 0x${introducer.toRadixString(16)}');
  }

  if (!sawTrailer) return fail('Truncated GIF missing trailer');
  return strippedAny ? out.takeBytes() : bytes;
}

int? _skipGifSubBlocks(Uint8List bytes, int pos) {
  while (pos < bytes.length) {
    final size = bytes[pos++];
    if (size == 0) return pos;
    if (size > bytes.length - pos) return null;
    pos += size;
  }
  return null;
}
