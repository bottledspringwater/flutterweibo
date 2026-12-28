import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_action_button.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/feed/feed_actions_settings.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_videos.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/navigation/deferred_tab_page.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_thumbnail.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/ui/app_ui.dart';

void main() {
  testWidgets('root viewport keeps its height with either toolbar',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'weibo.appearance.bottom_subscriptions': 'true',
      'weibo.appearance.message_layout': 'notifications',
      'weibo.appearance.home_boards': '["latest"]',
      'weibo.appearance.long_press_feed_like': 'true',
    });
    await FeedActionsSettings.load();
    addTearDown(() async {
      FlutterSecureStorage.setMockInitialValues({});
      await FeedActionsSettings.load();
    });
    final preferences = await ClientShellPreferences.load();
    final actions =
        PostActionsApi(getJson: (_) async => {}, postForm: (_, __) async => {});
    FlutterSecureStorage.setMockInitialValues({});
    Widget embedded(String title) => Builder(
          builder: (context) => Scaffold(
            appBar: AppPageBar(
              toolbarHeight: TopBarMetrics.of(context).outerToolbarHeight,
              title: Text(title),
            ),
          ),
        );
    final authenticated = ValueNotifier(false);
    addTearDown(authenticated.dispose);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: const EdgeInsets.only(top: 31, bottom: 22),
          viewPadding: const EdgeInsets.only(top: 31, bottom: 22),
        ),
        child: PostActions(api: actions, child: child!),
      ),
      home: ValueListenableBuilder<bool>(
        valueListenable: authenticated,
        builder: (_, verified, __) => ClientShell(
          authenticated: verified,
          accountStatus: 'Ready',
          preferences: preferences,
          defaultHomeFeed: 1,
          accountName: 'Test account',
          feedBuilder: (_, __) => const SizedBox.expand(),
          searchBuilder: (_, __, ___) => embedded('Search toolbar'),
          onFeedSelected: (_) {},
          onLogin: () {},
          onSearch: (_, __) {},
          onProfile: () {},
          onClearSession: () async {},
        ),
      ),
    ));
    expect(find.text('Latest'), findsOneWidget);
    expect(FeedActionsSettings.longPressActions.value, isTrue);
    expect(find.byType(GlassTabBar), findsNothing);
    expect(
        tester
            .widget<GlassBottomNavigation>(find.byType(GlassBottomNavigation))
            .destinations,
        hasLength(5));

    final stack = find
        .descendant(
          of: find.byType(ClientShell),
          matching: find.byType(IndexedStack),
        )
        .first;
    final bounds = tester.getRect(stack);
    final bar = find.byType(GlassBottomNavigation);
    final barSize = tester.getSize(bar);
    expect(find.bySemanticsLabel('Subscriptions'), findsNothing);
    authenticated.value = true;
    await tester.pump();
    expect(tester.getRect(stack), bounds);
    expect(tester.getSize(bar), barSize);

    for (final index in [2, 4, 3, 1, 0]) {
      final tab = tester
          .widget<GlassBottomNavigation>(find.byType(GlassBottomNavigation))
          .destinations[index];
      await tester.tap(find.bySemanticsLabel(tab.label));
      await tester.pump();
      expect(tester.getRect(stack), bounds);
      final toolbar = find.byType(AppBar);
      expect(toolbar, findsOneWidget);
      expect(tester.getSize(toolbar).height, 71);
      if (index == 3) expect(find.text('Mentions'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.getRect(stack), bounds);
    }
  });

  testWidgets('ready deferred pages build synchronously and keep their owner',
      (tester) async {
    var builds = 0;
    Widget host(String owner) => MaterialApp(
          home: DeferredTabPage(
            owner: owner,
            ready: true,
            create: () {
              builds++;
              return Text(owner);
            },
          ),
        );
    await tester.pumpWidget(host('First account'));
    expect(find.text('First account'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpWidget(host('First account'));
    expect(builds, 1);

    await tester.pumpWidget(host('Second account'));
    expect(find.text('Second account'), findsOneWidget);
    expect(find.text('First account'), findsNothing);
    expect(builds, 2);
  });

  testWidgets('plain bar reports taps and only shows what its parent selects',
      (tester) async {
    const destinations = [
      NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
      NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
      NavigationDestination(icon: Icon(Icons.person), label: 'Profile'),
    ];
    final calls = <int>[];
    var accept = true;
    final selection = ValueNotifier(0);
    addTearDown(selection.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: ValueListenableBuilder<int>(
            valueListenable: selection,
            builder: (_, index, __) => GlassBottomNavigation(
              destinations: destinations,
              selectedIndex: index,
              onDestinationSelected: (value) {
                calls.add(value);
                if (accept) selection.value = value;
              },
            ),
          ),
        ),
      ),
    ));
    int shown() => tester
        .widget<GlassBottomNavigation>(find.byType(GlassBottomNavigation))
        .selectedIndex;
    expect(find.byType(GlassTabBar), findsNothing);

    await tester.tap(find.bySemanticsLabel('Search'));
    await tester.pump();
    expect(shown(), 1);
    expect(calls, [1]);

    accept = false;
    await tester.tap(find.bySemanticsLabel('Profile'));
    await tester.pump();
    expect(shown(), 1);
    expect(calls, [1, 2]);

    accept = true;
    await tester.tap(find.bySemanticsLabel('Profile'));
    await tester.pump();
    expect(shown(), 2);
    await tester.tap(find.bySemanticsLabel('Search'));
    await tester.pump();
    expect(shown(), 1);
    expect(calls, [1, 2, 2, 1]);
  });

  testWidgets('warm images and thumbnails render on their first frame',
      (tester) async {
    const url = 'https://wx1.sinaimg.cn/large/visual-stability.png';
    final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a5WQAAAAASUVORK5CYII=');
    final dir = Directory.systemTemp.createTempSync('visual-stability-');
    final key = sha256.convert(utf8.encode(url));
    File('${dir.path}/reading-v1/1/media/$key.img')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png);
    final store = ReadingStore(directory: () async => dir)..owner.value = '1';
    addTearDown(() {
      store.dispose();
      dir.deleteSync(recursive: true);
    });
    await tester.runAsync(() async => store.thumbnail('1', Uri.parse(url)));

    Widget host(Widget child) => MaterialApp(
          home: ReadingScope(
              store: store, child: Scaffold(body: Center(child: child))),
        );
    await tester
        .pumpWidget(host(const CachedImage(url, width: 32, height: 32)));
    final images = find.byType(Image);
    expect(images, findsOneWidget);
    expect(tester.widget<Image>(images).gaplessPlayback, isTrue);
    await tester
        .pumpWidget(host(const CachedImage('$url?new', width: 32, height: 32)));
    expect(images, findsNothing);

    await tester.pumpWidget(host(ReadingThumbnail(
      store: store,
      uid: '1',
      uri: Uri.parse(url),
      fit: BoxFit.cover,
      alignment: Alignment.center,
      cacheWidth: 32,
      placeholder: const SizedBox(),
      fallback: const SizedBox(),
    )));
    expect(images, findsOneWidget);
    expect(tester.widget<Image>(images).gaplessPlayback, isTrue);

    store.owner.value = '2';
    await tester.pump();
    expect(images, findsNothing);
    store.owner.value = '1';
    expect(store.knownImageFile('1', url), isNull);
  });

  testWidgets('interaction counts and video durations use tabular digits',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(children: [
          PostActionButton(action: PostAction.like, count: 69),
          PostVideos(videos: [
            PostVideo(title: 'Clip', duration: Duration(seconds: 69)),
          ]),
        ]),
      ),
    ));
    for (final value in ['69', '01:09']) {
      expect(
        tester.widget<Text>(find.text(value)).style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    }
  });
}
