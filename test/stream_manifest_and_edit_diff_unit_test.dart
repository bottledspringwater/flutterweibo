import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/history/edit_text_diff.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/list/feed_list_base.dart';
import 'package:flutterweibo/feed/stream_manifest.dart';
import 'package:flutterweibo/feed/stream_manifest_parsers.dart';

final _rootUri = Uri.parse('https://f.video.weibocdn.com/v/master.m3u8');

List<(EditDiffOp, String)> _diffPairs(String previous, String current) =>
    computeEditTextDiff(previous, current)
        .map((segment) => (segment.op, segment.text))
        .toList();

WeiboPost _post(String id, {String? retweetId}) => WeiboPost(
      id: id,
      author: 'author-$id',
      text: 'text-$id',
      retweet: retweetId == null
          ? null
          : WeiboPost(id: retweetId, author: 'orig', text: 'orig'),
    );

List<List<String>> _rowIds(FeedRows rows) =>
    rows.items.map((row) => row.map((p) => p.id).toList()).toList();

StreamManifestResolver _resolver(
  Map<String, String> fixtures, {
  StreamManifestLimits limits = const StreamManifestLimits(),
}) =>
    StreamManifestResolver(
      fetchManifest: (uri) async =>
          fixtures[uri.path] ?? (throw StateError('Missing fixture $uri')),
      validateUri: (uri) {
        if (!uri.host.endsWith('.weibocdn.com')) {
          throw const FormatException('Untrusted stream host');
        }
      },
      limits: limits,
    );

DashManifestParser _dashParser({
  StreamManifestLimits limits = const StreamManifestLimits(),
}) {
  var count = 0;
  return DashManifestParser(
    limits,
    (base, ref) => base.resolve(ref.trim()),
    (duration) {
      if (duration <= Duration.zero || duration > limits.maxDuration) {
        throw const FormatException('Invalid presentation duration');
      }
    },
    () {
      if (++count > limits.maxSegments) {
        throw const FormatException('Too many DASH segments');
      }
    },
  );
}

