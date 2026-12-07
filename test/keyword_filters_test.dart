import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/keyword_filters.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the selection menu saves the highlighted word', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final filters = KeywordFilters();
    addTearDown(filters.dispose);
    await filters.initialize();
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: KeywordFilterScope(
        filters: filters,
        child: const Scaffold(
          body: Center(child: FilterableSelection(child: Text('hideword'))),
        ),
      ),
    ));
    await tester.longPress(find.text('hideword'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Filter selected text'));
    await tester.pumpAndSettle();
    expect(filters.value, ['hideword']);
  });

  test('a selected phrase hides matching originals and quotes until removed',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final first = KeywordFilters();
    await first.add('  HELLO\nWORLD ');
    await first.add('hello world');
    expect(first.value, ['HELLO WORLD']);
    first.dispose();

    const original = WeiboPost(id: '1', author: 'a', text: 'hello    world');
    const quote =
        WeiboPost(id: '2', author: 'b', text: 'quote', retweet: original);
    final restored = KeywordFilters();
    addTearDown(restored.dispose);
    await restored.initialize();
    expect(restored.hides(original), isTrue);
    expect(restored.hides(quote), isTrue);
    await restored.remove(restored.value.single);
    expect(restored.hides(quote), isFalse);
  });
}
