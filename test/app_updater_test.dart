import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/timeline_image_settings.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/update/app_update_sheet.dart';
import 'package:flutterweibo/update/app_updater.dart';

const _name = 'flutterweibo-1.28-release-arm64-v8a.apk';
const _url =
    'https://github.com/bottledspringwater/flutterweibo/releases/download/v1.28/$_name';
const _bytes = [80, 75, 3, 4, 1, 2, 3, 4];
final _hash = sha256.convert(_bytes).toString();

Map<String, dynamic> _release({String? digest}) => {
      'tag_name': 'v1.28',
      'assets': [
        for (final abi in [
          'arm64-v8a',
          'armeabi-v7a',
          'x86_64',
          'universal',
          'unsigned.ipa'
        ])
          {
            'name': _name.replaceAll(
                'arm64-v8a.apk', abi.endsWith('ipa') ? abi : '$abi.apk'),
            'browser_download_url': _url,
            'size': _bytes.length,
            if (digest != null) 'digest': 'sha256:$digest'
          },
        {
          'name': 'bad.apk',
          'browser_download_url': 'http://example.com/bad.apk'
        }
      ]
    };

class _Headers implements HttpHeaders {
  final values = <String, String>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      values[name] = value.toString();
  @override
  String? value(String name) => values[name];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.bytes, [this.statusCode = 200]);
  final List<int> bytes;
  @override
  final int statusCode;
  @override
  final _Headers headers = _Headers();
  @override
  int get contentLength => bytes.length;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.fromIterable([bytes.take(2).toList(), bytes.skip(2).toList()])
          .listen(onData,
              onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request implements HttpClientRequest {
  _Request(this.respond);
  final _Response Function(_Headers) respond;
  @override
  final _Headers headers = _Headers();
  @override
  bool followRedirects = true;
  @override
  Future<HttpClientResponse> close() async => respond(headers);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client implements HttpClient {
  final urls = <Uri>[];
  var release = _release(digest: _hash);
  _Response Function(_Headers) download = (_) => _Response(_bytes);
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    urls.add(url);
    return _Request(url.host == 'api.github.com'
        ? (_) => _Response(utf8.encode(jsonEncode(release)))
        : download);
  }

  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SheetController extends AppUpdateController {
  _SheetController() : super(isAndroidOverride: true) {
    currentVersion = '1.27.0';
    release = GitHubReleaseInfo.fromJson(_release(digest: _hash));
    asset = release!.assets.first;
    status = AppUpdateStatus.updateAvailable;
  }
  final finish = Completer<void>();
  @override
  Future<void> downloadAndInstall() async {
    status = AppUpdateStatus.downloading;
    downloadedBytes = 4;
    totalBytes = 8;
    notifyListeners();
    await finish.future;
    status = AppUpdateStatus.launched;
    notifyListeners();
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('weibo/app_updater');
  late Directory dir;
  late _Client client;
  late List<MethodCall> calls;
  late bool allowed;
  late AppUpdateController updater;
  AppUpdateController create(bool android) => AppUpdateController(
      isAndroidOverride: android,
      currentVersionLoader: () async => '1.27.0',
      httpClientFactory: () => client,
      channel: channel);
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('update-test');
    client = _Client();
    calls = [];
    allowed = true;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      calls.add(call);
      return switch (call.method) {
        'getInstallInfo' => {
            'abis': ['arm64-v8a'],
            'updatesDir': dir.path,
            'canInstallPackages': allowed
          },
        'installApk' => allowed ? 'launched' : 'permission_required',
        'openInstallPermissionSettings' => true,
        'canInstallPackages' => allowed,
        'cleanupStaleApks' => 0,
        _ => throw UnsupportedError(call.method)
      };
    });
    updater = create(true);
  });
  tearDown(() {
    updater.dispose();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    dir.deleteSync(recursive: true);
  });
  test('numeric versions compare core first and pad missing segments', () {
    expect(compareAppVersions('v1.27', '1.27.0'), 0);
    expect(compareAppVersions('v1.28', '1.27.0'), greaterThan(0));
    expect(compareAppVersions('V1.27.1-rc+4', '1.27.0'), greaterThan(0));
    expect(compareAppVersions('v1.26', '1.27.0'), lessThan(0));
  });
  test('display versions shorten only a zero patch and preserve pre-release',
      () {
    expect(formatDisplayAppVersion('v1.29.0+32'), '1.29');
    expect(formatDisplayAppVersion('1.29.0-dev.1'), '1.29-dev.1');
    expect(formatDisplayAppVersion(' V1.29.0-rc.1+32 '), '1.29-rc.1');
    expect(formatDisplayAppVersion('1.29.1'), '1.29.1');
    expect(formatDisplayAppVersion('1.29'), '1.29');
    expect(formatDisplayAppVersion('1.29.0.1'), '1.29.0.1');
  });

  test('SemVer orders identifiers, prefixes and stable releases', () {
    const versions = [
      '1.29.0-1',
      '1.29.0-2',
      '1.29.0-10',
      '1.29.0-11a',
      '1.29.0-A',
      '1.29.0-alpha',
      '1.29.0-alpha.1',
      '1.29.0-alpha.beta',
      '1.29.0-beta',
      '1.29.0-beta.2',
      '1.29.0-beta.11',
      '1.29.0-dev.1',
      '1.29.0-rc.1',
      '1.29.0-rc-1',
      '1.29',
      '1.29.1-dev.1',
    ];
    for (var i = 0; i < versions.length; i++) {
      for (var j = 0; j < versions.length; j++) {
        expect(
            compareAppVersions(versions[i], versions[j]).sign, i.compareTo(j),
            reason: '${versions[i]} vs ${versions[j]}');
      }
    }
    expect(compareAppVersions(' V1.29-dev.1+32 ', '1.29.0-dev.1+33'), 0);
    expect(compareAppVersions('1.29.0', '1.29-dev.1'), greaterThan(0));
    expect(
        compareAppVersions('1-99999999999999999999', '1-100000000000000000000'),
        lessThan(0));
  });

  test('GitHub tags retain pre-release precedence', () {
    final release = GitHubReleaseInfo.fromJson(
        _release()..['tag_name'] = 'v1.29.0-rc.1+32');
    expect(release.version, '1.29.0-rc.1');
  });

  test('APK selection skips incompatible Flutter split builds', () {
    GitHubReleaseInfo release(List<String> names) =>
        GitHubReleaseInfo.fromJson({
          'tag_name': 'v1.28',
          'assets': [
            for (final name in names)
              {'name': name, 'browser_download_url': _url},
          ],
        });
    const arm = 'app-arm64-v8a-release.apk';
    final onlyArm = release([arm, _name]);
    expect(onlyArm.assets.first.abi, 'arm64-v8a');
    expect(onlyArm.selectBestApk(['ARM64-V8A'])?.name, arm);
    expect(onlyArm.selectBestApk(['x86_64']), isNull);
    final fallback = release([arm, 'app-release.apk']);
    expect(fallback.selectBestApk(['x86_64'])?.name, 'app-release.apk');
  });

  test('APK selection respects ABI priority and parses both checksum sources',
      () {
    final body = 'Fixes\n\n\n\nMore\n### SHA-256 校验值\n```\n$_hash *$_name\n```';
    final info = GitHubReleaseInfo.fromJson(_release()..['body'] = body);
    expect(cleanReleaseNotes(body), 'Fixes\n\nMore');
    expect(info.assets, hasLength(4));
    expect(info.selectBestApk(['arm64-v8a'])!.sha256, _hash);
    expect(info.selectBestApk(['x86_64', 'arm64-v8a'])!.name,
        endsWith('x86_64.apk'));
    expect(info.selectBestApk([])!.name, endsWith('universal.apk'));
    expect(
        GitHubReleaseInfo.fromJson(_release(digest: _hash.toUpperCase()))
            .assets
            .first
            .sha256,
        _hash);
  });
  test('background checks throttle but still clean stale files', () async {
    await updater.maybeCheckInBackground();
    updater.dispose();
    updater = create(true);
    await updater.maybeCheckInBackground();
    expect(client.urls, hasLength(1));
    expect(calls.where((c) => c.method == 'cleanupStaleApks'), hasLength(2));
  });
  test('same release is current and cannot start a download', () async {
    client.release['tag_name'] = 'v1.27';
    await updater.checkForUpdate();
    expect(updater.status, AppUpdateStatus.upToDate);
    await updater.downloadAndInstall();
    expect(client.urls, hasLength(1));
  });
  test('invalid ZIP signature is rejected even without a digest', () async {
    client.release = _release();
    client.download = (_) => _Response([..._bytes]..first = 0);
    await updater.checkForUpdate();
    await updater.downloadAndInstall();
    expect(updater.errorKind, AppUpdateErrorKind.checksumMismatch);
    expect(dir.listSync(), isEmpty);
    expect(calls.any((c) => c.method == 'installApk'), isFalse);
  });
  test('corrupt cached APK is replaced before installation', () async {
    final target = File('${dir.path}/$_name')
      ..writeAsBytesSync([..._bytes]..last = 0);
    await updater.checkForUpdate();
    await updater.downloadAndInstall();
    expect(client.urls, hasLength(2));
    expect(target.readAsBytesSync(), _bytes);
    expect(updater.status, AppUpdateStatus.launched);
  });
  test('verified APK launches installer and is reused', () async {
    await updater.checkForUpdate();
    await updater.downloadAndInstall();
    expect(updater.status, AppUpdateStatus.launched);
    expect(calls.last.arguments, {'path': '${dir.path}/$_name'});
    await updater.downloadAndInstall();
    expect(client.urls, hasLength(2));
    expect(calls.where((c) => c.method == 'installApk'), hasLength(2));
  });
  test(
      'resume requests remaining bytes, accepts full restart or partial response',
      () async {
    await updater.checkForUpdate();
    for (final partial in [true, false]) {
      File('${dir.path}/$_name.part').writeAsBytesSync(_bytes.take(4).toList());
      client.download = (headers) {
        expect(headers.value('range'), 'bytes=4-');
        return partial
            ? (_Response(_bytes.sublist(4), 206)
              ..headers.set('content-range', 'bytes 4-7/8'))
            : _Response(_bytes);
      };
      await updater.downloadAndInstall();
      expect(updater.status, AppUpdateStatus.launched);
      File('${dir.path}/$_name').deleteSync();
    }
  });
  test('HTTP redirects are rejected before contacting the insecure host',
      () async {
    client.download = (_) =>
        _Response([], 302)..headers.set('location', 'http://unsafe.test/apk');
    await updater.checkForUpdate();
    await updater.downloadAndInstall();
    expect(updater.errorKind, AppUpdateErrorKind.download);
    expect(client.urls, hasLength(2));
    expect(calls.any((c) => c.method == 'installApk'), isFalse);
  });
  test('cancel interrupts the download before installation', () async {
    await updater.checkForUpdate();
    final pending = updater.downloadAndInstall();
    updater.cancelDownload();
    await pending;
    expect(updater.status, AppUpdateStatus.updateAvailable);
    expect(calls.any((c) => c.method == 'installApk'), isFalse);
  });
  test('checksum mismatch removes partial file and blocks installer', () async {
    client.download = (_) => _Response([..._bytes]..last = 0);
    await updater.checkForUpdate();
    await updater.downloadAndInstall();
    expect(updater.errorKind, AppUpdateErrorKind.checksumMismatch);
    expect(dir.listSync(), isEmpty);
    expect(calls.any((c) => c.method == 'installApk'), isFalse);
  });
  test('mirror requires HTTPS and a trusted checksum', () async {
    for (final prefix in [
      'http://host',
      'https://u:p@host',
      'https://a b',
      'https:///'
    ]) {
      expect(() => buildDownloadUri(_url, prefix), throwsFormatException);
    }
    expect(buildDownloadUri(_url, 'https://mirror.test///').toString(),
        'https://mirror.test/$_url');
    client.release = _release();
    await updater.setMirrorPrefix('https://mirror.test/');
    await updater.checkForUpdate();
    await updater.downloadAndInstall();
    expect(updater.errorKind, AppUpdateErrorKind.missingChecksum);
    expect(client.urls, hasLength(1));
    client.release = _release(digest: _hash);
    await updater.checkForUpdate();
    await updater.downloadAndInstall();
    expect(client.urls.last.host, 'mirror.test');
    expect(updater.status, AppUpdateStatus.launched);
  });
  test('return from permission settings retries installation once', () async {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    allowed = false;
    await updater.checkForUpdate();
    await updater.downloadAndInstall();
    expect(updater.status, AppUpdateStatus.awaitingPermission);
    expect(calls.last.method, 'openInstallPermissionSettings');
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    allowed = true;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(updater.status, AppUpdateStatus.launched);
    expect(calls.where((c) => c.method == 'installApk'), hasLength(2));
  });
  test('unsupported platform skips all work', () async {
    updater.dispose();
    updater = create(false);
    await updater.maybeCheckInBackground();
    await updater.checkForUpdate();
    await updater.downloadAndInstall();
    await updater.installDownloadedApk();
    expect(calls, isEmpty);
    expect(client.urls, isEmpty);
  });

  Widget app(Widget home) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: home);
  for (final android in [false, true]) {
    testWidgets('settings update visibility on Android = $android',
        (tester) async {
      tester.view.physicalSize = const Size(800, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final images = TimelineImageSettings();
      addTearDown(images.dispose);
      final controller = create(android);
      addTearDown(controller.dispose);
      await tester.pumpWidget(TimelineImageScope(
          settings: images,
          child: app(ClientShell(
              appUpdater: controller,
              feedBuilder: (_, scroll) => ListView(controller: scroll),
              onFeedSelected: (_) {},
              accountStatus: '已登录',
              authenticated: true,
              onLogin: () {},
              onSearch: (_, __) {},
              onProfile: () {},
              onClearSession: () async {}))));
      await tester.tapAt(tester.getCenter(find.descendant(
          of: find.byType(GlassBottomNavigation),
          matching: find.bySemanticsLabel('我的'))));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      expect(find.text('问题反馈与诊断'), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-check-updates')),
          android ? findsOneWidget : findsNothing);
    });
  }
  testWidgets('sheet shows progress and installer handoff', (tester) async {
    final sheet = _SheetController();
    addTearDown(sheet.dispose);
    await tester.pumpWidget(app(Scaffold(
        body: Builder(
            builder: (context) => TextButton(
                onPressed: () => showAppUpdateSheet(context, sheet),
                child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final button = find.text('下载并安装');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    sheet.finish.complete();
    await tester.pumpAndSettle();
    expect(find.text('已打开系统安装程序'), findsOneWidget);
  });
}
