import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutterweibo/feed/stream_muxer.dart';
import 'package:flutterweibo/feed/stream_transfer.dart';
import '../test/fixtures/stream_media_fixture.dart';

// Synthetic fixtures only. No app account, network, photo library or real media.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  for (final kind in ['ts', 'split', 'silent', 'dash', 'aes', 'dash-cut']) {
    testWidgets('native complete $kind stream retains tracks and duration',
        (tester) async {
      await tester.runAsync(() async {
        final directory = await (await getTemporaryDirectory())
            .createTemp('stream-native-check-');
        try {
          final inputs = Directory('${directory.path}/source');
          await writeStreamMediaFixture(inputs);
          const master =
              '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="sound",DEFAULT=YES,URI="audio.m3u8"\n#EXT-X-STREAM-INF:BANDWIDTH=100000,CODECS="avc1.42c00a,mp4a.40.2",AUDIO="sound"\nvideo.m3u8\n';
          const dash =
              '<MPD type="static" mediaPresentationDuration="PT1S"><Period><AdaptationSet mimeType="video/mp4"><Representation id="v" bandwidth="1000"><SegmentTemplate timescale="10" duration="5" startNumber="0" initialization="video-init.mp4" media="video-\$Number\$.m4s"/></Representation></AdaptationSet><AdaptationSet mimeType="audio/mp4"><Representation id="a" bandwidth="100"><SegmentTemplate timescale="10" duration="5" startNumber="0" initialization="audio-init.mp4" media="audio-\$Number\$.m4s"/></Representation></AdaptationSet></Period></MPD>';
          final root = Uri.parse(
              'https://f.video.weibocdn.com/fixture/${kind == 'aes' ? 'aes.m3u8' : kind == 'ts' ? 'ts.m3u8' : kind == 'silent' ? 'video.m3u8' : kind.startsWith('dash') ? 'all.mpd' : 'master.m3u8'}');
          var readBytes = 0;
          final transfer = StreamTransfer(fetch: (uri, range) async {
            expect(range, isNull);
            final name = uri.pathSegments.last;
            final bytes = name == 'master.m3u8'
                ? utf8.encode(master)
                : name == 'all.mpd'
                    ? utf8.encode(kind == 'dash-cut'
                        ? dash.replaceFirst('PT1S', 'PT0.75S')
                        : dash)
                    : await File('${inputs.path}/$name').readAsBytes();
            readBytes += bytes.length;
            return StreamTransferResponse(
                bytes: Stream.value(bytes),
                length: bytes.length,
                contentType: name.endsWith('.m3u8')
                    ? 'application/vnd.apple.mpegurl'
                    : name.endsWith('.mpd')
                        ? 'application/dash+xml'
                        : 'application/octet-stream');
          });
          final output = await transfer.run(root, directory);
          expect(await output.length(), greaterThan(32));
          expect(readBytes, greaterThan(0));
          final session = await FFmpegKitStreamRunner().start([
            '-v',
            'error',
            '-print_format',
            'json',
            '-show_streams',
            '-show_format',
            '-i',
            output.path
          ], probe: true);
          final probe = await session.completed;
          expect(probe.returnCode, 0);
          final data = jsonDecode(probe.output) as Map<String, dynamic>;
          final streams = data['streams'] as List;
          expect(
              streams.where((s) => s['codec_type'] == 'video'), hasLength(1));
          expect(streams.where((s) => s['codec_type'] == 'audio'),
              hasLength(kind == 'silent' ? 0 : 1));
          expect(double.parse(data['format']['duration'] as String),
              closeTo(kind == 'dash-cut' ? .75 : 1, .1));
        } finally {
          await directory.delete(recursive: true);
        }
      });
    }, timeout: const Timeout(Duration(minutes: 5)));
  }
}
