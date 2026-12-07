// Read-only attachment diagnostic. Run with --no-uninstall; never logs URLs,
// credentials, message text or recipient IDs, and never uploads or sends.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_attachment_loader.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'inbox_identity_diagnostic_test.dart' as probe;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('read an existing chat attachment with scoped native cookies',
      (tester) async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    await tester.runAsync(() async {
      final mobile = WebSession();
      final desktop = WebSession(site: WeiboSite.desktop);
      try {
        await mobile.restore();
        await desktop.restore();
        final config = await probe.read(mobile, '/api/config');
        final data = config?['data'];
        expect(data is Map && data['login'] == true, isTrue);
        final uid = '${(data as Map)['uid']}';
        final api = ChatApi(
            uid: uid,
            sendText: (_, __) async => throw StateError('Read only'),
            getJson: (uri) async =>
                await probe.read(mobile, uri.path,
                    query: uri.queryParameters) ??
                {});
        final chats = await api.conversations(1);
        final directory =
            await Directory.systemTemp.createTemp('attachment-check-');
        late ReadingStore store;
        final loader = ChatAttachmentLoader(
            session: desktop,
            owner: () => store.owner.value,
            getJson: (uri) async =>
                await probe.read(desktop, uri.path,
                    query: uri.queryParameters) ??
                {});
        store = ReadingStore(
            directory: () async => directory, attachmentFetch: loader.fetch)
          ..owner.value = uid;
        addTearDown(() async {
          store.dispose();
          await directory.delete(recursive: true);
        });
        await store.initializeStorage();
        var found = false;
        for (final chat in chats.items
            .where((chat) => !chat.requiresExplicitHistoryRead)
            .take(5)) {
          final rows = await api.history(chat);
          final image =
              rows.where((row) => row.image != null).lastOrNull?.image;
          if (image == null) continue;
          found = true;
          for (final url in [image.thumbnailUrl, image.fullUrl]) {
            final uri = Uri.parse(url);
            expect(uri.host, 'attachment.api.weibo.com');
            final file = await store.media.obtain(uid, url);
            expect(file, isNotNull);
            final codec =
                await ui.instantiateImageCodec(await file!.readAsBytes());
            final decoded = (await codec.getNextFrame()).image;
            expect(decoded.width, greaterThan(0));
            expect(decoded.height, greaterThan(0));
            debugPrint(
                'CHAT_ATTACHMENT_FIXED ${uri.path} decoded=${decoded.width}x${decoded.height} cached=${(await store.media.cached(uid, url)) != null}');
            decoded.dispose();
            codec.dispose();
          }
          break;
        }
        expect(found, isTrue);
      } finally {
        mobile.dispose();
        desktop.dispose();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 3)));
}
