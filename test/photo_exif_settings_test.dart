import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/settings/app_preferences_store.dart';
import 'package:flutterweibo/settings/photo_exif_settings.dart';

Uint8List _jpegSegment(int marker, List<int> payload) {
  final length = payload.length + 2;
  return Uint8List.fromList([
    0xFF,
    marker,
    (length >> 8) & 0xFF,
    length & 0xFF,
    ...payload,
  ]);
}

Uint8List _pngChunk(String type, List<int> data) {
  final out = BytesBuilder();
  final header = ByteData(4)..setUint32(0, data.length, Endian.big);
  out.add(header.buffer.asUint8List());
  out.add(ascii.encode(type));
  out.add(data);
  out.add(const [0x11, 0x22, 0x33, 0x44]); // Dummy 4-byte CRC.
  return out.takeBytes();
}

Uint8List _riffChunk(String fourCc, List<int> payload) {
  final out = BytesBuilder();
  out.add(ascii.encode(fourCc));
  final size = ByteData(4)..setUint32(0, payload.length, Endian.little);
  out.add(size.buffer.asUint8List());
  out.add(payload);
  if (payload.length.isOdd) out.add(const [0x00]);
  return out.takeBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PhotoExifSettings persistence', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      AppPreferencesStore.instance.resetForTest();
      PhotoExifSettings.resetForTest();
    });

    test('defaults to false and persists true/false toggles', () async {
      await PhotoExifSettings.load();
      expect(PhotoExifSettings.enabled.value, isFalse);

      await PhotoExifSettings.setEnabled(true);
      expect(PhotoExifSettings.enabled.value, isTrue);

      PhotoExifSettings.resetForTest();
      await PhotoExifSettings.load();
      expect(PhotoExifSettings.enabled.value, isTrue);

      await PhotoExifSettings.setEnabled(false);
      PhotoExifSettings.resetForTest(enabled: true);
      await PhotoExifSettings.load();
      expect(PhotoExifSettings.enabled.value, isFalse);
    });
  });

  group('stripImageExif', () {
    test('strips JPEG APP1/APP3..15/COM while preserving APP0, ICC APP2, and SOS', () {
      final app0 = _jpegSegment(0xE0, ascii.encode('JFIF\x00\x01\x01'));
      final app1Exif = _jpegSegment(0xE1, ascii.encode('Exif\x00\x00GPSDATA'));
      final app2Icc = _jpegSegment(0xE2, ascii.encode('ICC_PROFILE\x00RGB'));
      final app2Other = _jpegSegment(0xE2, ascii.encode('OTHER_APP2'));
      final app13Iptc = _jpegSegment(0xED, ascii.encode('Photoshop 3.0'));
      final comment = _jpegSegment(0xFE, ascii.encode('camera note'));
      final scan = Uint8List.fromList([0xFF, 0xDA, 0x00, 0x08, 1, 2, 3, 4, 0xFF, 0xD9]);

      final input = Uint8List.fromList([
        0xFF,
        0xD8,
        ...app0,
        ...app1Exif,
        ...app2Icc,
        ...app2Other,
        ...app13Iptc,
        ...comment,
        ...scan,
      ]);

      final stripped = stripImageExif(input);
      final expected = Uint8List.fromList([
        0xFF,
        0xD8,
        ...app0,
        ...app2Icc,
        ...scan,
      ]);
      expect(stripped, expected);
    });

    test('strips PNG eXIf/tEXt/iTXt/zTXt/tIME while preserving image and ICC chunks', () {
      final sig = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      final ihdr = _pngChunk('IHDR', List.filled(13, 1));
      final iccp = _pngChunk('iCCP', [1, 2, 3]);
      final exif = _pngChunk('eXIf', [0x4D, 0x4D, 0, 42]);
      final text = _pngChunk('tEXt', ascii.encode('Author\x00Alice'));
      final itxt = _pngChunk('iTXt', ascii.encode('XML:com.adobe.xmp'));
      final ztxt = _pngChunk('zTXt', [1, 2, 3]);
      final time = _pngChunk('tIME', [7, 234, 12, 13, 9, 0, 0]);
      final idat = _pngChunk('IDAT', [9, 8, 7, 6, 5]);
      final iend = _pngChunk('IEND', const []);

      final input = Uint8List.fromList([
        ...sig,
        ...ihdr,
        ...iccp,
        ...exif,
        ...text,
        ...itxt,
        ...ztxt,
        ...time,
        ...idat,
        ...iend,
      ]);

      final stripped = stripImageExif(input);
      final expected = Uint8List.fromList([
        ...sig,
        ...ihdr,
        ...iccp,
        ...idat,
        ...iend,
      ]);
      expect(stripped, expected);
    });

    test('strips WebP EXIF and XMP chunks, clears VP8X flags, and updates RIFF size', () {
      // VP8X payload: flags byte has EXIF (0x08) | XMP (0x04) | ICC (0x20) = 0x2C
      final vp8xPayload = [0x2C, 0, 0, 0, 99, 0, 0, 99, 0, 0];
      final vp8x = _riffChunk('VP8X', vp8xPayload);
      final vp8 = _riffChunk('VP8 ', [1, 2, 3, 4, 5]); // odd size -> padded
      final exif = _riffChunk('EXIF', ascii.encode('ExifGPS'));
      final xmp = _riffChunk('XMP ', ascii.encode('<xmp/>'));

      final body = Uint8List.fromList([...vp8x, ...vp8, ...exif, ...xmp]);
      final riffSize = ByteData(4)..setUint32(0, body.length + 4, Endian.little);
      final input = Uint8List.fromList([
        ...ascii.encode('RIFF'),
        ...riffSize.buffer.asUint8List(),
        ...ascii.encode('WEBP'),
        ...body,
      ]);

      final stripped = stripImageExif(input);
      final strippedData = ByteData.sublistView(stripped);
      expect(strippedData.getUint32(4, Endian.little), stripped.length - 8);
      // VP8X payload flag byte at offset 12 (RIFF+WEBP) + 8 (chunk hdr) = 20.
      // ICC (0x20) must remain set, while EXIF (0x08) & XMP (0x04) are cleared.
      expect(stripped[20], 0x20);
      expect(String.fromCharCodes(stripped), isNot(contains('EXIF')));
      expect(String.fromCharCodes(stripped), isNot(contains('XMP ')));
      expect(stripped.length, 12 + vp8x.length + vp8.length);
    });

    test('returns malformed or unsupported data untouched without throwing', () {
      final nonImage = Uint8List.fromList(ascii.encode('GIF89a...'));
      expect(stripImageExif(nonImage), same(nonImage));

      final truncatedJpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x20]);
      expect(stripImageExif(truncatedJpeg), same(truncatedJpeg));

      final truncatedPng = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0]);
      expect(stripImageExif(truncatedPng), same(truncatedPng));
    });
  });
}
