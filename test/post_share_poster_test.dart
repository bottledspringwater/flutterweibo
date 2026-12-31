import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/emoji/emoji_catalog_store.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/emoji/safe_emoji_text.dart';
import 'package:flutterweibo/ui/app_theme_data.dart';
import 'package:flutterweibo/feed/live_photo_indicator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/identity/identity_display_settings.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/sharing/post_share_page.dart';
import 'package:flutterweibo/sharing/post_share_poster.dart';
import 'package:flutterweibo/ui/app_ui.dart';

const post = WeiboPost(
  id: '123',
  author: 'Author',
  text: 'Initial @friend #topic#',
  isLongText: true,
  identity: UserIdentity(
      membership: Membership.vip, rank: 3, verification: Verification.personal),
);
const media = PostImage(
  thumbnailUrl: '',
  fullUrl: '',
  width: 400,
  height: 600,
);
const quote = WeiboPost(
  id: '124',
  author: 'Quoted author',
  text: 'Quoted text',
  images: [media, media],
);

Widget app(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData(brightness: brightness),
      home: child,
    );

Map<String, dynamic> detail({bool long = false}) => {
      'ok': 1,
      'data': {
        'id': '123',
        'text': 'Network excerpt',
        'isLongText': long,
        'user': {'screen_name': 'Author'},
      },
    };

Map<String, dynamic> hotResponse() => {
      'ok': 1,
      'data': {
        'data': [
          for (var i = 0; i < 4; i++)
            {
              'id': '${i + 1}',
              'text': 'Top comment $i',
              'like_count': 10 - i,
              'user': {'screen_name': 'Reader $i', 'mbtype': 3, 'mbrank': 3},
            },
        ],
      },
    };

Finder toggle(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byType(AppSwitchRow),
    );

class _CachedReadingStore extends ReadingStore {
  _CachedReadingStore({
    this.cachedImage,
    this.cachedByUrl = const {},
    this.cachedHistory,
  });
  final File? cachedImage;
  final Map<String, File> cachedByUrl;
  final Future<List<WeiboPost>>? cachedHistory;

  @override
  Future<File?> cachedMedia(String uid, String url,
      {void Function(File)? onFound}) async {
    final file = cachedByUrl[url] ?? cachedImage;
    if (file != null) onFound?.call(file);
    return file;
  }

  @override
  Future<List<WeiboPost>> history(String uid) async =>
      cachedHistory ?? const [];
}

class _FakeHttpHeaders extends Fake implements HttpHeaders {
  final values = <String, String>{};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name] = value.toString();
  }

  @override
  String? value(String name) => values[name];

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name] = value.toString();
  }
}

class _FakeHttpResponse extends Fake implements HttpClientResponse {
  _FakeHttpResponse(this.statusCode, this.bytes);
  @override
  final int statusCode;
  final List<int> bytes;

  @override
  int get contentLength => bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final controller = StreamController<List<int>>();
    scheduleMicrotask(() {
      if (bytes.isNotEmpty) controller.add(bytes);
      controller.close();
    });
    return controller.stream.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}

class _FakeHttpRequest extends Fake implements HttpClientRequest {
  _FakeHttpRequest(this._handler);
  final Future<HttpClientResponse> Function(_FakeHttpRequest) _handler;
  @override
  final _FakeHttpHeaders headers = _FakeHttpHeaders();

  @override
  Future<HttpClientResponse> close() => _handler(this);
}

class _FakeHttpClient extends Fake implements HttpClient {
  _FakeHttpClient(this._onRequest);
  final Future<HttpClientResponse> Function(
      Uri uri, Map<String, String> headers) _onRequest;
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _FakeHttpRequest((req) => _onRequest(url, req.headers.values));

  @override
  void close({bool force = false}) {}
}

Future<void> pumpUntil(WidgetTester tester, bool Function() done) async {
  for (var frame = 0; frame < 80 && !done(); frame++) {
    await tester.pump(const Duration(milliseconds: 25));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 12)));
  }
  await tester.pump();
  expect(done(), isTrue);
}

