import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../performance/fast_patterns.dart';

final _versionPrefix = RegExp(r'^[vV]');
final _zeroPatch = RegExp(r'^(\d+\.\d+)\.0(?=-|$)');
final _checksumHeading =
    RegExp(r'^###\s+SHA-256', multiLine: true, caseSensitive: false);
final _markdownHeading = RegExp(r'^#{1,6}[ \t]+', multiLine: true);
final _excessNewlines = RegExp(r'\n(?:[ \t]*\n){2,}');
final _invalidMirrorCharacter = RegExp(r'[\s\x00-\x1f\x7f\\]');
final _trailingSlashes = RegExp(r'/+$');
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
const _timeout = Duration(seconds: 15);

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

bool _https(Uri uri) =>
    uri.scheme == 'https' && uri.host.isNotEmpty && uri.userInfo.isEmpty;
String _normalizeMirror(String prefix) {
  if (prefix.isEmpty) return '';
  final uri = Uri.tryParse(prefix);
  if (uri == null ||
      !_https(uri) ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.authority.contains('@') ||
      _invalidMirrorCharacter.hasMatch(prefix)) {
    throw const FormatException('Invalid HTTPS mirror');
  }
  return prefix.replaceFirst(_trailingSlashes, '');
}

Uri buildDownloadUri(String rawUrl, String? mirrorPrefix) {
  final direct = Uri.parse(rawUrl);
  if (!_https(direct)) throw const FormatException('Expected HTTPS');
  final mirror = _normalizeMirror(mirrorPrefix ?? '');
  return mirror.isEmpty ? direct : Uri.parse('$mirror/$rawUrl');
}

