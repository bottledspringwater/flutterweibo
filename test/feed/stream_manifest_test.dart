import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/stream_manifest.dart';

void main() {
  final root = Uri.parse('https://f.video.weibocdn.com/v/master.m3u8');
  StreamManifestResolver resolver(Map<String, String> fixtures,
          {StreamManifestLimits limits = const StreamManifestLimits()}) =>
      StreamManifestResolver(
        fetchManifest: (uri) async =>
            fixtures[uri.path] ?? (throw StateError('Missing fixture $uri')),
        validateUri: (uri) {
          if (!uri.host.endsWith('.weibocdn.com'))
            throw const FormatException('Untrusted');
        },
        limits: limits,
      );
  test('unknown HLS audio remains optional while declared audio is required',
      () async {
    const media = '#EXTM3U\n#EXTINF:2,\na.ts\n#EXT-X-ENDLIST';
    final unknown = await resolver({'/v/master.m3u8': media}).resolve(root);
    expect(unknown.expectsAudio, isFalse);
    final known = await resolver({
      '/v/master.m3u8':
          '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=100,CODECS="avc1.64001e,mp4a.40.2"\na.m3u8',
      '/v/a.m3u8': media
    }).resolve(root);
    expect(known.expectsAudio, isTrue);
  });
  test('relative HLS segments use the validated final manifest redirect URI',
      () async {
    final moved = Uri.parse('https://f.video.weibocdn.com/new/m.m3u8');
    final parser = StreamManifestResolver(
        fetchManifest: (_) async => '#EXTM3U\n#EXTINF:2,\na.ts\n#EXT-X-ENDLIST',
        validateUri: (_) {},
        canonicalUri: (_) => moved);
    final parsed = await parser.resolve(root);
    expect(parsed.tracks.single.segments.single.uri.path, '/new/a.ts');
  });
  test('finite HLS selects best variant and matching default external audio',
      () async {
    final plan = await resolver({
      '/v/master.m3u8':
          '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="main",DEFAULT=YES,URI="audio.m3u8"\n#EXT-X-STREAM-INF:BANDWIDTH=100,AUDIO="a"\nlow.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=200,AUDIO="a"\nhigh.m3u8',
      '/v/high.m3u8': '#EXTM3U\n#EXTINF:2,\nhi.ts\n#EXT-X-ENDLIST',
      '/v/audio.m3u8': '#EXTM3U\n#EXTINF:2,\na.aac\n#EXT-X-ENDLIST',
    }).resolve(root);
    expect(plan.tracks.length, 2);
    expect(plan.tracks.first.segments.single.uri.path, '/v/hi.ts');
    expect(plan.tracks.last.kind, StreamTrackKind.audio);
    expect(plan.duration, const Duration(seconds: 2));
    expect(plan.expectsAudio, isTrue);
  });
  test('fMP4 HLS preserves maps, implicit byte offsets and AES sequence IV',
      () async {
    final plan = await resolver({
      '/v/master.m3u8': '''#EXTM3U
#EXT-X-MEDIA-SEQUENCE:9
#EXT-X-MAP:URI="init.mp4",BYTERANGE="20@0"
#EXT-X-KEY:METHOD=AES-128,URI="key",IV=0x00000000000000000000000000000009
#EXTINF:2,
#EXT-X-BYTERANGE:30@20
all.mp4
#EXTINF:2,
#EXT-X-BYTERANGE:40
all.mp4
#EXT-X-ENDLIST'''
    }).resolve(root);
    final track = plan.tracks.single;
    expect(track.mediaSequence, 9);
    expect(track.segments.first.initialization!.range!.length, 20);
    expect(track.segments.first.range!.start, 20);
    expect(track.segments.last.range!.start, 50);
    expect(track.segments.last.key!.uri.path, '/v/key');
    expect(track.segments.last.key!.iv, '0x00000000000000000000000000000009');
  });
  for (final bad in <String>[
    '#EXTM3U\n#EXTINF:2,\na.ts',
    '#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI="key"\n#EXTINF:2,\na.ts\n#EXT-X-ENDLIST',
    '#EXTM3U\n#EXT-X-GAP\n#EXTINF:2,\na.ts\n#EXT-X-ENDLIST',
    '#EXTM3U\na.ts\n#EXT-X-ENDLIST',
    '#EXTM3U\n#EXTINF:2,\nhttps://evil.test/a.ts\n#EXT-X-ENDLIST',
    '#EXTM3U\n#EXTINF:2,\nhttp://f.video.weibocdn.com/a.ts\n#EXT-X-ENDLIST',
    '#EXTM3U\n#EXTINF:2,\n#EXT-X-BYTERANGE:20\na.ts\n#EXT-X-ENDLIST',
  ]) {
    test('rejects incomplete, protected, missing or unsafe HLS ${bad.hashCode}',
        () async {
      await expectLater(resolver({'/v/master.m3u8': bad}).resolve(root),
          throwsFormatException);
    });
  }
  test('master-level DRM session keys are rejected before resolving variants',
      () async {
    await expectLater(
        resolver({
          '/v/master.m3u8':
              '#EXTM3U\n#EXT-X-SESSION-KEY:METHOD=SAMPLE-AES,URI="key"\n#EXT-X-STREAM-INF:BANDWIDTH=100\na.m3u8',
          '/v/a.m3u8': '#EXTM3U\n#EXTINF:2,\na.ts\n#EXT-X-ENDLIST',
        }).resolve(root),
        throwsFormatException);
  });
  test('DASH SegmentList byte ranges can address the representation BaseURL',
      () async {
    const manifest =
        '<MPD type="static" mediaPresentationDuration="PT2S"><Period><AdaptationSet contentType="video"><Representation id="v"><BaseURL>all.mp4</BaseURL><SegmentList duration="2"><Initialization range="0-19"/><SegmentURL mediaRange="20-49"/></SegmentList></Representation></AdaptationSet></Period></MPD>';
    final parsed = await resolver({'/v/master.m3u8': manifest}).resolve(root);
    final segment = parsed.tracks.single.segments.single;
    expect(segment.uri.path, '/v/all.mp4');
    expect(segment.range!.start, 20);
    expect(segment.range!.length, 30);
    expect(segment.initialization!.range!.length, 20);
  });
  test('bounds HLS count duration recursion and manifest size', () async {
    for (final fixtures in <Map<String, String>>[
      {
        '/v/master.m3u8':
            '#EXTM3U\n#EXTINF:2,\na.ts\n#EXTINF:2,\nb.ts\n#EXT-X-ENDLIST'
      },
      {'/v/master.m3u8': '#EXTM3U\n#EXTINF:5,\na.ts\n#EXT-X-ENDLIST'},
      {
        '/v/master.m3u8':
            '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=100\nmaster.m3u8'
      },
    ]) {
      await expectLater(
          resolver(fixtures,
                  limits: const StreamManifestLimits(
                      maxSegments: 1, maxDuration: Duration(seconds: 4)))
              .resolve(root),
          throwsFormatException);
    }
    await expectLater(
        resolver(
                {'/v/master.m3u8': '#EXTM3U\n#EXTINF:2,\na.ts\n#EXT-X-ENDLIST'},
                limits: const StreamManifestLimits(maxManifestBytes: 8))
            .resolve(root),
        throwsFormatException);
  });
  test('static DASH expands inherited numbered templates for split AV',
      () async {
    final plan = await resolver({
      '/v/master.m3u8':
          r'''<MPD type="static" mediaPresentationDuration="PT4S"><BaseURL>dash/</BaseURL><Period><AdaptationSet contentType="video" mimeType="video/mp4"><SegmentTemplate timescale="1" duration="2" initialization="$RepresentationID$/init.mp4" media="$RepresentationID$/$Number%03d$.m4s"/><Representation id="v" bandwidth="20"/></AdaptationSet><AdaptationSet contentType="audio" mimeType="audio/mp4"><Representation id="a" bandwidth="10"><SegmentList duration="2" timescale="1"><Initialization sourceURL="init-a.mp4"/><SegmentURL media="a1.m4s"/><SegmentURL media="a2.m4s"/></SegmentList></Representation></AdaptationSet></Period></MPD>'''
    }).resolve(root);
    expect(plan.tracks.length, 2);
    expect(plan.tracks.first.segments.map((s) => s.uri.path),
        ['/v/dash/v/001.m4s', '/v/dash/v/002.m4s']);
    expect(plan.tracks.first.segments.first.initialization!.uri.path,
        '/v/dash/v/init.mp4');
    expect(plan.tracks.last.segments.last.uri.path, '/v/dash/a2.m4s');
  });
  test('DASH SegmentBase inherits index and resolves initialization per track',
      () async {
    const manifest = '''
<MPD mediaPresentationDuration="PT4S"><BaseURL>dash/</BaseURL>
  <Period><BaseURL>period/</BaseURL><SegmentBase indexRange="20-39"/>
    <AdaptationSet mimeType="video/mp4"><BaseURL>video/</BaseURL>
      <SegmentBase><Initialization range="0-19"/></SegmentBase>
      <Representation><BaseURL>master.mp4?key=test</BaseURL></Representation>
    </AdaptationSet>
    <AdaptationSet mimeType="audio/mp4"><BaseURL>audio.m4a</BaseURL>
      <Representation><SegmentBase indexRange="10-19">
        <Initialization sourceURL="../init.mp4"/>
      </SegmentBase></Representation>
    </AdaptationSet>
  </Period>
</MPD>''';
    final plan = await resolver({'/v/master.m3u8': manifest}).resolve(root);
    final video = plan.tracks.first.segments.single as StreamSegmentBase;
    final audio = plan.tracks.last.segments.single as StreamSegmentBase;
    expect(video.uri.toString(),
        'https://f.video.weibocdn.com/v/dash/period/video/master.mp4?key=test');
    expect(video.initialization!.uri, video.uri);
    expect(video.initialization!.range!.end, 19);
    expect(video.indexRange!.start, 20);
    expect(video.range, isNull);
    expect(audio.uri.path, '/v/dash/period/audio.m4a');
    expect(audio.initialization!.uri.path, '/v/dash/init.mp4');
    expect(audio.initialization!.range, isNull);
    expect(audio.indexRange!.end, 19);
    expect(plan.expectsAudio, isTrue);
  });
  test('DASH accepts zero based segment numbering and rejects negatives',
      () async {
    const manifest =
        r'''<MPD type="static" mediaPresentationDuration="PT1S"><Period><AdaptationSet contentType="video"><Representation id="v"><SegmentTemplate timescale="10" duration="5" startNumber="0" initialization="init.mp4" media="video-$Number$.m4s"/></Representation></AdaptationSet></Period></MPD>''';
    final plan = await resolver({'/v/master.m3u8': manifest}).resolve(root);
    expect(plan.tracks.single.segments.map((s) => s.uri.path),
        ['/v/video-0.m4s', '/v/video-1.m4s']);
    await expectLater(
        resolver({
          '/v/master.m3u8':
              manifest.replaceFirst('startNumber="0"', 'startNumber="-1"')
        }).resolve(root),
        throwsFormatException);
  });
  test('DASH timeline rejects missing presentation intervals', () async {
    const manifest =
        r'''<MPD type="static" mediaPresentationDuration="PT3S"><Period><AdaptationSet contentType="video"><Representation id="v"><SegmentTemplate timescale="1" media="$Time$.m4s"><SegmentTimeline><S t="0" d="1"/><S t="2" d="1"/></SegmentTimeline></SegmentTemplate></Representation></AdaptationSet></Period></MPD>''';
    await expectLater(resolver({'/v/master.m3u8': manifest}).resolve(root),
        throwsFormatException);
  });
  test('DASH timeline uses Time substitution and bounds negative repeat',
      () async {
    final plan = await resolver({
      '/v/master.m3u8':
          r'''<MPD type="static" mediaPresentationDuration="PT6S"><Period><AdaptationSet contentType="video"><Representation id="v"><SegmentTemplate timescale="10" initialization="init.mp4" media="$Time$.m4s"><SegmentTimeline><S t="0" d="20" r="-1"/></SegmentTimeline></SegmentTemplate></Representation></AdaptationSet></Period></MPD>'''
    }).resolve(root);
    expect(plan.tracks.single.segments.map((s) => s.uri.path),
        ['/v/0.m4s', '/v/20.m4s', '/v/40.m4s']);
    expect(plan.duration, const Duration(seconds: 6));
  });
  for (final bad in <String>[
    '<MPD type="dynamic"><Period/></MPD>',
    '<MPD type="static" mediaPresentationDuration="PT2S"><Period><AdaptationSet><ContentProtection schemeIdUri="drm"/></AdaptationSet></Period></MPD>',
    '<MPD type="static" mediaPresentationDuration="PT2S"><Period><AdaptationSet contentType="video"><Representation id="v"><SegmentTemplate duration="0" media="a"/></Representation></AdaptationSet></Period></MPD>',
    '<MPD type="static" mediaPresentationDuration="PT2S"><Period/><Period/></MPD>',
  ]) {
    test('rejects unsafe or unsupported DASH ${bad.hashCode}', () async {
      await expectLater(resolver({'/v/master.m3u8': bad}).resolve(root),
          throwsFormatException);
    });
  }
}
