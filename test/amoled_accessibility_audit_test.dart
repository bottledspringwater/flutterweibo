import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/feed/grouped_repost_card.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/home_board_navigation.dart';
import 'package:flutterweibo/settings/official_preferences_settings.dart';
import 'package:flutterweibo/settings/official_settings_page.dart';
import 'package:flutterweibo/sharing/post_share_page.dart';
import 'package:flutterweibo/supertopics/followed_supertopics_strip.dart';
import 'package:flutterweibo/supertopics/supertopic_api.dart';
import 'package:flutterweibo/ui/app_ui.dart';

const _outline = Color(0xff2e2e2e);

Future<void> _pump(WidgetTester tester, Widget child, double scale,
    {Locale locale = const Locale('en')}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 720);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    theme: buildAppTheme(Brightness.dark, pureBlack: true),
    builder: (context, content) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale), disableAnimations: true),
      child: content!,
    ),
    home: Scaffold(body: SafeArea(child: child)),
  ));
  await tester.pumpAndSettle();
}

bool _outlined(ShapeBorder? shape) =>
    shape is OutlinedBorder &&
    shape.side.color == _outline &&
    shape.side.width > 0;

void main() {
  testWidgets('detail, share poster and official settings fit at 2.0x',
      (tester) async {
    const post = WeiboPost(
        id: '42',
        author: 'An author with a long name',
        text: 'A post body that wraps naturally at the system reading size.');
    await _pump(
        tester,
        PostDetailPage(
            initial: post,
            api: PostDetailApi(
                getJson: (uri) async => {
                      'ok': 1,
                      'data': uri.path == '/statuses/show'
                          ? {
                              'id': '42',
                              'user': {'id': '7', 'screen_name': post.author},
                              'text': post.text
                            }
                          : {'data': [], 'max_id': 0},
                    })),
        2);
    expect(find.byType(PostDetailPage), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _pump(tester, const PostSharePage(initial: post), 2);
    expect(find.byType(PostSharePage), findsOneWidget);
    expect(tester.takeException(), isNull);

    final settings = OfficialPreferencesSettings(
      owner: () => null,
      getJson: (_) async => fail('Guest settings cannot request account data'),
    );
    addTearDown(settings.dispose);
    await _pump(tester, OfficialSettingsPage(preferences: settings), 2,
        locale: const Locale('zh'));
    expect(find.byType(OfficialSettingsPage), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final scale in [1.8, 2.0]) {
    testWidgets(
        'cards, form fields and overlays have outlines and fit at ${scale}x',
        (tester) async {
      await _pump(tester, Builder(builder: (context) {
        return ListView(padding: const EdgeInsets.all(12), children: [
          const AppSection(children: [
            AppRow(
                title: 'Account preferences',
                subtitle: 'Privacy, media and notification settings',
                value: 'Enabled')
          ]),
          const SizedBox(height: 8),
          const TextField(
              decoration: InputDecoration(labelText: 'Account name')),
          TextButton(
              onPressed: () => showAppConfirmDialog(context,
                  title: 'Change post visibility?',
                  message:
                      'Everyone will be able to read this post and share it.',
                  cancelLabel: 'Keep settings',
                  confirmLabel: 'Change visibility'),
              child: const Text('Open dialog')),
          TextButton(
              onPressed: () => showAppActionSheet(context,
                      title: 'Choose an audience',
                      actions: const [
                        AppSheetAction(
                            value: 1,
                            label: 'Your followers only',
                            icon: Icons.people_outline)
                      ]),
              child: const Text('Open sheet')),
        ]);
      }), scale);
      final context = tester.element(find.byType(Scaffold));
      final theme = Theme.of(context);
      expect(theme.scaffoldBackgroundColor, Colors.black);
      expect(_outlined(tester.widget<Card>(find.byType(Card)).shape), isTrue);
      final border = theme.inputDecorationTheme.enabledBorder!;
      expect(border.borderSide.color, _outline);
      await tester.tap(find.text('Open dialog'));
      await tester.pump();
      expect(find.text('Change post visibility?'), findsOneWidget);
      expect(_outlined(theme.dialogTheme.shape), isTrue);
      final route = ModalRoute.of(tester.element(find.byType(AppDialog)))!;
      expect(route.transitionDuration, Duration.zero);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Keep settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open sheet'));
      await tester.pump();
      final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
      expect(_outlined(sheet.shape), isTrue);
      expect(find.text('Your followers only'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Home boards and timeline pills fit a 360px screen at ${scale}x',
        (tester) async {
      final boards = homeBoards.values.toList();
      await _pump(
          tester,
          Column(children: [
            ReadingFeedButton(
                label: 'View new posts',
                icon: Icons.arrow_upward,
                onPressed: () {}),
            Expanded(
                child: Align(
                    alignment: Alignment.topCenter,
                    child: HomeBoardPanel(
                        boards: boards,
                        pinned: boards.take(3).toList(),
                        selected: boards.first.key,
                        editing: false,
                        onToggleEditing: () {},
                        onBoardPressed: (_) {},
                        onReorder: (_, __) {},
                        onFollowGroups: () {}))),
            ReadingFeedButton(
                label: 'Return to where you left off',
                icon: Icons.arrow_downward,
                onPressed: () {}),
          ]),
          scale);
      for (final pill in find.byType(ReadingFeedButton).evaluate()) {
        final material = tester.widget<Material>(find
            .descendant(
                of: find.byWidget(pill.widget), matching: find.byType(Material))
            .first);
        expect(_outlined(material.shape), isTrue);
      }
      expect(find.byType(HomeBoardPanel), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'grouped reposts and followed topics retain outlines at ${scale}x',
        (tester) async {
      const original = WeiboPost(
          id: '3',
          author: 'The original author',
          text: 'A shared post that can wrap over multiple lines.');
      const reposts = [
        WeiboPost(
            id: '4',
            author: 'First repost author',
            text: 'Repost one',
            rawTime: 'Tue Nov 24 12:34:56 +0800 2026',
            retweet: original),
        WeiboPost(
            id: '5',
            author: 'Second repost author',
            text: 'Repost two',
            retweet: original),
      ];
      var expanded = 0;
      await _pump(
          tester,
          ListView(children: [
            FollowedSuperTopicsStrip(
                load: () async => const SuperTopicListPage(topics: [
                      SuperTopicSummary(
                          id: 'one',
                          name: 'A long followed topic name',
                          checkedIn: false)
                    ]),
                session: const ('123', 1, 1),
                refreshRevision: 0,
                onOpenSuperTopic: (_) {},
                onOpenAll: () {}),
            GroupedRepostCard(
                posts: reposts,
                buildPost: (post) {
                  expanded++;
                  return Text(post.text);
                },
                readingKey: ValueKey.new)
          ]),
          scale);
      final strip = find.byType(FollowedSuperTopicsStrip);
      final outlines = tester.widgetList<DecoratedBox>(
          find.descendant(of: strip, matching: find.byType(DecoratedBox)));
      expect(outlines.any((box) {
        final style = box.decoration;
        final border = style is BoxDecoration ? style.border : null;
        return border is Border &&
            border.top.color == _outline &&
            border.top.width > 0;
      }), isTrue);
      final originalCard = find.descendant(
          of: find.byType(GroupedRepostCard), matching: find.byType(PostCard));
      final surface = find
          .ancestor(of: originalCard, matching: find.byType(Material))
          .first;
      expect(_outlined(tester.widget<Material>(surface).shape), isTrue);
      final toggle = find.descendant(
          of: find.byType(GroupedRepostCard),
          matching: find.byType(TextButton));
      await tester.tap(toggle.first);
      await tester.pump();
      expect(expanded, reposts.length);
      expect(tester.takeException(), isNull);
    });
  }
}
