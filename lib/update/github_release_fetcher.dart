import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../performance/fast_patterns.dart';

final _zeroPatch = RegExp(r'^(\d+\.\d+)\.0(?=-|$)');
final _versionPrefix = RegExp(r'^[vV]');
final _checksumHeading =
    RegExp(r'^###\s+SHA-256', multiLine: true, caseSensitive: false);
final _markdownHeading = RegExp(r'^#{1,6}[ \t]+', multiLine: true);
final _excessNewlines = RegExp(r'\n(?:[ \t]*\n){2,}');
final _apkAbi = RegExp(
    r'(?:^|[-_])(arm64-v8a|armeabi-v7a|x86_64|universal)(?:[-_.]|\.apk$)',
    caseSensitive: false);
final _unsafeFileCharacter = RegExp(r'[^A-Za-z0-9_.-]');
final _checksumLine = RegExp(r'\b([a-fA-F0-9]{64})\s+\*?([^\r\n]+)');
final _sha256Digest = RegExp(r'^sha256:([a-f0-9]{64})$', caseSensitive: false);

final githubReleasesUri =
    Uri.parse('https://github.com/bottledspringwater/flutterweibo/releases');
final _latest = Uri.parse(
    'https://api.github.com/repos/bottledspringwater/flutterweibo/releases/latest');

String _version(String input) =>
    input.trim().replaceFirst(_versionPrefix, '').split('+').first;

String formatDisplayAppVersion(String input) =>
    _version(input).replaceFirstMapped(_zeroPatch, (m) => m[1]!);

int compareAppVersions(String a, String b) {
  final left = _version(a).split('-'), right = _version(b).split('-');
  List<BigInt> core(String value) => value
      .split('.')
      .map((part) => BigInt.tryParse(part) ?? BigInt.zero)
      .toList();
  final x = core(left.first), y = core(right.first);
  for (var i = 0; i < x.length || i < y.length; i++) {
    final result = (i < x.length ? x[i] : BigInt.zero)
        .compareTo(i < y.length ? y[i] : BigInt.zero);
    if (result != 0) return result;
  }

  if (left.length == 1 || right.length == 1) {
    return right.length.compareTo(left.length);
  }
  // Only the first hyphen separates the core from the pre-release.
  final preA = left.skip(1).join('-').split('.');
  final preB = right.skip(1).join('-').split('.');
  for (var i = 0; i < preA.length && i < preB.length; i++) {
    final a = preA[i], b = preB[i];
    if (a == b) continue;
    final numericA = isAsciiDigits(a), numericB = isAsciiDigits(b);
    if (numericA != numericB) return numericA ? -1 : 1;
    if (!numericA) return a.compareTo(b);
    final result = BigInt.parse(a).compareTo(BigInt.parse(b));
    if (result != 0) return result;
  }
  return preA.length.compareTo(preB.length);
}

String cleanReleaseNotes(String rawBody) => rawBody
    .replaceAll('\r\n', '\n')
    .split(_checksumHeading)
    .first
    .replaceAll(_markdownHeading, '')
    .replaceAll(_excessNewlines, '\n\n')
    .trim();

bool isTrustedHttpsUri(Uri uri) =>
    uri.scheme == 'https' && uri.host.isNotEmpty && uri.userInfo.isEmpty;

class GitHubApkAsset {
  const GitHubApkAsset(this.name, this.url, this.size, this.sha256,
      {this.sizeLabel});
  final String name, url;
  final int size;
  final String? sha256, sizeLabel;
  String get abi => _apkAbi.firstMatch(name)?.group(1)?.toLowerCase() ?? 'APK';
  String get safeName => name.replaceAll(_unsafeFileCharacter, '_');
}

