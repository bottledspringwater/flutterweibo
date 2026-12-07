import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/keyword_filters.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/ui/app_theme_data.dart';
import 'package:material_ui/material_ui.dart';

const body = '第一行微博正文\n第二行微博正文';
final post = WeiboPost.fromJson({
  'id': '123',
  'text_raw': body,
  'favorited': true,
  'user': {'id': '42', 'screen_name': '作者'},
});

Future<void> pumpCard(
  WidgetTester tester, {
  bool dark = false,
  bool amoled = false,
  PostActionsApi? api,
  KeywordFilters? filters,
  ValueNotifier<bool>? visible,
  Future<void> Function()? onNotInterested,
}) async {
  final card = PostCard(
    post: post,
    showMetrics: false,
    onNotInterested: onNotInterested,
  );
  Widget app = MaterialApp(
    locale: const Locale('zh'),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    theme: buildAppTheme(dark ? Brightness.dark : Brightness.light,
        pureBlack: amoled),
    home: Scaffold(
      body: visible == null
          ? card
          : ValueListenableBuilder<bool>(
              valueListenable: visible,
              builder: (_, show, __) => show ? card : const SizedBox.shrink(),
            ),
    ),
  );
  if (api != null) app = PostActions(api: api, child: app);
  if (filters != null) app = KeywordFilterScope(filters: filters, child: app);
  await tester.pumpWidget(app);
}

Future<void> openCardMenu(WidgetTester tester) async {
  await tester.longPress(find.text(body));
  await tester.pumpAndSettle();
}

void main() {
  for (final (name, dark, amoled) in [
    ('light', false, false),
    ('neutral dark', true, false),
    ('AMOLED', true, true),
  ]) {
    testWidgets('feed menu lists only supported actions in order in $name',
        (tester) async {
      await pumpCard(tester, dark: dark, amoled: amoled);
      await openCardMenu(tester);
      expect(find.text('不感兴趣'), findsNothing);
      expect(find.text('复制正文'), findsNothing);
      expect(find.text('复制链接'), findsNothing);
      final labels = ['取消收藏', '分享', '屏蔽'].map(find.text).toList();
      for (final label in labels) {
        expect(label, findsOneWidget);
      }
      expect(tester.getCenter(labels[0]).dy,
          lessThan(tester.getCenter(labels[1]).dy));
      expect(tester.getCenter(labels[1]).dy,
          lessThan(tester.getCenter(labels[2]).dy));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('supported negative feedback is first and calls the feed action',
      (tester) async {
    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    var submissions = 0;
    await pumpCard(
      tester,
      visible: visible,
      onNotInterested: () async {
        submissions++;
        visible.value = false;
      },
    );
    await openCardMenu(tester);
    final feedback = find.text('不感兴趣');
    expect(feedback, findsOneWidget);
    expect(tester.getCenter(feedback).dy,
        lessThan(tester.getCenter(find.text('取消收藏')).dy));
    await tester.tap(feedback);
    await tester.pumpAndSettle();
    expect(submissions, 1);
    expect(find.text(body), findsNothing);
    expect(find.text('已反馈'), findsOneWidget);
  });

  testWidgets('bookmark and removal use authenticated Weibo actions',
      (tester) async {
    final writes = <String>[];
    final api = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': true, 'st': 'test-token'},
      },
      postForm: (uri, form) async {
        expect(form['id'], '123');
        expect(form['st'], 'test-token');
        writes.add(uri.path);
        return {'ok': 1};
      },
    );
    await pumpCard(tester, api: api);
    await openCardMenu(tester);
    await tester.tap(find.text('取消收藏'));
    await tester.pumpAndSettle();
    await openCardMenu(tester);
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    expect(writes, ['/api/statuses/destroyfav', '/api/statuses/createfav']);
  });

  testWidgets('share submenu copies the complete post body only',
      (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    Object? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await pumpCard(tester);
    await openCardMenu(tester);
    await tester.tap(find.text('分享'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制正文'));
    await tester.pumpAndSettle();
    expect(copied, body);
  });

  testWidgets('block menu can add a local keyword', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final filters = KeywordFilters();
    addTearDown(filters.dispose);
    await filters.initialize();
    await pumpCard(tester, filters: filters);
    await openCardMenu(tester);
    await tester.tap(find.text('屏蔽'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加关键词'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '第二行微博');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(filters.match(post), (reason: FilterReason.keyword, value: '第二行微博'));
  });

  testWidgets('block menu can mute the post author with the local filter',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final filters = KeywordFilters();
    addTearDown(filters.dispose);
    await filters.initialize();
    await pumpCard(tester, filters: filters);
    await openCardMenu(tester);
    await tester.tap(find.text('屏蔽'));
    await tester.pumpAndSettle();
    expect(find.text('添加关键词'), findsOneWidget);
    await tester.tap(find.text('屏蔽此账号'));
    await tester.pumpAndSettle();
    expect(filters.match(post), (reason: FilterReason.account, value: '作者'));
  });
}
