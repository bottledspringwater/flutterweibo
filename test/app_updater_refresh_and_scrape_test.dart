import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/update/app_update_sheet.dart';
import 'package:flutterweibo/update/app_updater.dart';

const _base = '/bottledspringwater/flutterweibo/releases';
const _bytes = [80, 75, 3, 4, 1, 2, 3, 4];
final _hash = sha256.convert(_bytes).toString();
const _apk = 'app-arm64-v8a.apk';
const _ipa = 'unsigned.ipa';

Map<String, dynamic> _release(String tag, List<String> names) => {
      'tag_name': tag,
      'assets': [
        for (final name in names)
          {
            'name': name,
            'browser_download_url':
                'https://github.com$_base/download/$tag/$name',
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
  final requests = <_Request>[];
  String? redirect;
  String? notesPage;
  var tag = 'v1.53', apiStatus = 200, pageStatus = 200;
  var names = [_apk, _ipa];
  bool htmlIpa = true, webAvailable = true;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    urls.add(url);
    final request = _Request((headers) {
      if (url.host == 'api.github.com') {
        return _Response(
            utf8.encode(jsonEncode(_release(tag, names))), apiStatus);
      }
      if (!webAvailable) return _Response([], 503);
      if (url.path == '$_base/latest') {
        return _Response([], 302)
          ..headers.set('location', redirect ?? '$_base/tag/$tag');
      }
      if (url.path == '$_base/expanded_assets/$tag') {
        return _Response(utf8.encode('''
<li><a href="$_base/download/$tag/$_apk">APK</a>
<span>sha256:$_hash</span><span>74.2 MB</span></li>
${htmlIpa ? '<li><a href="https://github.com$_base/download/$tag/$_ipa">IPA</a><span>81 MB</span></li>' : ''}
<li><a href="/archive/$tag.zip">Source code</a></li>'''));
      }
      if (url.path == '$_base/tag/$tag') {
        return _Response(
            utf8.encode(notesPage ??
                '''
<div class="markdown-body release"><div><h3>更新内容</h3></div>
<ul><li>Fix &amp; improve &#x41;&#66;</li></ul>
<h3>SHA-256 校验值</h3><li><code>$_ipa</code>：<code>$_hash</code></li>
</div><div>Outside</div>'''),
            pageStatus);
      }
      if (url.path.endsWith('/$_apk')) return _Response(_bytes);
      throw HttpException('Unexpected request $url');
    });
    requests.add(request);
    return request;
  }

  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('Markdown checksums support backticks and both colons', () {
    final info = GitHubReleaseInfo.fromJson(_release('v1.54', [_apk, _ipa])
      ..['body'] = '- `$_apk`: `$_hash`\n- $_ipa：$_hash');
    expect(info.assets.single.sha256, _hash);
    expect(info.ipaAsset?.sha256, _hash);
  });
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('weibo/app_updater');
  late Directory dir;
  late _Client client;
  late DateTime now;
  late int installs;
  late AppUpdateController updater;
  AppUpdateController create({bool ios = false}) => AppUpdateController(
      isAndroidOverride: !ios,
      isIosOverride: ios,
      currentVersionLoader: () async => '1.52.0',
      clock: () => now,
      httpClientFactory: () => client,
      channel: channel);
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('update-refresh-');
    client = _Client();
    now = DateTime.utc(2026);
    installs = 0;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      if (call.method == 'installApk') {
        installs++;
        return 'launched';
      }
      if (call.method == 'cleanupStaleApks') return 0;
      return {
        'abis': ['arm64-v8a'],
        'updatesDir': dir.path,
        'canInstallPackages': true
      };
    });
    updater = create();
  });
  tearDown(() {
    updater.dispose();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    dir.deleteSync(recursive: true);
  });
  Future<void> tap(WidgetTester tester, Finder button) async {
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showAppUpdateSheet(context, updater),
                    child: const Text('open'))))));
    await tap(tester, find.text('open'));
  }

  final refresh = find.byKey(const ValueKey('app-update-refresh'));
  testWidgets('reopening after 15 seconds discovers the next release',
      (tester) async {
    await open(tester);
    expect(updater.release?.version, '1.53');
    Navigator.pop(tester.element(refresh));
    await tester.pumpAndSettle();
    client.tag = 'v1.54';
    now = now.add(const Duration(seconds: 15));
    await tap(tester, find.text('open'));
    expect(updater.release?.version, '1.54');
    expect(client.urls, hasLength(2));
  });
  testWidgets('manual refresh inside cooldown invalidates the installed path',
      (tester) async {
    await updater.checkForUpdate();
    await tester.runAsync(updater.downloadAndInstall);
    expect(installs, 1);
    await updater.checkForUpdate();
    await updater.installDownloadedApk();
    expect(installs, 2);
    await updater.checkForUpdate();
    client.tag = 'v1.54';
    await open(tester);
    expect(updater.release?.version, '1.53');
    await tap(tester, refresh);
    expect(updater.release?.version, '1.54');
    expect(updater.downloadedBytes, 0);
    expect(updater.totalBytes, 0);
    await updater.installDownloadedApk();
    expect(installs, 2);
  });
  testWidgets('403 refresh loads HTML notes, sizes and verified mirror APK',
      (tester) async {
    await updater.setMirrorPrefix('https://mirror.test');
    await open(tester);
    expect(updater.release?.version, '1.53');
    client
      ..tag = 'v1.54'
      ..apiStatus = 403;
    await tap(tester, refresh);
    expect(client.urls.skip(1).map((u) => u.path), [
      '/repos$_base/latest',
      '$_base/latest',
      '$_base/expanded_assets/v1.54',
      '$_base/tag/v1.54'
    ]);
    expect(updater.release?.version, '1.54');
    for (final request in client.requests) {
      expect(request.followRedirects, isFalse);
      expect(request.headers.value('cache-control'), 'no-cache');
      expect(request.headers.value('user-agent'), 'flutterweibo-updater');
    }
    expect(client.requests.first.headers.value('accept'),
        'application/vnd.github+json');
    expect(client.requests.last.headers.value('accept'), 'text/html');
    expect(updater.release!.assets.single.sha256, _hash);
    expect(updater.release!.ipaAsset?.sha256, _hash);
    expect(find.text('arm64-v8a / 74.2 MB'), findsOneWidget);
    expect(find.textContaining('- Fix & improve AB'), findsOneWidget);
    expect(updater.release!.notes, isNot(contains('SHA-256')));
    await tester.runAsync(updater.downloadAndInstall);
    await tester.pumpAndSettle();
    expect(client.urls.last.host, 'mirror.test');
    expect(updater.status, AppUpdateStatus.launched);
    expect(installs, 1);
  });
  test('429 uses body-content notes and checksums from a pre block', () async {
    client
      ..apiStatus = 429
      ..notesPage =
          '<div data-test-selector="body-content"><div><p>Fix&nbsp;&lt;A&gt;</p></div>'
              '<h3>SHA-256</h3><pre>$_hash *$_ipa</pre></div><p>Outside</p>';
    await updater.checkForUpdate();
    expect(updater.release?.notes, 'Fix <A>');
    expect(updater.release?.ipaAsset?.sha256, _hash);
  });
  test('web fallback never follows an insecure tag redirect', () async {
    client
      ..apiStatus = 403
      ..redirect = 'http://github.com$_base/tag/v1.54';
    await updater.checkForUpdate();
    expect(updater.errorKind, AppUpdateErrorKind.check);
    expect(client.urls, hasLength(2));
  });
  test('partial API release recovers both files even if notes fail', () async {
    client
      ..tag = 'v1.54'
      ..names = []
      ..pageStatus = 503;
    await updater.checkForUpdate();
    expect(updater.release?.version, '1.54');
    expect(updater.asset?.name, _apk);
    expect(updater.release?.ipaAsset?.name, _ipa);
    expect(updater.release?.notes, '');
  });
  testWidgets('missing IPA fails the check and retry recovers via HTML',
      (tester) async {
    updater.dispose();
    updater = create(ios: true);
    client
      ..names = [_apk]
      ..htmlIpa = false;
    await open(tester);
    expect(updater.status, AppUpdateStatus.error);
    expect(updater.errorKind, AppUpdateErrorKind.check);
    client.htmlIpa = true;
    await tap(tester, find.text('重试'));
    expect(updater.status, AppUpdateStatus.updateAvailable);
    expect(find.text('IPA / 81 MB'), findsOneWidget);
  });
  testWidgets('failed check keeps old details and retry checks again',
      (tester) async {
    await open(tester);
    client
      ..tag = 'v1.54'
      ..apiStatus = 429
      ..webAvailable = false;
    await updater.checkForUpdate(silent: true);
    expect(updater.status, AppUpdateStatus.updateAvailable);
    expect(updater.release?.version, '1.53');
    await tap(tester, refresh);
    expect(updater.errorKind, AppUpdateErrorKind.check);
    expect(updater.release?.version, '1.53');
    client.apiStatus = 200;
    await tap(tester, find.text('重试'));
    expect(updater.release?.version, '1.54');
    expect(installs, 0);
  });
  test('background check revalidates an available update after 12 hours',
      () async {
    await updater.checkForUpdate();
    client.tag = 'v1.54';
    now = now.add(const Duration(hours: 12));
    await updater.maybeCheckInBackground();
    expect(updater.release?.version, '1.54');
  });
}
