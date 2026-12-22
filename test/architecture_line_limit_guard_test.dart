import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const maxLines = 800;
  const entrypoints = [
    'lib/main.dart',
    'lib/feed/feed_data.dart',
    'lib/feed/video_viewer.dart',
    'lib/messages/chat_pages.dart',
    'lib/profile/profile_page.dart',
    'lib/detail/post_detail_page.dart',
    'lib/navigation/client_shell.dart',
  ];
  const subdirs = [
    'lib/app',
    'lib/feed/models',
    'lib/feed/video',
    'lib/messages/chat',
    'lib/profile/page',
    'lib/detail/page',
    'lib/navigation/shell',
  ];
  final partDirective = RegExp(r'^\s*part(?:\s+of)?\s+', multiLine: true);

  test('refactored core subsystems stay below 800 lines without part directives',
      () {
    for (final rel in entrypoints) {
      final file = File(rel);
      expect(file.existsSync(), isTrue, reason: 'Missing entrypoint $rel');
      final text = file.readAsStringSync();
      final lineCount = '\n'.allMatches(text).length +
          (text.isNotEmpty && !text.endsWith('\n') ? 1 : 0);
      expect(
        lineCount,
        lessThan(maxLines),
        reason: '$rel exceeds $maxLines lines ($lineCount)',
      );
      expect(
        partDirective.hasMatch(text),
        isFalse,
        reason: '$rel must not use part / part of directives',
      );
    }

    for (final dirPath in subdirs) {
      final dir = Directory(dirPath);
      expect(dir.existsSync(), isTrue, reason: 'Missing module dir $dirPath');
      final dartFiles = dir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      expect(
        dartFiles,
        isNotEmpty,
        reason: 'Expected extracted Dart libraries in $dirPath',
      );
      for (final file in dartFiles) {
        final text = file.readAsStringSync();
        final lineCount = '\n'.allMatches(text).length +
            (text.isNotEmpty && !text.endsWith('\n') ? 1 : 0);
        expect(
          lineCount,
          lessThan(maxLines),
          reason: '${file.path} exceeds $maxLines lines ($lineCount)',
        );
        expect(
          partDirective.hasMatch(text),
          isFalse,
          reason: '${file.path} must not use part / part of directives',
        );
      }
    }
  });
}
