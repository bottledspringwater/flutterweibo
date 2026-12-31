import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/app/feed_probe_page.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/app_localizations_en.dart';
import 'package:flutterweibo/messages/chat/chat_conversation_prefs.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/messages/notifications/notification_platform.dart';
import 'package:flutterweibo/messages/notifications/notification_runtime.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/messages/webim_transport.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/session/account_session.dart';
import 'package:flutterweibo/session/native_cookie_access.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_transport.dart';
import 'package:material_ui/material_ui.dart';

import 'notification_runtime_test.dart' show TestDelivery, TestScheduler;

// Exercise the native warmup path, which skips bindings named *Test*.
class _HostBinding extends AutomatedTestWidgetsFlutterBinding {}

const _owner =
    NotificationIdentity(uid: '1', fingerprint: 'fp', userAgent: 'a');
NotificationTap _group(String epoch, {int version = 1, String? id = '9001'}) =>
    NotificationTap(epoch, NotificationKind.groups,
        version: version, chatId: id, titleText: '测试群');

class _Stalled extends TestScheduler {
  final entered = Completer<void>();
  @override
  Future<void> reconcile(NotificationPreferences prefs) {
    if (!entered.isCompleted) entered.complete();
    return Completer<void>().future;
  }
}

class _Web extends web.InAppWebViewPlatform {
  int starts = 0, stops = 0, reads = 0;
  @override
  web.PlatformHeadlessInAppWebView createPlatformHeadlessInAppWebView(
          web.PlatformHeadlessInAppWebViewCreationParams params) =>
      _View(params, this);
  @override
  web.PlatformCookieManager createPlatformCookieManager(
          web.PlatformCookieManagerCreationParams params) =>
      _Jar(params, this);
}

class _View extends web.PlatformHeadlessInAppWebView {
  _View(super.params, this.host) : super.implementation();
  final _Web host;
  @override
  Future<void> run() async {
    host.starts++;
  }

  @override
  Future<void> dispose() async {
    host.stops++;
  }
}

class _Jar extends web.PlatformCookieManager {
  _Jar(super.params, this.host) : super.implementation();
  final _Web host;
  @override
  Future<List<web.Cookie>> getCookies(
          {required web.WebUri url,
          web.PlatformInAppWebViewController? iosBelow11WebViewController,
          web.PlatformInAppWebViewController? webViewController}) async =>
      ++host.reads == 1 ? [web.Cookie(name: 'test', value: 'ok')] : [];
}

class _Mobile extends Fake implements WeiboTransport {
  _Mobile(this.count);
  final int count;
  @override
  Future<Map<String, dynamic>> getJson(Uri uri,
          {bool restoreSession = true,
          bool backgroundDecode = false,
          bool bypassCache = false,
          bool background = false}) async =>
      {
        'ok': 1,
        'data': uri.path == '/message/msglist'
            ? [
                for (var i = 0; i < count; i++)
                  {
                    'scheme': '/message/chat?gid=${9001 + i}',
                    'title': '测试群',
                    'unread': 2
                  },
                {'scheme': '/message/chat?gid=99', 'unread': 1},
                {'scheme': '/message/chat?gid=88', 'unread': 0},
                {'scheme': '/message/chat?uid=77', 'unread': 3},
              ]
            : {'msgs': []}
      };
}

class _Remote extends Fake implements WebImTransport {
  @override
  Future<Map<String, dynamic>> get(
          String path, Map<String, String> params, String uid) async =>
      {'messages': []};
}

class _Account extends AccountSession {
  _Account(WebSession session)
      : super(session: session, getJson: (_) async => {}) {
    uid = '1';
    status = AccountStatus.authenticated;
  }
  @override
  bool get isLoggedIn => true;
}

class _Host extends FeedProbePage {
  const _Host(this.count, {required super.session});
  final int count;
  @override
  State<FeedProbePage> createState() => _State();
}

class _State extends FeedProbePageState {
  @override
  late final accountSession = _Account(mobileSession);
  @override
  late final transport = _Mobile((widget as _Host).count);
  @override
  final webIm = _Remote();
  @override
  Future<void> refreshUnread(
      {bool automatic = false, bool polling = false}) async {}
  @override
  Widget build(BuildContext context) => ClientShell(
        navigationRequest: shellNavigationRequest,
        boards: homeBoards,
        feedBuilder: (id, scroll) => ListView(controller: scroll),
        onFeedSelected: (_) {},
        accountStatus: '已登录',
        authenticated: true,
        onLogin: () {},
        onSearch: (_, __) {},
        onProfile: () {},
        onClearSession: () async {},
        chatsBuilder: buildChats,
        notificationFeedBuilder: (_, kind, scroll, __) =>
            ListView(controller: scroll),
      );

  @override
  void dispose() {
    accountSession.dispose();
    super.dispose();
  }
}

