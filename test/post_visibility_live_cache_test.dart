import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';

void main() {
  testWidgets(
      'verified audience updates existing cards and survives unrelated post updates',
      (tester) async {
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('audience-live-')))!;
    final store = ReadingStore(directory: () async => dir)..owner.value = '1';
    const old = WeiboPost(
        id: '7',
        author: 'A',
        text: '完整正文',
        visibilityType: 10,
        visibilityObservedAt: 100);
    const verified = WeiboPost(
        id: '7',
        author: 'A',
        text: '完整正文',
        visibilityType: 0,
        visibilityObservedAt: 200);
    try {
      await tester.pumpWidget(MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: ReadingScope(
              store: store, child: const Scaffold(body: PostCard(post: old)))));
      expect(find.text('仅粉丝可见'), findsOneWidget);
      await tester.runAsync(() => store.updatePost('1', verified));
      await tester.pumpAndSettle();
      expect(find.text('仅粉丝可见'), findsNothing);
      expect(find.text('完整正文'), findsOneWidget);
      await tester.runAsync(() => store.updatePost(
          '1',
          const WeiboPost(
              id: '8',
              author: 'B',
              text: '其他微博',
              visibilityType: 1,
              visibilityObservedAt: 300)));
      await tester.pumpAndSettle();
      expect(find.text('仅粉丝可见'), findsNothing);
      store.owner.value = '2';
      expect(store.audiences.value, isEmpty);
    } finally {
      await tester.pumpWidget(const SizedBox());
      store.dispose();
      await tester.runAsync(() => dir.delete(recursive: true));
    }
  });
}
