import 'package:flutterweibo/sharing/media_share_menu.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutterweibo/feed/live_photo_hint.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

const live = PostImage(
    thumbnailUrl: 'https://example.invalid/live.jpg',
    fullUrl: 'https://example.invalid/live.jpg',
    liveVideoUrl: 'https://example.invalid/live.mov',
    mediaType: 'livephoto');
const ordinary = PostImage(
    thumbnailUrl: 'https://example.invalid/still.gif',
    fullUrl: 'https://example.invalid/still.gif');
const malformed = PostImage(
    thumbnailUrl: 'https://example.invalid/invalid.jpg',
    fullUrl: 'https://example.invalid/invalid.jpg',
    liveVideoUrl: 'not-a-url');

Widget app(Widget child, {String language = 'zh'}) => MaterialApp(
    locale: Locale(language),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates
    ],
    home: Scaffold(body: child));

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  testWidgets(
      'viewer places a single Live Photo hint pill at bottom-right above safe inset',
      (tester) async {
    tester.view.padding = const FakeViewPadding(top: 54, bottom: 34);
    addTearDown(tester.view.resetPadding);
    await tester.pumpWidget(app(ImageViewer(
        images: const [live],
        initialIndex: 0,
        hintStore:
            LivePhotoHintStore(read: () async => null, write: (_) async {}))));
    await tester.pumpAndSettle();
    final hint = find.text('Live Photo · 长按播放');
    expect(hint, findsOneWidget);
    expect(find.byType(LiveClipPill), findsOneWidget);
    final pillRect = tester.getRect(find.byType(LiveClipPill));
    final viewerRect = tester.getRect(find.byType(ImageViewer));
    expect(pillRect.top,
        greaterThanOrEqualTo(tester.getBottomLeft(find.byType(AppBar)).dy + 8));
    // Bottom-right corner, strictly above bottom safe inset.
    expect(pillRect.center.dx, greaterThan(viewerRect.center.dx));
    expect(pillRect.center.dy, greaterThan(viewerRect.center.dy));
    expect(pillRect.right, closeTo(viewerRect.right - 16, 1));
    expect(pillRect.bottom, lessThanOrEqualTo(viewerRect.bottom - 20));
  });
  testWidgets(
      'viewer shares both resources only for an explicitly typed Live Photo',
      (tester) async {
    await tester.pumpWidget(app(ImageViewer(
        images: const [live, ordinary],
        initialIndex: 0,
        hintStore:
            LivePhotoHintStore(read: () async => null, write: (_) async {}))));
    await tester.pumpAndSettle();
    var share = tester.widget<MediaShareMenu>(find.byType(MediaShareMenu));
    expect(share.livePhotoVideoUrl, 'https://example.invalid/live.mov');
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('接收应用需支持实况照片'), findsOneWidget);
    await tester.tapAt(const Offset(8, 240));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(PageView), const Offset(-750, 0));
    await tester.pumpAndSettle();
    share = tester.widget<MediaShareMenu>(find.byType(MediaShareMenu));
    expect(share.url, 'https://example.invalid/still.gif');
    expect(share.livePhotoVideoUrl, isNull);
  });
  testWidgets('shows only a live icon in previews and detail grids',
      (tester) async {
    for (final detail in [false, true]) {
      await tester.pumpWidget(app(PostImages(
          images: const [live, ordinary, malformed], detailLayout: detail)));
      await tester.pumpAndSettle();
      expect(find.text('Live Photo'), findsNothing);
      expect(find.bySemanticsLabel('Live Photo'), findsOneWidget);
      expect(find.text('长按播放'), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('compact live preview handles large text without overflow',
      (tester) async {
    await tester.pumpWidget(app(const MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(2.5)),
      child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
              width: 144,
              child: PostImages(images: [live], squarePreview: true))),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Live Photo'), findsNothing);
    expect(find.bySemanticsLabel('Live Photo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('video-backed GIF is not labeled as a Live Photo',
      (tester) async {
    final post = WeiboPost.fromJson({
      'idstr': 'gif',
      'text': '',
      'pics': [
        {
          'type': 'gifvideos',
          'url': 'https://example.invalid/preview.jpg',
          'videoSrc': 'https://example.invalid/converted.mp4'
        }
      ]
    });
    await tester.pumpWidget(app(PostImages(images: post.images)));
    await tester.pumpAndSettle();
    expect(find.text('Live Photo'), findsNothing);
  });
  testWidgets(
      'timeline and refreshed detail label main and quoted live photos before opening viewer',
      (tester) async {
    const raw = {
      'idstr': '123',
      'text': '主帖正文',
      'user': {'idstr': '42', 'screen_name': '作者'},
      'pics': [
        {
          'pid': 'a',
          'type': 'livephoto',
          'url': 'https://example.invalid/main.jpg',
          'videoSrc': 'https://example.invalid/main.mov'
        }
      ],
      'retweeted_status': {
        'idstr': '456',
        'text': '转发原帖',
        'user': {'idstr': '43', 'screen_name': '原作者'},
        'pic_ids': ['b'],
        'pic_infos': {
          'b': {
            'type': 'livephoto',
            'thumbnail': {'url': 'https://example.invalid/quoted.jpg'},
            'video': 'https://example.invalid/quoted.mov'
          }
        }
      }
    };
    final controller = FeedController(
        load: (_) async => FeedPage(posts: [WeiboPost.fromJson(raw)]));
    addTearDown(controller.dispose);
    await controller.refresh();
    final api = PostDetailApi(
        getJson: (uri) async => uri.path == '/statuses/show'
            ? {'ok': 1, 'data': raw}
            : {
                'ok': 1,
                'data': {'data': []}
              });
    await tester.pumpWidget(app(FeedList(
        controller: controller,
        storageKey: 'live-photo',
        hasSession: true,
        onOpenSession: () {},
        detailApi: api)));
    await tester.pumpAndSettle();
    expect(find.text('Live Photo'), findsNothing);
    expect(find.bySemanticsLabel('Live Photo'), findsNWidgets(2));
    expect(find.byType(ImageViewer), findsNothing);
    await tester.tap(find.text('主帖正文'));
    await tester.pumpAndSettle();
    expect(find.byType(PostDetailPage), findsOneWidget);
    expect(find.text('Live Photo'), findsNothing);
    expect(find.bySemanticsLabel('Live Photo'), findsNWidgets(2));
    expect(find.byType(ImageViewer), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'viewer keeps Live Photo badge but hides playback hint after three entries',
      (tester) async {
    String? saved;
    final store = LivePhotoHintStore(
        read: () async => saved, write: (value) async => saved = value);
    for (var entry = 0; entry < 4; entry++) {
      await tester.pumpWidget(app(ImageViewer(
          key: ValueKey(entry),
          images: const [live],
          initialIndex: 0,
          hintStore: store)));
      await tester.pumpAndSettle();
      expect(find.text('Live Photo · 长按播放'),
          entry < 3 ? findsOneWidget : findsNothing);
      if (entry == 3) expect(find.text('Live Photo'), findsOneWidget);
    }
  });
  for (final language in ['zh', 'en']) {
    testWidgets(
        'badge tap opens viewer and hint follows the active image ($language)',
        (tester) async {
      await tester.pumpWidget(
          app(const PostImages(images: [live, ordinary]), language: language));
      await tester.pumpAndSettle();
      // The decorative badge must not consume the image's tap.
      await tester.tapAt(tester.getCenter(find.bySemanticsLabel('Live Photo')));
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewer), findsOneWidget);
      // The global onboarding allowance may already be spent. Verify wording
      // with a fresh deterministic store, separately from the tap-through path.
      Navigator.of(tester.element(find.byType(ImageViewer))).pop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(app(
          ImageViewer(
            images: const [live, ordinary],
            initialIndex: 0,
            hintStore:
                LivePhotoHintStore(read: () async => null, write: (_) async {}),
          ),
          language: language));
      await tester.pumpAndSettle();
      final hint = language == 'zh' ? '长按播放' : 'Touch and hold to play';
      expect(find.text('Live Photo · $hint'), findsOneWidget,
          reason: tester
              .widgetList<Text>(find.byType(Text))
              .map((text) => text.data)
              .join(' | '));
      await tester.drag(find.byType(PageView), const Offset(-750, 0));
      await tester.pumpAndSettle();
      expect(find.text('Live Photo · $hint'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
