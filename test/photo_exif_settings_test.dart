import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/l10n/app_language.dart';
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

Uint8List _exifOrientationApp1({
  required Endian endian,
  required int orientation,
  List<int> extraTagBytes = const [],
}) {
  final tiff = BytesBuilder();
  tiff.add(endian == Endian.little ? ascii.encode('II') : ascii.encode('MM'));
  final magic = ByteData(2)..setUint16(0, 42, endian);
  tiff.add(magic.buffer.asUint8List());
  final ifdOffset = ByteData(4)..setUint32(0, 8, endian);
  tiff.add(ifdOffset.buffer.asUint8List());

  final entryCount = extraTagBytes.isEmpty ? 1 : 2;
  final countData = ByteData(2)..setUint16(0, entryCount, endian);
  tiff.add(countData.buffer.asUint8List());

  final entry = ByteData(12);
  entry.setUint16(0, 0x0112, endian); // Orientation
  entry.setUint16(2, 3, endian); // SHORT
  entry.setUint32(4, 1, endian);
  entry.setUint16(8, orientation, endian);
  tiff.add(entry.buffer.asUint8List());

  if (extraTagBytes.isNotEmpty) {
    final makeOffset = 8 + 2 + 24 + 4;
    final extraEntry = ByteData(12);
    extraEntry.setUint16(0, 0x010F, endian); // Make
    extraEntry.setUint16(2, 2, endian); // ASCII
    extraEntry.setUint32(4, extraTagBytes.length, endian);
    extraEntry.setUint32(8, makeOffset, endian);
    tiff.add(extraEntry.buffer.asUint8List());
  }

  final nextIfd = ByteData(4)..setUint32(0, 0, endian);
  tiff.add(nextIfd.buffer.asUint8List());
  if (extraTagBytes.isNotEmpty) {
    tiff.add(extraTagBytes);
  }

  return _jpegSegment(0xE1, [
    ...ascii.encode('Exif\x00\x00'),
    ...tiff.takeBytes(),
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

Uint8List _riffChunk(String fourCc, List<int> payload, {bool pad = true}) {
  final out = BytesBuilder();
  out.add(ascii.encode(fourCc));
  final size = ByteData(4)..setUint32(0, payload.length, Endian.little);
  out.add(size.buffer.asUint8List());
  out.add(payload);
  if (pad && payload.length.isOdd) out.add(const [0x00]);
  return out.takeBytes();
}

Uint8List _gifSubBlocks(List<int> data) {
  final out = BytesBuilder();
  for (var offset = 0; offset < data.length; offset += 255) {
    final end = offset + 255 < data.length ? offset + 255 : data.length;
    out.addByte(end - offset);
    out.add(data.sublist(offset, end));
  }
  out.addByte(0x00);
  return out.takeBytes();
}

Uint8List _gifFrame({List<int> lct = const []}) {
  final hasLct = lct.isNotEmpty;
  final packed = hasLct ? 0x80 : 0x00; // 2-color LCT when present (6 bytes)
  return Uint8List.fromList([
    0x2C,
    0, 0, 0, 0, // left, top
    1, 0, 1, 0, // 1x1
    packed,
    ...lct,
    0x02, // LZW min code size
    0x02, 0x4C, 0x01, // sub-block
    0x00, // terminator
  ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Must run before FlutterSecureStorage.setMockInitialValues replaces the
  // MethodChannel platform instance.
  group('AppLanguage iOS Keychain migration', () {
    const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

    test('uses accountName weibo_ui and falls back once to default account',
        () async {
      final reads = <(String?, String)>[];
      final writes = <(String?, String, String)>[];
      final storeByAccount = <String, Map<String, String>>{
        'flutter_secure_storage_service': {'weibo.appearance.language': 'zh'},
      };

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final options = Map<String, dynamic>.from(args['options'] as Map);
        final account = options['accountName'] as String?;
        final bucket = account ?? 'flutter_secure_storage_service';
        switch (call.method) {
          case 'read':
            final key = args['key'] as String;
            reads.add((account, key));
            return storeByAccount[bucket]?[key];
          case 'write':
            final key = args['key'] as String;
            final value = args['value'] as String;
            writes.add((account, key, value));
            (storeByAccount[bucket] ??= {})[key] = value;
            return null;
          default:
            return null;
        }
      });
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        AppPreferencesStore.instance.resetForTest();
      });

      AppPreferencesStore.instance.resetForTest();
      final first = AppLanguage();
      addTearDown(first.dispose);
      await first.restore();
      expect(first.selection, 'zh');
      expect(reads, [
        ('weibo_ui', 'weibo.appearance.language'),
        ('flutter_secure_storage_service', 'weibo.appearance.language'),
      ]);
      expect(writes, [('weibo_ui', 'weibo.appearance.language', 'zh')]);

      reads.clear();
      final second = AppLanguage();
      addTearDown(second.dispose);
      await second.restore();
      expect(second.selection, 'zh');
      expect(reads, [('weibo_ui', 'weibo.appearance.language')]);
    });

    test('persists one-time check in AppPreferencesStore when legacy is empty',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('app-lang-ios-');
      final reads = <(String?, String)>[];
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final options = Map<String, dynamic>.from(args['options'] as Map);
        final account = options['accountName'] as String?;
        if (call.method == 'read') {
          reads.add((account, args['key'] as String));
        }
        return null;
      });
      addTearDown(() async {
        debugDefaultTargetPlatformOverride = null;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        AppPreferencesStore.instance.resetForTest();
        await tempDir.delete(recursive: true);
      });

      AppPreferencesStore.instance
          .configureForTest(directory: () async => tempDir);
      final first = AppLanguage();
      addTearDown(first.dispose);
      await first.restore();
      expect(first.selection, 'system');
      expect(reads, [
        ('weibo_ui', 'weibo.appearance.language'),
        ('flutter_secure_storage_service', 'weibo.appearance.language'),
      ]);

      reads.clear();
      final second = AppLanguage();
      addTearDown(second.dispose);
      await second.restore();
      expect(second.selection, 'system');
      expect(reads, isEmpty);
    });
  });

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

    test('cold-start load never clobbers a concurrent setEnabled toggle',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('exif-race-');
      addTearDown(() async {
        AppPreferencesStore.instance.resetForTest();
        await tempDir.delete(recursive: true);
      });
      final gate = Completer<void>();
      var firstLookup = true;
      AppPreferencesStore.instance.configureForTest(directory: () async {
        if (firstLookup) {
          firstLookup = false;
          await gate.future;
        }
        return tempDir;
      });
      FlutterSecureStorage.setMockInitialValues({
        'weibo.privacy.strip_photo_exif': 'false',
      });

      final loading = PhotoExifSettings.load();
      final toggling = PhotoExifSettings.setEnabled(true);
      expect(PhotoExifSettings.enabled.value, isTrue);

      gate.complete();
      await Future.wait([loading, toggling]);

      expect(PhotoExifSettings.enabled.value, isTrue);
      PhotoExifSettings.resetForTest();
      await PhotoExifSettings.load();
      expect(PhotoExifSettings.enabled.value, isTrue);
    });
  });

  group('stripImageExif', () {
    test(
        'strips JPEG APP1/APP3..15/COM while preserving APP0, ICC APP2, TEM, Adobe APP14, and SOS',
        () {
      final app0 = _jpegSegment(0xE0, ascii.encode('JFIF\x00\x01\x01'));
      final app1Exif = _jpegSegment(0xE1, ascii.encode('Exif\x00\x00GPSDATA'));
      final app2Icc = _jpegSegment(0xE2, ascii.encode('ICC_PROFILE\x00RGB'));
      final app2Other = _jpegSegment(0xE2, ascii.encode('OTHER_APP2'));
      final app13Iptc = _jpegSegment(0xED, ascii.encode('Photoshop 3.0'));
      final app14Adobe = _jpegSegment(0xEE, [
        ...ascii.encode('Adobe'),
        0x00, 0x64, 0x00, 0x00, 0x00, 0x00, 0x02, // 12-byte Adobe APP14
      ]);
      final app14Short = _jpegSegment(0xEE, ascii.encode('Adobe123'));
      final comment = _jpegSegment(0xFE, ascii.encode('camera note'));
      final scan = Uint8List.fromList(
          [0xFF, 0xDA, 0x00, 0x08, 1, 1, 0, 0, 0, 0, 1, 2, 3, 4, 0xFF, 0xD9]);

      final input = Uint8List.fromList([
        0xFF, 0xD8,
        0xFF, 0x01, // standalone TEM marker
        ...app0,
        ...app1Exif,
        ...app2Icc,
        ...app2Other,
        ...app13Iptc,
        ...app14Adobe,
        ...app14Short,
        ...comment,
        ...scan,
      ]);

      final stripped = stripImageExifStrict(input);
      final expected = Uint8List.fromList([
        0xFF,
        0xD8,
        0xFF,
        0x01,
        ...app0,
        ...app2Icc,
        ...app14Adobe,
        ...scan,
      ]);
      expect(stripped, expected);
    });

    test(
        'preserves JPEG TIFF Orientation 2..8 in minimal sanitized APP1 (II and MM) and drops Orientation 1',
        () {
      for (final endian in [Endian.little, Endian.big]) {
        final sensitiveMake = ascii.encode('GPS_CAMERA_SECRET\x00');
        final app1 = _exifOrientationApp1(
          endian: endian,
          orientation: 6,
          extraTagBytes: sensitiveMake,
        );
        final input = Uint8List.fromList([
          0xFF,
          0xD8,
          ...app1,
          0xFF,
          0xDA,
          0x00,
          0x06,
          1,
          2,
          3,
          4,
          0xFF,
          0xD9,
        ]);

        final stripped = stripImageExifStrict(input);
        expect(latin1.decode(stripped), isNot(contains('GPS_CAMERA_SECRET')));
        // Minimal APP1 segment: FF E1 len(34=0x0022) Exif\0\0 MM * 8 count=1 0x0112 SHORT 1 val=6 next=0
        expect(stripped.sublist(2, 4), [0xFF, 0xE1]);
        final segLen = (stripped[4] << 8) | stripped[5];
        expect(segLen, 34);
        expect(stripped.sublist(6, 12), ascii.encode('Exif\x00\x00'));
        expect(stripped[30], 0);
        expect(stripped[31], 6);
        // Re-stripping is idempotent.
        expect(stripImageExifStrict(stripped), stripped);
      }

      // Orientation = 1 drops APP1 completely.
      final orient1 = _exifOrientationApp1(
        endian: Endian.little,
        orientation: 1,
        extraTagBytes: ascii.encode('SECRET\x00'),
      );
      final input1 = Uint8List.fromList([
        0xFF,
        0xD8,
        ...orient1,
        0xFF,
        0xDA,
        0x00,
        0x06,
        1,
        2,
        3,
        4,
        0xFF,
        0xD9,
      ]);
      expect(
        stripImageExifStrict(input1),
        [0xFF, 0xD8, 0xFF, 0xDA, 0x00, 0x06, 1, 2, 3, 4, 0xFF, 0xD9],
      );
    });

    test(
        'strips progressive inter-scan metadata, Motion Photo MP4 trailer, and post-EOI secondary JPEG',
        () {
      final sof2 = _jpegSegment(0xC2, [8, 0, 1, 0, 1, 1, 1, 0x11, 0]);
      final sos1 = [0xFF, 0xDA, 0x00, 0x08, 1, 1, 0, 0, 0, 0];
      final ecs1 = [0x12, 0xFF, 0x00, 0x34, 0xFF, 0xD0, 0x56];
      final dht = _jpegSegment(0xC4, [0, 1, 2, 3]);
      final interScanApp1 =
          _jpegSegment(0xE1, ascii.encode('Exif\x00\x00INTERSCAN_GPS'));
      final interScanCom = _jpegSegment(0xFE, ascii.encode('interscan note'));
      final sos2 = [0xFF, 0xDA, 0x00, 0x08, 1, 1, 0, 1, 63, 0];
      final ecs2 = [0x78, 0x9A];
      final primaryEoi = [0xFF, 0xD9];

      final mp4Trailer = [0, 0, 0, 16, ...ascii.encode('ftypmp42'), 0, 0, 0, 0];
      final secondaryJpeg = [
        0xFF,
        0xD8,
        ..._jpegSegment(0xE1, ascii.encode('Exif\x00\x00GAINMAP_GPS')),
        0xFF,
        0xDA,
        0x00,
        0x06,
        1,
        2,
        3,
        4,
        0xFF,
        0xD9,
      ];

      final input = Uint8List.fromList([
        0xFF,
        0xD8,
        ...sof2,
        ...sos1,
        ...ecs1,
        ...dht,
        ...interScanApp1,
        ...interScanCom,
        ...sos2,
        ...ecs2,
        ...primaryEoi,
        ...mp4Trailer,
        ...secondaryJpeg,
      ]);

      final stripped = stripImageExifStrict(input);
      final expected = Uint8List.fromList([
        0xFF,
        0xD8,
        ...sof2,
        ...sos1,
        ...ecs1,
        ...dht,
        ...sos2,
        ...ecs2,
        ...primaryEoi,
      ]);
      expect(stripped, expected);
      expect(latin1.decode(stripped), isNot(contains('INTERSCAN_GPS')));
      expect(latin1.decode(stripped), isNot(contains('ftyp')));
      expect(latin1.decode(stripped), isNot(contains('GAINMAP_GPS')));
    });

    test(
        'strips PNG eXIf/tEXt/iTXt/zTXt/tIME and post-IEND trailers while preserving image and ICC chunks',
        () {
      final sig =
          Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      final ihdr = _pngChunk('IHDR', List.filled(13, 1));
      final iccp = _pngChunk('iCCP', [1, 2, 3]);
      final exif = _pngChunk('eXIf', [0x4D, 0x4D, 0, 42]);
      final text = _pngChunk('tEXt', ascii.encode('Author\x00Alice'));
      final itxt = _pngChunk('iTXt', ascii.encode('XML:com.adobe.xmp'));
      final ztxt = _pngChunk('zTXt', [1, 2, 3]);
      final time = _pngChunk('tIME', [7, 234, 12, 13, 9, 0, 0]);
      final idat = _pngChunk('IDAT', [9, 8, 7, 6, 5]);
      final iend = _pngChunk('IEND', const []);
      final trailing = _pngChunk('tEXt', ascii.encode('PostIend\x00Secret'));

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
        ...trailing,
      ]);

      final stripped = stripImageExifStrict(input);
      final expected = Uint8List.fromList([
        ...sig,
        ...ihdr,
        ...iccp,
        ...idat,
        ...iend,
      ]);
      expect(stripped, expected);
    });

    test(
        'strips WebP EXIF/XMP chunks including odd-EOF chunks, bounds to RIFF size, clears VP8X flags, and updates RIFF size',
        () {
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
        1, 2, 3, // Trailing garbage bytes outside RIFF size (< 8 bytes).
      ]);

      final stripped = stripImageExifStrict(input);
      final strippedData = ByteData.sublistView(stripped);
      expect(strippedData.getUint32(4, Endian.little), stripped.length - 8);
      // VP8X payload flag byte at offset 12 (RIFF+WEBP) + 8 (chunk hdr) = 20.
      // ICC (0x20) must remain set, while EXIF (0x08) & XMP (0x04) are cleared.
      expect(stripped[20], 0x20);
      expect(String.fromCharCodes(stripped), isNot(contains('EXIF')));
      expect(String.fromCharCodes(stripped), isNot(contains('XMP ')));
      expect(stripped.length, 12 + vp8x.length + vp8.length);

      // Unpadded odd-EOF final EXIF chunk.
      final oddExif =
          _riffChunk('EXIF', ascii.encode('OddExif'), pad: false); // 7 bytes
      final oddBody = Uint8List.fromList([...vp8x, ...vp8, ...oddExif]);
      final oddRiffSize = ByteData(4)
        ..setUint32(0, oddBody.length + 4, Endian.little);
      final oddInput = Uint8List.fromList([
        ...ascii.encode('RIFF'),
        ...oddRiffSize.buffer.asUint8List(),
        ...ascii.encode('WEBP'),
        ...oddBody,
      ]);
      final oddStripped = stripImageExifStrict(oddInput);
      expect(String.fromCharCodes(oddStripped), isNot(contains('EXIF')));
      expect(oddStripped[20], 0x20);
      expect(oddStripped.length, 12 + vp8x.length + vp8.length);
    });

    test(
        'strips GIF87a/GIF89a Comment and XMP Application Extension while preserving animation and image blocks',
        () {
      final headerAndLsd = [
        ...ascii.encode('GIF89a'),
        1, 0, 1, 0, // 1x1
        0x80, 0, 0, // GCT flag + 2-entry GCT (6 bytes)
        0, 0, 0, 255, 255, 255,
      ];
      final netscapeLoop = [
        0x21,
        0xFF,
        11,
        ...ascii.encode('NETSCAPE2.0'),
        3,
        1,
        0,
        0,
        0x00,
      ];
      final comment = [
        0x21,
        0xFE,
        ..._gifSubBlocks(ascii.encode('secret camera comment')),
      ];
      final xmpMagicTrailer = [
        0x01,
        0xFF,
        0xFE,
        for (var b = 0xFD; b >= 0x00; b--) b,
        0x00,
      ];
      final xmpPayload = ascii.encode('<x:xmpmeta/>');
      final xmpBlock = [
        0x21,
        0xFF,
        11,
        ...ascii.encode('XMP DataXMP'),
        xmpPayload.length,
        ...xmpPayload,
        ...xmpMagicTrailer,
      ];
      final gce = [0x21, 0xF9, 4, 0x04, 10, 0, 0, 0x00];
      final frame = _gifFrame(lct: [0, 0, 0, 1, 1, 1]);

      final input = Uint8List.fromList([
        ...headerAndLsd,
        ...netscapeLoop,
        ...comment,
        ...xmpBlock,
        ...gce,
        ...frame,
        0x3B, // trailer
        ...ascii.encode('TRAILING'),
      ]);

      final stripped = stripImageExifStrict(input);
      final expected = Uint8List.fromList([
        ...headerAndLsd,
        ...netscapeLoop,
        ...gce,
        ...frame,
        0x3B,
      ]);
      expect(stripped, expected);
      expect(latin1.decode(stripped), isNot(contains('secret camera comment')));
      expect(latin1.decode(stripped), isNot(contains('XMP DataXMP')));
      expect(latin1.decode(stripped), isNot(contains('TRAILING')));
    });

    test('non-strict returns malformed/unsupported untouched while strict throws',
        () {
      final nonImage = Uint8List.fromList(ascii.encode('GIF89a...'));
      expect(stripImageExif(nonImage), same(nonImage));
      expect(() => stripImageExifStrict(nonImage), throwsFormatException);

      final truncatedJpeg =
          Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x20]);
      expect(stripImageExif(truncatedJpeg), same(truncatedJpeg));
      expect(() => stripImageExifStrict(truncatedJpeg), throwsFormatException);

      final jpegMissingEoi = Uint8List.fromList(
          [0xFF, 0xD8, 0xFF, 0xDA, 0x00, 0x08, 1, 2, 3, 4]);
      expect(stripImageExif(jpegMissingEoi), same(jpegMissingEoi));
      expect(() => stripImageExifStrict(jpegMissingEoi), throwsFormatException);

      final truncatedPng = Uint8List.fromList(
          [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0]);
      expect(stripImageExif(truncatedPng), same(truncatedPng));
      expect(() => stripImageExifStrict(truncatedPng), throwsFormatException);

      final pngNoIend = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        ..._pngChunk('IHDR', List.filled(13, 1)),
      ]);
      expect(stripImageExif(pngNoIend), same(pngNoIend));
      expect(() => stripImageExifStrict(pngNoIend), throwsFormatException);

      final bmp = Uint8List.fromList([0x42, 0x4D, 10, 0, 0, 0, 0, 0, 0, 0]);
      expect(stripImageExif(bmp), same(bmp));
      expect(() => stripImageExifStrict(bmp), throwsFormatException);

      final heic = Uint8List.fromList([
        0, 0, 0, 20, ...ascii.encode('ftypheic'), 0, 0, 0, 0, ...ascii.encode('mif1'),
      ]);
      expect(stripImageExif(heic), same(heic));
      expect(() => stripImageExifStrict(heic), throwsFormatException);
    });
  });
}
