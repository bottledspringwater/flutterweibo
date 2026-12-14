import 'package:flutterweibo/ui/app_ui.dart';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/tab_swipe_settings.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/reading/offline_library_page.dart';
import 'package:flutterweibo/reading/offline_library.dart';

void main() {
  for (final (locale, brightness, amoled) in [
    (const Locale('zh'), Brightness.light, false),
    (const Locale('en'), Brightness.dark, false),
    (const Locale('zh'), Brightness.dark, true),
  ]) {
    testWidgets('offline and history switch in $locale / $brightness / $amoled',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      await TabSwipeSettings.setEnabled(true);
      addTearDown(() => TabSwipeSettings.setEnabled(true));
      await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('offline-history-');
        final store = ReadingStore(directory: () async => dir)
          ..owner.value = '1';
        addTearDown(() async {
          await store.close();
          await dir.delete(recursive: true);
        });
        await store.library.download(
            '1', const WeiboPost(id: '11', author: 'A', text: 'Saved post'));
        await store.record(
            '1', const WeiboPost(id: '12', author: 'B', text: 'Read post'));

        final theme = buildAppTheme(brightness, pureBlack: amoled);
        await tester.pumpWidget(MaterialApp(
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          theme: theme,
          home: OfflineLibraryPage(
              store: store,
              uid: '1',
              api: PostDetailApi(getJson: (_) async => {}),
              includeHistory: true),
        ));
        Future<void> waitFor(Finder finder) async {
          for (var i = 0; i < 250 && finder.evaluate().isEmpty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await tester.pump();
          }
          expect(finder, findsOneWidget);
        }

        final strings = lookupAppLocalizations(locale);
        expect(find.text(strings.offlineAndHistory), findsOneWidget);
        expect(find.text(strings.offlineLibrary), findsOneWidget);
        expect(find.text(strings.readingHistory), findsOneWidget);
        if (amoled) {
          expect(
              Theme.of(tester.element(find.byType(Scaffold)))
                  .scaffoldBackgroundColor,
              const Color(0xff000000));
        }
        await waitFor(find.text('Saved post'));
        await tester.enterText(find.byType(TextField), 'Saved');
        await tester.pump();
        expect(find.byType(ReadingHistoryPage), findsNothing);
        final pager = find.byType(PageView);
        await tester.drag(pager, Offset(-tester.getSize(pager).width * .65, 0));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        await waitFor(find.text('Read post'));
        expect(find.text('Saved post'), findsNothing);
        await waitFor(find.byTooltip(strings.clearReadingHistoryQuestion));
        expect(tester.takeException(), isNull);
        expect(
            tester.widget<TextField>(find.byType(TextField)).controller!.text,
            isEmpty);
        await tester.tap(find.text(strings.offlineLibrary));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        await waitFor(find.text('Saved post'));
        expect(
            tester.widget<TextField>(find.byType(TextField)).controller!.text,
            'Saved');
        await tester.pumpWidget(const SizedBox.shrink());
      });
    });
  }

  testWidgets('a changed saved attachment asks for an update', (tester) async {
    final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('offline-ui-update-')))!;
    late ReadingStore store;
    addTearDown(() async {
      store.dispose();
      await dir.delete(recursive: true);
    });
    await tester.pump();
    await tester.runAsync(() async {
      store = ReadingStore(directory: () async => dir)..owner.value = '1';
      await store.library
          .download('1', const WeiboPost(id: '7', author: 'A', text: 'saved'));
      await store.updatePost(
          '1',
          const WeiboPost(id: '7', author: 'A', text: 'updated', images: [
            PostImage(
                thumbnailUrl: 'https://wx1.sinaimg.cn/new.jpg',
                fullUrl: 'https://wx1.sinaimg.cn/new.jpg')
          ]));
      await tester.pumpWidget(MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates
          ],
          home: OfflineLibraryPage(
              store: store,
              uid: '1',
              api: PostDetailApi(getJson: (_) async => {}))));
      for (var i = 0; i < 250 && find.text('updated').evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
      expect(find.text('需要更新'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
  testWidgets(
      'detail can save locally while offline and the library opens its saved post',
      (tester) async {
    late ReadingStore store;
    final api =
        PostDetailApi(getJson: (_) async => {'ok': 0, 'msg': 'offline'});
    const post =
        WeiboPost(id: '7', author: 'Saved author', text: 'Read offline');
    Widget app(Widget home) => MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        builder: (context, child) => ReadingScope(store: store, child: child!),
        home: home);
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('offline-ui-');
      store = ReadingStore(directory: () async => dir)..owner.value = '1';
      addTearDown(() async {
        await store.close();
        await dir.delete(recursive: true);
      });

      await store.library.setReadLater(
          '1',
          const WeiboPost(id: '8', author: 'Legacy', text: 'Legacy only'),
          true);
      await tester.pumpWidget(app(PostDetailPage(initial: post, api: api)));
      await tester.pumpAndSettle();
      Future<void> openMenu() async {
        await tester.tap(find.byTooltip('更多操作').first);
        for (var i = 0;
            i < 250 && find.byType(BottomSheet).evaluate().isEmpty;
            i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
        await tester.pumpAndSettle();
      }

      await openMenu();
      expect(find.textContaining('稍后读'), findsNothing);
      expect(find.text('离线保存'), findsOneWidget);
      await tester.tap(find.text('离线保存'));
      for (var i = 0;
          i < 250 &&
              (await store.library.entries('1', downloads: true)).every(
                  (entry) => entry.state != OfflineDownloadState.complete);
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(await store.library.count('1', downloads: true), 1);
      expect(await store.library.isReadLater('1', '8'), isTrue);
      await openMenu();
      expect(find.text('已离线保存'), findsOneWidget);
      expect(find.text('移出离线保存'), findsOneWidget);
      expect(find.textContaining('稍后读'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.pumpWidget(
          app(OfflineLibraryPage(store: store, uid: '1', api: api)));
      for (var i = 0;
          i < 250 && find.text('Read offline').evaluate().isEmpty;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('离线保存'), findsOneWidget);
      expect(find.byType(TabBar), findsNothing);
      expect(find.textContaining('稍后读'), findsNothing);
      expect(find.text('Legacy only'), findsNothing);
      expect(find.text('已离线保存'), findsOneWidget);
      expect(find.byTooltip('移出离线保存'), findsOneWidget);
      expect(find.text('Read offline'), findsOneWidget);
      await tester.tap(find.text('Read offline'));
      await tester.pumpAndSettle();
      expect(find.byType(PostDetailPage), findsOneWidget);
      store.owner.value = '2';
      await tester.pumpAndSettle();
      expect(find.text('Read offline'), findsNothing);
      await tester.tap(find.byTooltip('返回').first);
      await tester.pumpAndSettle();
      expect(find.text('Read offline'), findsNothing);
      store.owner.value = '1';
      for (var i = 0;
          i < 250 && find.text('Read offline').evaluate().isEmpty;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
      await tester.tap(find.text('Read offline'));
      await tester.pumpAndSettle();
      await openMenu();
      await tester.tap(find.text('移出离线保存'));
      await tester.pumpAndSettle();
      expect(find.text('将移除微博的离线副本及其离线媒体。'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '移除'));
      for (var i = 0;
          i < 250 && await store.library.count('1', downloads: true) != 0;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(await store.library.count('1', downloads: true), 0);
      expect(await store.library.isReadLater('1', '8'), isTrue);
      await tester.tap(find.byTooltip('返回').first);
      for (var i = 0;
          i < 250 && find.text('还没有离线保存的微博').evaluate().isEmpty;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
      expect(find.text('还没有离线保存的微博'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