class GitHubReleaseInfo {
  GitHubReleaseInfo._(this.version, this.notes, this.assets, this.ipaAsset);
  final GitHubApkAsset? ipaAsset;
  final String version, notes;
  final List<GitHubApkAsset> assets;
  factory GitHubReleaseInfo.fromJson(Map<String, dynamic> json) {
    final body = json['body'] as String? ?? '';
    final hashes = _checksums(body);
    final assets = <GitHubApkAsset>[];
    GitHubApkAsset? ipa;
    for (final entry in (json['assets'] as List? ?? []).whereType<Map>()) {
      final name = entry['name'], url = entry['browser_download_url'];
      if (name is! String ||
          !(name.toLowerCase().endsWith('.apk') ||
              name.toLowerCase().endsWith('.ipa')) ||
          url is! String) continue;
      final uri = Uri.tryParse(url);
      if (uri == null || !isTrustedHttpsUri(uri)) continue;
      final digest =
          _sha256Digest.firstMatch(entry['digest']?.toString() ?? '');
      final asset = GitHubApkAsset(
          name,
          url,
          (entry['size'] as num?)?.toInt() ?? 0,
          digest?.group(1)?.toLowerCase() ?? hashes[name]);
      if (name.toLowerCase().endsWith('.ipa')) {
        ipa ??= asset;
      } else {
        assets.add(asset);
      }
    }
    return GitHubReleaseInfo._(_version(json['tag_name'] as String),
        cleanReleaseNotes(body), assets, ipa);
  }
  GitHubApkAsset? selectBestApk(List<String> supportedAbis) {
    for (final abi in [
      ...supportedAbis.map((e) => e.toLowerCase()),
      'universal'
    ]) {
      for (final asset in assets) {
        if (asset.abi == abi) return asset;
      }
    }
    return assets.where((asset) => asset.abi == 'APK').firstOrNull;
  }
}

final _namedHash = RegExp(
    r'`?([A-Za-z0-9_.-]+\.(?:apk|ipa))`?\s*[:：]\s*`?([a-fA-F0-9]{64})`?');
final _releaseDiv = RegExp(
    r'''<div\b[^>]*(?:data-test-selector=["']body-content["']|class=["'][^"']*\bmarkdown-body\b[^"']*["'])[^>]*>''');
final _divEdge = RegExp(r'<div(?:\s|>)|</div\s*>');
final _heading = RegExp(r'<h[1-6][^>]*>');
final _item = RegExp(r'<li\b[^>]*>');
final _break = RegExp(r'</(?:h[1-6]|li|p|div|pre|blockquote)>|<br\s*/?>');
final _tag = RegExp(r'<[^>]*>');
final _entity = RegExp(r'&(?:amp|lt|gt|quot|nbsp|#(\d+)|#x([0-9a-fA-F]+));');
final _assetBlock = RegExp(r'<li\b.*?</li>', dotAll: true);
final _downloadLink = RegExp(
    r'\shref="((?:https://github\.com)?/bottledspringwater/flutterweibo/releases/download/[^"\x27\s<>?#]+)"');
final _assetHash = RegExp(r'sha256:([a-fA-F0-9]{64})\b');
final _size = RegExp(r'>\s*(\d+(?:\.\d+)?\s*(?:Bytes|B|KB|MB|GB))\s*<');

Map<String, String> _checksums(String body) => {
      for (final m in _checksumLine.allMatches(body))
        m[2]!.trimRight(): m[1]!.toLowerCase(),
      for (final m in _namedHash.allMatches(body)) m[1]!: m[2]!.toLowerCase(),
    };

String _decodeEntity(Match match) {
  const named = {
    '&amp;': '&',
    '&lt;': '<',
    '&gt;': '>',
    '&quot;': '"',
    '&nbsp;': ' '
  };
  final raw = match[0]!;
  final value = named[raw];
  if (value != null) return value;
  final code =
      int.tryParse(match[1] ?? match[2]!, radix: match[1] == null ? 16 : 10);
  return code == null || code > 0x10ffff ? raw : String.fromCharCode(code);
}

String _releaseBody(String page) {
  final start = _releaseDiv.firstMatch(page)?.end;
  if (start == null) return '';
  var depth = 1;
  for (final edge in _divEdge.allMatches(page, start)) {
    depth += edge[0]!.startsWith('</') ? -1 : 1;
    if (depth == 0) {
      return page
          .substring(start, edge.start)
          .replaceAll(_heading, '\n### ')
          .replaceAll(_item, '\n- ')
          .replaceAll(_break, '\n')
          .replaceAll(_tag, '')
          .replaceAllMapped(_entity, _decodeEntity);
    }
  }
  return '';
}

