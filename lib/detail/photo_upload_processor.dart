import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import '../settings/photo_exif_settings.dart';
import 'jpeg_motion_photo.dart';

class PreparedUploadPhoto {
  const PreparedUploadPhoto({
    required this.bytes,
    required this.format,
    required this.isOriginal,
    this.preferDesktopChannel = true,
    this.requiresDesktopChannel = false,
    this.losslessPngRecompressed = false,
    this.visualLosslessCompressed = false,
  });

  final Uint8List bytes;
  final String format;
  final bool isOriginal;
  final bool preferDesktopChannel;
  final bool requiresDesktopChannel;
  final bool losslessPngRecompressed;
  final bool visualLosslessCompressed;

  int get size => bytes.length;
}

const _pngSignature = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

bool _matches(List<int> bytes, List<int> prefix, [int offset = 0]) {
  if (bytes.length < offset + prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (bytes[offset + i] != prefix[i]) return false;
  }
  return true;
}

String? detectUploadPhotoFormat(List<int> bytes) {
  if (_matches(bytes, const [0xff, 0xd8, 0xff])) return 'jpg';
  if (_matches(bytes, _pngSignature)) return 'png';
  if (_matches(bytes, 'GIF8'.codeUnits)) return 'gif';
  if (_matches(bytes, 'RIFF'.codeUnits) &&
      _matches(bytes, 'WEBP'.codeUnits, 8)) {
    return 'webp';
  }
  if (_matches(bytes, 'BM'.codeUnits)) return 'bmp';
  return null;
}

final _crcTable = Uint32List.fromList(List.generate(256, (value) {
  for (var bit = 0; bit < 8; bit++) {
    value = (value >>> 1) ^ ((value & 1) == 0 ? 0 : 0xedb88320);
  }
  return value;
}));

int photoUploadCrc32(Uint8List bytes) => _crc32(bytes, 0, bytes.length);

int _crc32(Uint8List bytes, int start, int end) {
  var crc = 0xffffffff;
  for (var i = start; i < end; i++) {
    crc = _crcTable[(crc ^ bytes[i]) & 0xff] ^ (crc >>> 8);
  }
  return crc ^ 0xffffffff;
}

Future<Uint8List> recompressPngLossless(Uint8List bytes) async =>
    await Isolate.run<Uint8List?>(() => _recompressPng(bytes)) ?? bytes;

final _pngChunkType = RegExp(r'^[A-Za-z]{2}[A-Z][A-Za-z]$');

