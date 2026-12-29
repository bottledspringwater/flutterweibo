import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutterweibo/app/feed_probe_page.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'web_session_test.dart' show MemoryCookieStore;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/app/system_entry_coordinator.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/update/app_update_sheet.dart';
import 'package:flutterweibo/update/app_updater.dart';
import 'package:flutterweibo/update/ios_update_links.dart';

const ipa = 'https://github.com/example/release/unsigned.ipa?a=b&c=d';
final releaseData = {
  'tag_name': 'v2.0',
  'assets': [
    {'name': 'ignored.ipa', 'browser_download_url': 'http://test/ignored.ipa'},
    {'name': 'unsigned.ipa', 'browser_download_url': ipa},
    {'name': 'app.apk', 'browser_download_url': 'https://test/app.apk'}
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
  _Response(this.bytes);
  final List<int> bytes;
  @override
  final int statusCode = 200;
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
  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _Request((_) => _Response(utf8.encode(jsonEncode(releaseData))));
  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget app(Widget home) => MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: home));

class _Drafts extends DraftsBoxStore {
  _Drafts() : super(const FlutterSecureStorage());
  @override
  Future<DraftEntry> save(String? uid,
          {required DraftKind kind,
          required OriginalPostDraft content,
          DraftTarget? target,
          String? id}) async =>
      DraftEntry(
          id: 'test', kind: kind, content: content, updatedAt: DateTime(2026));
}

class _Host extends FeedProbePage {
  const _Host(
      {required super.session, required super.draftsBox, required super.key});
  @override
  State<FeedProbePage> createState() => _HostState();
}

class _HostState extends FeedProbePageState {
  final log = <String>[];
  @override
  String? get draftOwner => 'test';
  @override
  void initState() {
    super.initState();
    unawaited(startSystemEntries());
  }

