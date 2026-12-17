import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/detail/comment_like_menu.dart';
import 'package:flutterweibo/detail/drafts_box_page.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/detail/post_action_button.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/chat_recall_settings.dart';
import 'package:flutterweibo/reading/offline_library_page.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/reading/storage_page.dart';
import 'package:flutterweibo/settings/app_preferences_store.dart';
import 'package:flutterweibo/ui/app_ui.dart';

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: home,
    );

class _CacheStore extends ReadingStore {
  int clears = 0;
  @override
  Future<void> refreshStorage() async {}
  @override
  Future<void> clearAll({bool includeSaved = false}) async {
    clears++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('recall confirmation survives a fresh preferences load', () async {
    final dir = await Directory.systemTemp.createTemp();
    final prefs = AppPreferencesStore.instance;
    addTearDown(ChatRecallSettings.resetForTest);
    addTearDown(() async {
      prefs.resetForTest();
      await dir.delete(recursive: true);
    });
    prefs.configureForTest(directory: () async => dir);
    await ChatRecallSettings.load();
    expect(ChatRecallSettings.hasConfirmedOnce, isFalse);
    await ChatRecallSettings.markConfirmed();
    ChatRecallSettings.resetForTest();
    expect(ChatRecallSettings.hasConfirmedOnce, isFalse);
    prefs.configureForTest(directory: () async => dir);
    await ChatRecallSettings.load();
    expect(ChatRecallSettings.hasConfirmedOnce, isTrue);
  });

  testWidgets('destructive sheet action skips selection feedback',
      (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') calls.add(call.arguments);
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(_app(const Scaffold(body: Text('Home'))));
    for (final destructive in [false, true]) {
      final result = showAppActionSheet<int>(tester.element(find.text('Home')),
          actions: [
            AppSheetAction(value: 1, label: 'Action', destructive: destructive)
          ]);
      await tester.pumpAndSettle();
      calls.clear();
      await tester.tap(find.text('Action'));
      await tester.pumpAndSettle();
      expect(await result, 1);
      expect(
          calls,
          destructive
              ? isEmpty
              : equals(['HapticFeedbackType.selectionClick']));
    }
  });

  testWidgets('cache clearing requires confirmation and shows success',
      (tester) async {
    final store = _CacheStore();
    addTearDown(store.dispose);
    await tester.pumpWidget(_app(StoragePage(store: store)));
    final clear = find.text('Clear cache');
    await tester.ensureVisible(clear);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(store.clears, 0);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(store.clears, 0);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Clear'));
    await tester.pumpAndSettle();
    expect(store.clears, 1);
    expect(find.text('Cache cleared'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
  });

  testWidgets('single offline removal can be cancelled', (tester) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp();
      final store = ReadingStore(directory: () async => dir)..owner.value = '1';
      addTearDown(() async {
        store.dispose();
        await dir.delete(recursive: true);
      });
      const post = WeiboPost(id: '123', author: 'A', text: 'Offline post');
      await store.library.setReadLater('1', post, true);
      await store.library.download('1', post);
      await tester.pumpWidget(_app(OfflineLibraryPage(
          store: store,
          uid: '1',
          api: PostDetailApi(getJson: (_) async => {}))));
      final remove = find.byTooltip('Remove from offline saves');
      for (var i = 0; i < 250 && remove.evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Remove'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(await store.library.count('1', downloads: true), 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  testWidgets('single draft stays until confirmed', (tester) async {
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        paths, (_) async => Directory.systemTemp.path);
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
    final box = DraftsBoxStore(const FlutterSecureStorage());
    addTearDown(box.dispose);
    await box.save('1',
        kind: DraftKind.post, content: const OriginalPostDraft(text: 'Draft'));
    await tester.pumpWidget(
        _app(DraftsBoxPage(store: box, owner: '1', onResume: (_) {})));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete draft'));
    await tester.pumpAndSettle();
    expect(box.count('1'), 1);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete draft'));
    await tester.pumpAndSettle();
    expect(box.count('1'), 0);
    expect(find.text('Draft deleted'), findsOneWidget);
  });

  testWidgets('compact actions retain full tap targets', (tester) async {
    await tester.pumpWidget(_app(Scaffold(
        body: PostActions(
      api: PostActionsApi(
          getJson: (_) async => {}, postForm: (_, __) async => {}),
      child: Column(children: [
        PostActionButton(action: PostAction.comment, onPressed: () {}),
        const CommentLikeMenu(
            compact: true,
            entry: DetailEntry(id: '1', author: 'A', text: 'Comment')),
        AppCycleToggle<int>(
            value: 0,
            options: const [(0, 'Hot'), (1, 'New')],
            onChanged: (_) {}),
      ]),
    ))));
    for (final key in ['action-comment', 'comment-like-1', 'comment-menu-1']) {
      final size = tester.getSize(find.byKey(ValueKey(key)));
      expect(size.height, greaterThanOrEqualTo(42), reason: key);
      expect(size.width, greaterThanOrEqualTo(44), reason: key);
    }
    expect(tester.getSize(find.byType(AppCycleToggle<int>)).height,
        greaterThanOrEqualTo(44));
  });

  testWidgets('a changed system timeout applies to the next hold',
      (tester) async {
    addTearDown(SystemLongPressTimeout.resetForTest);
    var holds = 0;
    await tester.pumpWidget(_app(Scaffold(
        body: AppLongPressDetector(
            onLongPress: () => holds++, child: const Text('Hold')))));
    SystemLongPressTimeout.resetForTest(
        duration: const Duration(milliseconds: 800));
    await tester.pump();
    final gesture =
        await tester.startGesture(tester.getCenter(find.text('Hold')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(holds, 0);
    await tester.pump(const Duration(milliseconds: 250));
    expect(holds, 1);
    await gesture.up();
  });
}
