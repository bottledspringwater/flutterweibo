import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';
import 'package:flutterweibo/profile/profile_section_view.dart';
import 'package:flutterweibo/profile/profile_sections.dart';
import 'package:material_ui/material_ui.dart';

const _vaultClients = {
  'lib/session/cookie_backup.dart',
  'lib/session/saved_accounts_store.dart',
  'lib/session/sso_session_renewer.dart',
  'lib/app/feed_probe_state.dart',
};
const _launchers = {
  'lib/app/content_link_router.dart',
  'lib/app/content_link_media_opener.dart',
  'lib/detail/article_reader_page.dart',
  'lib/detail/text_translation.dart',
  'lib/feed/image_vision.dart',
  'lib/feed/video/video_menus_and_headers.dart',
  'lib/messages/chat/chat_thread_media.dart',
  'lib/profile/profile_section_view.dart',
  'lib/update/app_update_sheet.dart',
};

final _rawController =
    RegExp(r'\bTextEditingController\s*(?:\.\s*fromValue\s*)?\(');
final _fields = RegExp(r'\bText(?:Form)?Field\s*\(');
final _controller = RegExp(r'controller\s*:');
final _wipe = RegExp(r'\.\s*deleteAllCookies\s*\(');
final _launch = RegExp(r'\blaunchUrl\s*\(');
final _vault = RegExp(r'\bSessionCredentialVault\b');
final _credential =
    RegExp(r'weibo\.(?:cookies|accounts)\.|message_cache_owner');
final _tokens =
    RegExp(r'''//[^\n]*|/\*|r?"""|r?''' + "'''|" + r'''r?['"]|[{}]''');
final _commentBoundary = RegExp(r'/\*|\*/');

// Preserve offsets, exposing interpolation expressions as code. Only literal
// segments are inspected for keys, so quoted examples in comments are inert.
class _Scanner {
  _Scanner(this.source) : code = source.codeUnits.toList();
  final String source;
  final List<int> code;
  final literals = <(int, String)>[];

  void mask(int start, int end, {bool literal = false}) {
    if (literal) literals.add((start, source.substring(start, end)));
    code.fillRange(start, end, 32);
  }

  int scan([int start = 0, bool interpolation = false]) {
    var depth = 0;
    while (start < source.length) {
      final next = source.indexOf(_tokens, start);
      if (next < 0) break;
      final m = _tokens.matchAsPrefix(source, next)!;
      start = m.end;
      final token = m[0]!;
      if (token == '{') {
        depth++;
      } else if (token == '}') {
        if (interpolation && depth == 0) return m.end;
        depth--;
      } else if (token.startsWith('//')) {
        mask(m.start, m.end);
      } else if (token == '/*') {
        var nesting = 1;
        start = source.length;
        for (final edge in _commentBoundary.allMatches(source, m.end)) {
          nesting += edge[0] == '/*' ? 1 : -1;
          if (nesting == 0) {
            start = edge.end;
            break;
          }
        }
        mask(m.start, start);
      } else {
        start = string(m);
      }
    }
    return source.length;
  }

  int string(Match m) {
    final raw = m[0]!.startsWith('r');
    final quote = raw ? m[0]!.substring(1) : m[0]!;
    var segment = m.start;
    var i = m.end;
    while (i < source.length) {
      if (source.startsWith(quote, i)) {
        i += quote.length;
        mask(segment, i, literal: true);
        return i;
      }
      if (!raw && source[i] == '\\') {
        i += 2;
      } else if (!raw && source.startsWith(r'${', i)) {
        mask(segment, i + 1, literal: true);
        i = scan(i + 2, true);
        segment = i;
      } else {
        i++;
      }
    }
    mask(segment, source.length, literal: true);
    return source.length;
  }
}

// Only a named argument on this field counts, never one on a nested widget.
bool _hasController(String code, int start) {
  var depth = 0;
  var argument = start;
  for (var i = start; i < code.length; i++) {
    final c = code[i];
    if ('([{'.contains(c)) {
      depth++;
    } else if (')]}'.contains(c)) {
      if (depth == 0) break;
      depth--;
    } else if (depth == 0 && c == ',') {
      argument = i + 1;
    } else if (depth == 0 &&
        c == ':' &&
        _controller.matchAsPrefix(code.substring(argument, i + 1).trimLeft()) !=
            null) {
      return true;
    }
  }
  return false;
}

