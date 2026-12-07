import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

/// Returns a lossless still for a JPEG Motion Photo, or null for a plain JPEG
/// or when the primary image alone reaches [maxBytes]. No movie data is read
/// into the result, regardless of the source file size.
Future<Uint8List?> readMotionPhotoStill(String path, int maxBytes) =>
    Isolate.run(() {
      final file = File(path).openSync();
      try {
        return _MotionJpeg(file, maxBytes).readStill();
      } finally {
        file.closeSync();
      }
    });

class _MotionJpeg {
  _MotionJpeg(this._file, this._maxBytes) : _length = _file.lengthSync();

  static final _xmpHeader = ascii.encode('http://ns.adobe.com/xap/1.0/\x00');
  static final _extendedXmpHeader =
      ascii.encode('http://ns.adobe.com/xmp/extension/\x00');
  static final _motionProperty = RegExp(
    r'(?:^|[\s<])[\w.-]+:(?:MotionPhoto\w*|MicroVideo\w*)\b',
  );
  static final _motionDirectory = RegExp(
    r'<[\w.-]+:Directory\b[\s\S]*?(?:MotionPhoto|video/mp4)',
  );
  static final _extensionId =
      RegExp(r'\bHasExtendedXMP\b\s*=\s*["\x27]([a-fA-F0-9]{32})["\x27]');

  final RandomAccessFile _file;
  final int _maxBytes;
  final int _length;
  Uint8List _window = Uint8List(0);
  int _windowStart = 0;

  int _byte(int offset) {
    if (offset < _windowStart || offset >= _windowStart + _window.length) {
      _windowStart = offset;
      _window = _readAt(offset, min(64 * 1024, _length - offset));
    }
    return _window[offset - _windowStart];
  }

  Uint8List _readAt(int offset, int count) {
    _file.setPositionSync(offset);
    final bytes = _file.readSync(count);
    if (bytes.length != count) throw const FormatException('Truncated JPEG');
    return bytes;
  }

  Uint8List? readStill() {
    if (_length < 4 || _byte(0) != 0xff || _byte(1) != 0xd8) return null;
    final motionXmp = <({int start, int end})>[];
    final linkedExtensions = <String>{};
    final extensions = <({int start, int end, String id})>[];
    var pos = 2;
    var possiblyRemovedBytes = 0;
    var inScan = false;
    var sawFrame = false;
    var sawScan = false;
    Uint8List? malformed() {
      if (motionXmp.isNotEmpty) {
        throw const FormatException('Malformed Motion Photo JPEG');
      }
      return null;
    }

    while (pos < _length && pos - possiblyRemovedBytes < _maxBytes) {
      final start = pos;
      if (_byte(pos++) != 0xff) {
        if (!inScan) return malformed();
        continue;
      }
      while (pos < _length && _byte(pos) == 0xff) {
        if (++pos - possiblyRemovedBytes >= _maxBytes) return null;
      }
      if (pos >= _length) return malformed();
      final marker = _byte(pos++);
      if (inScan && (marker == 0x00 || marker >= 0xd0 && marker <= 0xd7)) {
        continue;
      }
      if (marker == 0x01 || marker >= 0xd0 && marker <= 0xd7) continue;
      if (marker == 0xd9) {
        if (!sawFrame || !sawScan) return malformed();
        if (motionXmp.isEmpty && !_hasMovieBox(pos)) return null;
        final drop = [
          ...motionXmp,
          for (final packet in extensions)
            if (linkedExtensions.contains(packet.id))
              (start: packet.start, end: packet.end),
        ]..sort((a, b) => a.start.compareTo(b.start));
        final length =
            pos - drop.fold<int>(0, (sum, r) => sum + r.end - r.start);
        if (length >= _maxBytes) return null;

        final still = BytesBuilder(copy: false);
        var from = 0;
        for (final packet in drop) {
          still.add(_readAt(from, packet.start - from));
          from = packet.end;
        }
        still.add(_readAt(from, pos - from));
        return still.takeBytes();
      }
      if (marker < 0xc0 || marker == 0xd8 || pos + 2 > _length) {
        return malformed();
      }
      final segmentLength = (_byte(pos) << 8) | _byte(pos + 1);
      final end = pos + segmentLength;
      if (segmentLength < 2 || end > _length) return malformed();

      if (marker == 0xe1) {
        final payload = pos + 2;
        if (_matches(payload, end, _xmpHeader)) {
          final offset = payload + _xmpHeader.length;
          final packet = latin1.decode(_readAt(offset, end - offset));
          if (_motionProperty.hasMatch(packet) ||
              _motionDirectory.hasMatch(packet)) {
            possiblyRemovedBytes += end - start;
            motionXmp.add((start: start, end: end));
            final id = _extensionId.firstMatch(packet)?.group(1);
            if (id != null) linkedExtensions.add(id.toUpperCase());
          }
        } else if (_matches(payload, end, _extendedXmpHeader)) {
          final offset = payload + _extendedXmpHeader.length;
          if (end - offset >= 40) {
            // The packet linking this extension can come later. The exact
            // retained length is checked at EOI before copying any image data.
            possiblyRemovedBytes += end - start;
            extensions.add((
              start: start,
              end: end,
              id: latin1.decode(_readAt(offset, 32)).toUpperCase(),
            ));
          }
        }
      }
      if (marker >= 0xc0 &&
          marker <= 0xcf &&
          marker != 0xc4 &&
          marker != 0xc8 &&
          marker != 0xcc) {
        sawFrame = true;
      }
      // A progressive JPEG can transition from entropy data to tables and
      // another SOS. DNL may also occur within entropy data.
      inScan = marker == 0xda || (inScan && marker == 0xdc);
      sawScan = sawScan || marker == 0xda;
      pos = end;
    }
    if (pos - possiblyRemovedBytes >= _maxBytes) return null;
    return malformed();
  }

  bool _matches(int start, int end, List<int> prefix) {
    if (end - start < prefix.length) return false;
    for (var index = 0; index < prefix.length; index++) {
      if (_byte(start + index) != prefix[index]) return false;
    }
    return true;
  }

  bool _hasMovieBox(int start) {
    // Skip small alignment padding, but never hunt for a tag deep in the tail.
    const ftyp = [0x66, 0x74, 0x79, 0x70];
    for (var offset = start;
        offset <= start + 16 && offset + 16 <= _length;
        offset++) {
      if (_matches(offset + 4, _length, ftyp)) {
        final header =
            ByteData.sublistView(_readAt(offset, min(24, _length - offset)));
        final size = header.getUint32(0);
        if (size == 1 && header.lengthInBytes >= 24) {
          final extendedSize = header.getUint64(8);
          return extendedSize >= 24 && extendedSize <= _length - offset;
        }
        return size >= 16 && size <= _length - offset;
      }
      if (_byte(offset) != 0) break;
    }
    return false;
  }
}