void main() {
  _HostBinding();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  Future<NotificationStore> enabledStore() async {
    final dir = await Directory.systemTemp.createTemp('ios-tap-');
    addTearDown(() => dir.delete(recursive: true));
    final store = NotificationStore(path: '${dir.path}/state.db');
    await store.bind(_owner);
    await store.setEnabled(true);
    return store;
  }

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });
  test('scene payload recovers cold tap and live duplicates share receipts',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    IOSFlutterLocalNotificationsPlugin.registerWith();
    final store = await enabledStore();
    final epoch = (await store.read()).epoch;
    const channel = MethodChannel('weibo/notification_settings');
    const plugin = MethodChannel('dexterous.com/flutter/local_notifications');
    messenger.setMockMethodCallHandler(
        plugin,
        (call) async => call.method == 'getNotificationAppLaunchDetails'
            ? {'notificationLaunchedApp': false}
            : true);
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'consumeLaunchTapPayload');
      return _group(epoch).encode();
    });
    addTearDown(() {
      channel.setMethodCallHandler(null);
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(plugin, null);
    });
    final runtime = NotificationRuntime(
        store: store,
        delivery: NotificationPlatform(
            localizations: () async => AppLocalizationsEn()),
        scheduler: TestScheduler());
    addTearDown(runtime.dispose);
    Future<NotificationTap?> take() =>
        runtime.takeTap(verifiedUid: '1', verifiedFingerprint: 'fp');
    await runtime.captureLaunchTap();
    final cold = await take();
    expect((cold?.kind, cold?.chatId, cold?.titleText),
        (NotificationKind.groups, '9001', '测试群'));
    for (final (version, expected) in [(1, null), (2, 2), (2, null)]) {
      await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(
              'onNotificationTap', _group(epoch, version: version).encode())),
          (_) {});
      expect(runtime.pendingTap.value?.version, version);
      final tap = await take();
      expect(tap?.version, expected);
    }
  });

  test('owner dispatch precedes stalled reconciliation', () async {
    final store = await enabledStore();
    final scheduler = _Stalled();
    final runtime = NotificationRuntime(
        store: store, delivery: TestDelivery(), scheduler: scheduler);
    addTearDown(runtime.dispose);
    runtime.queueTap(_group((await store.read()).epoch));
    final opened = Completer<NotificationTap>();
    var finished = false;
    final binding = runtime.bindVerifiedOwner(_owner, onOwnerBound: () {
      unawaited(runtime.dispatchNotificationTap(
          verifiedUid: '1',
          verifiedFingerprint: 'fp',
          current: () => true,
          open: opened.complete));
    }).whenComplete(() {
      finished = true;
    });
    expect((await opened.future.timeout(const Duration(seconds: 1))).chatId,
        '9001');
    await scheduler.entered.future.timeout(const Duration(seconds: 1));
    expect(finished, isFalse);
    await binding;
  });

  test('queued empty cookie read reuses the first headless view', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final previous = web.InAppWebViewPlatform.instance;
    final host = _Web();
    web.InAppWebViewPlatform.instance = host;
    registerNativeWebImTransport();
    addTearDown(() async {
      releaseNativeWebImTransport();
      await readCookiesWithRetry(() async => []);
      if (previous != null) web.InAppWebViewPlatform.instance = previous;
    });
    final url = web.WebUri('https://m.weibo.cn/');
    final reads = await Future.wait(
        [readNativeCookiesWithWarmup(url), readNativeCookiesWithWarmup(url)]);
    expect(reads.first, isNotEmpty);
    expect(reads.last, isEmpty);
    expect((host.starts, host.stops, host.reads), (1, 0, 2));
  });

  for (final (id, count, opens) in [
    ('9001', 2, true),
    (null, 1, true),
    (null, 2, false)
  ]) {
    testWidgets('group tap id=$id with $count unmuted unread groups',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({
        ChatConversationPrefs.storageKey('1'): '{"mutedKeys":["group:99"]}'
      });
      final session = WebSession();
      addTearDown(session.dispose);
      await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: PostActions(
              api: PostActionsApi(
                  getJson: (_) async => {}, postForm: (_, __) async => {}),
              child: _Host(count, session: session))));
      final state = tester.state<_State>(find.byType(_Host));
      state.restoring = false;
      state.landingReady = true;
      unawaited(state.openNotificationTarget(_group('epoch', id: id)));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(state.shellNavigationRequest?.destination,
          ShellNavigationDestination.messages);

      if (opens) {
        final chat = tester.widget<ChatThread>(find.byType(ChatThread)).chat;
        expect((chat.group, chat.id), (true, '9001'));
        Navigator.of(tester.element(find.byType(ChatThread))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
      } else {
        expect(find.byType(ChatThread), findsNothing);
      }
      expect(find.byType(ChatInbox), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
