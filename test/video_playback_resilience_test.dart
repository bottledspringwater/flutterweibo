import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/diagnostics/diagnostic_log.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/floating_video_overlay.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/feed/post_videos.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/feed/weibo_live_api.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _ResilientVideoPlatform extends VideoPlayerPlatform {
  final sources = <DataSource>[];
  final streams = <int, StreamController<VideoEvent>>{};
  final disposed = <int>[];
  final seeks = <int, List<Duration>>{};
  Duration reportedPosition = Duration.zero;
  bool Function(DataSource source, int attemptId)? shouldFail;

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    sources.add(options.dataSource);
    final id = sources.length;
    final stream = streams[id] = StreamController<VideoEvent>();
    if (shouldFail?.call(options.dataSource, id) == true) {
      stream.addError(
        PlatformException(
          code: 'VideoError',
          message: 'HTTP 403 token=super_secret_token',
        ),
      );
    } else {
      stream.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          size: const Size(1280, 720),
          duration: const Duration(seconds: 120),
        ),
      );
    }
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => streams[playerId]!.stream;

  @override
  Future<void> dispose(int playerId) async {
    disposed.add(playerId);
  }

  @override
  Future<void> play(int playerId) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    (seeks[playerId] ??= []).add(position);
  }

  @override
  Future<Duration> getPosition(int playerId) async => reportedPosition;

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Future<void> setPreventsDisplaySleepDuringVideoPlayback(
      int playerId, bool preventsDisplaySleepDuringVideoPlayback) async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

class _BadCacheStore extends ReadingStore {
  _BadCacheStore(this.cachedFile);

  final File cachedFile;
  final evicted = <String>[];
  bool _hasBadCache = true;

  @override
  Future<File?> cachedMedia(String uid, String url,
      {void Function(File)? onFound}) async {
    if (!_hasBadCache) return null;
    onFound?.call(cachedFile);
    return cachedFile;
  }