void main() {
  setUp(() => PosterOptionsSettings.resetForTest());

  void networkImageTest(String description, WidgetTesterCallback body) {
    testWidgets(description, (tester) async {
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

  test('export ratio scales down from 3 and respects both bounds', () {
    expect(posterPixelRatioFor(0), 3);
    expect(posterPixelRatioFor(3000), 3);
    expect(posterPixelRatioFor(5000), 2);
    expect((posterPixelRatioFor(4102.33) * 4102.33).ceil(), 10000);
    expect(posterPixelRatioFor(10000), 1.2);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
        'poster 5377884413231775 isolates source and ornament on $platform',
        (tester) async {
      const value = WeiboPost(
          id: '5377884413231775',
          author: '你要多喜欢自己一点',
          source: '🐕iPhone客户端',
          text: '🏰🎀ྀི ');
      await tester.pumpWidget(app(Theme(
          data: ThemeData(platform: platform),
          child: const Align(
              child: PostSharePoster(
                  post: value, options: defaultPosterOptions)))));
      expect(tester.getSize(find.byType(PostSharePoster)).width, 390);
      final ornament = tester
          .widget<EmojiCombiningOrnament>(find.byType(EmojiCombiningOrnament));
      final android = platform == TargetPlatform.android;
      final font = android ? appEmojiFontFamily : 'Apple Color Emoji';
      expect(ornament.base, '🎀');
      expect(ornament.marks, 'ྀི');
      expect(ornament.baseStyle!.fontFamily, font);
      final source = find.byWidgetPredicate(
          (w) => w is SafeEmojiText && w.data == value.source);
      final theme = Theme.of(tester.element(source));
      expect(theme.platform, platform);
      expect(theme.textTheme.bodyMedium!.fontFamilyFallback,
          android ? appFontFamilyFallback : isNot(appFontFamilyFallback));
      final metadata = tester.widget<Text>(
          find.descendant(of: source, matching: find.byType(Text)));
      final children =
          (metadata.textSpan! as TextSpan).children!.cast<TextSpan>();
      expect(children.map((s) => s.text), ['🐕', 'iPhone客户端']);
      expect(children.first.style!.fontFamily, font);
      expect(children.last.style?.fontFamily, isNot(font));
    });
  }

  testWidgets('poster uses fixed width, text scale, DPI and no membership',
      (tester) async {
    final settings = IdentityDisplaySettings();
    addTearDown(settings.dispose);
    for (final dpi in [1.0, 4.0]) {
      await tester.pumpWidget(app(IdentityDisplayScope(
        settings: settings,
        child: MediaQuery(
          data: MediaQueryData(
              devicePixelRatio: dpi, textScaler: TextScaler.linear(dpi + 1)),
          child: const Align(
            alignment: Alignment.topLeft,
            child: PostSharePoster(
                post: post,
                options: defaultPosterOptions,
                exportPixelRatio: 2.5),
          ),
        ),
      )));
      final body = find.text('Initial @friend #topic#', findRichText: true);
      expect(
          MediaQuery.textScalerOf(tester.element(body)), TextScaler.noScaling);
      expect(MediaQuery.devicePixelRatioOf(tester.element(body)), 2.5);
      expect(tester.getSize(find.byType(PostSharePoster)).width, 390);
      final text = tester.widget<RichText>(body);
      expect(text.text.style?.height, 1.6);
      expect(text.strutStyle?.forceStrutHeight, isTrue);
      expect(find.text('V'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    }
  });

  testWidgets('options control colors, quoted pictures, counts and opt-in QR',
      (tester) async {
    await tester.pumpWidget(app(const PostSharePage(
        initial: WeiboPost(
      id: '123',
      author: 'Author',
      text: 'Main',
      retweet: quote,
    ))));
    final qr = find.byKey(const ValueKey('poster-qr'));
    final grid = find.byKey(const ValueKey('poster-grid-124'));
    final stack = find.byKey(const ValueKey('poster-stack-124'));
    final canvas = find.byKey(const ValueKey('poster-canvas'));
    expect(find.text('m.weibo.cn/detail/123'), findsOneWidget);
    expect(qr, findsNothing);
    expect(grid, findsOneWidget);
    expect(find.byKey(const ValueKey('poster-counts')), findsOneWidget);

    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    expect(tester.widget<AppSwitchRow>(toggle('Original post QR code')).value,
        isFalse);
    await tester.tap(find.byTooltip('Warm paper'));
    await tester.tap(find.text('Stack multiple images'));
    await tester.tap(find.text('Repost, comment and like counts'));
    await tester.tap(find.text('Original post QR code'));
    await tester.pumpAndSettle();
    expect(tester.widget<ColoredBox>(canvas).color, const Color(0xfffbf7ee));
    expect(grid, findsNothing);
    expect(stack, findsOneWidget);
    expect(qr, findsOneWidget);
    expect(find.text('Scan to view post'), findsOneWidget);
    expect(find.byKey(const ValueKey('poster-counts')), findsNothing);

    await tester.tap(find.text('Show images'));
    await tester.pumpAndSettle();
    expect(stack, findsNothing);
    expect(
        tester.widget<AppSwitchRow>(toggle('Stack multiple images')).onChanged,
        isNull);
  });

  testWidgets('hot comments load on demand and follow the poster options',
      (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(app(PostSharePage(
      initial: post,
      getJson: (uri) async {
        calls.add(uri.path);
        return uri.path == '/comments/hotflow' ? hotResponse() : detail();
      },
    )));
    await tester.pumpAndSettle();
    expect(calls, ['/statuses/show']);
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    expect(tester.widget<AppSwitchRow>(toggle('Include top comments')).value,
        isFalse);
    await tester.tap(find.text('Include top comments'));
    await tester.pumpAndSettle();
    expect(calls, ['/statuses/show', '/comments/hotflow']);
    final canvas = find.byKey(const ValueKey('poster-canvas'));
    for (final (background, label) in [
      (PosterBackground.white, 'White'),
      (PosterBackground.paper, 'Warm paper'),
      (PosterBackground.gray, 'Soft gray'),
      (PosterBackground.dark, 'Dark'),
    ]) {
      await tester.tap(find.byTooltip(label));
      await tester.pumpAndSettle();
      expect(tester.widget<ColoredBox>(canvas).color, background.color);
      final comment = find.text('Top comment 0', findRichText: true);
      expect(comment, findsOneWidget);
      expect(MediaQuery.textScalerOf(tester.element(comment)),
          TextScaler.noScaling);
      expect(tester.widget<RichText>(comment).strutStyle?.forceStrutHeight,
          isTrue);
      expect(find.text('Top comment 2', findRichText: true), findsOneWidget);
      expect(find.text('Top comment 3', findRichText: true), findsNothing);
      final section = find.byKey(const ValueKey('poster-hot-comments'));
      expect(find.descendant(of: section, matching: find.byType(Image)),
          findsNothing);
      final likes = find.descendant(of: section, matching: find.text('10'));
      expect(tester.widget<Text>(likes).style?.fontFeatures,
          const [FontFeature.tabularFigures()]);
    }
    await tester.tap(find.text('Include top comments'));
    await tester.pumpAndSettle();
    expect(find.text('Top comment 0', findRichText: true), findsNothing);
    await tester.tap(find.text('Include top comments'));
    await tester.pumpAndSettle();
    expect(calls.where((path) => path == '/comments/hotflow'), hasLength(1));
  });

  testWidgets('account generation changes discard pending hot comments',
      (tester) async {
    var generation = 1;
    final response = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(app(PostSharePage(
      initial: post,
      session: PosterSession(null, () => generation),
      getJson: (uri) => uri.path == '/comments/hotflow'
          ? response.future
          : Future.value(detail()),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Include top comments'));
    await tester.pumpAndSettle();
    generation++;
    response.complete(hotResponse());
    await tester.pumpAndSettle();
    expect(find.text('Top comment 0', findRichText: true), findsNothing);
  });

  for (final failed in [false, true]) {
    testWidgets('unavailable hot comments keep the poster usable ($failed)',
        (tester) async {
      await tester.pumpWidget(app(PostSharePage(
        initial: post,
        getJson: (uri) async {
          if (uri.path != '/comments/hotflow') return detail();
          return failed
              ? {'ok': 0}
              : {
                  'ok': 1,
                  'data': {'data': []}
                };
        },
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Include top comments'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(20, 80));
      await tester.pumpAndSettle();
      expect(
          find.text(failed ? "Couldn't load top comments" : 'No top comments'),
          findsOneWidget);
      expect(find.byKey(const ValueKey('poster-hot-comments')), findsNothing);
      expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, 'Share'))
              .onPressed,
          isNotNull);
    });
  }

  testWidgets('initial comments reuse the preview emoji in the exported PNG',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('poster-comment-png-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final emoji = EmojiCatalogStore();
    addTearDown(emoji.dispose);
    await tester.runAsync(emoji.initialize);
    final calls = <String>[];
    final section = find.byKey(const ValueKey('poster-hot-comments'));
    final commentEmoji =
        find.descendant(of: section, matching: find.byType(Image));
    int? height;
    await tester.pumpWidget(app(EmojiScope(
      store: emoji,
      child: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.5)),
        child: PostSharePage(
          initial: post,
          initialHotComments: const [
            DetailEntry(
              id: '91',
              author: 'Comment author',
              identity: UserIdentity(membership: Membership.vip, rank: 3),
              text: '[2021]',
              likeCount: 42,
            ),
          ],
          getJson: (uri) async {
            calls.add(uri.path);
            return detail();
          },
          directory: () async => temp,
          systemShare: (params) async {
            final bytes = File(params.files!.single.path).readAsBytesSync();
            expect(bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
            height = ByteData.sublistView(bytes).getUint32(20);
            expect(ByteData.sublistView(bytes).getUint32(16), 1170);
            expect(commentEmoji, findsOneWidget);
            return const ShareResult('', ShareResultStatus.dismissed);
          },
        ),
      ),
    )));
    await tester.pumpAndSettle();
    expect(section, findsNothing);
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Include top comments'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 80));
    await tester.pumpAndSettle();
    expect(calls, ['/statuses/show']);
    expect(MediaQuery.textScalerOf(tester.element(find.text('Comment author'))),
        TextScaler.noScaling);
    await tester.tap(find.text('Share'));
    await pumpUntil(tester, () => height != null && temp.listSync().isEmpty);
    expect(height,
        (tester.getSize(find.byType(PostSharePoster)).height * 3).ceil());
  });

  testWidgets('dark preview starts with the dark background', (tester) async {
    await tester.pumpWidget(app(
      const PostSharePage(initial: post),
      brightness: Brightness.dark,
    ));
    expect(
        tester
            .widget<ColoredBox>(find.byKey(const ValueKey('poster-canvas')))
            .color,
        const Color(0xff16181d));
  });

  testWidgets('preloads cached avatar, full picture, video cover and emoji',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('poster-media-');
    addTearDown(() => temp.deleteSync(recursive: true));
    // A 2 × 8 PNG supplied without width or height metadata by the post.
    final imageFile = File('${temp.path}/image.png')
      ..writeAsBytesSync(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAIAAAAICAIAAABcT7kVAAAAEElEQVR4nGM42qAJRAykUgCKlhbhae30egAAAABJRU5ErkJggg==',
        ),
      );
    final store = _CachedReadingStore(cachedImage: imageFile)
      ..owner.value = 'one';
    final emoji = EmojiCatalogStore();
    addTearDown(store.dispose);
    addTearDown(emoji.dispose);
    await tester.runAsync(emoji.initialize);
    const url = 'https://wx1.sinaimg.cn/large/post.png';
    const image = PostImage(
      thumbnailUrl: url,
      fullUrl: url,
      mediaType: 'livephoto',
      liveVideoUrl: 'https://wx1.sinaimg.cn/post.mov',
    );
    await tester.pumpWidget(app(EmojiScope(
      store: emoji,
      child: PostSharePage(
          store: store,
          initial: const WeiboPost(
            id: '123',
            author: 'Author',
            text: '[2021]',
            avatarUrl: url,
            images: [image],
            videos: [PostVideo(title: '', coverUrl: url)],
          )),
    )));
    await pumpUntil(tester, () => find.byType(Image).evaluate().length == 4);
    final widths = tester
        .widgetList<Image>(find.byType(Image))
        .map((widget) => (widget.image as ResizeImage).width);
    expect(widths, unorderedEquals([120, 57, 531, 531]));
    final live = find.ancestor(
      of: find.byType(LivePhotoIndicator),
      matching: find.byType(ClipRRect),
    );
    expect(tester.getSize(live), const Size.square(177));
    final liveImage = find.descendant(of: live, matching: find.byType(Image));
    expect(tester.widget<Image>(liveImage).alignment, Alignment.topCenter);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
  });

  for (final changeAccount in [true, false]) {
    testWidgets(
        'pending export is cancelled when ${changeAccount ? 'account changes' : 'the page closes'}',
        (tester) async {
      final temp = Directory.systemTemp.createTempSync('poster-cancel-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final store = ReadingStore()..owner.value = 'one';
      addTearDown(store.dispose);
      final directory = Completer<Directory>();
      var preparing = false;
      var shares = 0;
      await tester.pumpWidget(app(Builder(builder: (context) {
        return Scaffold(
            body: TextButton(
          child: const Text('Open preview'),
          onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
            builder: (_) => PostSharePage(
                initial: post,
                store: store,
                directory: () {
                  preparing = true;
                  return directory.future;
                },
                systemShare: (_) async {
                  shares++;
                  return const ShareResult('', ShareResultStatus.dismissed);
                }),
          )),
        ));
      })));
      await tester.tap(find.text('Open preview'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share'));
      await pumpUntil(tester, () => preparing);
      if (changeAccount) {
        store.owner.value = 'two';
      } else {
        await tester.tap(find.byTooltip('Close'));
      }
      directory.complete(temp);
      await tester.pumpAndSettle();
      expect(shares, 0);
      expect(temp.listSync(), isEmpty);
      expect(find.text(post.text, findRichText: true), findsNothing);
    });
  }

  testWidgets('initial post is replaced by the expanded detail',
      (tester) async {
    final response = Completer<Map<String, dynamic>>();
    final seen = <String>[];
    await tester.pumpWidget(app(PostSharePage(
        initial: post,
        getJson: (uri) {
          seen.add(uri.path);
          return uri.path == '/statuses/show'
              ? response.future
              : Future.value({
                  'ok': 1,
                  'data': {'longTextContent': 'Full body'}
                });
        })));
    expect(find.text(post.text, findRichText: true), findsOneWidget);
    response.complete(detail(long: true));
    await tester.pumpAndSettle();
    expect(seen, ['/statuses/show', '/statuses/extend']);
    expect(find.text('Full body'), findsOneWidget);
    expect(find.text('V'), findsOneWidget);
  });

  testWidgets('a delayed cache hit fills in text after expansion fails',
      (tester) async {
    final history = Completer<List<WeiboPost>>();
    final store = _CachedReadingStore(cachedHistory: history.future)
      ..owner.value = 'one';
    addTearDown(store.dispose);
    await tester.pumpWidget(app(PostSharePage(
      initial: post,
      store: store,
      getJson: (uri) async =>
          uri.path == '/statuses/show' ? detail(long: true) : {'ok': 0},
    )));
    await tester.pumpAndSettle();
    expect(find.text('Network excerpt'), findsOneWidget);
    history.complete(const [
      WeiboPost(
        id: '123',
        author: 'Author',
        text: 'Full cached body',
      )
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Full cached body'), findsOneWidget);
    expect(find.text('V'), findsOneWidget);
  });

  testWidgets('changing account cancels an in-flight detail and its extension',
      (tester) async {
    final store = ReadingStore()..owner.value = 'one';
    addTearDown(store.dispose);
    final response = Completer<Map<String, dynamic>>();
    final seen = <String>[];
    await tester.pumpWidget(app(PostSharePage(
        initial: post,
        store: store,
        getJson: (uri) {
          seen.add(uri.path);
          return response.future;
        })));
    expect(find.text(post.text, findRichText: true), findsOneWidget);
    store.owner.value = 'two';
    store.owner.value = 'one';
    response.complete(detail(long: true));
    await tester.pumpAndSettle();
    expect(seen, ['/statuses/show']);
    expect(find.text('Network excerpt'), findsNothing);
    expect(find.text(post.text, findRichText: true), findsNothing);
  });

  for (final tall in [false, true]) {
    testWidgets('dark PNG has solid bottom and right edges (tall=$tall)',
        (tester) async {
      PosterOptionsSettings.resetForTest((
        background: PosterBackground.dark,
        stackImages: false,
        showImages: true,
        showCounts: true,
        showQr: false,
        includeHotComments: false,
      ));
      final temp = Directory.systemTemp.createTempSync('poster-edge-');
      addTearDown(() => temp.deleteSync(recursive: true));
      Uint8List? png;
      await tester.pumpWidget(app(PostSharePage(
        initial: WeiboPost(
            id: '123',
            author: 'A',
            text: List.filled(tall ? 155 : 1, 'Line').join('\n'),
            images: const [
              PostImage(thumbnailUrl: '', fullUrl: '', width: 101, height: 73)
            ]),
        directory: () async => temp,
        systemShare: (params) async {
          png = File(params.files!.single.path).readAsBytesSync();
          return const ShareResult('', ShareResultStatus.dismissed);
        },
      )));
      await tester.pumpAndSettle();
      final poster = find.byType(PostSharePoster);
      final height = tester.getSize(poster).height;
      final ratio = posterPixelRatioFor(height);
      expect(height % 1, isNot(0));
      expect(ratio, tall ? lessThan(3.0) : equals(3.0));
      final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.ancestor(of: poster, matching: find.byType(RepaintBoundary)).first);
      await tester.runAsync(() async {
        final raw = await boundary.toImage(pixelRatio: ratio);
        try {
          final rawRgba =
              (await raw.toByteData(format: ui.ImageByteFormat.rawRgba))!;
          var minAlpha = 0xff;
          for (var x = 0; x < raw.width; x++) {
            final a = rawRgba.getUint32(4 * ((raw.height - 1) * raw.width + x)) & 0xff;
            if (a < minAlpha) minAlpha = a;
          }
          for (var y = 0; y < raw.height; y++) {
            final a = rawRgba.getUint32(4 * (y * raw.width + raw.width - 1)) & 0xff;
            if (a < minAlpha) minAlpha = a;
          }
          expect(minAlpha, lessThan(0xff));
        } finally {
          raw.dispose();
        }
      });
      await tester.tap(find.text('Share'));
      await pumpUntil(tester, () => png != null && temp.listSync().isEmpty);
      await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(png!);
        try {
          final image = (await codec.getNextFrame()).image;
          try {
            final rgba =
                (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
            void check(int x, int y) {
              final pixel = rgba.getUint32(4 * (y * image.width + x));
              expect(pixel & 0xff, 0xff, reason: 'alpha at ($x, $y)');
              expect((pixel >> 24) & 0xff, closeTo(0x16, 1),
                  reason: 'red at ($x, $y)');
              expect((pixel >> 16) & 0xff, closeTo(0x18, 1),
                  reason: 'green at ($x, $y)');
              expect((pixel >> 8) & 0xff, closeTo(0x1d, 1),
                  reason: 'blue at ($x, $y)');
            }

            for (var x = 0; x < image.width; x++) {
              check(x, image.height - 1);
            }
            for (var y = 0; y < image.height; y++) {
              check(image.width - 1, y);
            }
          } finally {
            image.dispose();
          }
        } finally {
          codec.dispose();
        }
      });
    });
  }

  testWidgets('a scrolled long poster exports the whole canvas within 10000px',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('poster-long-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final longPost = WeiboPost(
      id: '123',
      author: 'Author',
      text: List.filled(155, 'Line of text').join('\n'),
    );
    ({int width, int height})? png;
    await tester.pumpWidget(app(PostSharePage(
        initial: longPost,
        directory: () async => temp,
        systemShare: (params) async {
          final bytes = File(params.files!.single.path).readAsBytesSync();
          final header = ByteData.sublistView(bytes);
          png = (width: header.getUint32(16), height: header.getUint32(20));
          return const ShareResult('', ShareResultStatus.dismissed);
        })));
    await tester.drag(
        find.byType(SingleChildScrollView), const Offset(0, -400));
    await tester.pumpAndSettle();
    final size = tester.getSize(find.byType(PostSharePoster));
    expect(size.height, greaterThan(10000 / 3));
    await tester.tap(find.text('Share'));
    await pumpUntil(tester, () => png != null && temp.listSync().isEmpty);
    expect(png, (
      width: (390 * posterPixelRatioFor(size.height)).ceil(),
      height: 10000
    ));
  });

  testWidgets('save publishes a PNG and share sends a PNG with an anchor',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('poster-test-');
    addTearDown(() => temp.deleteSync(recursive: true));
    const gallery = MethodChannel('weibo/media_save');
    final messenger = tester.binding.defaultBinaryMessenger;
    final paths = <String>[];
    void verifyPng(String path) {
      paths.add(path);
      final bytes = File(path).readAsBytesSync();
      expect(bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
      expect(ByteData.sublistView(bytes).getUint32(16), 1170);
    }

    messenger.setMockMethodCallHandler(gallery, (call) async {
      expect(call.method, 'save');
      expect(call.arguments['mime'], 'image/png');
      verifyPng(call.arguments['path'] as String);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(gallery, null));
    await tester.pumpWidget(app(PostSharePage(
        initial: post,
        directory: () async => temp,
        systemShare: (params) async {
          expect(params.sharePositionOrigin?.isEmpty, isFalse);
          final file = params.files!.single;
          expect(file.mimeType, 'image/png');
          verifyPng(file.path);
          return const ShareResult('', ShareResultStatus.dismissed);
        })));
    for (final label in ['Save to photos', 'Share']) {
      await tester.tap(find.text(label));
      await pumpUntil(
          tester,
          () =>
              paths.length == (label == 'Share' ? 2 : 1) &&
              paths.every((path) => !File(path).existsSync()));
    }
    expect(paths, hasLength(2));
    expect(paths.every((path) => !File(path).existsSync()), isTrue);
  });

  test(
      'formatExactPosterTime renders exact timestamps instead of relative text',
      () {
    final now = DateTime(2026, 12, 7, 15, 30);
    expect(formatExactPosterTime('刚刚', now: now), '2026-12-07 15:30');
    expect(formatExactPosterTime('5分钟前', now: now), '2026-12-07 15:25');
    expect(formatExactPosterTime('2小时前', now: now), '2026-12-07 13:30');
    expect(formatExactPosterTime('3天前', now: now), '2026-12-04 15:30');
    expect(
      formatExactPosterTime(
        '5分钟前',
        parsed: DateTime(2026, 11, 23, 20, 41),
        now: now,
      ),
      '2026-11-23 20:41',
    );
  });

  testWidgets(
      'poster header shows exact date/time rather than relative minutes',
      (tester) async {
    final timedPost = WeiboPost(
      id: '999',
      author: 'Author',
      text: 'Exact time check',
      rawTime: '5分钟前',
      createdAt: DateTime(2026, 11, 23, 20, 41),
    );
    await tester.pumpWidget(app(Scaffold(
      body: SingleChildScrollView(
        child: PostSharePoster(
          post: timedPost,
          options: defaultPosterOptions,
        ),
      ),
    )));
    await tester.pumpAndSettle();
    expect(find.textContaining('2026-11-23 20:41'), findsOneWidget);
    expect(find.textContaining('5分钟前'), findsNothing);
  });

  test('posterImageCandidates upgrades thumbnail/mid-size variants to /large/',
      () {
    expect(
      upgradeWeiboImageToLarge('https://wx1.sinaimg.cn/orj360/sample.jpg'),
      'https://wx1.sinaimg.cn/large/sample.jpg',
    );
    expect(
      upgradeWeiboImageToLarge('https://wx1.sinaimg.cn/mw690/sample.jpg'),
      'https://wx1.sinaimg.cn/large/sample.jpg',
    );
    expect(
      upgradeWeiboImageToLarge('https://wx1.sinaimg.cn/mw2000/sample.jpg'),
      isNull,
    );

    const midOnly = PostImage(
      thumbnailUrl: 'https://wx1.sinaimg.cn/orj360/mid.jpg',
      viewerUrl: 'https://wx1.sinaimg.cn/mw690/mid.jpg',
      fullUrl: 'https://wx1.sinaimg.cn/mw690/mid.jpg',
    );
    expect(posterImageCandidates(midOnly), [
      'https://wx1.sinaimg.cn/large/mid.jpg',
      'https://wx1.sinaimg.cn/mw690/mid.jpg',
      'https://wx1.sinaimg.cn/orj360/mid.jpg',
    ]);

    const hasOriginal = PostImage(
      thumbnailUrl: 'https://wx1.sinaimg.cn/orj360/ori.jpg',
      viewerUrl: 'https://wx1.sinaimg.cn/large/ori.jpg',
      fullUrl: 'https://wx1.sinaimg.cn/mw2000/ori.jpg',
    );
    expect(posterImageCandidates(hasOriginal), [
      'https://wx1.sinaimg.cn/mw2000/ori.jpg',
      'https://wx1.sinaimg.cn/large/ori.jpg',
      'https://wx1.sinaimg.cn/orj360/ori.jpg',
    ]);
  });

  networkImageTest(
      'poster fetches /large/ original from network even when thumbnail is cached',
      (tester) async {
    PaintingBinding.instance.imageCache.clear();
    final temp = Directory.systemTemp.createTempSync('poster-original-');
    addTearDown(() => temp.deleteSync(recursive: true));

    const thumbUrl = 'https://wx1.sinaimg.cn/orj360/sample.png';
    const largeUrl = 'https://wx1.sinaimg.cn/large/sample.png';
    final thumbFile = File('${temp.path}/thumb.png')
      ..writeAsBytesSync(base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAEElEQVR4nGNgaPj/H4xhDABS0gn5PEa22gAAAABJRU5ErkJggg=='));
    final largeBytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEUlEQVR4nGNgaPj/HwXTQgAAwas70SyyQUEAAAAASUVORK5CYII=');

    final store = _CachedReadingStore(cachedByUrl: {thumbUrl: thumbFile})
      ..owner.value = 'one';
    addTearDown(store.dispose);

    final requests = <(String url, String? referer)>[];
    final canvasKey = GlobalKey();

    debugNetworkImageHttpClientProvider =
        () => _FakeHttpClient((uri, headers) async {
              requests.add((uri.toString(), headers['Referer']));
              if (uri.toString() == largeUrl) {
                return _FakeHttpResponse(200, largeBytes);
              }
              return _FakeHttpResponse(404, const []);
            });

    await tester.pumpWidget(app(Scaffold(
      body: SingleChildScrollView(
        child: PostSharePoster(
          key: canvasKey,
          store: store,
          post: const WeiboPost(
            id: '501',
            author: 'Author',
            text: 'Original photo check',
            images: [
              PostImage(
                thumbnailUrl: thumbUrl,
                fullUrl: thumbUrl,
              ),
            ],
          ),
        ),
      ),
    )));
    var preloaded = false;
    unawaited(PostSharePoster.preload(canvasKey.currentContext!)
        .whenComplete(() => preloaded = true));
    await pumpUntil(tester, () => preloaded);
    await tester.pumpAndSettle();

    expect(
      requests,
      contains((largeUrl, 'https://m.weibo.cn/')),
    );
    expect(find.byType(Image), findsOneWidget);
    final imageWidget = tester.widget<Image>(find.byType(Image));
    final inner = (imageWidget.image as ResizeImage).imageProvider;
    expect(inner, isA<NetworkImage>());
    expect((inner as NetworkImage).url, largeUrl);
    // 4x6 original at 358 logical width -> naturalHeight = 537 (NOT 2x2 thumb = 358).
    expect(tester.getSize(find.byType(Image)).height, closeTo(537, 1));
  });

  networkImageTest(
      'poster falls back to cached thumbnail when original network fetch fails',
      (tester) async {
    PaintingBinding.instance.imageCache.clear();
    final temp = Directory.systemTemp.createTempSync('poster-fallback-');
    addTearDown(() => temp.deleteSync(recursive: true));

    const thumbUrl = 'https://wx1.sinaimg.cn/orj360/fallback.png';
    const largeUrl = 'https://wx1.sinaimg.cn/large/fallback.png';
    final thumbFile = File('${temp.path}/thumb.png')
      ..writeAsBytesSync(base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAEElEQVR4nGNgaPj/H4xhDABS0gn5PEa22gAAAABJRU5ErkJggg=='));

    final store = _CachedReadingStore(cachedByUrl: {thumbUrl: thumbFile})
      ..owner.value = 'one';
    addTearDown(store.dispose);

    final requests = <String>[];
    final canvasKey = GlobalKey();

    debugNetworkImageHttpClientProvider = () => _FakeHttpClient((uri, _) async {
          requests.add(uri.toString());
          return _FakeHttpResponse(500, const []);
        });

    await tester.pumpWidget(app(Scaffold(
      body: SingleChildScrollView(
        child: PostSharePoster(
          key: canvasKey,
          store: store,
          post: const WeiboPost(
            id: '502',
            author: 'Author',
            text: 'Fallback photo check',
            images: [
              PostImage(
                thumbnailUrl: thumbUrl,
                fullUrl: largeUrl,
              ),
            ],
          ),
        ),
      ),
    )));
    var preloaded = false;
    unawaited(PostSharePoster.preload(canvasKey.currentContext!)
        .whenComplete(() => preloaded = true));
    await pumpUntil(tester, () => preloaded);
    await tester.pumpAndSettle();

    expect(requests, contains(largeUrl));
    expect(find.byType(Image), findsOneWidget);
    final imageWidget = tester.widget<Image>(find.byType(Image));
    final inner = (imageWidget.image as ResizeImage).imageProvider;
    expect(inner, isA<FileImage>());
    expect((inner as FileImage).file.path, thumbFile.path);
  });

  testWidgets(
      'square grid scales cacheWidth by aspect ratio for wide landscape originals',
      (tester) async {
    PaintingBinding.instance.imageCache.clear();
    addTearDown(PaintingBinding.instance.imageCache.clear);
    final temp = Directory.systemTemp.createTempSync('poster-wide-');
    addTearDown(() => temp.deleteSync(recursive: true));

    final imageFile = File('${temp.path}/wide.png')
      ..writeAsBytesSync(base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAICAYAAADeM14FAAAAEUlEQVR4nGNgaPj/HwUPjAAA+PRPwV0FtPQAAAAASUVORK5CYII='));
    final store = _CachedReadingStore(cachedImage: imageFile)
      ..owner.value = 'one';
    addTearDown(store.dispose);

    await tester.pumpWidget(app(Scaffold(
      body: SingleChildScrollView(
        child: PostSharePoster(
          store: store,
          post: const WeiboPost(
            id: '503',
            author: 'Author',
            text: 'Wide landscape grid',
            images: [
              PostImage(
                thumbnailUrl: 'https://wx1.sinaimg.cn/large/w1.png',
                fullUrl: 'https://wx1.sinaimg.cn/large/w1.png',
                width: 2000,
                height: 1000,
              ),
              PostImage(
                thumbnailUrl: 'https://wx1.sinaimg.cn/large/w2.png',
                fullUrl: 'https://wx1.sinaimg.cn/large/w2.png',
                width: 2000,
                height: 1000,
              ),
            ],
          ),
        ),
      ),
    )));
    await pumpUntil(tester, () => find.byType(Image).evaluate().length == 2);
    final widths = tester
        .widgetList<Image>(find.byType(Image))
        .map((widget) => (widget.image as ResizeImage).width);
    expect(widths, everyElement(1062));
  });
}
