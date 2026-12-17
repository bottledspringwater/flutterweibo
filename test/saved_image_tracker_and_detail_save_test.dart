import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/media_save_button.dart';
import 'package:flutterweibo/feed/media_saver.dart';
import 'package:flutterweibo/feed/saved_image_tracker.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/ui/app_ui.dart';

const a = 'https://wx1.sinaimg.cn/orj360/a.jpg';
const large = 'https://wx1.sinaimg.cn/large/a.jpg';
const alias = 'https://wx4.sinaimg.cn/mw2000/a.png?x=1';
const b = 'https://wx2.sinaimg.cn/original/b.jpg';
PostImage pic(String url) => PostImage(thumbnailUrl: url, fullUrl: url);
WeiboPost post(List<PostImage> images, {WeiboPost? quote, String text = ''}) =>
    WeiboPost(
        id: quote == null ? '123' : '456',
        author: 'Author',
        text: text,
        images: images,
        retweet: quote);

class _Saver extends MediaSaver {
  final calls = <String>[];
  Future<void> Function(String)? run;
  bool Function()? active;
  final options = <(bool, String?)>[];
  String? motion;
  @override
  Future<MediaSaveResult> save(String url,
      {bool video = false, String? livePhotoVideoUrl}) async {
    calls.add(url);
    options.add((video, livePhotoVideoUrl));
    motion = livePhotoVideoUrl;
    await run?.call(url);
    if (active?.call() == false) throw const MediaCacheCancelled();
    return MediaSaveResult.standard;
  }
}

