import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

void main() {
  testWidgets('composer toolbar inserts a mention and a manually entered topic',
      (tester) async {
    final requests = <Uri>[];
    final edits = <String>[];
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: ActionComposer(
        title: '评论',
        initialText: '前后',
        sendWithPhoto: (text, photo) async {},
        onTextChanged: edits.add,
        getEntitySuggestions: (uri) async {
          requests.add(uri);
          if (uri.path == '/api/search/atusers') {
            return {
              'ok': 1,
              'data': {
                'users': [
                  {'screen_name': '小明'}
                ]
              }
            };
          }
          throw StateError('unavailable');
        },
      ),
    ));

    final composer = find.byType(TextField);
    final controller = tester.widget<TextField>(composer).controller!;
    controller.selection = const TextSelection.collapsed(offset: 1);
    expect(find.byTooltip('添加图片'), findsOneWidget);
    await tester.tap(find.byTooltip('@'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '小');
    await tester.pump(const Duration(milliseconds: 310));
    await tester.pumpAndSettle();
    await tester.tap(find.text('@小明'));
    await tester.pumpAndSettle();
    expect(controller.text, '前@小明 后');
    expect(controller.selection.baseOffset, '前@小明 '.length);

    await tester.tap(find.byTooltip('话题'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '#日常#');
    await tester.pump(const Duration(milliseconds: 310));
    await tester.pumpAndSettle();
    await tester.tap(find.text('插入 #日常#'));
    await tester.pumpAndSettle();
    expect(controller.text, '前@小明 #日常#后');
    expect(edits, ['前@小明 后', '前@小明 #日常#后']);
    expect(requests.map((uri) => uri.path),
        ['/api/search/atusers', '/api/suggest/shotspot']);
    expect(requests.map((uri) => uri.queryParameters['keyword']), ['小', '日常']);
  });
}