Uint8List? _recompressPng(Uint8List bytes) {
  if (!_matches(bytes, _pngSignature)) return null;
  const preserved = {
    'IHDR',
    'PLTE',
    'tRNS',
    'cHRM',
    'gAMA',
    'iCCP',
    'sBIT',
    'sRGB',
    'pHYs',
  };
  final view = ByteData.sublistView(bytes);
  final output = BytesBuilder(copy: false)..add(_pngSignature);
  final idat = <Uint8List>[];
  final seen = <String>{};
  var offset = _pngSignature.length;
  var idatEnded = false;
  var paletteSize = 0;

  while (bytes.length - offset >= 12) {
    final length = view.getUint32(offset);
    if (length > 0x7fffffff || length > bytes.length - offset - 12) return null;
    final dataStart = offset + 8;
    final dataEnd = dataStart + length;
    final end = dataEnd + 4;
    final type = String.fromCharCodes(bytes, offset + 4, dataStart);
    if (!_pngChunkType.hasMatch(type) ||
        _crc32(bytes, offset + 4, dataEnd) != view.getUint32(dataEnd)) {
      return null;
    }
    if (type == 'acTL' || (offset == 8 && type != 'IHDR')) return null;
    if (type != 'IDAT' && idat.isNotEmpty) idatEnded = true;

    switch (type) {
      case 'IHDR':
        if (offset != 8 || length != 13) return null;
      case 'PLTE':
        final color = bytes[25];
        final depth = bytes[24];
        if (idatEnded ||
            seen.contains('tRNS') ||
            color == 0 ||
            color == 4 ||
            length == 0 ||
            length % 3 != 0 ||
            length > 768 ||
            (color == 3 && length ~/ 3 > 1 << depth)) {
          return null;
        }
        paletteSize = length ~/ 3;
      case 'tRNS':
        final validLength = switch (bytes[25]) {
          0 => length == 2,
          2 => length == 6,
          3 => length > 0 && length <= paletteSize,
          _ => false,
        };
        if (!validLength) return null;
      case 'IDAT':
        if (idatEnded || (bytes[25] == 3 && !seen.contains('PLTE')))
          return null;
        idat.add(Uint8List.sublistView(bytes, dataStart, dataEnd));
      case 'IEND':
        if (length != 0 || end != bytes.length || idat.isEmpty) return null;
        try {
          final scanlines = _PngScanlines(view);
          final decoder = zlib.decoder.startChunkedConversion(scanlines);
          for (final chunk in idat) {
            if (chunk.isNotEmpty) decoder.add(chunk);
          }
          decoder.close();
          final encoded = ZLibCodec(level: 9).encode(scanlines.takeBytes());
          // Dart's inflater may return all pixels even if the zlib trailer
          // was truncated. Both streams must end in the same Adler-32.
          if (!_hasMatchingZlibTrailer(idat, encoded)) return null;
          if (output.length + encoded.length + 24 >= bytes.length) return null;
          output.add(_pngChunk('IDAT', encoded));
          output.add(_pngChunk('IEND', const []));
          return output.takeBytes();
        } on FormatException {
          return null;
        }
      default:
        // Unknown critical chunks may change pixel interpretation.
        if (bytes[offset + 4] & 0x20 == 0) return null;
    }

    if (preserved.contains(type)) {
      if (idatEnded || !seen.add(type)) return null;
      output.add(Uint8List.sublistView(bytes, offset, end));
    }
    offset = end;
  }
  return null;
}

bool _hasMatchingZlibTrailer(List<Uint8List> idat, List<int> encoded) {
  var checked = 0;
  for (final chunk in idat.reversed) {
    for (var i = chunk.length - 1; i >= 0; i--) {
      if (chunk[i] != encoded[encoded.length - 1 - checked]) return false;
      if (++checked == 4) return true;
    }
  }
  return false;
}

Uint8List _pngChunk(String type, List<int> payload) {
  final chunk = Uint8List(payload.length + 12);
  final view = ByteData.sublistView(chunk)..setUint32(0, payload.length);
  chunk.setRange(4, 8, type.codeUnits);
  chunk.setRange(8, chunk.length - 4, payload);
  view.setUint32(chunk.length - 4, _crc32(chunk, 4, chunk.length - 4));
  return chunk;
}

/// Bounds zlib output and validates each scanline before re-encoding IDAT.
class _PngScanlines implements Sink<List<int>> {
  _PngScanlines(ByteData header) {
    final width = header.getUint32(16);
    final height = header.getUint32(20);
    final depth = header.getUint8(24);
    final color = header.getUint8(25);
    final interlace = header.getUint8(28);
    final channels = switch (color) {
      0 || 3 => 1,
      2 => 3,
      4 => 2,
      6 => 4,
      _ => 0,
    };
    final validDepth = switch (color) {
      0 => const {1, 2, 4, 8, 16}.contains(depth),
      3 => const {1, 2, 4, 8}.contains(depth),
      _ => depth == 8 || depth == 16,
    };
    if (width == 0 ||
        height == 0 ||
        width > 0x7fffffff ||
        height > 0x7fffffff ||
        channels == 0 ||
        !validDepth ||
        header.getUint8(26) != 0 ||
        header.getUint8(27) != 0 ||
        interlace > 1) {
      throw const FormatException('Invalid PNG header');
    }
    const adam7 = [
      (0, 0, 8, 8),
      (4, 0, 8, 8),
      (0, 4, 4, 8),
      (2, 0, 4, 4),
      (0, 2, 2, 4),
      (1, 0, 2, 2),
      (0, 1, 1, 2),
    ];
    for (final (x, y, dx, dy)
        in interlace == 0 ? const [(0, 0, 1, 1)] : adam7) {
      if (x >= width || y >= height) continue;
      final columns = (width - x + dx - 1) ~/ dx;
      final rows = (height - y + dy - 1) ~/ dy;
      final stride = 1 + (columns * depth * channels + 7) ~/ 8;
      // Very large images can fall back to their source without allocating IDAT.
      if (rows > ((128 * 1024 * 1024) - _expected) ~/ stride) {
        throw const FormatException(
            'PNG scanlines exceed recompression budget');
      }
      _passes.add((stride, rows));
      _expected += stride * rows;
    }
  }

