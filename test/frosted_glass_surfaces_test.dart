import 'dart:ui' show ImageFilter, TileMode;
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/article_reader_page.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/models/post_video_model.dart';
import 'package:flutterweibo/feed/video/video_controls_overlay.dart';
import 'package:flutterweibo/feed/video/video_quality_and_subtitles.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/navigation/home_top_bar_glass_settings.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'video_viewer_test.dart' show TestVideoPlatform;

Widget _app(Widget home) => MaterialApp(
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: home,
    );

Widget _surfaces(
        {GlassQuality quality = GlassQuality.standard,
        bool transparency = false,
        bool motion = false}) =>
    GlassAdaptiveScope(
        key: ValueKey(quality),
        initialQuality: quality,
        maxQuality: quality,
        child: _app(GlassAccessibilityScope(
            reduceTransparency: transparency,
            reduceMotion: motion,
            child: Scaffold(
                body: const Column(children: [
                  AppGlassBottomBar(child: Text('bar')),
                  AppGlassPillSurface(
                      borderRadius: BorderRadius.all(Radius.circular(12)),
                      child: Text('pill')),
                  AppDarkGlassSurface(
                      circular: true, child: SizedBox.square(dimension: 40)),
                ]),
                bottomNavigationBar: GlassBottomNavigation(
                    selectedIndex: 0,
                    onDestinationSelected: (_) {},
                    destinations: [
                      for (var i = 0; i < 5; i++)
                        NavigationDestination(
                            icon: const Icon(Icons.home), label: 'Tab $i')
                    ])))));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    final old = HomeTopBarGlassSettings.enabled.value;
    addTearDown(() => HomeTopBarGlassSettings.setEnabled(old));
    await HomeTopBarGlassSettings.setEnabled(true);
  });
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('clamped blur and live setting on $platform', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        await tester.pumpWidget(_surfaces());
        final nav = find.byType(GlassBottomNavigation);
        final height = tester.getSize(nav).height;
        expect(height,
            GlassBottomNavigation.effectiveHeightOf(tester.element(nav)));
        final android = platform == TargetPlatform.android;
        for (final entry in {
          AppGlassBottomBar: android ? 10.0 : 18.0,
          AppGlassPillSurface: android ? 10.0 : 16.0,
          AppDarkGlassSurface: android ? 10.0 : 16.0,
          GlassBottomNavigation: android ? 10.0 : 18.0
        }.entries) {
          final filters = find.descendant(
              of: find.byType(entry.key),
              matching: find.byType(BackdropFilter));
          expect(
              filters, findsNWidgets(entry.key == AppGlassBottomBar ? 2 : 1));
          for (final blur in tester.widgetList<BackdropFilter>(filters)) {
            expect(
                blur.filter,
                ImageFilter.blur(
                    sigmaX: entry.value,
                    sigmaY: entry.value,
                    tileMode: TileMode.clamp));
          }
        }
        expect(GlassPerformanceMonitor.activePremiumCount, 0);
        await HomeTopBarGlassSettings.setEnabled(false);
        await tester.pump();
        expect(tester.getSize(nav).height, height);
        expect(find.byType(BackdropFilter), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
  testWidgets('minimal quality and accessibility remove all filters',
      (tester) async {
    for (final widget in [
      _surfaces(quality: GlassQuality.minimal),
      _surfaces(transparency: true),
      _surfaces(motion: true)
    ]) {
      await tester.pumpWidget(widget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(GlassPerformanceMonitor.activePremiumCount, 0);
    }
  });
  testWidgets('inline pills stay solid and floating pills opt in',
      (tester) async {
    await tester.pumpWidget(_app(Scaffold(
        body: Column(children: [
      for (final frosted in [false, true])
        AppPillButton(
            frosted: frosted, label: Text('$frosted'), onPressed: () {}),
      AppPillButton(
          frosted: true,
          selected: true,
          label: const Text('selected'),
          onPressed: () {}),
    ]))));
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(
        find.ancestor(
            of: find.text('true'), matching: find.byType(BackdropFilter)),
        findsOneWidget);
  });
  testWidgets('article scrolls under the page bar', (tester) async {
    await tester.pumpWidget(
        _app(const ArticleReaderPage(article: PostArticle(title: 'Article'))));
    expect(find.byType(AppPageBar), findsOneWidget);
    expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).extendBodyBehindAppBar,
        isTrue);
  });
  testWidgets('detail tabs pin under glass and content clears the dock',
      (tester) async {
    await tester.pumpWidget(_app(PostDetailPage(
        initial: const WeiboPost(id: '701', author: 'Author', text: 'Post'),
        api: PostDetailApi(
            getJson: (uri) async => {
                  'ok': 1,
                  'data': uri.path == '/statuses/show'
                      ? {
                          'idstr': '701',
                          'text': 'Post',
                          'comments_count': 25,
                          'user': {'idstr': '42', 'screen_name': 'Author'}
                        }
                      : {
                          'max': 0,
                          'data': [
                            for (var i = 1; i <= 25; i++)
                              {
                                'idstr': '$i',
                                'text': 'Comment item $i',
                                'user': {'idstr': '42', 'screen_name': 'Author'}
                              }
                          ]
                        }
                }))));
    await tester.pumpAndSettle();
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.extendBody, isTrue);
    expect(scaffold.extendBodyBehindAppBar, isTrue);
    expect(find.byType(AppGlassBar), findsOneWidget);
    expect(find.byType(AppGlassBottomBar), findsOneWidget);
    final scroll = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    scroll.jumpTo(420);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const ValueKey('detail-tabs'))).dy,
        closeTo(tester.getBottomLeft(find.byType(AppPageBar)).dy, .5));
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(
        tester
            .getBottomLeft(find.text('Comment item 25', findRichText: true))
            .dy,
        lessThanOrEqualTo(
            tester.getTopLeft(find.byKey(const Key('detail-action-bar'))).dy));
  });
  testWidgets('video controls blur independently of subtitles', (tester) async {
    final old = VideoPlayerPlatform.instance;
    addTearDown(() {
      VideoPlayerPlatform.instance = old;
      VideoQualityAndSubtitles.initialSubtitleFetcherForTest = null;
      VideoPlaybackSettings.resetForTest();
    });
    VideoPlayerPlatform.instance = TestVideoPlatform();
    VideoPlaybackSettings.resetForTest(
        autoPlayVideo: false, subtitleMode: VideoSubtitleMode.primary);
    VideoQualityAndSubtitles.initialSubtitleFetcherForTest =
        (_) async => '1\n00:00:00,000 --> 00:00:05,000\nCaption\n\n';
    final video = parsePageVideo({
      'media_info': {
        'playback_list': [
          {
            'meta': {'quality_label': '720P'},
            'play_info': {
              'url': 'https://example.org/a.mp4',
              'label': 'avc',
              'mime': 'video/mp4'
            }
          },
          {
            'meta': {'quality_label': null},
            'play_info': {
              'url': 'https://example.org/manual.srt',
              'label': 'zh_media_subtitle_manual',
              'mime': 'text/plain'
            }
          }
        ]
      }
    });
    await tester.pumpWidget(_app(MediaVideoPlayback(video: video)));
    await tester.pumpAndSettle();
    expect(find.byType(VideoControlsOverlay), findsOneWidget);
    final caption = find.text('Caption', findRichText: true);
    expect(caption, findsOneWidget);
    expect(
        find.ancestor(
            of: caption,
            matching: find.byWidgetPredicate((widget) =>
                widget is Container &&
                widget.decoration is BoxDecoration &&
                (widget.decoration! as BoxDecoration).color ==
                    const Color(0xB3000000))),
        findsOneWidget);
    expect(find.ancestor(of: caption, matching: find.byType(BackdropFilter)),
        findsNothing);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('video-center-play-button')),
            matching: find.byType(AppDarkGlassSurface)),
        findsOneWidget);
    expect(
        find.ancestor(
            of: find.byKey(const ValueKey('video-subtitle-button')),
            matching: find.byType(AppDarkGlassSurface)),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
