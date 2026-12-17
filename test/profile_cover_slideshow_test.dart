import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'support/cover_image_client.dart';
import 'package:flutterweibo/profile/profile_cover_slideshow.dart';

const white = 'https://example.com/white.png';
const black = 'https://example.com/black.png';
Widget app(Widget child) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: child,
    );
Finder image(String url) => find.byWidgetPredicate((widget) =>
    widget is Image &&
    widget.image is NetworkImage &&
    (widget.image as NetworkImage).url == url);

void main() {
  late CoverImageClient client;
  setUp(() => client = CoverImageClient());
  void coverTest(String description, WidgetTesterCallback body) {
    testWidgets(description, (tester) async {
      debugNetworkImageHttpClientProvider = () => client;
      try {
        await body(tester);
      } finally {
        debugNetworkImageHttpClientProvider = null;
        await tester.pumpWidget(const SizedBox.shrink());
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
      }
    });
  }

  Widget host(ScrollController scroll, List<String> urls,
          ValueChanged<String?> changed,
          {bool reduce = false}) =>
      app(Builder(
          builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
              child: Scaffold(
                  body: SingleChildScrollView(
                      controller: scroll,
                      child: Column(children: [
                        ProfileCoverSlideshow(
                            images: urls,
                            height: 150,
                            scroll: scroll,
                            onImageChanged: changed),
                        const SizedBox(height: 1200),
                      ]))))));
  Future<void> warm(WidgetTester tester, Iterable<String> urls) async {
    final context = tester.element(find.byType(ProfileCoverSlideshow));
    await tester.runAsync(() async {
      for (final url in urls) {
        await precacheImage(NetworkImage(url), context);
      }
    });
    await tester.pumpAndSettle();
  }

  Future<void> advance(WidgetTester tester) async {
    await tester.pump(ProfileCoverSlideshow.interval);
    await tester.pumpAndSettle();
  }

  for (final urls in [
    <String>[],
    [white],
    [white, black]
  ]) {
    coverTest('profile cover menu opens current cover (${urls.length})',
        (tester) async {
      await tester.pumpWidget(app(ProfilePage(
          uid: '12',
          getJson: (uri) async => {
                'ok': 1,
                'data': {
                  'userInfo': {
                    'idstr': '12',
                    'screen_name': 'author',
                    'cover_image_phone': urls.join(';'),
                  }
                }
              })));
      await tester.pumpAndSettle();
      if (urls.isEmpty) {
        expect(find.byKey(const ValueKey('profile-actions')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('profile-actions')));
        await tester.pumpAndSettle();
        expect(find.text('分享'), findsOneWidget);
        expect(find.text('查看头图'), findsNothing);
        return;
      }
      await warm(tester, urls);
      if (urls.length > 1) await advance(tester);
      await tester.tap(find.byKey(const ValueKey('profile-actions')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('查看头图'));
      await tester.pumpAndSettle();
      final viewer = tester.widget<ImageViewer>(find.byType(ImageViewer));
      expect(viewer.images.map((image) => image.fullUrl), urls);
      expect(viewer.initialIndex, urls.length - 1);
      expect(find.text('${urls.length} / ${urls.length}'), findsOneWidget);
      if (urls.length > 1) {
        await tester.drag(find.byType(PageView), const Offset(600, 0));
        await tester.pumpAndSettle();
        expect(find.text('1 / 2'), findsOneWidget);
      }
      await tester.pump(const Duration(seconds: 10));
      Navigator.of(tester.element(find.byType(ImageViewer))).pop();
      await tester.pumpAndSettle();
      expect(image(urls.last), findsOneWidget);
    });
  }

  for (final richerDesktop in [false, true]) {
    coverTest(
        'profile automatically advances covers and preserves dimensions (desktop=$richerDesktop)',
        (tester) async {
      tester.view.padding = const FakeViewPadding(top: 24);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(ProfilePage(
          uid: '12',
          getJson: (uri) async {
            if (uri.path == '/ajax/profile/info')
              return {
                'ok': 1,
                'data': {
                  'user': {
                    'idstr': '12',
                    if (richerDesktop) 'cover_image_phone': '$white;$black'
                  }
                }
              };
            return {
              'ok': 1,
              'data': {
                'userInfo': {
                  'idstr': '12',
                  'screen_name': 'author',
                  'cover_image_phone': richerDesktop ? white : '$white;$black'
                }
              }
            };
          })));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final context = tester.element(find.byType(ProfilePage));
        await precacheImage(const NetworkImage(white), context);
        await precacheImage(const NetworkImage(black), context);
      });
      await tester.pumpAndSettle();
      expect(image(white), findsOneWidget);
      expect(tester.getSize(image(white)).height, 124);
      await tester.pump(ProfileCoverSlideshow.interval);
      await tester.pumpAndSettle();
      expect(image(black), findsOneWidget);
      expect(image(white), findsNothing);
      expect(tester.getSize(image(black)).height, 124);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  coverTest('one or no cover stays static', (tester) async {
    final scroll = ScrollController();
    final seen = <String?>[];
    await tester.pumpWidget(host(scroll, [white], seen.add));
    await warm(tester, [white]);
    await tester.pump(const Duration(seconds: 20));
    expect(seen, [white]);
    expect(image(white), findsOneWidget);
    await tester.pumpWidget(host(scroll, [], seen.add));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 20));
    expect(seen.last, isNull);
    expect(find.byType(Image), findsNothing);
  });
  coverTest('offscreen header pauses and resumes with a full interval',
      (tester) async {
    final scroll = ScrollController();
    final seen = <String?>[];
    await tester.pumpWidget(host(scroll, [white, black], seen.add));
    await warm(tester, [white, black]);
    scroll.jumpTo(200);
    await tester.pump(const Duration(seconds: 20));
    expect(seen, [white]);
    scroll.jumpTo(0);
    await advance(tester);
    expect(seen.last, black);
  });
  coverTest('background and covered routes do not advance', (tester) async {
    final scroll = ScrollController();
    final seen = <String?>[];
    await tester.pumpWidget(host(scroll, [white, black], seen.add));
    await warm(tester, [white, black]);
    addTearDown(() => tester.binding
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 20));
    expect(seen, [white]);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await advance(tester);
    expect(seen.last, black);
    final navigator =
        tester.state<NavigatorState>(find.byType(Navigator).first);
    navigator.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('covered'))));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 20));
    expect(seen, [white, black]);
    navigator.pop();
    await tester.pumpAndSettle();
    await advance(tester);
    expect(seen.last, white);
  });
  coverTest('reduced motion keeps the current cover still', (tester) async {
    final scroll = ScrollController();
    final seen = <String?>[];
    await tester
        .pumpWidget(host(scroll, [white, black], seen.add, reduce: true));
    await warm(tester, [white, black]);
    await tester.pump(const Duration(seconds: 20));
    expect(seen, [white]);
    await tester.pumpWidget(host(scroll, [white, black], seen.add));
    await tester.pumpAndSettle();
    await advance(tester);
    expect(seen.last, black);
  });
  coverTest(
      'changed image lists retain the current cover and discard old timers',
      (tester) async {
    const third = 'https://example.com/third.png';
    final scroll = ScrollController();
    final seen = <String?>[];
    await tester.pumpWidget(host(scroll, [white, black], seen.add));
    await warm(tester, [white, black, third]);
    await advance(tester);
    expect(seen.last, black);
    await tester.pumpWidget(host(scroll, [black, third], seen.add));
    await tester.pumpAndSettle();
    expect(image(black), findsOneWidget);
    await advance(tester);
    expect(seen.last, third);
    await tester.pumpWidget(host(scroll, [white], seen.add));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 20));
    expect(seen.last, white);
  });
  coverTest('failed preload retains the good cover without repeated requests',
      (tester) async {
    client.failures.add(black);
    final scroll = ScrollController();
    final seen = <String?>[];
    await tester.pumpWidget(host(scroll, [white, black], seen.add));
    await warm(tester, [white]);
    await advance(tester);
    await tester.pump(const Duration(seconds: 20));
    expect(seen, [white]);
    expect(client.requests.where((uri) => uri.toString() == black).length, 1);
  });
  coverTest(
      'concurrent current-image and preload failures select a usable third cover',
      (tester) async {
    const third = 'https://example.com/third.png';
    final first = Completer<void>(), second = Completer<void>();
    client.failures.addAll([white, black]);
    client.gates.addAll({white: first, black: second});
    final scroll = ScrollController();
    final seen = <String?>[];
    await tester.pumpWidget(host(scroll, [white, black, third], seen.add));
    await warm(tester, [third]);
    await tester.pump(ProfileCoverSlideshow.interval);
    first.complete();
    await tester.pumpAndSettle();
    second.complete();
    await tester.pumpAndSettle();
    expect(image(third), findsOneWidget);
    expect(seen.last, third);
  });

  coverTest('profile overflow menu offers view avatar and opens ImageViewer',
      (tester) async {
    await tester.pumpWidget(app(ProfilePage(
        uid: '12',
        getJson: (uri) async => {
              'ok': 1,
              'data': {
                'userInfo': {
                  'idstr': '12',
                  'screen_name': 'author',
                  'avatar_hd': white,
                  'cover_image_phone': black,
                }
              }
            })));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-actions')));
    await tester.pumpAndSettle();
    expect(find.text('查看头像'), findsOneWidget);
    expect(find.text('查看头图'), findsOneWidget);
    await tester.tap(find.text('查看头像'));
    await tester.pumpAndSettle();
    final viewer = tester.widget<ImageViewer>(find.byType(ImageViewer));
    expect(viewer.images.single.fullUrl, white);
  });
}
