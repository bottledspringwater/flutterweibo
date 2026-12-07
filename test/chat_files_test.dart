import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/chat_files.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('weibo/chat_files');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory directory;
  late File source;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('chat-files-test-');
    source = File('${directory.path}/original.amr');
    await source.writeAsBytes([1, 2, 3, 4]);
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await directory.delete(recursive: true);
  });

  test('pick returns copied file and preserves Unicode names and extension',
      () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pick');
      expect(call.arguments, isNull);
      return {'path': source.path, 'name': '语音 原始.amr'};
    });
    final picked = await ChatFiles.pick();
    expect(picked!.name, '语音 原始.amr');
    expect(await picked.file.readAsBytes(), [1, 2, 3, 4]);
  });

  test('pick cancellation returns null', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    expect(await ChatFiles.pick(), isNull);
  });

  test('pick rejects malformed native paths and missing files', () async {
    for (final response in [
      {'path': 'relative/private.txt', 'name': 'private.txt'},
      {'path': '${directory.path}/missing', 'name': 'missing'},
      {'name': 'missing path'},
      'not a document',
    ]) {
      messenger.setMockMethodCallHandler(channel, (_) async => response);
      await expectLater(ChatFiles.pick(), throwsA(isA<PlatformException>()));
    }
  });

  test('empty and oversized documents are rejected before use', () async {
    final empty = File('${directory.path}/empty');
    await empty.writeAsBytes([]);
    final oversized = File('${directory.path}/oversized.mov');
    final handle = await oversized.open(mode: FileMode.write);
    await handle.truncate(100 * 1024 * 1024 + 1);
    await handle.close();
    for (final file in [empty, oversized]) {
      messenger.setMockMethodCallHandler(
          channel, (_) async => {'path': file.path, 'name': 'movie.mov'});
      await expectLater(ChatFiles.pick(), throwsA(isA<PlatformException>()));
      await expectLater(ChatFiles.export(file, 'movie.mov'),
          throwsA(isA<PlatformException>()));
    }
  });

  test('the 100 MiB document boundary remains usable', () async {
    final boundary = File('${directory.path}/boundary.mp4');
    final handle = await boundary.open(mode: FileMode.write);
    await handle.truncate(100 * 1024 * 1024);
    await handle.close();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'pick') {
        return {'path': boundary.path, 'name': 'boundary.mp4'};
      }
      return true;
    });
    expect((await ChatFiles.pick())!.name, 'boundary.mp4');
    expect(await ChatFiles.export(boundary, 'boundary.mp4'), isTrue);
  });

  test('export awaits native copy and sanitizes name without changing media',
      () async {
    var copied = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'export');
      expect(call.arguments, {
        'path': source.absolute.path,
        'name': '片段 原声.amr',
      });
      await Future<void>.delayed(Duration.zero);
      copied = true;
      return true;
    });
    final exported = await ChatFiles.export(source, '../folder\\片段\r\n 原声.amr');
    expect(exported, isTrue);
    expect(copied, isTrue);
    expect(await source.readAsBytes(), [1, 2, 3, 4]);
  });

  test('pick sanitizes provider names and export gives empty names a fallback',
      () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'pick') {
        return {'path': source.path, 'name': '../../folder\\clip\n.mp4'};
      }
      expect(
          call.arguments, {'path': source.absolute.path, 'name': 'attachment'});
      return false;
    });
    expect((await ChatFiles.pick())!.name, 'clip.mp4');
    expect(await ChatFiles.export(source, '../\r\n'), isFalse);
  });

  test('native cancellation and failures are distinguishable', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => false);
    expect(await ChatFiles.export(source, 'original.amr'), isFalse);
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'copy_failed');
    });
    await expectLater(
        ChatFiles.pick(),
        throwsA(isA<PlatformException>()
            .having((e) => e.code, 'code', 'copy_failed')));
    await expectLater(
        ChatFiles.export(source, 'original.amr'),
        throwsA(isA<PlatformException>()
            .having((e) => e.code, 'code', 'copy_failed')));
  });

  test('an unavailable native picker reports a platform error', () async {
    messenger.setMockMethodCallHandler(channel, null);
    final unavailable = throwsA(isA<PlatformException>()
        .having((error) => error.code, 'code', 'document_unavailable'));
    await expectLater(ChatFiles.pick(), unavailable);
    await expectLater(ChatFiles.export(source, 'original.amr'), unavailable);
  });

  test('export refuses unexpected success payloads', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => 'success');
    await expectLater(ChatFiles.export(source, 'original.amr'),
        throwsA(isA<PlatformException>()));
  });
}
