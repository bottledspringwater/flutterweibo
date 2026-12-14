import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

const _retweeted = WeiboPost(
  id: '200',
  author: 'Morioh-chou',
  authorUid: '22',
  text: '10个科普视频点进去8个都在算账//@--复仇者--://@鱼的头:同意',
  canRepost: true,
  retweet: WeiboPost(
    id: '100',
    author: '无边桃炎',
    authorUid: '11',
    text: '原博正文',
  ),
);

const _original = WeiboPost(
  id: '100',
  author: '无边桃炎',
  authorUid: '11',
  text: '原博正文',
  canRepost: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('repostChainPrefix builds chain only when post has a retweet', () {
    expect(repostChainPrefix(_original), isEmpty);
    expect(
      repostChainPrefix(_retweeted),
      '//@Morioh-chou:10个科普视频点进去8个都在算账//@--复仇者--://@鱼的头:同意',
    );
  });

  testWidgets(
      'reposting a retweet from PostCard prefills chain with cursor at start and sends combined text',
      (tester) async {
    final sent = <(String id, String text)>[];
    final api = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': 1, 'st': 'tok', 'uid': '1'},
      },
      postForm: (uri, fields) async {
        sent.add((fields['mid'] ?? '', fields['content'] ?? fields['text'] ?? ''));
        return {'ok': 1};
      },
    );

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: PostActions(
        api: api,
        child: const Scaffold(
          body: SingleChildScrollView(
            child: PostCard(post: _retweeted),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('转发').last);
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField));
    final controller = field.controller!;
    expect(
      controller.text,
      '//@Morioh-chou:10个科普视频点进去8个都在算账//@--复仇者--://@鱼的头:同意',
    );
    expect(controller.selection, const TextSelection.collapsed(offset: 0));

    // Closing immediately without edits must not ask to discard a draft.
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsNothing);

    // Reopen and insert text before the chain.
    await tester.tap(find.text('转发').last);
    await tester.pumpAndSettle();
    final ctrl2 = tester.widget<TextField>(find.byType(TextField)).controller!;
    expect(ctrl2.selection.baseOffset, 0);
    // Simulate user typing at cursor 0.
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: '科普视频还是太零成本了...${ctrl2.text}',
      selection: const TextSelection.collapsed(offset: 13),
    ));
    await tester.pump();

    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pumpAndSettle();

    expect(sent, hasLength(1));
    expect(sent.single.$1, '200');
    expect(
      sent.single.$2,
      '科普视频还是太零成本了...//@Morioh-chou:10个科普视频点进去8个都在算账//@--复仇者--://@鱼的头:同意',
    );
  });

  testWidgets('reposting a retweet from PostDetailPage also prefills chain',
      (tester) async {
    final sent = <String>[];
    final actions = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': 1, 'st': 'tok', 'uid': '1'},
      },
      postForm: (uri, fields) async {
        sent.add(fields['content'] ?? fields['text'] ?? '');
        return {'ok': 1};
      },
    );
    final detailApi = PostDetailApi(
      getJson: (uri) async => uri.path == '/statuses/show'
          ? {
              'ok': 1,
              'data': {
                'idstr': '200',
                'text': _retweeted.text,
                'user': {'idstr': '22', 'screen_name': 'Morioh-chou'},
                'retweeted_status': {
                  'idstr': '100',
                  'text': '原博正文',
                  'user': {'idstr': '11', 'screen_name': '无边桃炎'},
                },
              },
            }
          : {'ok': 1, 'data': {'data': [], 'max': 0}},
    );

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: PostActions(
        api: actions,
        child: PostDetailPage(initial: _retweeted, api: detailApi),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('action-repost')));
    await tester.pumpAndSettle();

    final controller =
        tester.widget<TextField>(find.byType(TextField)).controller!;
    expect(controller.text, startsWith('//@Morioh-chou:'));
    expect(controller.selection, const TextSelection.collapsed(offset: 0));

    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pumpAndSettle();
    expect(sent.single, startsWith('//@Morioh-chou:'));
  });
}