  void finishRestore() {
    setState(() {
      restoring = false;
      landingReady = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    resumeSystemEntries();
    return const SizedBox();
  }

  @override
  void dispose() {
    stopSystemEntries();
    super.dispose();
  }

  @override
  void openSavedLibrary() => log.add('saved');
  @override
  void openSearch(String query, bool showHotSearch) => log.add('search');
  @override
  void openShellMessages(MessageKind? kind) => log.add('messages');
  @override
  Future<bool> openComposer({DraftEntry? entry}) async {
    log.add(entry == null
        ? 'compose'
        : 'post ${entry.content.text} ${entry.content.photos.length}');
    return true;
  }

  @override
  Future<void> shareToChat(BuildContext sourceContext, String text) async {
    log.add('chat $text');
  }

  @override
  Future<void> sharePhotoToChat(
      BuildContext sourceContext, File photoFile) async {
    log.add('photo ${photoFile.path}');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final lateResult in [false, true]) {
    testWidgets(
        lateResult
            ? 'unmounted consumeInitialEntries cleans imports'
            : 'stopSystemEntries cleans queued imports', (tester) async {
      final root = Directory.systemTemp.createTempSync('share-test-');
      addTearDown(() => root.deleteSync(recursive: true));
      final image = File('${root.path}/shared_imports/share-test.jpg')
        ..createSync(recursive: true);
      final other = File('${root.path}/other.jpg')..createSync();
      final initial = Completer<List<Map>>();
      const channel = MethodChannel('weibo/system_entry');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) => initial.future);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final session = WebSession(store: MemoryCookieStore());
      final drafts = _Drafts();
      addTearDown(session.dispose);
      addTearDown(drafts.dispose);
      await tester.pumpWidget(app(_Host(
          key: GlobalKey<_HostState>(), session: session, draftsBox: drafts)));
      if (lateResult) await tester.pumpWidget(const SizedBox());
      initial.complete([
        {
          'type': 'share',
          'images': [image.path, other.path]
        }
      ]);
      await tester.pump();
      if (!lateResult) {
        expect(image.existsSync(), isTrue);
        await tester.pumpWidget(const SizedBox());
      }
      await tester.runAsync(() async {
        for (var i = 0; i < 50 && image.existsSync(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      });
      expect(image.existsSync(), isFalse);
      expect(other.existsSync(), isTrue);
    });
  }
  testWidgets(
      'channel queues until restoration, then routes shortcuts, links and shared content',
      (tester) async {
    const channel = MethodChannel('weibo/system_entry');
    final messenger = tester.binding.defaultBinaryMessenger;
    const url = 'https://weibo.com/123/abc';
    final key = GlobalKey<_HostState>();
    final session = WebSession(store: MemoryCookieStore());
    final drafts = _Drafts();
    addTearDown(session.dispose);
    addTearDown(drafts.dispose);
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'consumeInitialEntries');
      return [
        {'type': 'url', 'url': url},
        for (final id in ['compose', 'search', 'messages', 'saved'])
          {'type': 'shortcut', 'id': id}
      ];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(app(PostEmbedScope(
        onOpenWeb: (_, uri) => key.currentState!.log.add(uri.toString()),
        child: _Host(key: key, session: session, draftsBox: drafts))));
    final state = key.currentState!;
    expect(state.log, isEmpty);
    state.finishRestore();
    for (var i = 0; i < 8; i++) {
      await tester.pump();
    }
    expect(state.log, [url, 'compose', 'search', 'messages', 'saved']);
    Future<void> share(
        SystemShareAction action, String text, List<String> images) async {
      await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall('onSystemEntry',
              {'type': 'share', 'text': text, 'images': images})),
          (_) {});
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(action)));
      await tester.pumpAndSettle();
    }

    await share(SystemShareAction.post, 'sample', ['a.jpg', 'b.jpg']);
    await share(SystemShareAction.chat, 'hello', []);
    await share(SystemShareAction.chat, '', ['a.jpg']);
    await share(SystemShareAction.link, 'see $url', []);
    expect(
        state.log.skip(5), ['post sample 2', 'chat hello', 'photo a.jpg', url]);
    await tester.pumpWidget(const SizedBox());
  });
  test('IPA is separate from APK and installer links preserve nested query',
      () {
    final release = GitHubReleaseInfo.fromJson(releaseData);
    expect(release.assets.single.name, 'app.apk');
    expect(release.ipaAsset?.url, ipa);
    for (final uri in [
      sideStoreInstallUri(Uri.parse(ipa)),
      altStoreInstallUri(Uri.parse(ipa))
    ]) {
      expect(uri.host, 'install');
      expect(uri.queryParameters['url'], ipa);
    }
    expect(sideStoreInstallUri(Uri.parse(ipa)).scheme, 'sidestore');
    expect(altStoreInstallUri(Uri.parse(ipa)).scheme, 'altstore');
  });
  test('iOS ignores insecure IPA links and equal versions', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final missing = GitHubReleaseInfo.fromJson({
      'tag_name': 'v3.0',
      'assets': [
        {
          'name': 'unsigned.ipa',
          'browser_download_url': 'http://example.org/app.ipa'
        }
      ]
    });
    expect(missing.ipaAsset, isNull);
    final updater = AppUpdateController(
        isIosOverride: true,
        currentVersionLoader: () async => '2.0.0',
        httpClientFactory: _Client.new);
    addTearDown(updater.dispose);
    await updater.checkForUpdate();
    expect(updater.status, AppUpdateStatus.upToDate);
    expect(updater.hasUpdate, isFalse);
    expect(updater.ipaAsset?.url, ipa);
  });
  testWidgets('iOS checks without Android installer and offers IPA choices',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final c = AppUpdateController(
        isIosOverride: true,
        currentVersionLoader: () async => '1.0',
        httpClientFactory: _Client.new);
    addTearDown(c.dispose);
    await c.checkForUpdate();
    expect(c.hasUpdate, isTrue);
    expect(c.asset, isNull);
    expect(c.ipaDownloadUri.toString(), ipa);
    await c.setMirrorPrefix('https://mirror.test/');
    expect(c.ipaDownloadUri.toString(), 'https://mirror.test/$ipa');
    await tester.pumpWidget(app(Builder(
        builder: (context) => TextButton(
            onPressed: () => showAppUpdateSheet(context, c),
            child: const Text('open')))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final s = AppLocalizations.of(
        tester.element(find.text('open', skipOffstage: false)))!;
    for (final label in [
      s.iosUpdateInstallSideStore,
      s.iosUpdateInstallAltStore,
      s.iosUpdateDownloadIpa,
      s.iosUpdateCopyIpaLink
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text(s.appUpdateDownload), findsNothing);
  });
  test('system links accept only Weibo hosts and known shortcuts', () {
    expect(systemWeiboLink('see https://m.weibo.cn/status/123。')?.path,
        '/status/123');
    const fx = 'https://mapp.api.weibo.cn/fx/abcdef.html';
    expect(systemWeiboLink(fx), Uri.parse(fx));
    expect(systemWeiboLink('https://weibo.com.example.org/123'), isNull);
    for (final id in ['compose', 'search', 'messages', 'saved']) {
      expect(systemShortcut({'type': 'shortcut', 'id': id}), id);
      expect(
          systemShortcut({'type': 'url', 'url': 'flutterweibo://shortcut/$id'}),
          id);
    }
    expect(systemShortcut({'type': 'shortcut', 'id': 'unknown'}), isNull);
  });
  for (final choice in SystemShareAction.values) {
    testWidgets('share sheet returns ${choice.name}', (tester) async {
      SystemShareAction? selected;
      await tester.pumpWidget(app(Builder(
          builder: (context) => TextButton(
              onPressed: () async {
                selected = await showSystemShareSheet(context, hasLink: true);
              },
              child: const Text('open')))));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(choice)));
      await tester.pumpAndSettle();
      expect(selected, choice);
    });
  }
}
