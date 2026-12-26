import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  bool isGeneratedL10n(String path) {
    final normalized = path.replaceAll('\\', '/');
    return normalized == 'lib/l10n' || normalized.startsWith('lib/l10n/');
  }

  // Only truly dynamic runtime RegExps that interpolate runtime arguments belong here.
  const dynamicRuntimeAllowlist = {
    'lib/feed/models/weibo_rich_text.dart',
    'lib/messages/page/message_row_body.dart',
    'lib/update/app_updater.dart',
  };

  final topLevelDecl = RegExp(r'^(?:final|const)\s');
  final staticDecl = RegExp(r'^\s*static\s+(?:final|const)\s');

  bool isHoistedDeclaration(List<String> lines, int index) {
    final current = lines[index];
    final trimmed = current.trimLeft();
    if (trimmed.startsWith('final ') ||
        trimmed.startsWith('static final ') ||
        trimmed.startsWith('static const ')) {
      // Only treat `final ` at column 0 as top-level (indented `final ` is method-local).
      if (trimmed.startsWith('final ') && current.startsWith(' ')) {
        return false;
      }
      return true;
    }
    for (var back = 1; back <= 3 && index - back >= 0; back++) {
      final prev = lines[index - back];
      if (topLevelDecl.hasMatch(prev) || staticDecl.hasMatch(prev)) {
        return true;
      }
    }
    return false;
  }

  test(
      'all constant-pattern RegExps in lib/ are hoisted as top-level or static finals',
      () {
    final libDir = Directory('lib');
    expect(libDir.existsSync(), isTrue);

    final dartFiles = libDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart') && !isGeneratedL10n(f.path))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    final violations = <String>[];
    for (final file in dartFiles) {
      final normalized = file.path.replaceAll('\\', '/');
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (!line.contains('RegExp(')) continue;
        final trimmed = line.trim();
        if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
        if (isHoistedDeclaration(lines, i)) continue;
        if (dynamicRuntimeAllowlist.contains(normalized) &&
            lines
                .skip(i)
                .take(4)
                .any((snippet) => snippet.contains('RegExp.escape'))) {
          continue;
        }
        violations.add('$normalized:${i + 1}: $trimmed');
      }
    }

    expect(
      violations,
      isEmpty,
      reason:
          'Found non-hoisted method-local RegExp calls:\n${violations.join('\n')}',
    );
  });
}