List<String> _violations(String source, {String path = 'feature.dart'}) {
  final scanner = _Scanner(source)..scan();
  final code = String.fromCharCodes(scanner.code);
  final errors = <String>[];
  void report(int offset, String issue) {
    final line = '\n'.allMatches(source.substring(0, offset)).length + 1;
    errors.add('$path:$line $issue');
  }

  for (final m in _rawController.allMatches(code)) {
    report(m.start, 'Use EmojiSafeTextEditingController');
  }
  for (final m in _fields.allMatches(code)) {
    if (!_hasController(code, m.end)) report(m.start, 'Missing controller');
  }
  if (path != 'lib/session/web_session_store.dart') {
    for (final m in _wipe.allMatches(code)) {
      report(m.start, 'Global cookie wipe');
    }
  }
  if (!_launchers.contains(path)) {
    for (final m in _launch.allMatches(code)) {
      report(m.start, 'Unapproved launchUrl');
    }
  }
  if (_vaultClients.contains(path) && !_vault.hasMatch(code)) {
    report(0, 'Missing SessionCredentialVault');
  }
  for (final (offset, literal) in scanner.literals) {
    if (!_vaultClients.contains(path) && _credential.hasMatch(literal)) {
      report(offset, 'Credential key outside vault clients');
    }
    if (path != 'lib/session/session_credential_vault.dart' &&
        literal.contains('weibo.vault.master_key.')) {
      report(offset, 'Master key outside vault');
    }
  }
  return errors;
}

void main() {
  test('detects raw controllers and scopes named arguments to each field', () {
    for (final snippet in [
      'TextEditingController()',
      'TextEditingController /* gap */ .fromValue(value)',
      'TextField(\n decoration: Other(controller: x),\n)',
      'TextFormField(onChanged: (v) { f(controller: v); })',
      'TextField(/* controller: x */ hint: "controller: y")',
      'TextField(), TextField(controller: x)',
    ]) {
      expect(_violations(snippet), hasLength(1), reason: snippet);
    }
    expect(_violations('TextFormField(\n decoration: f(")"), controller : c)'),
        isEmpty);
  });

  test('detects destructive wipes, launches and misplaced key literals', () {
    for (final snippet in [
      'CookieManager.instance().deleteAllCookies ()',
      'await launchUrl (uri)',
      "'weibo.cookies.v1'",
      'r"weibo.accounts.v1"',
      "'''message_cache_owner'''",
      "'weibo.vault.master_key.v1'",
      r'"value: ${launchUrl(uri)}"',
    ]) {
      expect(_violations(snippet), hasLength(1), reason: snippet);
    }
    for (final path in _vaultClients) {
      expect(
          _violations('// SessionCredentialVault\n"SessionCredentialVault"',
              path: path),
          hasLength(1));
      expect(
          _violations("SessionCredentialVault.read('weibo.cookies.v1')",
              path: path),
          isEmpty);
    }
  });

  test('ignores comments, strings and safe constructor names', () {
    expect(_violations(r"""
      // TextField() launchUrl() 'weibo.accounts.v1'
      /* 'weibo.cookies.v1' /* nested */ 'message_cache_owner'
         'weibo.vault.master_key.v1' x.deleteAllCookies() */
      'escaped \' TextEditingController()';
      r'''TextFormField() launchUrl(uri)''';
      "https://example.org/x.deleteAllCookies()"; "launchUrl(uri)";
      EmojiSafeTextEditingController.fromValue(value);
      class EmojiSafeTextEditingController extends TextEditingController {}
    """), isEmpty);
  });

  test('guard input isolation, cookie deletion, vault access and URL launching',
      () {
    final scanned = <String>{};
    final failures = <String>[];
    for (final file in Directory('lib')
        .listSync(recursive: true, followLinks: false)
        .whereType<File>()) {
      final path = file.path.replaceAll('\\', '/');
      if (!path.endsWith('.dart') || path.startsWith('lib/l10n/')) continue;
      scanned.add(path);
      failures.addAll(_violations(file.readAsStringSync(), path: path));
    }
    expect(_vaultClients.difference(scanned), isEmpty);
    expect(failures, isEmpty, reason: failures.join('\n'));
  });

  testWidgets(
      'weibo content and shortener profile links use PostEmbedScope while direct external URLs use in-app browser',
      (tester) async {
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    final launches = <String>[];
    messenger.setMockMethodCallHandler(launcher, (call) async {
      launches.add(call.method);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    final opened = <Uri>[];
    await tester.pumpWidget(PostEmbedScope(
      onOpenWeb: (_, uri) => opened.add(uri),
      child: const SizedBox(),
    ));
    final context = tester.element(find.byType(SizedBox));
    for (final url in [
      'https://huodong.weibo.com/event/2026',
      'https://t.cn/A6test12',
    ]) {
      await openProfileSectionLink(context, '1',
          ProfileSectionLink(title: 'Link', url: url), (_) async => {});
      expect(launches, isEmpty);
      expect(opened.last, Uri.parse(url));
    }
    const externalUrl = 'https://example.org/about';
    await openProfileSectionLink(
        context,
        '1',
        const ProfileSectionLink(title: 'About', url: externalUrl),
        (_) async => {});
    expect(launches, isNotEmpty);
    expect(opened, hasLength(2));
  });
}
