import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/emoji/safe_emoji_text.dart';
import 'package:flutterweibo/feed/batch_media_saver.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/feed/live_photo_hint.dart';
import 'package:flutterweibo/feed/media_saver.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/saved_image_tracker.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'support/cover_image_client.dart';

const a = 'https://wx1.sinaimg.cn/large/first.jpg';
const b = 'https://wx1.sinaimg.cn/large/second.jpg';
const first = PostImage(thumbnailUrl: a, fullUrl: a);
const duplicate = PostImage(
    thumbnailUrl: a, fullUrl: 'https://wx2.sinaimg.cn/mw690/first.jpg');
const second = PostImage(
    thumbnailUrl: b,
    fullUrl: b,
    mediaType: 'livephoto',
    liveVideoUrl: 'http://example.org/live.mov');

class _Saver extends MediaSaver {
  _Saver(this.run);
  final Future<void> Function(String, String?) run;

  @override
  Future<MediaSaveResult> save(String url,
      {bool video = false, String? livePhotoVideoUrl}) async {
    await run(url, livePhotoVideoUrl);
    return MediaSaveResult.standard;
  }
}

class _Harness {
  final tracker = SavedImageTracker()..resetForTest();
  final urls = <String>[];
  final videos = <String?>[];
  final progress = <int>[];
  late BuildContext context;
  late bool Function() active;
  Future<void> Function(String)? handle;

  Future<void> mount(WidgetTester tester) async {
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (ctx) {
      context = ctx;
      return const SizedBox();
    }))));
  }

  Future<void> start(
          [List<PostImage> images = const [first, duplicate, second]]) =>
      saveAllOriginalImages(context, images,
          tracker: tracker, onProgressUpdate: progress.add,
          saverFactory: ({isActive, onPublishing, onProgress}) {
        active = isActive!;
        return _Saver((url, video) async {
          urls.add(url);
          videos.add(video);
          onProgress!(0.5);
          await handle?.call(url);
        });
      });
}

