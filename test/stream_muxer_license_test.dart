import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/stream_muxer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('license page can load native notices and incorporated license texts',
      () async {
    registerStreamMuxerLicenses();
    final appLicenses = await LicenseRegistry.licenses
        .where((entry) => entry.packages.contains('FlutterWeibo'))
        .toList();
    final appText = appLicenses
        .expand((entry) => entry.paragraphs)
        .map((paragraph) => paragraph.text)
        .join('\n');
    expect(appText, contains('MIT + NO CLAUDE License (MITNC-1.0)'));
    expect(appText, contains('SPDX-License-Identifier: LicenseRef-MITNC-1.0'));
    expect(appText, contains('Copyright (c) 2026 bottledspringwater'));
    expect(appText, contains('NO CLAUDE EXCLUSION'));

    final emojiLicenses = await LicenseRegistry.licenses
        .where((entry) => entry.packages.contains('Noto Color Emoji'))
        .toList();
    final emojiText = emojiLicenses
        .expand((entry) => entry.paragraphs)
        .map((paragraph) => paragraph.text)
        .join('\n');
    expect(emojiText, contains('SIL Open Font License'));

    final first = await LicenseRegistry.licenses
        .where((entry) => entry.packages
            .contains('FFmpeg / FFmpegKit minimal native libraries'))
        .toList();
    final text = first
        .expand((entry) => entry.paragraphs)
        .map((paragraph) => paragraph.text)
        .join('\n');
    expect(text, contains('FFmpegKit 8.1.3 for Android'));
    expect(text, contains('FFmpegKit 8.1.3 for iOS'));
    expect(text, contains('kapraton@gmail.com'));
    expect(text, contains('cpu_features 0.11.0'));
    expect(text, contains('GNU LESSER GENERAL PUBLIC LICENSE'));
    expect(text, contains('GNU GENERAL PUBLIC LICENSE'));
    expect(text, contains('Apache License'));
    registerStreamMuxerLicenses();
    final appSecond = await LicenseRegistry.licenses
        .where((entry) => entry.packages.contains('FlutterWeibo'))
        .toList();
    expect(appSecond.length, appLicenses.length);
    final second = await LicenseRegistry.licenses
        .where((entry) => entry.packages
            .contains('FFmpeg / FFmpegKit minimal native libraries'))
        .toList();
    expect(second.length, first.length);
  });
}
