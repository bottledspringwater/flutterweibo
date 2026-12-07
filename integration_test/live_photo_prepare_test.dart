import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutterweibo/feed/stream_muxer.dart';
import '../test/fixtures/stream_media_fixture.dart';

// Synthetic media only: no account, network, gallery write or external share.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native Live Photo preparation retains both resources',
      (tester) async {
    await tester.runAsync(() async {
      const channel = MethodChannel('weibo/media_save');
      final directory = await (await getTemporaryDirectory())
          .createTemp('live-prepare-check-');
      try {
        await writeStreamMediaFixture(directory);
        final image = File('${directory.path}/source.jpg');
        final video = File('${directory.path}/source.mp4');
        Future<void> run(List<String> args) async {
          final task = await FFmpegKitStreamRunner().start(args, probe: false);
          final result = await task.completed;
          expect(result.returnCode, 0, reason: result.output);
        }

        await run([
          '-y',
          '-i',
          '${directory.path}/video.m3u8',
          '-frames:v',
          '1',
          image.path
        ]);
        await run([
          '-y',
          '-i',
          '${directory.path}/video.m3u8',
          '-c',
          'copy',
          video.path
        ]);
        final prepared =
            await channel.invokeMapMethod<String, dynamic>('prepareLivePhoto', {
          'imagePath': image.path,
          'videoPath': video.path,
        });
        expect(prepared, isNotNull);
        final output = File(prepared!['imagePath'] as String);
        expect(await output.length(), greaterThan(100));
        if (Platform.isIOS) {
          // Returning from prepare means Apple's PHLivePhoto decoder accepted
          // the shared identifier and timed still-image metadata.
          expect(prepared['kind'], 'livePhoto');
          expect(await File(prepared['videoPath'] as String).length(),
              greaterThan(100));
        } else {
          expect(prepared['kind'], 'motionPhoto');
          expect(await output.length(), greaterThan(await video.length()));
          final text = String.fromCharCodes(await output.readAsBytes());
          expect(text, contains('MotionPhoto'));
          expect(text, contains('ftyp'));
        }
        await channel.invokeMethod<void>(
            'releaseLivePhoto', {'directory': directory.path});
        // Preparation/release never removes files before the Dart lease ends.
        expect(await output.exists(), isTrue);
      } finally {
        await directory.delete(recursive: true);
      }
    });
  }, timeout: const Timeout(Duration(minutes: 5)));
}