void main() {
  group('computeEditTextDiff', () {
    test('handles identical empty and non-empty strings', () {
      expect(computeEditTextDiff('', ''), isEmpty);
      final List<EditTextDiffSegment> same =
          computeEditTextDiff('原封不动的内容', '原封不动的内容');
      expect(same, hasLength(1));
      expect(same.single.op, EditDiffOp.equal);
      expect(same.single.text, '原封不动的内容');
    });

    test('handles pure prefix, middle, and suffix inserts and deletes', () {
      const eq = EditDiffOp.equal;
      const ins = EditDiffOp.insert;
      const del = EditDiffOp.delete;
      expect(_diffPairs('正文', '前缀 正文'), [(ins, '前缀 '), (eq, '正文')]);
      expect(_diffPairs('前缀 正文', '正文'), [(del, '前缀 '), (eq, '正文')]);
      expect(_diffPairs('前段尾段', '前段中间尾段'),
          [(eq, '前段'), (ins, '中间'), (eq, '尾段')]);
      expect(_diffPairs('前段中间尾段', '前段尾段'),
          [(eq, '前段'), (del, '中间'), (eq, '尾段')]);
      expect(_diffPairs('正文', '正文 后缀'), [(eq, '正文'), (ins, ' 后缀')]);
      expect(_diffPairs('正文 后缀', '正文'), [(eq, '正文'), (del, ' 后缀')]);
    });

    test('preserves grapheme clusters, keycaps, shortcodes, and URLs', () {
      const eq = EditDiffOp.equal;
      const ins = EditDiffOp.insert;
      const del = EditDiffOp.delete;
      expect(_diffPairs('看👨‍👩‍👧‍👦啦', '看👨‍👩‍👧啦'),
          [(eq, '看'), (del, '👨‍👩‍👧‍👦'), (ins, '👨‍👩‍👧'), (eq, '啦')]);
      expect(_diffPairs('看🏳️‍🌈啦', '看🏳️啦'),
          [(eq, '看'), (del, '🏳️‍🌈'), (ins, '🏳️'), (eq, '啦')]);
      expect(_diffPairs('step1️⃣', 'step1'),
          [(del, 'step1️⃣'), (ins, 'step1')]);
      expect(_diffPairs('1️⃣word', '2️⃣word'),
          [(del, '1️⃣'), (ins, '2️⃣'), (eq, 'word')]);
      expect(_diffPairs('tag1️⃣ok', 'tag2️⃣ok'),
          [(del, 'tag1️⃣'), (ins, 'tag2️⃣'), (eq, 'ok')]);
      expect(_diffPairs('早[微笑]安', '早[微醺]安'),
          [(eq, '早'), (del, '[微笑]'), (ins, '[微醺]'), (eq, '安')]);
      expect(_diffPairs('见 https://t.cn/abc1 详情', '见 https://t.cn/abc2 详情'),
          [(eq, '见 '), (del, 'https://t.cn/abc1'), (ins, 'https://t.cn/abc2'), (eq, ' 详情')]);
    });

    test('falls back to coarse delete+insert when m * n > 400000', () {
      const eq = EditDiffOp.equal;
      const ins = EditDiffOp.insert;
      const del = EditDiffOp.delete;
      expect(_diffPairs('甲甲甲甲甲中丙丙丙丙丙', '乙乙乙乙乙中丁丁丁丁丁'), [
        (del, '甲甲甲甲甲'), (ins, '乙乙乙乙乙'), (eq, '中'),
        (del, '丙丙丙丙丙'), (ins, '丁丁丁丁丁'),
      ]);
      final prevMid = '${'甲' * 350}中${'丙' * 350}';
      final currMid = '${'乙' * 350}中${'丁' * 350}';
      expect(_diffPairs('头$prevMid尾', '头$currMid尾'),
          [(eq, '头'), (del, prevMid), (ins, currMid), (eq, '尾')]);
    });
  });

  group('groupFeedRows', () {
    test('groups consecutive retweets of the same original when group is true',
        () {
      final posts = [
        _post('1', retweetId: 'orig-a'),
        _post('2', retweetId: 'orig-a'),
        _post('3', retweetId: 'orig-b'),
        _post('4'),
        _post('5', retweetId: 'orig-a'),
        _post('6', retweetId: ''),
        _post('7', retweetId: ''),
      ];
      final FeedRows rows = groupFeedRows(posts, true, const {});
      expect(_rowIds(rows), [['1', '2'], ['3'], ['4'], ['5'], ['6'], ['7']]);
      expect(rows.indexes, {'1': 0, '3': 1, '4': 2, '5': 3, '6': 4, '7': 5});
    });

    test('splits across gap post IDs even with same original retweet ID', () {
      final posts = [
        _post('1', retweetId: 'orig-a'),
        _post('2', retweetId: 'orig-a'),
        _post('3', retweetId: 'orig-a'),
        _post('4', retweetId: 'orig-a'),
      ];
      final rows = groupFeedRows(posts, true, const {'2', '4'});
      expect(_rowIds(rows), [['1'], ['2', '3'], ['4']]);
      expect(rows.indexes, {'1': 0, '2': 1, '4': 2});
    });

    test('keeps rows ungrouped when group is false', () {
      final posts = [
        _post('1', retweetId: 'orig-a'),
        _post('2', retweetId: 'orig-a'),
        _post('3', retweetId: 'orig-a'),
      ];
      final rows = groupFeedRows(posts, false, const {});
      expect(_rowIds(rows), [['1'], ['2'], ['3']]);
      expect(rows.indexes, {'1': 0, '2': 1, '3': 2});
    });

    test('reverses row order without reversing inner groups and updates indexes',
        () {
      final posts = [
        _post('1', retweetId: 'orig-a'),
        _post('2', retweetId: 'orig-a'),
        _post('3'),
        _post('4', retweetId: 'orig-b'),
        _post('5', retweetId: 'orig-b'),
      ];
      final rows = groupFeedRows(posts, true, const {}, reverse: true);
      expect(_rowIds(rows), [['4', '5'], ['3'], ['1', '2']]);
      expect(rows.indexes, {'4': 0, '3': 1, '1': 2});

      final empty = groupFeedRows(const [], true, const {}, reverse: true);
      expect(empty.items, isEmpty);
      expect(empty.indexes, isEmpty);
    });
  });

  group('stream_manifest_parsers HLS', () {
    test('parses HLS byte ranges and attribute lists', () {
      final explicit = parseHlsRange('25@10', null);
      expect((explicit.start, explicit.length, explicit.end), (10, 25, 34));
      final implicit = parseHlsRange('25', 35);
      expect((implicit.start, implicit.end), (35, 59));
      for (final bad in const ['25', '0@1', '-1@0', '5@-2', '1@2@3']) {
        expect(() => parseHlsRange(bad, null), throwsFormatException);
      }

      expect(parseHlsAttributes('TYPE=AUDIO,GROUP-ID="a1",DEFAULT=YES'),
          {'TYPE': 'AUDIO', 'GROUP-ID': 'a1', 'DEFAULT': 'YES'});
      expect(() => parseHlsAttributes('A=1,A=2'), throwsFormatException);
      expect(() => parseHlsAttributes('A=1,bad'), throwsFormatException);
    });

    test('parses HLS master playlists for variants, audio renditions, and codecs',
        () async {
      final plan = await _resolver({
        '/v/master.m3u8': '''#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="alt",DEFAULT=NO,URI="alt.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="main",DEFAULT=YES,URI="main.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=100,AUDIO="a"
low.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=500,AUDIO="a"
high.m3u8''',
        '/v/high.m3u8': '#EXTM3U\n#EXTINF:2,\nhigh.ts\n#EXT-X-ENDLIST',
        '/v/main.m3u8': '#EXTM3U\n#EXTINF:2,\nmain.aac\n#EXT-X-ENDLIST',
      }).resolve(_rootUri);
      expect(plan.tracks.map((t) => t.kind),
          [StreamTrackKind.video, StreamTrackKind.audio]);
      expect(plan.tracks.first.segments.single.uri.path, '/v/high.ts');
      expect(plan.tracks.last.segments.single.uri.path, '/v/main.aac');
      expect((plan.expectsVideo, plan.expectsAudio), (true, true));

      final muxed = await _resolver({
        '/v/master.m3u8':
            '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=300,CODECS="avc1.4d401f,mp4a.40.2"\nm.m3u8',
        '/v/m.m3u8': '#EXTM3U\n#EXTINF:2,\nm.ts\n#EXT-X-ENDLIST',
      }).resolve(_rootUri);
      expect(muxed.tracks.single.kind, StreamTrackKind.muxed);
      expect(muxed.tracks.single.audioDeclared, isTrue);
      expect(muxed.expectsAudio, isTrue);
    });

    test('parses HLS media map, AES key, byte ranges, and discontinuity',
        () async {
      final plan = await _resolver({
        '/v/master.m3u8': '''#EXTM3U
#EXT-X-MEDIA-SEQUENCE:12
#EXT-X-KEY:METHOD=AES-128,URI="keys/k1.key",IV=0x0000000000000000000000000000000c
#EXT-X-MAP:URI="init.mp4",BYTERANGE="50@0"
#EXTINF:2.5,
#EXT-X-BYTERANGE:100@50
seg.mp4
#EXT-X-DISCONTINUITY
#EXT-X-KEY:METHOD=NONE
#EXTINF:1.5,
#EXT-X-BYTERANGE:80
seg.mp4
#EXTINF:1,
tail.mp4
#EXT-X-ENDLIST'''
      }).resolve(_rootUri);
      final track = plan.tracks.single;
      expect(track.mediaSequence, 12);
      expect(track.segments, hasLength(3));
      expect(plan.duration, const Duration(seconds: 5));

      final s0 = track.segments[0];
      expect(s0.initialization!.uri.path, '/v/init.mp4');
      expect(s0.initialization!.range!.end, 49);
      expect(s0.initializationKey!.uri.path, '/v/keys/k1.key');
      expect(s0.initializationKey!.iv, '0x0000000000000000000000000000000c');
      expect(s0.key!.uri.path, '/v/keys/k1.key');
      expect((s0.range!.start, s0.range!.end), (50, 149));
      expect(s0.discontinuity, isFalse);

      final s1 = track.segments[1];
      expect(s1.discontinuity, isTrue);
      expect(s1.key, isNull);
      expect(s1.initializationKey!.uri.path, '/v/keys/k1.key');
      expect((s1.range!.start, s1.range!.end), (150, 229));
      expect((track.segments[2].discontinuity, track.segments[2].range),
          (false, null));
    });

    test('rejects live HLS without ENDLIST, invalid keys, and limit breaches',
        () async {
      for (final playlist in const [
        '#EXTM3U\n#EXTINF:2,\nlive.ts',
        '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="k"\n#EXT-X-MAP:URI="init.mp4"\n#EXTINF:2,\na.mp4\n#EXT-X-ENDLIST',
        '#EXTM3U\n#EXTINF:2,\n#EXT-X-BYTERANGE:20@0\na.mp4\n#EXTINF:2,\n#EXT-X-BYTERANGE:20\nb.mp4\n#EXT-X-ENDLIST',
      ]) {
        await expectLater(_resolver({'/v/master.m3u8': playlist}).resolve(_rootUri),
            throwsFormatException);
      }

      const twoSegs =
          '#EXTM3U\n#EXTINF:2,\na.ts\n#EXTINF:2,\nb.ts\n#EXT-X-ENDLIST';
      for (final limits in const [
        StreamManifestLimits(maxSegments: 1),
        StreamManifestLimits(maxManifestBytes: 12),
        StreamManifestLimits(maxDuration: Duration(seconds: 3)),
      ]) {
        await expectLater(
          _resolver({'/v/master.m3u8': twoSegs}, limits: limits)
              .resolve(_rootUri),
          throwsFormatException,
        );
      }
      await expectLater(
        _resolver({
          '/v/master.m3u8': '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=100\nsub.m3u8',
          '/v/sub.m3u8': '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=100\nleaf.m3u8',
          '/v/leaf.m3u8': '#EXTM3U\n#EXTINF:2,\na.ts\n#EXT-X-ENDLIST',
        }, limits: const StreamManifestLimits(maxDepth: 1))
            .resolve(_rootUri),
        throwsFormatException,
      );
    });
  });

  group('stream_manifest_parsers DASH MPD', () {
    test('expands SegmentTemplate tokens, escapes, and SegmentTimeline limits',
        () {
      const mpd = r'''<MPD type="static" mediaPresentationDuration="PT5S">
  <BaseURL>dash/</BaseURL>
  <Period><AdaptationSet contentType="video" mimeType="video/mp4">
    <SegmentTemplate timescale="1000" startNumber="3" presentationTimeOffset="1000"
                     initialization="$RepresentationID$/$Bandwidth$/init.mp4"
                     media="$RepresentationID$/$Bandwidth$/$Number%05d$-$Time$-$$.m4s">
      <SegmentTimeline><S t="1000" d="2000" r="1"/><S d="2000"/></SegmentTimeline>
    </SegmentTemplate>
    <Representation id="sd" bandwidth="800"/>
    <Representation id="hd" bandwidth="2500"/>
  </AdaptationSet></Period>
</MPD>''';
      final track = _dashParser().parse(_rootUri, mpd).single;
      expect(track.segments.map((s) => s.uri.path), [
        r'/v/dash/hd/2500/00003-1000-$.m4s',
        r'/v/dash/hd/2500/00004-3000-$.m4s',
        r'/v/dash/hd/2500/00005-5000-$.m4s',
      ]);
      expect(track.segments.first.initialization!.uri.path,
          '/v/dash/hd/2500/init.mp4');
      expect(track.segments.map((s) => s.duration),
          [const Duration(seconds: 2), const Duration(seconds: 2), const Duration(seconds: 1)]);
      expect(() => _dashParser(limits: const StreamManifestLimits(maxSegments: 2)).parse(_rootUri, mpd),
          throwsFormatException);
      for (final bad in [
        mpd.replaceFirst(r'$$', r'$Bad$'),
        mpd.replaceFirst(r'$Number%05d$', r'$Number%021d$'),
        mpd.replaceFirst('bandwidth="2500"', '').replaceFirst('bandwidth="800"', ''),
      ]) {
        expect(() => _dashParser().parse(_rootUri, bad), throwsFormatException);
      }
    });

    test('parses SegmentBase containers, codecs, indexRange, and rejects bad tracks',
        () async {
      const mpd = '''<MPD mediaPresentationDuration="PT3S"><Period>
  <AdaptationSet mimeType="video/mp4"><Representation codecs="avc1.64001f,mp4a.40.2">
    <BaseURL>muxed.mp4</BaseURL>
    <SegmentBase indexRange="100-199"><Initialization range="0-99"/></SegmentBase>
  </Representation></AdaptationSet>
  <AdaptationSet contentType="audio"><Representation codecs="mp4a.40.2">
    <BaseURL>track.m4a</BaseURL><SegmentBase indexRange="10-29"/>
  </Representation></AdaptationSet>
</Period></MPD>''';
      final plan = await _resolver({'/v/master.m3u8': mpd}).resolve(_rootUri);
      expect(plan.tracks, hasLength(2));
      expect(plan.expectsAudio, isTrue);
      final video = plan.tracks.first.segments.single as StreamSegmentBase;
      expect(video.uri.path, '/v/muxed.mp4');
      expect((video.indexRange!.start, video.indexRange!.end), (100, 199));
      expect(video.initialization!.range!.length, 100);
      expect(plan.tracks.first.audioDeclared, isTrue);
      final audio = plan.tracks.last.segments.single as StreamSegmentBase;
      expect((audio.uri.path, audio.indexRange!.length), ('/v/track.m4a', 20));

      for (final body in const [
        '<AdaptationSet contentType="video"><Representation><BaseURL>v.webm</BaseURL><SegmentBase/></Representation></AdaptationSet>',
        '<AdaptationSet mimeType="video/mp4"><Representation codecs="vp09.00.10.08"><BaseURL>v.mp4</BaseURL><SegmentBase/></Representation></AdaptationSet>',
        '<AdaptationSet mimeType="audio/mp4"><Representation codecs="avc1.64001f"><BaseURL>a.mp4</BaseURL><SegmentBase/></Representation></AdaptationSet>',
        '<AdaptationSet mimeType="video/mp4"><Representation><BaseURL>v.mp4</BaseURL><SegmentBase indexRange="20-10"/></Representation></AdaptationSet>',
        '<AdaptationSet mimeType="video/mp4"><Representation><BaseURL>v.mp4</BaseURL><SegmentBase><RepresentationIndex/></SegmentBase></Representation></AdaptationSet>',
        '<AdaptationSet mimeType="video/mp4"><Representation><BaseURL>dir/</BaseURL><SegmentBase/></Representation></AdaptationSet>',
      ]) {
        final invalid = '<MPD mediaPresentationDuration="PT2S"><Period>$body</Period></MPD>';
        expect(() => _dashParser().parse(_rootUri, invalid), throwsFormatException);
      }
    });

    test('rejects XXE DOCTYPE and ENTITY declarations', () async {
      final matcher = throwsA(isA<FormatException>()
          .having((e) => e.message, 'message', 'XML entities unsupported'));
      for (final xxe in const [
        '<!DOCTYPE MPD><MPD type="static" mediaPresentationDuration="PT1S"/>',
        '<!doctype mpd><MPD type="static" mediaPresentationDuration="PT1S"/>',
        '<?xml version="1.0"?><!DOCTYPE mpd [<!ENTITY xxe SYSTEM "file:///etc/passwd">]><MPD type="static" mediaPresentationDuration="PT1S"/>',
        '<MPD type="static" mediaPresentationDuration="PT1S"><!ENTITY x "y"/></MPD>',
      ]) {
        expect(() => _dashParser().parse(_rootUri, xxe), matcher);
        await expectLater(
            _resolver({'/v/master.m3u8': xxe}).resolve(_rootUri), matcher);
      }
    });

    test('parses and validates ISO-8601 durations', () {
      String segMpd(String mpdAttrs, {String periodAttrs = ''}) =>
          '<MPD $mpdAttrs><Period $periodAttrs><AdaptationSet mimeType="video/mp4"><Representation><BaseURL>v.mp4</BaseURL><SegmentBase/></Representation></AdaptationSet></Period></MPD>';

      const limits = StreamManifestLimits(maxDuration: Duration(days: 2));
      final longMpd = _dashParser(limits: limits).parse(
        _rootUri,
        segMpd('mediaPresentationDuration="P1DT2H3M4.5S"', periodAttrs: 'start="PT0S"'),
      );
      expect(longMpd.single.duration,
          const Duration(days: 1, hours: 2, minutes: 3, seconds: 4, milliseconds: 500));

      final overridden = _dashParser().parse(
        _rootUri,
        segMpd('mediaPresentationDuration="PT9S"', periodAttrs: 'duration="PT0.25S"'),
      );
      expect(overridden.single.duration, const Duration(milliseconds: 250));

      for (final bad in const ['PT', 'P', 'P1M', '-PT2S', 'PT0S']) {
        expect(() => _dashParser().parse(_rootUri, segMpd('mediaPresentationDuration="$bad"')),
            throwsFormatException);
      }
      expect(() => _dashParser().parse(_rootUri, segMpd('mediaPresentationDuration="PT2S"', periodAttrs: 'start="PT1S"')),
          throwsFormatException);
      expect(() => _dashParser().parse(_rootUri, segMpd('')), throwsFormatException);
    });
  });
}
