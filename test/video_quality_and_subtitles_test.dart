import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/models/post_video_model.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/feed/video/video_controls_overlay.dart';
import 'package:flutterweibo/feed/video/video_quality_and_subtitles.dart';
import 'package:flutterweibo/settings/app_preferences_store.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

import 'video_viewer_test.dart' show TestVideoPlatform;

const _root = 'https://example.org/';
const _srt = '\uFEFF2\r\n00:00:04,000 --> 00:00:05,000\r\nLater\r\n\r\n'
    '00:01.2 --> 00:03.00\n{\\an8}<i>Hello</i>\nworld\n\n'
    '00:02,000 --> 00:01,000\nInvalid\n\n00:06,000 --> 00:07,000\n<b></b>';

PostVideo _video({bool cc = true, bool translated = false}) {
  Map<String, dynamic> entry(String name, String label, {String? tier}) => {
        'meta': {'quality_label': tier},
        'play_info': {
          'url': '$_root$name',
          'label': label,
          'mime': tier == null ? 'text/plain' : 'video/mp4'
        }
      };
  return parsePageVideo({
    'media_info': {
      'playback_list': [
        entry('high265.mp4', 'hevc', tier: '1080p'),
        entry('low.mp4', 'avc', tier: '720P'),
        entry('high.mp4', 'avc', tier: '1080p'),
        if (translated) entry('en.srt', 'zh_media_subtitle_en'),
        if (cc) entry('manual.srt', 'zh_media_subtitle_manual'),
      ]
    }
  });
}