  @override
  Future<void> evictCachedMedia(String uid, String url) async {
    _hasBadCache = false;
    evicted.add(url);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _ResilientVideoPlatform platform;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    VideoPlaybackSettings.resetForTest(autoPlayVideo: true);
    FloatingVideoManager.instance.close();
    MediaSystemControl.isInPictureInPicture.value = false;
    final previous = VideoPlayerPlatform.instance;
    platform = _ResilientVideoPlatform();
    VideoPlayerPlatform.instance = platform;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MediaSystemControl.channel, (call) async {
      if (call.method == 'getScreenBrightness') return 0.5;
      if (call.method == 'getSystemVolume') return 0.5;
      return null;
    });
    addTearDown(() async {
      FloatingVideoManager.instance.close();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MediaSystemControl.channel, null);
      VideoPlayerPlatform.instance = previous;
      for (final stream in platform.streams.values) {
        await stream.close();
      }
    });
  });

  Widget wrapViewer(Widget child, {ReadingStore? store}) {
    final navKey = GlobalKey<NavigatorState>();
    return MaterialApp(
      navigatorKey: navKey,
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, inner) {
        final hosted = FloatingVideoHost(navigatorKey: navKey, child: inner!);
        return store == null ? hosted : ReadingScope(store: store, child: hosted);
      },
      home: child,
    );
  }

  test(
      '1. multi-candidate extraction prioritizes H.264 over HEVC, upgrades HTTP, merges fallbacks, and round-trips snapshots',
      () {
    final videos = parsePostVideos({
      'page_info': {
        'type': 'video',
        'object_id': '1034:5001',
        'page_url': 'https://video.weibo.com/show?fid=1034:5001',
        'media_info': {
          'mp4_hd_url': 'http://f.video.weibocdn.com/hd.mp4?ssig=1',
          'stream_url': 'http://cdn.other-host.cn/sd.mp4?ssig=2',
          'urls': {
            'mp4_720p_mp4': 'http://f.video.weibocdn.com/720.mp4',
            'mp4_ld_mp4': 'https://f.video.weibocdn.com/ld.mp4',
          },
          'playback_list': [
            {
              'play_info': {
                'url': 'http://f.video.weibocdn.com/hevc.mp4',
                'mime': 'video/mp4',
                'video_codecs': 'hev1.1.6.L93.B0',
                'label': 'mp4_1080p_hevc',
              },
            },
            {
              'play_info': {
                'url': 'https://f.video.weibocdn.com/avc.mp4',
                'mime': 'video/mp4',
                'video_codecs': 'avc1.640028',
                'label': 'mp4_1080p',
              },
            },
            {
              'play_info': {
                'url': 'https://f.video.weibocdn.com/live.flv',
                'mime': 'video/x-flv',
                'video_codecs': 'avc1',
              },
            },
            {
              'play_info': {
                'url': 'https://weibo.com/tv/show/1034:5001',
                'mime': 'text/html',
              },
            },
          ],
        },
      },
    });

    expect(videos, hasLength(1));
    final video = videos.single;
    expect(video.streamUrl, 'https://f.video.weibocdn.com/hd.mp4?ssig=1');
    expect(video.effectiveStreamCandidates, [
      'https://f.video.weibocdn.com/hd.mp4?ssig=1',
      'https://cdn.other-host.cn/sd.mp4?ssig=2',
      'https://f.video.weibocdn.com/720.mp4',
      'https://f.video.weibocdn.com/ld.mp4',
      'https://f.video.weibocdn.com/avc.mp4',
      'https://f.video.weibocdn.com/hevc.mp4',
    ]);
    expect(
      video.effectiveStreamCandidates.indexOf('https://f.video.weibocdn.com/avc.mp4'),
      lessThan(
        video.effectiveStreamCandidates.indexOf('https://f.video.weibocdn.com/hevc.mp4'),
      ),
    );

    final merged = const PostVideo(
      title: '微博视频',
      streamUrl: 'https://f.video.weibocdn.com/fresh.mp4',
      objectId: '1034:5001',
    ).withFallback(video);
    expect(merged.effectiveStreamCandidates.first,
        'https://f.video.weibocdn.com/fresh.mp4');
    expect(merged.effectiveStreamCandidates,
        containsAll(video.effectiveStreamCandidates));

    final restored = postFromSnapshot(
      postToSnapshot(
        WeiboPost(
          id: '42',
          author: '作者',
          text: '正文',
          mediaItems: [PostMediaVideo(video)],
        ),
      ),
    );
    expect(restored.videos.single.effectiveStreamCandidates,
        video.effectiveStreamCandidates);
  });

  test('2. isVideoStreamUrlExpired evaluates Expires boundary accurately', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000, isUtc: true);
    expect(
      isVideoStreamUrlExpired(
        'https://f.video.weibocdn.com/a.mp4?Expires=1699999999',
        now: now,
      ),
      isTrue,
    );
    expect(
      isVideoStreamUrlExpired(
        'https://f.video.weibocdn.com/a.mp4?expires=1700000030',
        now: now,
      ),
      isTrue,
      reason: 'Within 30s safety margin counts as expired',
    );
    expect(
      isVideoStreamUrlExpired(
        'https://f.video.weibocdn.com/a.mp4?Expires=1700000031',
        now: now,
      ),
      isFalse,
    );
    expect(
      isVideoStreamUrlExpired(
        'https://f.video.weibocdn.com/a.mp4?ssig=abc',
        now: now,
      ),
      isFalse,
    );
    expect(
      isVideoStreamUrlExpired(
        'https://f.video.weibocdn.com/a.mp4?Expires=invalid',
        now: now,
      ),
      isFalse,
    );
  });

  test('3. WeiboLiveApi collects multi-candidate HLS and excludes FLV on iOS',
      () async {
    final payload = {
      'data': {
        'status': 1,
        'title': '多线路直播',
        'live_origin_hls_url': 'http://pl.live.weibo.com/origin.m3u8',
        'live_hls_url': 'https://pl.live.weibo.com/cdn.m3u8',
        'stream_info': {
          'pull': {
            'live_hls_url': 'https://pl.live.weibo.com/pull.m3u8',
            'live_flv_url': 'https://pl.live.weibo.com/pull.flv',
          },
        },
        'live_flv_url': 'https://pl.live.weibo.com/main.flv',
      },
    };
    final iosApi = WeiboLiveApi(
      getDesktopJson: (_) async => payload,
      allowFlv: false,
    );
    final iosRoom = await iosApi.fetchRoom('1022:111111');
    expect(iosRoom.streamCandidates, [
      'https://pl.live.weibo.com/origin.m3u8',
      'https://pl.live.weibo.com/cdn.m3u8',
      'https://pl.live.weibo.com/pull.m3u8',
    ]);
    expect(iosRoom.toPostVideo().effectiveStreamCandidates,
        iosRoom.streamCandidates);

    final androidApi = WeiboLiveApi(
      getDesktopJson: (_) async => payload,
      allowFlv: true,
    );
    final androidRoom = await androidApi.fetchRoom('1022:111111');
    expect(androidRoom.streamCandidates, contains('https://pl.live.weibo.com/main.flv'));
  });

  testWidgets(
      '4. VideoViewer sends Referer, User-Agent, Accept-Language, and HLS formatHint',
      (tester) async {
    await tester.pumpWidget(
      wrapViewer(
        const VideoViewer(
          video: PostVideo(
            title: '直播间',
            streamUrl: 'https://pl.live.weibo.com/stream.m3u8?auth=1',
            isLive: true,
            liveId: '1022:222222',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(platform.sources, hasLength(1));
    final source = platform.sources.single;
    expect(source.formatHint, VideoFormat.hls);
    expect(source.httpHeaders['Referer'], 'https://weibo.com/');
    expect(source.httpHeaders['User-Agent'], WeiboSite.desktopUserAgent);
    expect(source.httpHeaders['Accept-Language'], WeiboSite.acceptLanguage);
  });

  testWidgets(
      '5. VideoViewer init candidate fallback switches to second candidate and disposes failed controller',
      (tester) async {
    const first = 'https://f.video.weibocdn.com/fail1.mp4';
    const second = 'https://f.video.weibocdn.com/ok2.mp4';
    platform.shouldFail = (src, _) => src.uri == first;

    await tester.pumpWidget(
      wrapViewer(
        const VideoViewer(
          video: PostVideo(
            title: '多线路视频',
            streamUrl: first,
            streamCandidates: [first, second],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pumpAndSettle();

    expect(platform.sources.map((s) => s.uri), [first, second]);
    expect(platform.disposed, contains(1));
    expect(find.byType(VideoPlayer), findsOneWidget);
  });

  testWidgets(
      '6. VideoViewer proactively refreshes expired signed URL before initializing player',
      (tester) async {
    const expired =
        'https://f.video.weibocdn.com/old.mp4?Expires=100&ssig=expired_sig';
    const refreshed =
        'https://f.video.weibocdn.com/fresh.mp4?Expires=4102444800&ssig=new_sig';
    var refreshCalls = 0;

    await tester.pumpWidget(
      wrapViewer(
        VideoViewer(
          video: const PostVideo(
            title: '过期签名视频',
            streamUrl: expired,
            objectId: '1034:777',
          ),
          refresh: () async {
            refreshCalls++;
            return const PostVideo(
              title: '过期签名视频',
              streamUrl: refreshed,
              objectId: '1034:777',
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(refreshCalls, 1);
    expect(platform.sources.map((s) => s.uri), [refreshed]);
    expect(find.byType(VideoPlayer), findsOneWidget);
  });

  testWidgets(
      '7. VideoViewer auto-recovers mid-playback runtime error, seeks VOD position, and reconnects live without seek',
      (tester) async {
    const vod1 = 'https://f.video.weibocdn.com/vod1.mp4';
    const vod2 = 'https://f.video.weibocdn.com/vod2.mp4';
    platform.reportedPosition = const Duration(seconds: 42);

    await tester.pumpWidget(
      wrapViewer(
        const VideoViewer(
          video: PostVideo(
            title: '断点续播视频',
            streamUrl: vod1,
            streamCandidates: [vod1, vod2],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));

    platform.streams[1]!.addError(
      PlatformException(code: 'VideoError', message: 'HTTP 403 mid-stream'),
    );
    await tester.pumpAndSettle();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pumpAndSettle();

    expect(platform.sources.map((s) => s.uri), [vod1, vod2]);
    expect(platform.seeks[2], contains(const Duration(seconds: 42)));

    // Live stream runtime recovery refreshes and does NOT seek.
    const live1 = 'https://pl.live.weibo.com/old.m3u8';
    const live2 = 'https://pl.live.weibo.com/new.m3u8';
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    platform.sources.clear();
    platform.seeks.clear();

    await tester.pumpWidget(
      wrapViewer(
        VideoViewer(
          video: const PostVideo(
            title: '直播间重连',
            streamUrl: live1,
            isLive: true,
            liveId: '1022:888',
          ),
          refresh: () async => const PostVideo(
            title: '直播间重连',
            streamUrl: live2,
            isLive: true,
            liveId: '1022:888',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    platform.streams[1]!.addError(
      PlatformException(code: 'VideoError', message: 'Connection lost'),
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(platform.sources.map((s) => s.uri), [live1, live2]);
    expect(platform.seeks[2], isNull);
  });

  test('8a. ReadingStore.evictCachedMedia removes cached .mp4 files', () async {
    final dir = await Directory.systemTemp.createTemp('video-evict-test-');
    final store = ReadingStore(directory: () async => dir)..owner.value = '1';
    await store.initializeStorage();
    addTearDown(() async {
      store.dispose();
      await dir.delete(recursive: true);
    });

    const url = 'https://f.video.weibocdn.com/corrupt.mp4';
    final cache = MediaCache(
      store,
      fetch: (_) async => MediaResponse(
        bytes: Stream.value([1, 2, 3, 4]),
        contentType: 'video/mp4',
        length: 4,
      ),
    );
    final file = await cache.obtain('1', url, video: true);
    expect(file, isNotNull);
    expect(file!.path, endsWith('.mp4'));
    expect(await file.exists(), isTrue);

    await store.evictCachedMedia('1', url);
    expect(await file.exists(), isFalse);
    expect(await store.cachedMedia('1', url), isNull);
  });

  testWidgets(
      '8b. VideoViewer evicts corrupt local cache and falls back to network stream',
      (tester) async {
    const netUrl = 'https://f.video.weibocdn.com/good_network.mp4';
    final store = _BadCacheStore(File('/tmp/fake_corrupt.mp4'))
      ..owner.value = '1';
    addTearDown(store.dispose);
    platform.shouldFail = (src, _) => src.sourceType == DataSourceType.file;

    await tester.pumpWidget(
      wrapViewer(
        const VideoViewer(
          video: PostVideo(title: '缓存回退', streamUrl: netUrl),
        ),
        store: store,
      ),
    );
    await tester.pumpAndSettle();

    expect(platform.sources, hasLength(2));
    expect(platform.sources.first.sourceType, DataSourceType.file);
    expect(platform.sources.last.sourceType, DataSourceType.network);
    expect(platform.sources.last.uri, netUrl);
    expect(store.evicted, [netUrl]);
    expect(find.byType(VideoPlayer), findsOneWidget);
  });

  test(
      '9. refreshPostVideo checks retweet videos and falls back to desktop API when mobile lacks stream',
      () async {
    final requested = <Uri>[];
    final result = await refreshPostVideo(
      (uri) async {
        requested.add(uri);
        if (uri.host == 'm.weibo.cn' && uri.path == '/statuses/show') {
          return {
            'ok': 1,
            'data': {
              'idstr': '9001',
              'text': '转发正文',
              'retweeted_status': {
                'idstr': '9000',
                'text': '原博视频',
                'page_info': {
                  'type': 'video',
                  'object_id': '1034:9000',
                },
              },
            },
          };
        }
        return {
          'ok': 1,
          'idstr': '9001',
          'text': '转发正文',
          'retweeted_status': {
            'idstr': '9000',
            'text': '原博视频',
            'page_info': {
              'type': 'video',
              'object_id': '1034:9000',
              'media_info': {
                'stream_url_hd': 'https://f.video.weibocdn.com/desktop_hd.mp4',
              },
            },
          },
        };
      },
      '9001',
      const PostVideo(
        title: '原博视频',
        objectId: '1034:9000',
        pageUrl: 'https://video.weibo.com/show?fid=1034:9000',
      ),
    );

    expect(
      requested.map((u) => '${u.host}${u.path}'),
      ['m.weibo.cn/statuses/show', 'weibo.com/ajax/statuses/show'],
    );
    expect(result?.streamUrl, 'https://f.video.weibocdn.com/desktop_hd.mp4');
  });

  testWidgets(
      '10. FloatingVideoManager auto-recovers runtime controller error and swaps session controller',
      (tester) async {
    const url1 = 'https://f.video.weibocdn.com/mini1.mp4';
    const url2 = 'https://f.video.weibocdn.com/mini2.mp4';
    platform.reportedPosition = const Duration(seconds: 15);

    final initial = VideoPlayerController.networkUrl(Uri.parse(url1));
    await initial.initialize();
    await initial.play();
    await tester.pump(const Duration(milliseconds: 200));

    FloatingVideoManager.instance.minimize(
      FloatingVideoSession(
        video: const PostVideo(
          title: '小窗恢复',
          streamUrl: url1,
          streamCandidates: [url1, url2],
        ),
        controller: initial,
      ),
    );

    platform.streams[1]!.addError(
      PlatformException(code: 'VideoError', message: 'HTTP 502 bad gateway'),
    );
    await tester.pumpAndSettle();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pumpAndSettle();

    final session = FloatingVideoManager.instance.session;
    expect(session, isNotNull);
    expect(session!.controller, isNot(same(initial)));
    expect(platform.sources.map((s) => s.uri), [url1, url2]);
    expect(platform.seeks[2], contains(const Duration(seconds: 15)));
    expect(platform.disposed, contains(1));

    FloatingVideoManager.instance.close();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
    expect(platform.disposed, contains(2));
  });

  testWidgets(
      '11. DiagnosticLog records sanitized videoPlayback events without leaking tokens or raw error text',
      (tester) async {
    final before = DiagnosticLog.app.snapshot().length;
    const secretUrl =
        'https://f.video.weibocdn.com/1234567890/clip.mp4?Expires=100&ssig=SUPER_SECRET_SIG';
    platform.shouldFail = (_, __) => true;

    await tester.pumpWidget(
      wrapViewer(
        const VideoViewer(
          video: PostVideo(title: '诊断脱敏', streamUrl: secretUrl),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final added = DiagnosticLog.app.snapshot().sublist(before);
    final videoEvents = added
        .where((e) => e['event'] == DiagnosticEvent.videoPlayback.name)
        .toList();
    expect(videoEvents, isNotEmpty);
    final encoded = jsonEncode(videoEvents);
    expect(encoded, contains('"target":"video"'));
    expect(encoded, contains('"path":"/:id/clip.mp4"'));
    expect(encoded, contains('"http":403'));
    expect(encoded, isNot(contains('SUPER_SECRET_SIG')));
    expect(encoded, isNot(contains('1234567890')));
    expect(encoded, isNot(contains('f.video.weibocdn.com')));
    expect(encoded, isNot(contains('super_secret_token')));
  });
}
