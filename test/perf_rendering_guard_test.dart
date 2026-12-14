import 'dart:ui' show FrameTiming, ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:liquid_glass_widgets/utils/glass_quality_adapter.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/emoji/emoji_catalog_store.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/performance/background_work.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/supertopics/supertopic_link.dart';
import 'package:flutterweibo/text/mention_links.dart';
import 'package:flutterweibo/text/topic_links.dart';
import 'package:flutterweibo/ui/app_glass.dart';
import 'package:flutterweibo/ui/app_pressable.dart';
import 'package:flutterweibo/widgets/status_bar_scroll_to_top.dart';

Widget _localizedApp(
  Widget child, {
  Locale locale = const Locale('zh'),
  ThemeData? theme,
}) =>
    MaterialApp(
      locale: locale,
      theme: theme,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: child,
    );

class _StatefulProbe extends StatefulWidget {
  const _StatefulProbe();

  @override
  State<_StatefulProbe> createState() => _StatefulProbeState();
}

class _StatefulProbeState extends State<_StatefulProbe> {
  @override
  Widget build(BuildContext context) => const Text('Pressable');
}

FrameTiming _frameTimingMs(double rasterMs) {
  final rasterUs = (rasterMs * 1000).round();
  return FrameTiming(
    vsyncStart: 0,
    buildStart: 0,
    buildFinish: 1000,
    rasterStart: 1000,
    rasterFinish: 1000 + rasterUs,
    rasterFinishWallTime: 1000 + rasterUs,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppGlassBar & appGlassQuality', () {
    late bool savedSkipProbe;
    late Duration savedCooldown;
    late int savedWindowSize;
    late int savedDegradeWindows;

    setUp(() {
      savedSkipProbe = GlassQualityAdapter.skipStaticProbeForTesting;
      savedCooldown = GlassQualityAdapter.cooldownDuration;
      savedWindowSize = GlassQualityAdapter.windowSize;
      savedDegradeWindows = GlassQualityAdapter.degradeWindowCount;
      GlassQualityAdapter.clearSessionCache();
      GlassQualityAdapter.resetMeasurementHoldsForTesting();
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      GlassQualityAdapter.skipStaticProbeForTesting = savedSkipProbe;
      GlassQualityAdapter.cooldownDuration = savedCooldown;
      GlassQualityAdapter.windowSize = savedWindowSize;
      GlassQualityAdapter.degradeWindowCount = savedDegradeWindows;
      GlassQualityAdapter.clearSessionCache();
      GlassQualityAdapter.resetMeasurementHoldsForTesting();
    });

    testWidgets(
        'Android AppGlassBar uses sigma 12 at standard and downgrades to ColoredBox when adaptive scope is minimal',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      GlassQualityAdapter.skipStaticProbeForTesting = true;
      GlassQualityAdapter.cooldownDuration = Duration.zero;
      GlassQualityAdapter.windowSize = 8;
      GlassQualityAdapter.degradeWindowCount = 1;

      await tester.pumpWidget(
        GlassAdaptiveScope(
          initialQuality: GlassQuality.standard,
          maxQuality: GlassQuality.standard,
          child: MaterialApp(
            home: Scaffold(
              appBar: const PreferredSize(
                preferredSize: Size.fromHeight(56),
                child: AppGlassBar(child: Text('Bar')),
              ),
              body: const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pump();

      final barContext = tester.element(find.text('Bar'));
      expect(appGlassQuality(barContext), GlassQuality.standard);
      final blur = tester.widget<BackdropFilter>(find.byType(BackdropFilter));
      expect(blur.filter, ImageFilter.blur(sigmaX: 12, sigmaY: 12));

      // Step adaptive scope down to minimal via over-budget raster frames.
      final report = tester.binding.platformDispatcher.onReportTimings!;
      report(List.generate(8, (_) => _frameTimingMs(32)));
      await tester.pump();
      await tester.pump();

      final updatedBarContext = tester.element(find.text('Bar'));
      expect(
        GlassAdaptiveScopeData.of(updatedBarContext).effectiveQuality,
        GlassQuality.minimal,
      );
      expect(appGlassQuality(updatedBarContext), GlassQuality.minimal);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(
        find.descendant(
          of: find.byType(AppGlassBar),
          matching: find.byType(ColoredBox),
        ),
        findsOneWidget,
      );
    });

    testWidgets('iOS preserves adaptive quality and sigma 18 on AppGlassBar',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      GlassQualityAdapter.skipStaticProbeForTesting = true;

      await tester.pumpWidget(
        GlassAdaptiveScope(
          initialQuality: GlassQuality.premium,
          child: const MaterialApp(
            home: Scaffold(
              appBar: PreferredSize(
                preferredSize: Size.fromHeight(56),
                child: AppGlassBar(child: Text('iOS Bar')),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final barContext = tester.element(find.text('iOS Bar'));
      expect(appGlassQuality(barContext), GlassQuality.premium);
      final blur = tester.widget<BackdropFilter>(find.byType(BackdropFilter));
      expect(blur.filter, ImageFilter.blur(sigmaX: 18, sigmaY: 18));
    });
  });

  group('AppPressable', () {
    testWidgets(
        'omits unconditional RepaintBoundary and preserves child State on first press',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: AppPressable(
                onPressed: () {},
                child: const _StatefulProbe(),
              ),
            ),
          ),
        ),
      );

      expect(
        find.descendant(
          of: find.byType(AppPressable),
          matching: find.byType(RepaintBoundary),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(AppPressable),
          matching: find.byType(ScaleTransition),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AppPressable),
          matching: find.byType(FadeTransition),
        ),
        findsOneWidget,
      );

      final before = tester.state(find.byType(_StatefulProbe));
      final gesture =
          await tester.startGesture(tester.getCenter(find.byType(_StatefulProbe)));
      await tester.pump();
      expect(tester.state(find.byType(_StatefulProbe)), same(before));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(_StatefulProbe)), same(before));
    });
  });

  group('CachedImage cacheHeight & ResizeImagePolicy.fit', () {
    setUp(() {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    });

    testWidgets(
        'uses ResizeImagePolicy.fit when both cacheWidth and cacheHeight are set and evict matches',
        (tester) async {
      const url = 'https://example.invalid/fit-test.jpg';
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CachedImage(
              url,
              width: 120,
              height: 120,
              cacheWidth: 240,
              cacheHeight: 180,
            ),
          ),
        ),
      );

      final image = tester.widget<Image>(find.byType(Image));
      final resized = image.image as ResizeImage;
      expect(resized.policy, ResizeImagePolicy.fit);
      expect(resized.width, 240);
      expect(resized.height, 180);

      final cache = PaintingBinding.instance.imageCache;
      final config = createLocalImageConfiguration(
        tester.element(find.byType(Image)),
      );
      final key = await resized.obtainKey(config);
      await tester.runAsync(() async {
        // Seed cache directly using the exact ResizeImage key.
        final img = await createTestImage(width: 1, height: 1);
        cache.putIfAbsent(
          key,
          () => OneFrameImageStreamCompleter(
            Future<ImageInfo>.value(ImageInfo(image: img)),
          ),
        );
        await Future<void>.delayed(Duration.zero);
      });
      expect(cache.statusForKey(key).keepAlive, isTrue);

      CachedImage.evict(url, cacheWidth: 240, cacheHeight: 180);
      expect(cache.statusForKey(key).keepAlive, isFalse);
      expect(cache.statusForKey(key).pending, isFalse);
    });

    testWidgets('uses ResizeImage.resizeIfNeeded when only cacheWidth is set',
        (tester) async {
      const url = 'https://example.invalid/width-only.jpg';
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CachedImage(url, width: 100, height: 100, cacheWidth: 200),
          ),
        ),
      );
      final resized = tester.widget<Image>(find.byType(Image)).image as ResizeImage;
      expect(resized.policy, ResizeImagePolicy.exact);
      expect(resized.width, 200);
      expect(resized.height, isNull);
    });
  });

  group('PostCard ultra-tall cacheWidth bound & avatar fallback', () {
    testWidgets(
        'bounds ultra-tall image decode width <= 1600*1600 and preserves normal ratios',
        (tester) async {
      final post = WeiboPost(
        id: '900',
        author: '',
        text: 'tall test',
        images: const [
          PostImage(
            thumbnailUrl: 'https://example.invalid/tall-1.jpg',
            fullUrl: 'https://example.invalid/tall-1-full.jpg',
            width: 1000,
            height: 10000,
          ),
          PostImage(
            thumbnailUrl: 'https://example.invalid/normal-2.jpg',
            fullUrl: 'https://example.invalid/normal-2-full.jpg',
            width: 1000,
            height: 2000,
          ),
          PostImage(
            thumbnailUrl: 'https://example.invalid/extreme-3.jpg',
            fullUrl: 'https://example.invalid/extreme-3-full.jpg',
            width: 1000,
            height: 30000,
          ),
        ],
      );

      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(devicePixelRatio: 3.0),
          child: _localizedApp(
            locale: const Locale('en'),
            Scaffold(
              body: SizedBox(
                width: 1200,
                child: PostCard(post: post, showMetrics: false),
              ),
            ),
          ),
        ),
      );

      // Empty author fallback uses localized Copy.w ('W' in English).
      expect(find.text('W'), findsOneWidget);

      CachedImage findCached(String url) => tester.widget<CachedImage>(
            find.byWidgetPredicate((w) => w is CachedImage && w.url == url),
          );

      final tall = findCached('https://example.invalid/tall-1.jpg').cacheWidth!;
      final normal =
          findCached('https://example.invalid/normal-2.jpg').cacheWidth!;
      final extreme =
          findCached('https://example.invalid/extreme-3.jpg').cacheWidth!;

      expect(normal, 1158);
      expect(tall, 505);
      expect(tall * (tall * 10000 / 1000), lessThanOrEqualTo(1600 * 1600));
      expect(extreme, 360);

      // Narrow 3-column grid where cell cacheWidth < 360 must not throw clamp ArgumentError.
      await tester.binding.setSurfaceSize(const Size(300, 800));
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(devicePixelRatio: 1.0),
          child: _localizedApp(
            Scaffold(
              body: SizedBox(
                width: 300,
                child: PostCard(post: post, showMetrics: false),
              ),
            ),
          ),
        ),
      );
      expect(
        findCached('https://example.invalid/tall-1.jpg').cacheWidth,
        lessThan(360),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('EmojiText optimizations, SuperTopicLinkScope & callback freshness', () {
    testWidgets(
        'passes bounded cacheWidth to asset and network emoji and handles SuperTopicLinkScope without TopicLinkScope',
        (tester) async {
      final store = EmojiCatalogStore();
      addTearDown(store.dispose);
      await tester.runAsync(store.initialize);

      String? openedSuperTopic;
      await tester.pumpWidget(
        EmojiScope(
          store: store,
          child: MediaQuery(
            data: const MediaQueryData(devicePixelRatio: 3.0),
            child: _localizedApp(
              SuperTopicLinkScope(
                onOpen: (id) => openedSuperTopic = id,
                child: const Scaffold(
                  body: EmojiText(
                    'Hello [微笑] [自定义] #测试[超话]# #普通话题#',
                    observed: {
                      '[自定义]':
                          'https://h5.sinaimg.cn/m/emoticon/icon/default/custom.png',
                    },
                    superTopicLinks: {'测试': '100808abc123'},
                    style: TextStyle(fontSize: 16),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      // Expected cacheWidth: (16 * 1.25 * 3.0).round().clamp(24, 128) = 60.
      final assetImage = tester.widget<Image>(
        find.byWidgetPredicate(
          (w) => w is Image && w.image is ResizeImage && w.semanticLabel == '[微笑]',
        ),
      );
      expect((assetImage.image as ResizeImage).width, 60);

      final networkEmoji = tester.widget<CachedImage>(find.byType(CachedImage));
      expect(networkEmoji.cacheWidth, 60);
      expect(networkEmoji.thumbnail, isTrue);

      await tester.tapOnText(find.textRange.ofSubstring('#测试[超话]#'));
      expect(openedSuperTopic, '100808abc123');
    });

    testWidgets(
        'caches segment plan across unchanged rebuilds while always dispatching current handlers',
        (tester) async {
      final calls = <String>[];
      var generation = 1;
      var fontSize = 15.0;

      late void Function(VoidCallback) rebuild;
      Widget buildTree() => StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              final gen = generation;
              return _localizedApp(
                MentionLinkScope(
                  onOpen: (target) => calls.add('mention-$gen:${target.name}'),
                  child: SuperTopicLinkScope(
                    onOpen: (id) => calls.add('super-$gen:$id'),
                    child: TopicLinkScope(
                      onOpen: (topic) => calls.add('topic-$gen:$topic'),
                      child: Scaffold(
                        body: EmojiText(
                          '@Alice #测试[超话]# #话题# 网页 展开',
                          superTopicLinks: const {'测试': '100808xyz'},
                          webLinks: const {'21:23': 'https://example.com/path'},
                          onOpenWeb: (uri) => calls.add('web-$gen:${uri.path}'),
                          trailingAction: (
                            start: 24,
                            end: 26,
                            onTap: () => calls.add('trail-$gen'),
                          ),
                          style: TextStyle(fontSize: fontSize),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          );

      await tester.pumpWidget(buildTree());

      List<TapGestureRecognizer?> currentRecognizers() {
        final rich = tester.widget<RichText>(find.byType(RichText));
        final result = <TapGestureRecognizer?>[];
        rich.text.visitChildren((span) {
          if (span is TextSpan && span.recognizer != null) {
            result.add(span.recognizer as TapGestureRecognizer);
          }
          return true;
        });
        return result;
      }

      final recognizersBefore = currentRecognizers();
      expect(recognizersBefore, hasLength(5));

      // Rebuild with new closure instances and style change (unchanged text/maps/flags).
      rebuild(() {
        generation = 2;
        fontSize = 18.0;
      });
      await tester.pump();

      final recognizersAfter = currentRecognizers();
      expect(recognizersAfter, hasLength(5));
      for (var i = 0; i < recognizersBefore.length; i++) {
        expect(identical(recognizersAfter[i], recognizersBefore[i]), isTrue);
      }

      await tester.tapOnText(find.textRange.ofSubstring('@Alice'));
      await tester.tapOnText(find.textRange.ofSubstring('#测试[超话]#'));
      await tester.tapOnText(find.textRange.ofSubstring('#话题#'));
      await tester.tapOnText(find.textRange.ofSubstring('网页'));
      await tester.tapOnText(find.textRange.ofSubstring('展开'));

      expect(calls, [
        'mention-2:Alice',
        'super-2:100808xyz',
        'topic-2:#话题#',
        'web-2:/path',
        'trail-2',
      ]);
    });

    testWidgets(
        'imageLinkAction rebuilds dispatch fresh closures and plain transitions dispose recognizers',
        (tester) async {
      final imageCalls = <int>[];
      var generation = 1;
      var text = '看图 查看图片';
      Map<String, String> links = const {'3:7': 'https://t.cn/Photo'};

      late void Function(VoidCallback) rebuild;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            final gen = generation;
            return _localizedApp(
              Scaffold(
                body: EmojiText(
                  text,
                  webLinks: links,
                  imageLinkAction: (label, uri) =>
                      label == '查看图片' ? () => imageCalls.add(gen) : null,
                ),
              ),
            );
          },
        ),
      );

      final richBefore = tester.widget<RichText>(
        find
            .descendant(
              of: find.byType(EmojiText),
              matching: find.byType(RichText),
            )
            .first,
      );
      TapGestureRecognizer? linkRecognizer(RichText rich) {
        TapGestureRecognizer? found;
        rich.text.visitChildren((span) {
          if (span is TextSpan && span.recognizer != null) {
            found = span.recognizer as TapGestureRecognizer;
            return false;
          }
          return true;
        });
        return found;
      }

      final r1 = linkRecognizer(richBefore);
      expect(r1, isNotNull);

      rebuild(() => generation = 2);
      await tester.pump();

      final richAfter = tester.widget<RichText>(
        find
            .descendant(
              of: find.byType(EmojiText),
              matching: find.byType(RichText),
            )
            .first,
      );
      expect(identical(linkRecognizer(richAfter), r1), isTrue);

      await tester.tap(find.byIcon(Icons.image_outlined));
      await tester.tapOnText(find.textRange.ofSubstring('查看图片'));
      expect(imageCalls, [2, 2]);

      // Transitioning to plain text must dispose recognizers cleanly.
      rebuild(() {
        text = '纯文本';
        links = const {};
      });
      await tester.pump();
      expect(find.byType(RichText), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('FeedList return-check throttle', () {
    testWidgets(
        'clears return pill once scrolled down past target while throttling intermediate checks',
        (tester) async {
      final controller = FeedController(
        load: (_) async => FeedPage(posts: [
          for (var i = 40; i > 0; i--)
            WeiboPost(id: '$i', author: 'Author', text: 'Post $i\nLine 2\nLine 3')
        ]),
      );
      await controller.refresh();
      final scroll = ScrollController();
      addTearDown(() {
        controller.dispose();
        scroll.dispose();
      });

      await tester.pumpWidget(
        _localizedApp(
          Scaffold(
            body: FeedList(
              controller: controller,
              storageKey: 'throttle-test',
              hasSession: true,
              onOpenSession: () {},
              scrollController: scroll,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
      await tester.pumpAndSettle();
      scrollControllerToTop(scroll);
      await tester.pumpAndSettle();
      expect(find.text('回到刚才'), findsOneWidget);

      // Small step down: stays visible until past saved position.
      scroll.jumpTo(12);
      await tester.pump();
      expect(find.text('回到刚才'), findsOneWidget);

      // Step >= 24px past saved position clears the return pill.
      scroll.jumpTo(600);
      await tester.pump();
      expect(find.text('回到刚才'), findsNothing);
    });
  });

  group('configurePlatformImageCache', () {
    late int savedMaxBytes;
    late int savedMaxSize;

    setUp(() {
      final cache = PaintingBinding.instance.imageCache;
      savedMaxBytes = cache.maximumSizeBytes;
      savedMaxSize = cache.maximumSize;
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      final cache = PaintingBinding.instance.imageCache;
      cache.maximumSizeBytes = savedMaxBytes;
      cache.maximumSize = savedMaxSize;
    });

    test('sets Android image cache caps and leaves iOS untouched', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final cache = PaintingBinding.instance.imageCache;
      cache.maximumSizeBytes = 100 << 20;
      cache.maximumSize = 1000;

      configurePlatformImageCache();
      expect(cache.maximumSizeBytes, 100 << 20);
      expect(cache.maximumSize, 1000);

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      configurePlatformImageCache();
      expect(cache.maximumSizeBytes, 80 << 20);
      expect(cache.maximumSize, 400);
    });
  });
}
