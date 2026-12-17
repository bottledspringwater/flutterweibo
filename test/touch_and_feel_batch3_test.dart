import 'package:flutter/services.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/sub_comment_sheet.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/reading/reading_collection_controls.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('search reacts to controller edits and submits and clears once',
      (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final events = <String>[];
    await tester.pumpWidget(_host(AppSearchField(
        controller: controller,
        hintText: 'Query',
        clearTooltip: 'Erase',
        onChanged: events.add,
        onSubmitted: (value) => events.add('submit $value'))));
    expect(find.byTooltip('Erase'), findsNothing);
    controller.text = 'typed';
    await tester.pump();
    await tester.showKeyboard(find.byType(TextField));
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(tester.getSize(find.byType(IconButton)).shortestSide,
        greaterThanOrEqualTo(40));
    await tester.tap(find.byTooltip('Erase'));
    await tester.pump();
    expect(events, ['submit typed', '']);
    expect(controller.text, isEmpty);
    expect(find.byTooltip('Erase'), findsNothing);
  });
  testWidgets('floating pill has independent jump and dismiss targets',
      (tester) async {
    int jumps = 0, dismissals = 0;
    await tester.pumpWidget(_host(AppFloatingPill(
        label: 'Preview',
        trailingLabel: 'Jump',
        icon: Icons.arrow_downward,
        onPressed: () => jumps++,
        onDismiss: () => dismissals++,
        dismissTooltip: 'Hide')));
    await tester.tap(find.text('Jump'));
    expect([jumps, dismissals], [1, 0]);
    await tester.tap(find.byTooltip('Hide'));
    expect([jumps, dismissals], [1, 1]);
  });
  testWidgets('routine session failures omit the diagnostic chip',
      (tester) async {
    for (final tag in ['[desktop] code=-100', '[mobile] sessionExpired']) {
      await tester.pumpWidget(
          _host(AppStateView(title: 'Sign in', diagnosticTag: tag)));
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.byType(DiagnosticTagChip), findsNothing);
    }
  });
  testWidgets('state exposes copyable diagnostics and retry', (tester) async {
    int calls = 0;
    await tester.pumpWidget(_host(AppStateView(
        title: 'Failed',
        detail: 'Offline',
        diagnosticTag: 'ERR1',
        retryLabel: 'Retry now',
        onRetry: () => calls++)));
    expect(find.text('Offline'), findsOneWidget);
    expect(find.widgetWithText(DiagnosticTagChip, 'ERR1'), findsOneWidget);
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData')
        copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.tap(find.byIcon(Icons.copy_rounded));
    await tester.pump();
    expect(copied, contains('ERR1'));
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry now'));
    expect(calls, 1);
  });
  testWidgets('inline banner switches tone and preserves action',
      (tester) async {
    int count = 0;
    for (final tone in AppInlineBannerTone.values) {
      await tester.pumpWidget(_host(AppInlineBanner(
          message: 'Notice',
          tone: tone,
          trailing: TextButton(
              onPressed: () => count++, child: const Text('Open')))));
      final banner = find.byType(AppInlineBanner);
      final colors = Theme.of(tester.element(banner)).colorScheme;
      expect(
          tester
              .widget<Material>(find
                  .descendant(of: banner, matching: find.byType(Material))
                  .first)
              .color,
          tone == AppInlineBannerTone.error
              ? colors.errorContainer
              : colors.secondaryContainer);
      await tester.tap(find.text('Open'));
    }
    expect(count, 2);
  });
  testWidgets('selection intercepts card actions and aligns checkbox',
      (tester) async {
    int calls = 0;
    await tester.pumpWidget(_host(SelectablePostRow(
        selected: false,
        semanticLabel: 'Select',
        onToggle: () => calls++,
        child: TextButton(
            onPressed: () => fail('opened post'), child: const Text('Post')))));
    expect(
        tester.getTopLeft(find.byType(Checkbox)).dy -
            tester.getTopLeft(find.byType(SelectablePostRow)).dy,
        11);
    await tester.tap(find.text('Post'), warnIfMissed: false);
    await tester.tap(find.byType(Checkbox));
    expect(calls, 2);
  });

  testWidgets('AMOLED search keeps the same outline on focus', (tester) async {
    final theme = buildAppTheme(Brightness.dark, pureBlack: true);
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
            body: AppSearchField(
                controller: controller, hintText: 'Search', capsule: true))));
    final decoration =
        tester.widget<TextField>(find.byType(TextField)).decoration!;
    expect(decoration.fillColor, theme.colorScheme.surfaceContainerLow);
    expect(decoration.enabledBorder!.borderSide,
        appSurfaceBorder(theme.colorScheme));
    expect(decoration.enabledBorder!.borderSide.width, .5);
    expect(decoration.focusedBorder, decoration.enabledBorder);
  });
  testWidgets('reply sheet keeps unsent input until discard is confirmed',
      (tester) async {
    Future<Map<String, dynamic>> get(Uri _) async => {};
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
            body: PostActions(
                api: PostActionsApi(
                    getJson: get,
                    postForm: (_, __) async => fail('Unexpected write')),
                child: Builder(
                    builder: (context) => TextButton(
                        onPressed: () => showSubCommentSheet(context,
                            postId: '1',
                            postAuthorUid: '2',
                            rootEntry: const DetailEntry(
                                id: '3', author: 'Alex', text: 'Root'),
                            getJson: get,
                            loadReplies: (_, __) async =>
                                const DetailEntries([], hasMore: false)),
                        child: const Text('Open')))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Keep this reply');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Keep this reply'), findsOneWidget);
    final handle = tester.getRect(find.byType(BottomSheet)).topCenter +
        const Offset(0, 24);
    await tester.dragFrom(handle, const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(find.text('Discard your changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Keep this reply'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sub-comment-sheet-close')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(SubCommentSheet), findsNothing);
  });
}
