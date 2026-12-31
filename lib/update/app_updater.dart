import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'github_release_fetcher.dart';

export 'github_release_fetcher.dart'
    show
        GitHubApkAsset,
        GitHubReleaseInfo,
        cleanReleaseNotes,
        githubReleasesUri,
        compareAppVersions,
        formatDisplayAppVersion;

final _invalidMirrorCharacter = RegExp(r'[\s\x00-\x1f\x7f\\]');
final _trailingSlashes = RegExp(r'/+$');
const _timeout = Duration(seconds: 15);

String _normalizeMirror(String prefix) {
  if (prefix.isEmpty) return '';
  final uri = Uri.tryParse(prefix);
  if (uri == null ||
      !isTrustedHttpsUri(uri) ||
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
  if (!isTrustedHttpsUri(direct)) throw const FormatException('Expected HTTPS');
  final mirror = _normalizeMirror(mirrorPrefix ?? '');
  return mirror.isEmpty ? direct : Uri.parse('$mirror/$rawUrl');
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

enum AppUpdateErrorKind { check, download, checksumMismatch, missingChecksum, install }

class AppUpdateController extends ChangeNotifier {
  AppUpdateController(
      {this.isAndroidOverride,
      this.isIosOverride,
      Future<String> Function()? currentVersionLoader,
      HttpClient Function()? httpClientFactory,
      DateTime Function()? clock,
      FlutterSecureStorage? storage,
      MethodChannel? channel})
      : _versionLoader = currentVersionLoader ??
            (() async => (await PackageInfo.fromPlatform()).version),
        _clientFactory = httpClientFactory ?? HttpClient.new,
        _clock = clock ?? DateTime.now,
        _storage = storage ?? const FlutterSecureStorage(),
        _channel = channel ?? const MethodChannel('weibo/app_updater');
  final bool? isAndroidOverride, isIosOverride;
  bool get isAndroid =>
      isAndroidOverride ?? (isIosOverride != true && Platform.isAndroid);
  bool get isIos => isIosOverride ?? (isAndroidOverride != true && Platform.isIOS);
  bool get isSupported => isAndroid || isIos;
  GitHubApkAsset? get ipaAsset => isIos ? release?.ipaAsset : null;
  Uri? get ipaDownloadUri =>
      ipaAsset == null ? null : buildDownloadUri(ipaAsset!.url, mirrorPrefix);
  final Future<String> Function() _versionLoader;
  final HttpClient Function() _clientFactory;
  final DateTime Function() _clock;
  DateTime? _lastCheckedAt;
  static const autoRefreshCooldown = Duration(seconds: 15);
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
  bool get _canCheck =>
      !_disabled &&
      _client == null &&
      !_installing &&
      status != AppUpdateStatus.downloading &&
      status != AppUpdateStatus.checking &&
      status != AppUpdateStatus.awaitingPermission;
  bool get _refreshable =>
      status == AppUpdateStatus.idle ||
      status == AppUpdateStatus.upToDate ||
      status == AppUpdateStatus.updateAvailable ||
      (status == AppUpdateStatus.error && errorKind == AppUpdateErrorKind.check);
  bool get shouldAutoRefreshOnOpen =>
      _canCheck &&
      _refreshable &&
      (status != AppUpdateStatus.updateAvailable ||
          (_lastCheckedAt != null &&
              _clock().difference(_lastCheckedAt!) >= autoRefreshCooldown));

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
    if (_disabled || status == AppUpdateStatus.downloading || _installing) return;
    if (!isIos) {
      try {
        await _channel.invokeMethod<int>('cleanupStaleApks');
      } catch (_) {}
    }
    if (_disabled) return;
    try {
      final last = int.tryParse(await _storage.read(key: _checkedKey) ?? '') ?? 0;
      final elapsed = _clock().millisecondsSinceEpoch - last;
      if (elapsed >= 0 && elapsed < const Duration(hours: 12).inMilliseconds) return;
    } catch (_) {}
    if (_refreshable) await checkForUpdate(silent: true);
  }

  Future<void> checkForUpdate({bool silent = false}) async {
    if (!_canCheck) return;
    final prevRelease = release, prevAsset = asset, prevApkPath = _apkPath;
    _set(AppUpdateStatus.checking);
    try {
      currentVersion = await _versionLoader();
      if (_disabled) return;
      var abis = <String>[];
      if (!isIos) {
        final info = await _channel.invokeMapMethod<String, dynamic>('getInstallInfo');
        abis = (info!['abis'] as List).cast<String>();
        canInstallPackages = info['canInstallPackages'] == true;
        _directory = info['updatesDir'] as String;
        if (_directory!.isEmpty) throw const FormatException();
      }
      try {
        mirrorPrefix = _normalizeMirror(await _storage.read(key: _mirrorKey) ?? '');
      } catch (_) {
        mirrorPrefix = '';
      }
      if (_disabled) return;
      final client = _client = _clientFactory();
      final data = await fetchLatestGitHubRelease(client, hasRequiredAsset: (info) {
        final newer = compareAppVersions(info.version, currentVersion) > 0;
        if (!newer) return true;
        return isIos ? info.ipaAsset != null : info.selectBestApk(abis) != null;
      }).timeout(_timeout);
      final best = isIos ? null : data.selectBestApk(abis);
      final newer = compareAppVersions(data.version, currentVersion) > 0;
      if (newer && (isIos ? data.ipaAsset == null : best == null)) {
        throw FormatException(isIos ? 'Missing IPA' : 'Missing APK');
      }
      if (prevRelease?.version != data.version || prevAsset?.url != best?.url) {
        _apkPath = null;
        downloadedBytes = totalBytes = 0;
      } else {
        _apkPath = prevApkPath;
      }
      release = data;
      asset = best;
      _lastCheckedAt = _clock();
      try {
        await _storage.write(
            key: _checkedKey, value: _clock().millisecondsSinceEpoch.toString());
      } catch (_) {}
      _set(hasUpdate ? AppUpdateStatus.updateAvailable : AppUpdateStatus.upToDate);
    } catch (_) {
      if (!silent) {
        _set(AppUpdateStatus.error, AppUpdateErrorKind.check);
      } else if (prevRelease == null) {
        _set(AppUpdateStatus.idle);
      } else {
        _set(hasUpdate ? AppUpdateStatus.updateAvailable : AppUpdateStatus.upToDate);
      }
    } finally {
      _client?.close(force: true);
      _client = null;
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
      final cached =
          apk.sha256 != null && await target.exists() && await _valid(target, apk);
      if (_stopped) return;
      if (!cached) {
        var offset = await part.exists() ? await part.length() : 0;
        // Never mix an old mirror fragment into an unverifiable direct download.
        if (apk.sha256 == null || (apk.size > 0 && offset > apk.size)) offset = 0;
        if (offset == 0 || offset != apk.size) {
          if (_stopped) return;
          final client = _client = _clientFactory();
          await _transfer(
              client, buildDownloadUri(apk.url, mirror), part, offset, apk.size);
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
      if (offset > 0) request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
      final response = await request.close().timeout(_timeout);
      final code = response.statusCode;
      if ([301, 302, 303, 307, 308].contains(code)) {
        if (++redirects > 5) throw const HttpException('Too many redirects');
        final location = response.headers.value(HttpHeaders.locationHeader);
        if (location == null) throw const HttpException('Missing redirect');
        uri = uri.resolve(location);
        if (!isTrustedHttpsUri(uri)) throw const HttpException('Invalid redirect');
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
        await for (final chunk in response.timeout(const Duration(seconds: 30))) {
          if (_stopped) return;
          if (size > 0 && downloadedBytes + chunk.length > size) {
            throw const HttpException('Oversized APK');
          }
          await output.writeFrom(chunk);
          downloadedBytes += chunk.length;
          if (timer.elapsedMilliseconds >= 100 || downloadedBytes == totalBytes) {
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
        if (await _channel.invokeMethod<bool>('openInstallPermissionSettings') !=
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