GitHubReleaseInfo _fromHtml(String tag, String assetsHtml, String page) {
  final body = _releaseBody(page);
  final hashes = _checksums(body);
  final apks = <GitHubApkAsset>[];
  GitHubApkAsset? ipa;
  for (final block in _assetBlock.allMatches(assetsHtml)) {
    final html = block[0]!;
    final link = _downloadLink.firstMatch(html)?[1];
    if (link == null) continue;
    final uri = githubReleasesUri.resolve(link);
    if (!isTrustedHttpsUri(uri)) continue;
    final name = uri.pathSegments.last;
    final lower = name.toLowerCase();
    if (!lower.endsWith('.apk') && !lower.endsWith('.ipa')) continue;
    final hash = _assetHash.firstMatch(html)?[1]?.toLowerCase() ?? hashes[name];
    final asset = GitHubApkAsset(name, uri.toString(), 0, hash,
        sizeLabel: _size.firstMatch(html)?[1]?.trim());
    if (lower.endsWith('.ipa')) {
      ipa ??= asset;
    } else {
      apks.add(asset);
    }
  }
  return GitHubReleaseInfo._(_version(tag), cleanReleaseNotes(body), apks, ipa);
}

const _jsonAccept = 'application/vnd.github+json';
const _mib = 1024 * 1024;

// A tag lookup stops at Location so the optional notes page is fetched only once.
Future<String> _read(HttpClient client, Uri uri,
    {bool findTag = false, bool api = false}) async {
  final prefix = '${githubReleasesUri.path}/tag/';
  for (var hops = 0;; hops++) {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    request.headers
      ..set(HttpHeaders.userAgentHeader, 'flutterweibo-updater')
      ..set(HttpHeaders.cacheControlHeader, 'no-cache')
      ..set(HttpHeaders.acceptHeader, api ? _jsonAccept : 'text/html');
    final response = await request.close();
    final code = response.statusCode;
    if (const [301, 302, 303, 307, 308].contains(code)) {
      await response.drain<void>();
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (hops >= 3 || location == null) {
        if (findTag) throw const HttpException('Missing release tag redirect');
        throw const HttpException('Invalid redirect');
      }
      uri = uri.resolve(location);
      if (!isTrustedHttpsUri(uri))
        throw const HttpException('Invalid redirect');
      if (findTag && uri.path.startsWith(prefix)) {
        final tag = Uri.decodeComponent(uri.path.substring(prefix.length));
        if (tag.isNotEmpty) return tag;
      }
      continue;
    }
    if (findTag || code != 200) {
      await response.drain<void>();
      if (findTag) throw const HttpException('Missing release tag redirect');
      throw HttpException('HTTP $code');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length > (api ? _mib : 2 * _mib)) {
        throw const HttpException('Oversized release metadata');
      }
      bytes.add(chunk);
    }
    return utf8.decode(bytes.takeBytes());
  }
}

Future<GitHubReleaseInfo> fetchLatestGitHubRelease(HttpClient client,
    {required bool Function(GitHubReleaseInfo) hasRequiredAsset}) async {
  final elapsed = Stopwatch()..start();
  try {
    // Leave time for the web fallback within the controller's 15-second budget.
    final json = await _read(client, _latest, api: true)
        .timeout(const Duration(seconds: 6));
    final info =
        GitHubReleaseInfo.fromJson(jsonDecode(json) as Map<String, dynamic>);
    if (hasRequiredAsset(info)) return info;
  } catch (_) {
    // The unauthenticated API can be rate limited independently of github.com.
  }
  final tag = await _read(client, Uri.parse('$githubReleasesUri/latest'),
      findTag: true);
  final encoded = Uri.encodeComponent(tag);
  final assets = await _read(
      client, Uri.parse('$githubReleasesUri/expanded_assets/$encoded'));
  var page = '';
  try {
    // Slow asset requests must not leave the optional page racing the outer timeout.
    final remaining = const Duration(seconds: 14) - elapsed.elapsed;
    if (remaining > Duration.zero) {
      page = await _read(client, Uri.parse('$githubReleasesUri/tag/$encoded'))
          .timeout(remaining);
    }
  } catch (_) {
    // Asset digests can still verify a download without release notes.
  }
  final info = _fromHtml(tag, assets, page);
  if (!hasRequiredAsset(info))
    throw const FormatException('Missing platform release asset');
  return info;
}
