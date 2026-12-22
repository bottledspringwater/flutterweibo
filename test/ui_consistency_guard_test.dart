import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

// Mask literals and comments while retaining line numbers for CI diagnostics.
final _nonCode = RegExp(
  r'''//[^\n]*|/\*[\s\S]*?\*/|"""[\s\S]*?"""|'''
  r"'''[\s\S]*?'''|"
  r'''r?'(?:\\.|[^'\\\n])*'|r?"(?:\\.|[^"\\\n])*"''',
);
final _calls = RegExp(
  r'\bScaffoldMessenger\s*\.\s*of\s*\(|\.\s*showSnackBar\s*\('
  r'|\b(?:showDialog|showGeneralDialog|showModalBottomSheet|ListTile|CheckboxListTile|SwitchListTile(?:\s*\.\s*adaptive)?)\s*(?:<[^;()]+>)?\s*\('
  r'|\bHapticFeedback\s*\.\s*\w+\s*\(|\bCircularProgressIndicator\s*\.\s*adaptive\s*\(',
);
final _route = RegExp(r'\bMaterialPageRoute\s*(?:<[^;()]+>)?\s*\(');
final _viewer = RegExp(r'\b(?:ImageViewer|VideoViewer)\s*\(');

Iterable<int> _violations(String source) sync* {
  final code = source.replaceAllMapped(
      _nonCode, (m) => m[0]!.replaceAll(RegExp(r'[^\n]'), ' '));
  for (final match in _calls.allMatches(code)) {
    yield match.start;
  }
  for (final route in _route.allMatches(code)) {
    var depth = 1;
    var end = route.end;
    while (end < code.length && depth > 0) {
      if (code[end] == '(') depth++;
      if (code[end] == ')') depth--;
      end++;
    }
    if (_viewer.hasMatch(code.substring(route.end, end))) yield route.start;
  }
}

void main() {
  test('guard ignores examples and scopes viewers to their route', () {
    expect(_violations("""
      // showDialog(context);
      /* HapticFeedback.mediumImpact(); */
      print('SwitchListTile()');
      MaterialPageRoute(builder: (_) => Other()); ImageViewer();
      showDialog<bool>(context: context);
      MaterialPageRoute<void>(builder: (_) => Wrap(child: VideoViewer()));
    """), hasLength(2));
  });

  test('guard catches each direct primitive including multiline calls', () {
    for (final snippet in [
      'ScaffoldMessenger.of(context)',
      'messenger.showSnackBar(bar)',
      'showDialog<void>(context: context)',
      'showGeneralDialog (context: context)',
      'showModalBottomSheet<String> (context: context)',
      'ListTile(title: Text("x"))',
      'CheckboxListTile(value: true, onChanged: null)',
      'SwitchListTile.adaptive(value: true)',
      'HapticFeedback.selectionClick()',
      'CircularProgressIndicator.adaptive()',
      'MaterialPageRoute<void>(\n builder: (_) => ImageViewer())',
    ]) {
      expect(_violations(snippet), hasLength(1), reason: snippet);
    }
  });

  test('feature code uses shared UI primitives and viewer routes', () {
    final failures = <String>[];
    for (final file in Directory('lib')
        .listSync(recursive: true, followLinks: false)
        .whereType<File>()) {
      final path = file.path.replaceAll('\\', '/');
      if (!path.endsWith('.dart') ||
          path.startsWith('lib/ui/') ||
          path.startsWith('lib/l10n/')) continue;
      final source = file.readAsStringSync();
      for (final offset in _violations(source)) {
        failures.add(
            '$path:${source.substring(0, offset).split('\n').length} ${source.substring(offset).split('\n').first}');
      }
    }
    expect(failures, isEmpty);
  });
}