class GitHubApkAsset {
  const GitHubApkAsset(this.name, this.url, this.size, this.sha256);
  final String name, url;
  final int size;
  final String? sha256;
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
    final assets = <GitHubApkAsset>[];
    GitHubApkAsset? ipa;
    for (final entry in (json['assets'] as List? ?? []).whereType<Map>()) {
      final name = entry['name'], url = entry['browser_download_url'];
      if (name is! String ||
          !(name.toLowerCase().endsWith('.apk') ||
              name.toLowerCase().endsWith('.ipa')) ||
          url is! String) continue;
      final uri = Uri.tryParse(url);
      if (uri == null || !_https(uri)) continue;
      final digest =
          _sha256Digest.firstMatch(entry['digest']?.toString() ?? '') ??
              _checksumLine
                  .allMatches(body)
                  .where((m) => m[2]!.trimRight() == name)
                  .firstOrNull;
      final asset = GitHubApkAsset(
          name,
          url,
          (entry['size'] as num?)?.toInt() ?? 0,
          digest?.group(1)?.toLowerCase());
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

enum AppUpdateStatus {
  idle,
  checking,
  upToDate,
  updateAvailable,
  downloading,
  installing,
  awaitingPermission,
  launched,
  error
}

enum AppUpdateErrorKind {
  check,
  download,
  checksumMismatch,
  missingChecksum,
  install
}

class AppUpdateController extends ChangeNotifier {
  AppUpdateController(
      {this.isAndroidOverride,
      this.isIosOverride,
      Future<String> Function()? currentVersionLoader,
      HttpClient Function()? httpClientFactory,
      FlutterSecureStorage? storage,
      MethodChannel? channel})
      : _versionLoader = currentVersionLoader ??
            (() async => (await PackageInfo.fromPlatform()).version),
        _clientFactory = httpClientFactory ?? HttpClient.new,
        _storage = storage ?? const FlutterSecureStorage(),
        _channel = channel ?? const MethodChannel('weibo/app_updater');
  final bool? isAndroidOverride, isIosOverride;
  bool get isAndroid =>
      isAndroidOverride ?? (isIosOverride != true && Platform.isAndroid);
  bool get isIos =>
      isIosOverride ?? (isAndroidOverride != true && Platform.isIOS);
  bool get isSupported => isAndroid || isIos;
  GitHubApkAsset? get ipaAsset => isIos ? release?.ipaAsset : null;
  Uri? get ipaDownloadUri =>
      ipaAsset == null ? null : buildDownloadUri(ipaAsset!.url, mirrorPrefix);
  final Future<String> Function() _versionLoader;
  final HttpClient Function() _clientFactory;
  final FlutterSecureStorage _storage;
  final MethodChannel _channel;
  static const _mirrorKey = 'weibo.update.mirror_prefix',
      _checkedKey = 'weibo.update.last_checked_ms';
  AppUpdateStatus status = AppUpdateStatus.idle;
  AppUpdateErrorKind? errorKind;
  GitHubReleaseInfo? release;
  GitHubApkAsset? asset;
  String currentVersion = '', mirrorPrefix = '';
  int downloadedBytes = 0, totalBytes = 0;
  String? _directory, _apkPath;
  HttpClient? _client;
  AppLifecycleListener? _listener;
  bool canInstallPackages = false;
  bool _disposed = false, _cancelled = false, _installing = false;
  bool get hasUpdate =>
      (isIos ? ipaAsset : asset) != null &&
      compareAppVersions(release!.version, currentVersion) > 0;
  bool get _disabled => _disposed || !isSupported;
  void _set(AppUpdateStatus next, [AppUpdateErrorKind? error]) {
    if (_disposed) return;
    status = next;
    errorKind = error;
    notifyListeners();
  }

  Future<void> setMirrorPrefix(String prefix) async {
    if (_disabled) return;
    final value = _normalizeMirror(prefix);
    await _storage.write(key: _mirrorKey, value: value);
    mirrorPrefix = value;
    if (!_disposed) notifyListeners();
  }

  Future<void> maybeCheckInBackground() async {
    if (_disabled || status == AppUpdateStatus.downloading || _installing)
      return;
    if (!isIos) {
      try {
        await _channel.invokeMethod<int>('cleanupStaleApks');
      } catch (_) {}
    }
    if (_disabled) return;
    try {
      final last =
          int.tryParse(await _storage.read(key: _checkedKey) ?? '') ?? 0;
      final elapsed = DateTime.now().millisecondsSinceEpoch - last;
      if (elapsed >= 0 && elapsed < const Duration(hours: 12).inMilliseconds)
        return;
    } catch (_) {}
    if (status == AppUpdateStatus.idle) await checkForUpdate(silent: true);
  }

  Future<void> checkForUpdate({bool silent = false}) async {
    if (_disabled ||
        _client != null ||
        _installing ||
        status == AppUpdateStatus.downloading ||
        status == AppUpdateStatus.checking ||
        status == AppUpdateStatus.awaitingPermission) return;
    _apkPath = null;
    asset = null;
    release = null;
    _set(AppUpdateStatus.checking);
    try {
      currentVersion = await _versionLoader();
      if (_disabled) return;
      var abis = <String>[];
      if (!isIos) {
        final info =
            await _channel.invokeMapMethod<String, dynamic>('getInstallInfo');
        abis = (info!['abis'] as List).cast<String>();
        canInstallPackages = info['canInstallPackages'] == true;
        _directory = info['updatesDir'] as String;
        if (_directory!.isEmpty) throw const FormatException();
      }
      try {
        mirrorPrefix =
            _normalizeMirror(await _storage.read(key: _mirrorKey) ?? '');
      } catch (_) {
        mirrorPrefix = '';
      }
      if (_disabled) return;
      final client = _client = _clientFactory();
      final data = await _getRelease(client).timeout(_timeout);
      final best = isIos ? null : data.selectBestApk(abis);
      final newer = compareAppVersions(data.version, currentVersion) > 0;
      if (!isIos && newer && best == null)
        throw const FormatException('Missing APK');
      release = data;
      asset = best;
      try {
        await _storage.write(
            key: _checkedKey,
            value: DateTime.now().millisecondsSinceEpoch.toString());
      } catch (_) {}
      _set(hasUpdate
          ? AppUpdateStatus.updateAvailable
          : AppUpdateStatus.upToDate);
    } catch (_) {
      _set(silent ? AppUpdateStatus.idle : AppUpdateStatus.error,
          silent ? null : AppUpdateErrorKind.check);
    } finally {
      _client?.close(force: true);
      _client = null;
    }
  }

  Future<GitHubReleaseInfo> _getRelease(HttpClient client) async {
    var uri = _latest;
    for (var redirects = 0;;) {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      request.headers
          .set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      request.headers.set(HttpHeaders.userAgentHeader, 'flutterweibo-updater');
      final response = await request.close();
      final code = response.statusCode;
      if ([301, 302, 303, 307, 308].contains(code)) {
        if (++redirects > 3) throw const HttpException('Too many redirects');
        final location = response.headers.value(HttpHeaders.locationHeader);
        if (location == null) throw const HttpException('Missing redirect');
        uri = uri.resolve(location);
        if (!_https(uri)) throw const HttpException('Invalid redirect');
        await response.drain<void>();
        continue;
      }
      if (code != 200) throw HttpException('HTTP $code');
      final chunks = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (chunks.length + chunk.length > 1024 * 1024) {
          throw const HttpException('Oversized release metadata');
        }
        chunks.add(chunk);
      }
      final body = utf8.decode(chunks.takeBytes());
      return GitHubReleaseInfo.fromJson(
          jsonDecode(body) as Map<String, dynamic>);
    }
  }

  void cancelDownload() {
    if (_disabled || status != AppUpdateStatus.downloading) return;
    _cancelled = true;
    _client?.close(force: true);
  }

  bool get _stopped => _disposed || _cancelled;

  Future<bool> _valid(File file, GitHubApkAsset apk) async {
    final length = await file.length();
    if (length < 4 || (apk.size > 0 && length != apk.size)) return false;
    final magic = await file.openRead(0, 4).expand((chunk) => chunk).toList();
    if (magic[0] != 80 || magic[1] != 75 || magic[2] != 3 || magic[3] != 4)
      return false;
    return apk.sha256 == null ||
        (await sha256.bind(file.openRead()).first).toString() == apk.sha256;
  }

  Future<void> downloadAndInstall() async {
    if (_disabled ||
        isIos ||
        !hasUpdate ||
        _client != null ||
        _installing ||
        status == AppUpdateStatus.downloading ||
        status == AppUpdateStatus.checking) return;
    final apk = asset!;
    final mirror = mirrorPrefix;
    if (mirror.isNotEmpty && apk.sha256 == null) {
      _set(AppUpdateStatus.error, AppUpdateErrorKind.missingChecksum);
      return;
    }
    _cancelled = false;
    _apkPath = null;
    downloadedBytes = 0;
    totalBytes = apk.size;
    _set(AppUpdateStatus.downloading);
    final target = File('$_directory/${apk.safeName}');
    final part = File('${target.path}.part');
    try {
      await target.parent.create(recursive: true);
      final cached = apk.sha256 != null &&
          await target.exists() &&
          await _valid(target, apk);
      if (_stopped) return;
      if (!cached) {
        var offset = await part.exists() ? await part.length() : 0;
        // Never mix an old mirror fragment into an unverifiable direct download.
        if (apk.sha256 == null || (apk.size > 0 && offset > apk.size))
          offset = 0;
        if (offset == 0 || offset != apk.size) {
          if (_stopped) return;
          final client = _client = _clientFactory();
          await _transfer(client, buildDownloadUri(apk.url, mirror), part,
              offset, apk.size);
        }
        if (_stopped) return;
        if (!await _valid(part, apk)) {
          await part.delete();
          _set(AppUpdateStatus.error, AppUpdateErrorKind.checksumMismatch);
          return;
        }
        if (_stopped) return;
        await part.rename(target.path);
      }
      if (_stopped) return;
      _apkPath = target.path;
      await installDownloadedApk();
    } catch (_) {
      if (!_stopped) _set(AppUpdateStatus.error, AppUpdateErrorKind.download);
    } finally {
      _client?.close(force: true);
      _client = null;
      if (_cancelled) _set(AppUpdateStatus.updateAvailable);
    }
  }

  Future<void> _transfer(
      HttpClient client, Uri uri, File part, int offset, int size) async {
    for (var redirects = 0;;) {
      if (_stopped) return;
      final request = await client.getUrl(uri).timeout(_timeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, 'flutterweibo-updater');
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      if (offset > 0)
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
      final response = await request.close().timeout(_timeout);
      final code = response.statusCode;
      if ([301, 302, 303, 307, 308].contains(code)) {
        if (++redirects > 5) throw const HttpException('Too many redirects');
        final location = response.headers.value(HttpHeaders.locationHeader);
        if (location == null) throw const HttpException('Missing redirect');
        uri = uri.resolve(location);
        if (!_https(uri)) throw const HttpException('Invalid redirect');
        await response.drain<void>().timeout(_timeout);
        continue;
      }
      if (code == 416 && offset > 0) {
        await response.drain<void>().timeout(_timeout);
        offset = 0;
        continue;
      }
      if (code == 200) {
        offset = 0;
      } else if (code == 206) {
        final range = response.headers.value(HttpHeaders.contentRangeHeader);
        if (range == null || !range.startsWith('bytes $offset-'))
          throw const HttpException('Invalid range');
      } else {
        throw HttpException('HTTP $code');
      }
      downloadedBytes = offset;
      totalBytes = size > 0
          ? size
          : response.contentLength > 0
              ? offset + response.contentLength
              : 0;
      final timer = Stopwatch()..start();
      final output =
          await part.open(mode: offset > 0 ? FileMode.append : FileMode.write);
      try {
        await for (final chunk
            in response.timeout(const Duration(seconds: 30))) {
          if (_stopped) return;
          if (size > 0 && downloadedBytes + chunk.length > size) {
            throw const HttpException('Oversized APK');
          }
          await output.writeFrom(chunk);
          downloadedBytes += chunk.length;
          if (timer.elapsedMilliseconds >= 100 ||
              downloadedBytes == totalBytes) {
            if (!_stopped) notifyListeners();
            timer.reset();
          }
        }
      } finally {
        await output.close();
      }
      return;
    }
  }

  Future<void> installDownloadedApk() async {
    if (_disabled || _apkPath == null || _installing) return;
    _installing = true;
    _set(AppUpdateStatus.installing);
    try {
      final result =
          await _channel.invokeMethod<String>('installApk', {'path': _apkPath});
      if (_disabled) return;
      if (result == 'permission_required') {
        canInstallPackages = false;
        _listener ??= AppLifecycleListener(onResume: _onAppResumed);
        _set(AppUpdateStatus.awaitingPermission);
        if (await _channel
                .invokeMethod<bool>('openInstallPermissionSettings') !=
            true) {
          _set(AppUpdateStatus.error, AppUpdateErrorKind.install);
        }
      } else if (result == 'launched') {
        canInstallPackages = true;
        _set(AppUpdateStatus.launched);
      } else {
        _set(AppUpdateStatus.error, AppUpdateErrorKind.install);
      }
    } catch (_) {
      _set(AppUpdateStatus.error, AppUpdateErrorKind.install);
    } finally {
      _installing = false;
    }
  }

  Future<void> _onAppResumed() async {
    if (_disabled || status != AppUpdateStatus.awaitingPermission) return;
    try {
      canInstallPackages =
          await _channel.invokeMethod<bool>('canInstallPackages') == true;
      if (canInstallPackages && status == AppUpdateStatus.awaitingPermission) {
        await installDownloadedApk();
      }
    } catch (_) {
      _set(AppUpdateStatus.error, AppUpdateErrorKind.install);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _client?.close(force: true);
    _listener?.dispose();
    super.dispose();
  }
}
