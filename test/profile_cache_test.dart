import 'package:flutterweibo/identity/user_identity.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/profile/profile_cache.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';

void main() {
  testWidgets('profile opens cached metadata and feed while network is pending',
      (tester) async {
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('profile-offline-')))!;
    final store = ReadingStore(directory: () async => dir)..owner.value = '1';
    addTearDown(() async {
      store.dispose();
      await dir.delete(recursive: true);
    });
    final cache = ProfileCache(store, '1', '2');
    await tester.runAsync(() async {
      await cache.saveProfile(const UserProfile(
          uid: '2',
          name: 'Cached author',
          identity:
              UserIdentity(membership: Membership.svip, rank: 7, known: true),
          description: 'Saved bio',
          containerId: '1076022'));
      await cache.saveFeed(
          'feed:false',
          const FeedPage(posts: [
            WeiboPost(
                id: '7', author: 'Cached author', text: 'Offline profile post')
          ]));
    });
    final pending = Completer<Map<String, dynamic>>();
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: ReadingScope(
              store: store,
              child: ProfilePage(uid: '2', getJson: (_) => pending.future))));
    });
    final savedPost = find.text('Offline profile post');
    for (var attempt = 0;
        attempt < 100 && savedPost.evaluate().isEmpty;
        attempt++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.text('Saved bio'), findsOneWidget);
    expect(find.byTooltip('SVIP 7'), findsOneWidget);
    expect(savedPost, findsOneWidget);
    await tester.runAsync(() async {
      pending.completeError(const SocketException('offline'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(find.text('Offline profile post'), findsOneWidget);
    store.owner.value = '3';
    await tester.pump();
    expect(find.text('Offline profile post'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
