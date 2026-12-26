import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const maxLines = 600;
  final partDirective = RegExp(r'^\s*part(?:\s+of)?\s+', multiLine: true);
  final selfInitFinal = RegExp(
    r'^\s*(?:static\s+)?final\s+(?:[\w<>?,\s]+\s+)?([A-Za-z_]\w*)\s*=\s*([A-Za-z_]\w*)\s*;',
    multiLine: true,
  );

  bool isGeneratedL10n(String path) {
    final normalized = path.replaceAll('\\', '/');
    return normalized == 'lib/l10n' || normalized.startsWith('lib/l10n/');
  }

  test(
      'all hand-written Dart files under lib/ stay below 600 lines without part directives or self-init globals',
      () {
    final libDir = Directory('lib');
    expect(libDir.existsSync(), isTrue);

    final dartFiles = libDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart') && !isGeneratedL10n(f.path))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    expect(dartFiles.length, greaterThan(400));

    final violations = <String>[];
    for (final file in dartFiles) {
      final text = file.readAsStringSync();
      final lineCount = '\n'.allMatches(text).length +
          (text.isNotEmpty && !text.endsWith('\n') ? 1 : 0);
      if (lineCount >= maxLines) {
        violations.add('${file.path}: $lineCount lines (>= $maxLines)');
      }
      if (partDirective.hasMatch(text)) {
        violations.add('${file.path}: contains part / part of directive');
      }
      for (final match in selfInitFinal.allMatches(text)) {
        if (match.group(1) == match.group(2)) {
          violations.add(
              '${file.path}: self-referential initializer "${match.group(0)?.trim()}"');
        }
      }
    }

    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}