  final _passes = <(int, int)>[];
  final _bytes = BytesBuilder(copy: false);
  var _expected = 0;
  var _pass = 0;
  var _row = 0;
  var _nextFilter = 0;

  @override
  void add(List<int> chunk) {
    final end = _bytes.length + chunk.length;
    if (end > _expected) throw const FormatException('Oversized PNG data');
    while (_nextFilter < end) {
      if (chunk[_nextFilter - _bytes.length] > 4) {
        throw const FormatException('Invalid PNG scanline filter');
      }
      final (stride, rows) = _passes[_pass];
      _nextFilter += stride;
      if (++_row == rows) {
        _pass++;
        _row = 0;
      }
    }
    _bytes.add(chunk);
  }

  @override
  void close() {
    if (_bytes.length != _expected) {
      throw const FormatException('Truncated PNG data');
    }
  }

  Uint8List takeBytes() => _bytes.takeBytes();
}

typedef _CompressedPhoto = ({
  Uint8List bytes,
  String format,
  int width,
  int height,
});

class NativePhotoCompressor {
  static const _channel = MethodChannel('weibo/photo_compress');

  @visibleForTesting
  static String? lastDebugError;

  @visibleForTesting
  static Future<_CompressedPhoto?> Function(
    File source, {
    required int maxLongEdge,
    required int targetBytes,
  })? compressOverride;

  static Future<_CompressedPhoto?> compressVisualLossless(
    File source, {
    int maxLongEdge = 2560,
    int longImageShortEdge = 1440,
    int longImageMaxEdge = 8192,
    int targetBytes = PhotoUploadProcessor.visualLosslessTargetBytes,
  }) async {
    Directory? temporary;
    lastDebugError = null;
    try {
      final override = compressOverride;
      if (override != null) {
        return await override(source,
            maxLongEdge: maxLongEdge, targetBytes: targetBytes);
      }
      temporary = await source.absolute.parent.createTemp('weibo-compress-');
      final output = File('${temporary.path}/photo.jpg');
      final reply = await _channel.invokeMapMethod<String, Object?>(
        'compressVisualLossless',
        {
          'path': source.absolute.path,
          'outputPath': output.path,
          'maxLongEdge': maxLongEdge,
          'longImageShortEdge': longImageShortEdge,
          'longImageMaxEdge': longImageMaxEdge,
          'targetBytes': targetBytes,
        },
      );
      if (reply == null ||
          reply['format'] != 'jpg' ||
          reply['width'] is! int ||
          reply['height'] is! int) {
        lastDebugError = 'Invalid native reply: $reply';
        return null;
      }
      final width = reply['width']! as int;
      final height = reply['height']! as int;
      final bytes = await output.readAsBytes();
      if (width <= 0 ||
          height <= 0 ||
          reply['bytes'] != bytes.length ||
          detectUploadPhotoFormat(bytes) != 'jpg') {
        lastDebugError =
            'Output mismatch w=$width h=$height replyBytes=${reply['bytes']} fileBytes=${bytes.length}';
        return null;
      }
      return (bytes: bytes, format: 'jpg', width: width, height: height);
    } catch (error) {
      lastDebugError = '$error';
      return null;
    } finally {
      await _deleteTemporary(temporary);
    }
  }
}

Future<void> _deleteTemporary(Directory? directory) async {
  try {
    await directory?.delete(recursive: true);
  } on FileSystemException {
    // The parent cache may have been cleaned up already.
  }
}

