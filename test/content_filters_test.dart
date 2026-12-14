import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/keyword_filters.dart';
import 'package:flutterweibo/feed/filtered_content.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

Widget app(KeywordFilters filters, Widget child) => MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: KeywordFilterScope(filters: filters, child: child),
    );
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test(
      'legacy keywords survive migration with concurrent account and type edits',
      () async {
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.feed.keyword_filters': '["spoiler"]'});
    final filters = KeywordFilters();
    await Future.wait([
      filters.muteAccount('12', 'Alice'),
      filters.setType(ContentFilterType.videos, true),
      filters.setShowPlaceholder(false),
    ]);
    filters.dispose();
    final restored = KeywordFilters();
    addTearDown(restored.dispose);
    await restored.initialize();
    expect(restored.value, ['spoiler']);
    expect(restored.showPlaceholder, false);
    expect(restored.types, {ContentFilterType.videos});
    expect(
        restored
            .match(const WeiboPost(
                id: '1', author: 'Alice', authorUid: '12', text: 'hello'))
            ?.reason,
        FilterReason.account);
    expect(
        restored.match(const WeiboPost(
            id: '2', author: 'Alice', authorUid: '13', text: 'hello')),
        isNull);
    expect(
        restored
            .hides(const WeiboPost(id: '3', author: 'Bob', text: 'SPOILER')),
        true);
    await restored.unmuteAccount('12');
    expect(restored.accounts, isEmpty);
  });
  test('unreadable preferences cannot be overwritten by an edit', () async {
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.feed.content_filters.v2': '{broken'});
    final filters = KeywordFilters();
    addTearDown(filters.dispose);
    await filters.initialize();
    await expectLater(filters.add('new'), throwsA(anything));
    const storage = FlutterSecureStorage(
        aOptions:
            AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
        iOptions: IOSOptions(accountName: 'weibo_ui'));
    expect(await storage.read(key: 'weibo.feed.content_filters.v2'), '{broken');
  });
  test('invalid saved structure is preserved instead of reset', () async {
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.feed.content_filters.v2': '[]'});
    final filters = KeywordFilters();
    addTearDown(filters.dispose);
    await filters.initialize();
    await expectLater(
        filters.setShowPlaceholder(false), throwsA(isA<FormatException>()));
  });
  test('failed writes do not publish new rules and the next edit can recover',
      () async {
    final filters = KeywordFilters();
    addTearDown(filters.dispose);
    await filters.initialize();
    FlutterSecureStoragePlatform.instance = _FailingStorage({});
    await expectLater(
        filters.muteAccount('12', 'Alice'), throwsA(isA<PlatformException>()));
    expect(filters.accounts, isEmpty);
    FlutterSecureStorage.setMockInitialValues({});
    await filters.add('hello');
    expect(filters.value, ['hello']);
  });
  testWidgets(
      'reveal is temporary and a new rule revision folds the content again',
      (tester) async {
    final filters = KeywordFilters();
    addTearDown(filters.dispose);
    await filters.add('spoiler');
    await tester.pumpWidget(app(
        filters,
        Scaffold(
            body: FilteredContent(
                identity: '1',
                match: (f) => f.matchText('spoiler'),
                child: const Text('secret content')))));
    await tester.pumpAndSettle();
    expect(find.text('secret content'), findsNothing);
    await tester.tap(find.text('View once'));
    await tester.pumpAndSettle();
    expect(find.text('secret content'), findsOneWidget);
    final restored = KeywordFilters();
    await restored.initialize();
    expect(restored.value, ['spoiler']);
    restored.dispose();
    await filters.add('another');
    await tester.pumpAndSettle();
    expect(find.text('secret content'), findsNothing);
    await filters.setShowPlaceholder(false);
    await tester.pumpAndSettle();
    expect(find.text('View once'), findsNothing);
    await filters.remove('spoiler');
    await tester.pumpAndSettle();
    expect(find.text('secret content'), findsOneWidget);
  });
  testWidgets(
      'management allows adding and removing rules without text selection',
      (tester) async {
    final filters = KeywordFilters();
    addTearDown(filters.dispose);
    await filters.initialize();
    await tester.pumpWidget(app(filters, KeywordFiltersPage(filters: filters)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add keyword'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'spoiler');
    await tester.tap(find.widgetWithText(FilledButton, 'Add keyword'));
    await tester.pumpAndSettle();
    expect(filters.value, ['spoiler']);
    expect(find.text('spoiler'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove keyword'));
    await tester.pumpAndSettle();
    expect(filters.value, isEmpty);
  });
}

class _FailingStorage extends TestFlutterSecureStoragePlatform {
  _FailingStorage(super.data);
  @override
  Future<void> write(
          {required String key,
          required String value,
          required Map<String, String> options}) async =>
      throw PlatformException(code: 'unavailable');
}
