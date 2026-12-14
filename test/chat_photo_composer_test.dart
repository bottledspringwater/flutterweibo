import 'package:flutterweibo/messages/chat_composer.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/feed/feed_data.dart';

class _Picker extends ImagePicker {
  _Picker(this.path);
  final String path;
  Completer<XFile?>? gate;
  @override
  Future<XFile?> pickImage(
          {required ImageSource source,
          double? maxWidth,
          double? maxHeight,
          int? imageQuality,
          CameraDevice preferredCameraDevice = CameraDevice.rear,
          bool requestFullMetadata = true}) async =>
      _pick(maxWidth, maxHeight, imageQuality);
  Future<XFile?> _pick(
      double? maxWidth, double? maxHeight, int? imageQuality) async {
    expect(maxWidth, isNull);
    expect(maxHeight, isNull);
    expect(imageQuality, isNull);
    return gate == null ? XFile(path) : await gate!.future;
  }
}

const _chat = (
  id: '2',
  group: false,
  request: false,
  title: '私信',
  preview: '',
  unread: 0,
  avatar: null,
  ext: null
);
Widget _app(ChatApi api, ImagePicker picker) => MaterialApp(
    locale: const Locale('zh'),
    supportedLocales: const [Locale('zh'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: ChatThread(api: api, chat: _chat, picker: picker));
void main() {
  testWidgets(
      'photo send retains draft on failure, blocks double taps and clears only on success',
      (tester) async {
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('chat-compose-')))!;
    final photo = (await tester.runAsync(() => File('${dir.path}/a.png')
        .writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10])))!;
    var denied = true, sends = 0;
    Completer<void>? pending;
    final api = ChatApi(
        uid: '1',
        getJson: (_) async => {
              'ok': 1,
              'data': {'msgs': []}
            },
        sendText: (_, __) async => fail('not text'),
        sendPhoto: (chat, file, text) async {
          sends++;
          expect(text, 'caption');
          expect(await file.exists(), true);
          if (denied) throw const FeedException('发送失败');
          await pending?.future;
        });
    await tester.pumpWidget(_app(api, _Picker(photo.path)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'caption');
    await tester.runAsync(() async {
      await (tester
          .widget<ChatComposer>(find.byType(ChatComposer))
          .onPickPhoto!)();
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat-photo-preview')), findsOneWidget);
    await tester.runAsync(() async {
      await (tester
          .widget<IconButton>(find.byKey(const Key('chat-send')))
          .onPressed! as Future<void> Function())();
    });
    await tester.pumpAndSettle();
    expect(sends, 1);
    expect(find.text('发送失败'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'caption');
    expect(find.byKey(const Key('chat-photo-preview')), findsOneWidget);
    denied = false;
    await tester.runAsync(() async {
      pending = Completer<void>();
      final send = tester
          .widget<IconButton>(find.byKey(const Key('chat-send')))
          .onPressed! as Future<void> Function();
      final first = send();
      await send();
      expect(sends, 2);
      pending!.complete();
      await first.timeout(const Duration(seconds: 5));
    });
    await tester.pumpAndSettle();
    expect(sends, 2);
    expect(find.byKey(const Key('chat-photo-preview')), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => dir.delete(recursive: true));
  });
  testWidgets(
      'competing history reads wait until a confirmed photo send is refreshed',
      (tester) async {
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('chat-refresh-')))!;
    final photo = (await tester.runAsync(
        () => File('${dir.path}/p.gif').writeAsBytes('GIF89a'.codeUnits)))!;
    var delivered = false, reads = 0;
    late Completer<void> gate;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        sendPhoto: (_, __, ___) async {
          await gate.future;
          delivered = true;
        },
        getJson: (_) async {
          reads++;
          return {
            'ok': 1,
            'data': {
              'msgs': [
                if (delivered)
                  {
                    'id': '5',
                    'attachment': {
                      'original_image': {'url': 'https://example.com/sent.gif'}
                    }
                  }
              ]
            }
          };
        });
    await tester.pumpWidget(_app(api, _Picker(photo.path)));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await (tester
          .widget<ChatComposer>(find.byType(ChatComposer))
          .onPickPhoto!)();
    });
    await tester.pumpAndSettle();
    final refresh = tester
        .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.refresh))
        .onPressed!;
    await tester.runAsync(() async {
      gate = Completer<void>();
      final send = tester
          .widget<IconButton>(find.byKey(const Key('chat-send')))
          .onPressed! as Future<void> Function();
      final pending = send();
      refresh();
      final duringSend = reads;
      gate.complete();
      await pending;
      expect(duringSend, 1);
    });
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('chat-image-https://example.com/sent.gif')),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => dir.delete(recursive: true));
  });
  testWidgets(
      'leaving the chat during upload keeps its staged file until the send finishes',
      (tester) async {
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('chat-leave-')))!;
    final source = (await tester.runAsync(
        () => File('${dir.path}/p.gif').writeAsBytes('GIF89a'.codeUnits)))!;
    late Completer<void> release;
    late File staged;
    bool? existedAtSend;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async => {
              'ok': 1,
              'data': {'msgs': []}
            },
        sendPhoto: (_, file, __) async {
          staged = file;
          await release.future;
          existedAtSend = await file.exists();
        });
    await tester.pumpWidget(_app(api, _Picker(source.path)));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await (tester
          .widget<ChatComposer>(find.byType(ChatComposer))
          .onPickPhoto!)();
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      release = Completer<void>();
      final pending = (tester
          .widget<IconButton>(find.byKey(const Key('chat-send')))
          .onPressed! as Future<void> Function())();
      await tester.pumpWidget(const SizedBox());
      // Let asynchronous directory cleanup settle before the transport resumes.
      for (var i = 0; i < 10; i++) {
        await staged.parent.exists();
      }
      release.complete();
      await pending;
    });
    expect(existedAtSend, true);
    await tester.runAsync(() => dir.delete(recursive: true));
  });
  testWidgets('picker completion after owner changes does not attach an image',
      (tester) async {
    var current = true;
    final picker = _Picker('unused')..gate = Completer<XFile?>();
    final api = ChatApi(
        uid: '1',
        isCurrent: () => current,
        sendText: (_, __) async {},
        sendPhoto: (_, __, ___) async {},
        getJson: (_) async => {
              'ok': 1,
              'data': {'msgs': []}
            });
    await tester.pumpWidget(_app(api, picker));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加附件'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('照片'));
    await tester.pump();
    current = false;
    picker.gate!.complete(XFile('unused'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat-photo-preview')), findsNothing);
  });
}
