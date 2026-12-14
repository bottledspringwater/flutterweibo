// Run with --no-uninstall. Never uploads, sends, or changes group state.
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_remote_api.dart';
import 'package:flutterweibo/messages/webim_transport.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'inbox_identity_diagnostic_test.dart' as probe;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('read existing WebIM profile search and group without writes',
      (tester) async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    await tester.runAsync(() async {
      final mobile = WebSession(),
          desktop = WebSession(site: WeiboSite.desktop);
      WebImTransport? transport;
      try {
        await mobile.restore();
        await desktop.restore();
        final config = await probe.read(mobile, '/api/config');
        expect(config?['data']?['login'], isTrue);
        final uid = '${config!['data']['uid']}';
        transport = WebImTransport(session: desktop, owner: () => uid);
        await transport.verifyAccount(uid);
        debugPrint('CHAT_REMOTE_PROFILE matched=true');
        final remote = ChatRemoteApi(
            uid: uid,
            get: (path, args) => transport!.get(path, args, uid),
            post: (_, __) async => throw StateError('Read only'));
        final api = ChatApi(
            uid: uid,
            sendText: (_, __) async => throw StateError('Read only'),
            getJson: (uri) async => (await probe.read(mobile, uri.path,
                query: uri.queryParameters))!);
        final chats = (await api.conversations(1)).items;
        final group = chats.where((c) => c.group).firstOrNull;
        if (group != null) {
          final info = await remote.groupInfo(group.id);
          debugPrint(
              'CHAT_REMOTE_GROUP member=${info.isMember} members=${info.members.length} role=${info.role.name}');
          expect(info.isMember, isTrue);
          final results = await remote.search(group.title);
          debugPrint('CHAT_REMOTE_SEARCH count=${results.length}');
          expect(results.any((c) => c.group && c.id == group.id), isTrue);
        }
        final friends = await remote.bilateralFriends();
        debugPrint('CHAT_REMOTE_FRIENDS count=${friends.length}');
      } finally {
        transport?.dispose();
        mobile.dispose();
        desktop.dispose();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 3)));
}
