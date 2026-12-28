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

const _appBarExceptions = {
  'lib/detail/article_reader_page.dart',
  'lib/detail/history/restored_post_version_page.dart',
  'lib/detail/post_detail_page.dart',
  'lib/feed/image_viewer.dart',
  'lib/feed/media_viewer_surface.dart',
  'lib/feed/video/video_controls_overlay.dart',
  'lib/messages/chat_attachment_viewer.dart',
  'lib/navigation/boards/home_style_top_bar.dart',
  'lib/navigation/client_shell.dart',
  'lib/profile/page/profile_tab_widgets.dart',
  'lib/search/page/search_page_banner.dart',
  'lib/supertopics/page/super_topic_detail_page.dart',
  'lib/supertopics/page/super_topic_header.dart',
};
final _appBar = RegExp(r'\bAppBar\s*\(');
final _sheet = RegExp(r'\bshowAppBottomSheet\s*(?:<[^;()]+>)?\s*\(');
final _bareSection =
    RegExp(r'\bbuilder:\s*\([^)]*\)\s*=>\s*(?:const\s+)?AppSection\s*\(');

Iterable<int> _violations(String source, {String path = ''}) sync* {
  final code = source.replaceAllMapped(
      _nonCode, (m) => m[0]!.replaceAll(RegExp(r'[^\n]'), ' '));
  if (path != 'lib/ui/app_page_bar.dart' && !_appBarExceptions.contains(path)) {
    yield* _appBar.allMatches(code).map((m) => m.start);
  }
  yield* _scopedCalls(code, _sheet, _bareSection);
  if (path.startsWith('lib/ui/')) return;
  yield* _calls.allMatches(code).map((m) => m.start);
  yield* _scopedCalls(code, _route, _viewer);
}

Iterable<int> _scopedCalls(String code, RegExp outer, RegExp inner) sync* {
  for (final call in outer.allMatches(code)) {
    var depth = 1;
    var end = call.end;
    while (end < code.length && depth > 0) {
      if (code[end] == '(') depth++;
      if (code[end] == ')') depth--;
      end++;
    }
    if (inner.hasMatch(code.substring(call.end, end))) yield call.start;
  }
}

void main() {
  test('guard ignores examples and scopes viewers to their route', () {
    expect(_violations("""
      // showDialog(context); AppBar();
      /* showAppBottomSheet(context,
          builder: (_) => AppSection()); */
      showAppBottomSheet(context, builder: (_) => Padding(child: AppSection()));
      Other(builder: (_) => AppSection());
      /* HapticFeedback.mediumImpact(); */
      print('SwitchListTile()');
      MaterialPageRoute(builder: (_) => Other()); ImageViewer();
      showDialog<bool>(context: context);
      MaterialPageRoute<void>(builder: (_) => Wrap(child: VideoViewer()));
    """), hasLength(2));
  });

  test('guard catches each direct primitive including multiline calls', () {
    for (final snippet in [
      'AppBar()',
      'showAppBottomSheet<void>(context,\n builder: (ctx) => /* gap */ AppSection())',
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
      if (!path.endsWith('.dart') || path.startsWith('lib/l10n/')) continue;
      final source = file.readAsStringSync();
      for (final offset in _violations(source, path: path)) {
        failures.add(
            '$path:${source.substring(0, offset).split('\n').length} ${source.substring(offset).split('\n').first}');
      }
    }
    expect(failures, isEmpty);
  });
}