Future<void> menu(WidgetTester tester, WeiboPost initial, _Saver saver) async {
  await tester.pumpWidget(MaterialApp(
      home: PostDetailPage(
          initial: initial,
          api: PostDetailApi(
              getJson: (_) async => throw const HttpException('offline')),
          mediaSaverFactory: ({isActive}) => saver..active = isActive)));
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.more_vert).first);
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  final tracker = SavedImageTracker.instance;
  late _Saver saver;
  setUp(() {
    tracker.resetForTest();
    saver = _Saver();
  });
  tearDown(tracker.resetForTest);
  test('canonical keys, ordered originals and fallback candidates', () {
    for (final url in [
      a,
      large,
      alias,
      'https://wx3.sinaimg.com/original/a.gif#x'
    ]) {
      expect(canonicalImageKey(url), 'sinaimg:a');
    }
    expect(canonicalImageKey('https://wx3.sinaimg.cn/get?id=1#x'),
        'sinaimg:/get?id=1');
    expect(canonicalImageKey('https://EXAMPLE.org/i?a=1#x'),
        'url:example.org/i?a=1');
    expect(originalImageCandidates(pic(a)), [large]);
    expect(
        originalImageCandidates(
            const PostImage(thumbnailUrl: b, fullUrl: a, viewerUrl: alias)),
        [large, a, alias]);
    for (final url in [alias, b, 'https://wx1.sinaimg.cn/largest/a.jpg']) {
      expect(resolveOriginalImageUrl(pic(url)), url);
    }
    expect(
        collectPostOriginalImages(
                post([pic(a)], quote: post([pic(alias), pic(b)])))
            .map(resolveOriginalImageUrl),
        [large, b]);
  });
  test('synchronous updates, serialized persistence and LRU eviction',
      () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    tracker.configureForTest(directory: () async => dir);
    await tracker.preload();
    String url(int n) => 'https://example.org/$n';
    final first = tracker.recordAllSaved(List.generate(5000, url));
    expect(tracker.hasSavedSync(url(0)), isTrue);
    await Future.wait(
        [first, tracker.recordSaved(url(0)), tracker.recordSaved(a)]);
    tracker.configureForTest(directory: () async => dir);
    await tracker.preload();
    expect(tracker.hasSavedSync(alias), isTrue);
    expect(tracker.hasSavedSync(url(0)), isTrue);
    expect(tracker.hasSavedSync(url(1)), isFalse);
    expect(await dir.list().length, 1);
  });
  testWidgets(
      'single save prompts across variants, cancel skips and confirm repeats',
      (tester) async {
    Future<void> mount(String url) => tester.pumpWidget(MaterialApp(
        home: Scaffold(body: MediaSaveButton(url: url, saverForTest: saver))));
    await mount(large);
    await tester.tap(find.byIcon(Icons.save_outlined));
    await tester.pumpAndSettle();
    expect(saver.calls, [large]);
    await mount(alias);
    await tester.tap(find.byIcon(Icons.save_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(AppDialog), findsOneWidget);
    await tap(tester, 'Cancel');
    expect(saver.calls, [large]);
    await tester.tap(find.byIcon(Icons.save_outlined));
    await tester.pumpAndSettle();
    await tap(tester, 'Save again');
    expect(saver.calls, [large, alias]);
  });
  testWidgets('text menu omits image action', (tester) async {
    await menu(tester, post([], text: 'Text'), saver);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byIcon(Icons.download_outlined), findsNothing);
  });
  testWidgets('image-only menu includes quoted images, progress and completion',
      (tester) async {
    final gate = Completer<void>();
    saver.run = (url) async {
      if (url == b) await gate.future;
    };
    await menu(
        tester, post([pic(a)], quote: post([pic(alias), pic(b)])), saver);
    await tap(tester, 'Save all original images (2)');
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsWidgets);
    expect(saver.calls, [large, b]);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AppDialog), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(tracker.hasSavedSync(b), isTrue);
  });
  for (final all in [false, true]) {
    testWidgets('partial duplicates save all = $all', (tester) async {
      await tracker.recordSaved(alias);
      await menu(tester, post([pic(a), pic(b)]), saver);
      await tap(tester, 'Save all original images (2)');
      await tap(tester, all ? 'Save all again (2)' : 'Save unsaved image (1)');
      expect(saver.calls, all ? [large, b] : [b]);
    });
    testWidgets('all saved confirmation, plural = $all', (tester) async {
      await tracker.recordAllSaved([alias, b]);
      await menu(tester, post([pic(a), if (all) pic(b)]), saver);
      await tap(
          tester, all ? 'Save all original images (2)' : 'Save original image');
      expect(find.byType(AppDialog), findsOneWidget);
      await tap(tester, all ? 'Save again' : 'Cancel');
      expect(saver.calls, all ? [large, b] : isEmpty);
    });
  }
  testWidgets('cancel preserves only completed items', (tester) async {
    final gate = Completer<void>();
    saver.run = (url) async {
      if (url == b) await gate.future;
    };
    await menu(tester, post([pic(a), pic(b)]), saver);
    await tap(tester, 'Save all original images (2)');
    await tap(tester, 'Cancel');
    gate.complete();
    await tester.pumpAndSettle();
    expect(tracker.hasSavedSync(alias), isTrue);
    expect(tracker.hasSavedSync(b), isFalse);
    expect(find.byType(AppDialog), findsNothing);
  });
  testWidgets('permission denial stops immediately', (tester) async {
    saver.run = (_) async => throw PlatformException(code: 'photos_permission');
    await menu(tester, post([pic(a), pic(b)]), saver);
    await tap(tester, 'Save all original images (2)');
    expect(saver.calls, [large]);
    expect(tracker.hasSavedSync(a), isFalse);
    expect(find.byType(SnackBarAction), findsNothing);
  });
  testWidgets('retry only failed items, HTTP fallback retains Live Photo',
      (tester) async {
    const live = PostImage(
        thumbnailUrl: b,
        fullUrl: a,
        mediaType: 'livephoto',
        liveVideoUrl: 'https://example.org/a.mov');
    saver.run = (url) async {
      if (url != b) throw const HttpException('404');
    };
    await menu(tester, post([pic(b), live]), saver);
    await tap(tester, 'Save all original images (2)');
    expect(saver.calls, [b, large, a]);
    expect(tracker.hasSavedSync(a), isFalse);
    saver.run = null;
    await tester.tap(find.byType(SnackBarAction));
    await tester.pumpAndSettle();
    expect(saver.calls, [b, large, a, large]);
    expect(saver.motion, live.liveVideoUrl);
    expect(tracker.hasSavedSync(alias), isTrue);
  });

  const stream = 'https://f.video.weibocdn.com/clip.mp4';
  const backup = 'https://f.video.weibocdn.com/backup.mp4';
  const motion = 'https://f.video.weibocdn.com/motion.mov';
  const clip = PostVideo(
      title: 'Clip',
      objectId: '1034:42',
      streamUrl: stream,
      streamCandidates: [backup]);
  const live = PostImage(
      thumbnailUrl: b,
      fullUrl: b,
      mediaType: 'livephoto',
      liveVideoUrl: motion);
  final mixed = WeiboPost(id: '123', author: 'A', text: '', mediaItems: [
    PostMediaImage(pic(a)),
    const PostMediaImage(live),
    const PostMediaVideo(clip)
  ]);
  test('mixed order, quoted duplicates, live rooms and stable video keys', () {
    final parsed = WeiboPost.fromJson({
      'idstr': '123',
      'mix_media_info': {
        'items': [
          {
            'type': 'pic',
            'data': {
              'pic_id': 'a',
              'large': {'url': large}
            }
          },
          {
            'type': 'video',
            'data': {
              'type': 'video',
              'object_id': '1034:42',
              'media_info': {'stream_url': stream}
            }
          },
          {
            'type': 'pic',
            'data': {
              'pic_id': 'b',
              'type': 'livephoto',
              'video': motion,
              'large': {'url': b}
            }
          },
        ]
      },
    });
    final items = collectPostSaveableMedia(WeiboPost(
        id: '456',
        author: 'A',
        text: '',
        mediaItems: parsed.mediaItems,
        retweet: WeiboPost(id: '123', author: 'B', text: '', images: [
          pic(alias),
          pic('https://example.org/c.jpg')
        ], videos: const [
          clip,
          PostVideo(title: 'Room', isLive: true, streamUrl: backup)
        ])));
    expect(items.map((m) => m.trackingUrl), [
      large,
      'https://video.weibo.com/object/1034:42',
      b,
      'https://example.org/c.jpg'
    ]);
    expect((items[2] as SaveableMediaImage).image.isLivePhoto, isTrue);
    expect(
        resolveVideoTrackUrl(
            const PostVideo(title: '', streamUrl: '$stream?token=1#x')),
        stream);
  });
  testWidgets(
      'mixed saves preserve options, retry failures and confirm duplicates',
      (tester) async {
    saver.run = (url) async {
      if (url != large) throw const HttpException('offline');
    };
    await menu(tester, mixed, saver);
    await tap(tester, 'Save all media (3)');
    expect(saver.calls, [large, b, stream, backup]);
    expect(saver.options,
        [(false, null), (false, motion), (true, null), (true, null)]);
    expect(tracker.hasSavedSync(b), isFalse);
    expect(tracker.hasSavedSync(resolveVideoTrackUrl(clip)), isFalse);
    saver.run = (url) async {
      if (url == stream) throw const HttpException('expired');
    };
    await tester.tap(find.byType(SnackBarAction));
    await tester.pumpAndSettle();
    expect(saver.calls.skip(4), [b, stream, backup]);
    for (final item in collectPostSaveableMedia(mixed)) {
      expect(tracker.hasSavedSync(item.trackingUrl), isTrue);
    }
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tap(tester, 'Save all media (3)');
    expect(find.text('All media already saved'), findsOneWidget);
    expect(saver.calls, hasLength(7));
  });
  for (final count in [1, 2]) {
    testWidgets('empty text with $count videos enables save menu',
        (tester) async {
      await menu(
          tester,
          WeiboPost(id: '123', author: 'A', text: '', videos: [
            clip,
            if (count == 2) const PostVideo(title: 'Other', streamUrl: backup)
          ]),
          saver);
      expect(find.text(count == 1 ? 'Save video' : 'Save all videos (2)'),
          findsOneWidget);
    });
  }
}