void main() {
  final strings = lookupAppLocalizations(const Locale('en'));
  Finder message(String text) =>
      find.byWidgetPredicate((w) => w is SafeEmojiText && w.data == text);
  late _Harness h;
  setUp(() => h = _Harness());

  test('canonical duplicates keep the first image and galleries skip video',
      () {
    expect(deduplicateOriginalImages([duplicate, first, second]),
        [duplicate, second]);
    expect(
        collectGalleryOriginalImages(const [
          PostMediaImage(first),
          PostMediaVideo(PostVideo(title: 'clip')),
          PostMediaImage(second),
          PostMediaImage(duplicate),
        ]),
        [first, second]);
  });

  testWidgets('saves originals once and forwards only Live Photo motion',
      (tester) async {
    await h.mount(tester);
    await h.start([]);
    final done = h.start();
    await tester.pumpAndSettle();
    await done;
    expect(h.urls, [a, b]);
    expect(h.videos, [null, 'https://example.org/live.mov']);
    expect(h.progress, [1, 2]);
    expect(h.tracker.hasSavedSync(a), isTrue);
    expect(h.tracker.hasSavedSync(b), isTrue);
    expect(message(strings.mediaBatchSavedAll(2)), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });

  for (final confirm in [false, true]) {
    testWidgets('already saved confirmation = $confirm', (tester) async {
      await h.mount(tester);
      await h.tracker.recordAllSaved([a, b]);
      final done = h.start();
      await tester.pumpAndSettle();
      expect(message(strings.mediaBatchAlreadySavedMessage(2)), findsOneWidget);
      expect(h.urls, isEmpty);
      await tester
          .tap(find.text(confirm ? strings.mediaSaveAgain : strings.cancel));
      await tester.pumpAndSettle();
      await done;
      expect(h.urls, confirm ? [a, b] : isEmpty);
    });
  }

  for (final onlyNew in [true, false]) {
    testWidgets('partially saved, unsaved only = $onlyNew', (tester) async {
      await h.mount(tester);
      await h.tracker.recordSaved(a);
      final done = h.start();
      await tester.pumpAndSettle();
      expect(h.urls, isEmpty);
      await tester.tap(find.text(onlyNew
          ? strings.mediaSaveUnsavedOnlyCount(1)
          : strings.mediaResaveAllCount(2)));
      await tester.pumpAndSettle();
      await done;
      expect(h.urls, onlyNew ? [b] : [a, b]);
    });
  }

  testWidgets('cancel invalidates in-flight saver and prevents further work',
      (tester) async {
    await h.mount(tester);
    final gate = Completer<void>();
    h.handle = (_) => gate.future;
    final done = h.start();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text(strings.mediaBatchSavingProgress(1, 2)), findsOneWidget);
    expect(
        tester
            .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator))
            .value,
        .5);
    expect(h.active(), isTrue);
    await h.start();
    await tester.tap(find.text(strings.cancel));
    await tester.pump();
    expect(h.active(), isFalse);
    gate.complete();
    await tester.pumpAndSettle();
    await done;
    expect(h.urls, [a]);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('permission denial stops the queue', (tester) async {
    await h.mount(tester);
    h.handle = (_) async => throw PlatformException(code: 'photos_permission');
    final done = h.start();
    await tester.pumpAndSettle();
    await done;
    expect(h.urls, [a]);
    expect(message(strings.mediaPhotoPermission), findsOneWidget);
    expect(h.tracker.hasSavedSync(a), isFalse);
  });

  testWidgets('failure continues and retry saves only failed images',
      (tester) async {
    await h.mount(tester);
    h.handle = (url) async {
      if (url == a) throw const FormatException();
    };
    final done = h.start();
    await tester.pumpAndSettle();
    await done;
    expect(h.urls, [a, b]);
    expect(h.tracker.hasSavedSync(a), isFalse);
    expect(message(strings.mediaBatchSavedPartial(1, 2, 1)), findsOneWidget);
    h.handle = null;
    await tester.tap(find.byType(SnackBarAction));
    await tester.pumpAndSettle();
    expect(h.urls, [a, b, a]);
    expect(h.progress, [1, 2, 1]);
    expect(message(strings.mediaBatchSavedAll(1)), findsOneWidget);
  });

  testWidgets('ImageViewer batch save appears only for >= 2 unique images',
      (tester) async {
    debugNetworkImageHttpClientProvider = () => CoverImageClient();
    final hints =
        LivePhotoHintStore(read: () async => '3', write: (_) async {});
    var counter = 0;
    try {
      Future<void> openGallery(Widget viewer) async {
        await tester.pumpWidget(MaterialApp(
          key: ValueKey(++counter),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: viewer,
        ));
        await tester.pump();
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }

      await openGallery(ImageViewer(
        images: const [first, duplicate, second],
        initialIndex: 0,
        hintStore: hints,
      ));
      await tester.tap(find.byIcon(Icons.more_horiz));
      await tester.pumpAndSettle();
      expect(find.text(strings.mediaSaveAllOriginalsCount(2)), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await openGallery(ImageViewer.mixed(
        media: const [
          PostMediaImage(first),
          PostMediaVideo(PostVideo(title: 'clip')),
          PostMediaImage(second),
        ],
        initialIndex: 0,
        hintStore: hints,
      ));
      await tester.longPress(find.byType(InteractiveViewer).first);
      await tester.pumpAndSettle();
      expect(find.text(strings.mediaSaveAllOriginalsCount(2)), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await openGallery(ImageViewer(
        images: const [first, duplicate],
        initialIndex: 0,
        hintStore: hints,
      ));
      await tester.tap(find.byIcon(Icons.more_horiz));
      await tester.pumpAndSettle();
      expect(find.textContaining(strings.mediaSaveAllOriginals), findsNothing);
      expect(find.byIcon(Icons.collections_outlined), findsNothing);
    } finally {
      debugNetworkImageHttpClientProvider = null;
      await tester.pumpWidget(const SizedBox.shrink());
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    }
  });

  testWidgets('PostCard long-press batch save requires >= 2 unique images',
      (tester) async {
    debugNetworkImageHttpClientProvider = () => CoverImageClient();
    try {
      Future<void> openSheet(WeiboPost post, String body) async {
        await tester.pumpWidget(MaterialApp(
          key: ValueKey(post.id),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
              body: SingleChildScrollView(child: PostCard(post: post))),
        ));
        await tester.pump();
        await tester.longPress(find.text(body));
        await tester.pumpAndSettle();
      }

      await openSheet(
        const WeiboPost(
          id: '91',
          author: 'Author',
          text: 'Multi image post',
          images: [first],
          retweet: WeiboPost(
            id: '92',
            author: 'Orig',
            text: 'Quoted',
            images: [duplicate, second],
          ),
        ),
        'Multi image post',
      );
      expect(find.text(strings.mediaSaveAllOriginalsCount(2)), findsOneWidget);

      await openSheet(
        const WeiboPost(
          id: '93',
          author: 'Author',
          text: 'Single unique image',
          images: [first],
          retweet: WeiboPost(
            id: '94',
            author: 'Orig',
            text: 'Quoted dup',
            images: [duplicate],
          ),
        ),
        'Single unique image',
      );
      expect(find.text(strings.share), findsOneWidget);
      expect(find.byIcon(Icons.collections_outlined), findsNothing);
    } finally {
      debugNetworkImageHttpClientProvider = null;
      await tester.pumpWidget(const SizedBox.shrink());
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    }
  });
}