Future<_CompressedPhoto?> _compressStill(File photo, Uint8List still) async {
  Directory? temporary;
  try {
    temporary = await photo.absolute.parent.createTemp('weibo-still-');
    final source =
        await File('${temporary.path}/photo.jpg').writeAsBytes(still);
    return await NativePhotoCompressor.compressVisualLossless(source);
  } on FileSystemException {
    return null;
  } finally {
    await _deleteTemporary(temporary);
  }
}

abstract final class PhotoUploadProcessor {
  static const visualLosslessTargetBytes = 4718592;
  static const smallPassthroughBytes = 2621440;
  static const defaultMobileLimitBytes = 5 * 1024 * 1024;
  static const defaultMaxOriginalBytes = 25 * 1024 * 1024;

  static Future<PreparedUploadPhoto?> compressForMobileFallback(
      File photo, PreparedUploadPhoto prepared,
      {required bool stripExif}) async {
    if (prepared.isOriginal ||
        prepared.size < defaultMobileLimitBytes ||
        prepared.format == 'gif') {
      return null;
    }
    try {
      final still = prepared.format == 'jpg'
          ? await readMotionPhotoStill(photo.path, defaultMaxOriginalBytes)
          : null;
      final compressed = still == null
          ? await NativePhotoCompressor.compressVisualLossless(photo,
              targetBytes: visualLosslessTargetBytes)
          : await _compressStill(photo, still);
      if (compressed == null) return null;
      final bytes =
          stripExif ? stripImageExifStrict(compressed.bytes) : compressed.bytes;
      if (bytes.isEmpty || bytes.length >= defaultMobileLimitBytes) return null;
      return PreparedUploadPhoto(
        bytes: bytes,
        format: compressed.format,
        isOriginal: false,
        visualLosslessCompressed: true,
      );
    } on FormatException {
      return null;
    } on FileSystemException {
      return null;
    }
  }

  static Future<PreparedUploadPhoto> prepareForUpload(
    File photo, {
    required bool original,
    required bool stripExif,
    int mobileLimitBytes = defaultMobileLimitBytes,
    int maxOriginalBytes = defaultMaxOriginalBytes,
  }) async {
    final size = await photo.length();
    if (size <= 0) throw const FeedException(Copy.composerPhotoTooLarge);
    final handle = await photo.open();
    final String? detected;
    try {
      detected = detectUploadPhotoFormat(await handle.read(min(12, size)));
    } finally {
      await handle.close();
    }
    if (detected == null) {
      throw const FeedException(Copy.composerUnsupportedPhoto);
    }

    var format = detected;
    try {
      final still = format == 'jpg'
          ? await readMotionPhotoStill(photo.path, maxOriginalBytes)
          : null;
      var bytes = still ?? await photo.readAsBytes();
      var losslessPng = false;
      var visualCompressed = false;

      if (original && format == 'png') {
        final recompressed = await recompressPngLossless(bytes);
        losslessPng = recompressed.length < bytes.length;
        bytes = recompressed;
      } else if (!original &&
          format != 'gif' &&
          (bytes.length > smallPassthroughBytes ||
              format == 'webp' ||
              format == 'bmp')) {
        final compressed = still == null
            ? await NativePhotoCompressor.compressVisualLossless(photo)
            : await _compressStill(photo, still);
        if (compressed != null &&
            (compressed.bytes.length < bytes.length ||
                format == 'webp' ||
                format == 'bmp')) {
          bytes = compressed.bytes;
          format = compressed.format;
          visualCompressed = true;
        }
      }

      if (stripExif) bytes = stripImageExifStrict(bytes);
      if (bytes.isEmpty || bytes.length >= maxOriginalBytes) {
        throw const FeedException(Copy.composerPhotoTooLarge);
      }
      return PreparedUploadPhoto(
        bytes: bytes,
        format: format,
        isOriginal: original,
        requiresDesktopChannel: bytes.length >= mobileLimitBytes,
        losslessPngRecompressed: losslessPng,
        visualLosslessCompressed: visualCompressed,
      );
    } on FormatException {
      throw const FeedException(Copy.composerUnsupportedPhoto);
    }
  }
}