void main() {
  setUp(() => VideoPlaybackSettings.resetForTest());

  test('tiers prefer AVC and keep subtitles out of streams', () {
    final video = _video(translated: true);
    expect(video.qualities.map((q) => q.id), ['1080p', '720p']);
    final high = video.qualities.first;
    expect(high.urls, ['${_root}high.mp4', '${_root}high265.mp4']);
    expect(PostVideoQualityOption.fromSnapshot(high.toSnapshot())!.urls,
        high.urls);
    expect(video.effectiveStreamCandidates, hasLength(3));
    expect(video.subtitles.first.label, 'zh_media_subtitle_manual');
    final en = video.subtitles.last;
    expect(en.isTranslated, isTrue);
    expect(
        PostVideoSubtitleTrack.fromSnapshot(en.toSnapshot())!
            .sourceLanguageCode,
        'en');
  });
  test('merge preserves tracks and deduplicates fallback tiers', () {
    final low = parsePageVideo({
      'media_info': {
        'mp4_sd_url': '${_root}sd.mp4',
        'mp4_hd_url': '${_root}sd.mp4'
      }
    });
    final merged =
        _video().withFallback(low).withFallback(_video(translated: true));
    expect(merged.qualities.map((q) => q.id), ['1080p', '720p', '480p']);
    expect(merged.qualities.first.urls, hasLength(2));
    expect(merged.subtitles, hasLength(2));
  });
  test('postToSnapshot and postFromSnapshot preserve video tracks and subtitles',
      () {
    final originalVideo = _video(translated: true);
    final original = WeiboPost(
      id: '42',
      author: 'Author',
      text: 'Video post',
      mediaItems: [PostMediaVideo(originalVideo)],
    );
    final restored = postFromSnapshot(postToSnapshot(original));
    final restoredVideo =
        restored.mediaItems.whereType<PostMediaVideo>().single.video;
    expect(
      restoredVideo.qualities
          .map((q) => (q.id, q.label, q.urls.join('|')))
          .toList(),
      originalVideo.qualities
          .map((q) => (q.id, q.label, q.urls.join('|')))
          .toList(),
    );
    expect(restoredVideo.qualities.first.urls,
        originalVideo.qualities.first.urls);
    expect(
      restoredVideo.subtitles
          .map((s) => (s.url, s.label, s.isTranslated, s.sourceLanguageCode))
          .toList(),
      originalVideo.subtitles
          .map((s) => (s.url, s.label, s.isTranslated, s.sourceLanguageCode))
          .toList(),
    );
  });
  test('SRT normalizes markup and uses half-open cue intervals', () {
    final cues = SrtSubtitleCue.parse(_srt);
    expect(cues, hasLength(2));
    String? at(int ms) =>
        SrtSubtitleCue.activeTextAt(cues, Duration(milliseconds: ms));
    expect(at(1199), isNull);
    expect(at(1200), 'Hello\nworld');
    expect(at(3000), isNull);
    expect(at(4000), 'Later');
    expect(at(5000), isNull);
  });

  const cc = ValueKey("video-subtitle-button");
  Future<TestVideoPlatform> open(WidgetTester tester, PostVideo video) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    final platform = TestVideoPlatform();
    VideoPlayerPlatform.instance = platform;

    await tester.pumpWidget(MaterialApp(
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaVideoPlayback(video: video)));
    await tester.pumpAndSettle();
    return platform;
  }

  final fetched = <String>[];
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    AppPreferencesStore.instance.resetForTest();
    VideoPlaybackSettings.resetForTest(autoPlayVideo: false);
    fetched.clear();
    VideoQualityAndSubtitles.initialSubtitleFetcherForTest = (uri) async {
      fetched.add(uri.path);
      return _srt;
    };
  });
  tearDown(() {
    VideoQualityAndSubtitles.initialSubtitleFetcherForTest = null;
    VideoPlaybackSettings.resetForTest();
    AppPreferencesStore.instance.resetForTest();
  });

  playbackOf(WidgetTester tester) => tester
      .widget<VideoControlsOverlay>(find.byType(VideoControlsOverlay))
      .playback;

  testWidgets('translated selection survives missing tracks and new players',
      (tester) async {
    await open(tester, _video(translated: true));
    final strings = AppLocalizations.of(tester.element(find.byKey(cc)))!;
    final language = subtitleLanguageName(strings, 'en')!;
    await tester.tap(find.byKey(cc));
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.videoSubtitlesTranslatedLang(language)));
    await tester.pumpAndSettle();
    expect(
        VideoPlaybackSettings.subtitleMode.value, VideoSubtitleMode.translated);
    await open(tester, _video(cc: false));
    expect(playbackOf(tester).subtitleMode, VideoSubtitleMode.off);
    await open(tester, _video());
    expect(playbackOf(tester).subtitleMode, VideoSubtitleMode.primary);
    expect(
        VideoPlaybackSettings.subtitleMode.value, VideoSubtitleMode.translated);
    await open(tester, _video(translated: true));
    expect(playbackOf(tester).subtitleMode, VideoSubtitleMode.translated);
    expect(playbackOf(tester).activeSubtitleText(const Duration(seconds: 4)),
        'Later');
    expect(fetched, ['/en.srt', '/manual.srt', '/en.srt']);
  });

  testWidgets('turning off CC stops automatic loading on the next video',
      (tester) async {
    VideoPlaybackSettings.resetForTest(
        autoPlayVideo: false, subtitleMode: VideoSubtitleMode.primary);
    await open(tester, _video());
    expect(playbackOf(tester).subtitleMode, VideoSubtitleMode.primary);
    await tester.tap(find.byKey(cc));
    await tester.pumpAndSettle();
    expect(VideoPlaybackSettings.subtitleMode.value, VideoSubtitleMode.off);
    await open(tester, _video(translated: true));
    expect(playbackOf(tester).subtitleMode, VideoSubtitleMode.off);
    expect(fetched, ['/manual.srt']);
  });

  testWidgets('refresh activates remembered subtitles when tracks arrive',
      (tester) async {
    VideoPlaybackSettings.resetForTest(
        autoPlayVideo: false, subtitleMode: VideoSubtitleMode.translated);
    await open(tester, _video(cc: false));
    final playback = playbackOf(tester);
    expect(fetched, isEmpty);
    playback.applyRefreshedVideo(_video(translated: true));
    await tester.pumpAndSettle();
    expect(playback.subtitleMode, VideoSubtitleMode.translated);
    expect(playback.activeSubtitleText(const Duration(seconds: 4)), 'Later');
    expect(fetched, ['/en.srt']);
  });

  testWidgets('CC absent without tracks', (tester) async {
    await open(tester, _video(cc: false));
    expect(find.byType(VideoControlsOverlay), findsOneWidget);
    expect(find.byKey(const ValueKey('video-quality-button')), findsOneWidget);
    expect(find.byKey(cc), findsNothing);
  });
  testWidgets(
      'CC follows position and quality switches preserve paused position',
      (tester) async {
    final platform = await open(tester, _video());
    final playback = tester
        .widget<VideoControlsOverlay>(find.byType(VideoControlsOverlay))
        .playback;
    var requests = 0;
    playback.subtitleFetcherOverride = (uri) async {
      expect(uri.toString(), '${_root}manual.srt');
      requests++;
      return _srt;
    };
    expect(find.byKey(cc), findsOneWidget);
    await tester.tap(find.byKey(cc));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(find.text('Later'), findsNothing);
    const position = Duration(seconds: 4);
    await playback.playerController!.seekTo(position);
    await tester.pump();
    expect(find.text('Later'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('video-quality-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1080P'));
    await tester.pumpAndSettle();
    expect(platform.sources.last.uri, '${_root}high.mp4');
    expect(playback.playerController!.value.position, position);
    expect(playback.playerController!.value.isPlaying, isFalse);
    expect(find.text('Later'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
