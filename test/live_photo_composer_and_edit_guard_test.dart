import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/copy.dart';

const _limit = 5 * 1024 * 1024;
const _converted = '已按静态图片添加';
const _editWarning = '编辑可能影响实况照片效果';

// An 8×8 JPEG with FF00 stuffing and a DRI marker.
final _jpeg = base64Decode(
    '/9j/4AAQSkZJRgABAQAASABIAAD/4QBMRXhpZgAATU0AKgAAAAgAAYdpAAQAAAABAAAAGgAAAAAAA6ABAAMAAAABAAEAAKACAAQAAAABAAAACKADAAQAAAABAAAACAAAAAD/7QA4UGhvdG9zaG9wIDMuMAA4QklNBAQAAAAAAAA4QklNBCUAAAAAABDUHYzZjwCyBOmACZjs+EJ+/8AAEQgACAAIAwEiAAIRAQMRAf/EAB8AAAEFAQEBAQEBAAAAAAAAAAABAgMEBQYHCAkKC//EALUQAAIBAwMCBAMFBQQEAAABfQECAwAEEQUSITFBBhNRYQcicRQygZGhCCNCscEVUtHwJDNicoIJChYXGBkaJSYnKCkqNDU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6g4SFhoeIiYqSk5SVlpeYmZqio6Slpqeoqaqys7S1tre4ubrCw8TFxsfIycrS09TV1tfY2drh4uPk5ebn6Onq8fLz9PX29/j5+v/EAB8BAAMBAQEBAQEBAQEAAAAAAAABAgMEBQYHCAkKC//EALURAAIBAgQEAwQHBQQEAAECdwABAgMRBAUhMQYSQVEHYXETIjKBCBRCkaGxwQkjM1LwFWJy0QoWJDThJfEXGBkaJicoKSo1Njc4OTpDREVGR0hJSlNUVVZXWFlaY2RlZmdoaWpzdHV2d3h5eoKDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uLj5OXm5+jp6vLz9PX29/j5+v/bAEMAAgICAgICAwICAwUDAwMFBgUFBQUGCAYGBgYGCAoICAgICAgKCgoKCgoKCgwMDAwMDA4ODg4ODw8PDw8PDw8PD//bAEMBAgICBAQEBwQEBxALCQsQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEP/dAAQAAf/aAAwDAQACEQMRAD8Ag8Q22pa2yXs/hMNDd21s5sLGdJraG5JDeTHJvUpaSQ2sVwXMCQIYZFQsPOYc5/Yt7/0Tqy/8Gmn17z4Q/wCPb/uB6b/6aNbrgK8bLs8jRpRjChHZbOpHoklaNSK0SSV1eySvZI+BxmZxpxpKtRjUbhB3k53+FWXuzirLZaX7tvU//9k=');

List<int> _segment(int marker, List<int> payload) {
  final length = payload.length + 2;
  return [0xff, marker, length >> 8, length & 0xff, ...payload];
}

Uint8List _smallJpeg() => Uint8List.fromList([
      0xff,
      0xd8,
      ..._segment(0xe1, [...ascii.encode('Exif\x00\x00'), ..._jpeg]),
      ..._jpeg.skip(2),
    ]);

List<int> _xmp(String metadata) =>
    _segment(0xe1, utf8.encode('http://ns.adobe.com/xap/1.0/\x00$metadata'));

final _motionXmp = _xmp(
    '<rdf:Description xmlns:GCamera="http://ns.google.com/photos/1.0/camera/" '
    'GCamera:MotionPhoto="1" GCamera:MicroVideoOffset="5242880">'
    '<Container:Directory><Item Item:Mime="video/mp4" '
    'Item:Semantic="MotionPhoto"/></Container:Directory></rdf:Description>');

Uint8List _motionJpeg(Uint8List still,
    {bool hasXmp = true, int movie = _limit}) {
  final mdatLength = ByteData(4)..setUint32(0, movie + 8);
  final bytes = BytesBuilder(copy: false)
    ..add(still.sublist(0, 2))
    ..add(hasXmp ? _motionXmp : const [])
    ..add(Uint8List.sublistView(still, 2))
    ..add([
      0,
      0,
      0,
      20,
      ...ascii.encode('ftypisom'),
      0,
      0,
      0,
      0,
      ...ascii.encode('mp42')
    ])
    ..add(mdatLength.buffer.asUint8List())
    ..add(ascii.encode('mdat'))
    ..add(Uint8List(movie));
  return bytes.takeBytes();
}

Uint8List _jpegAtSize(int size) {
  final bytes = BytesBuilder(copy: false)..add([0xff, 0xd8]);
  var remaining = size - _jpeg.length;
  while (remaining > 0) {
    final length = remaining > 60000 ? 60000 : remaining;
    bytes.add(_segment(0xfe, Uint8List(length - 4)));
    remaining -= length;
  }
  bytes.add(Uint8List.sublistView(_jpeg, 2));
  return bytes.takeBytes();
}

MaterialApp _app(Widget home) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    );

void _mockChannel(String name, Future<Object?> Function(MethodCall) handler) {
  final channel = MethodChannel(name);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, handler);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() ready) async {
  for (var attempt = 0; attempt < 200 && !ready(); attempt++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(ready(), isTrue, reason: 'Composer operation did not finish');
}

void main() {
  for (final mode in ['post', 'comment', 'repost']) {
    testWidgets(
        '$mode uploads the decoded original still from a large Motion Photo',
        (tester) async {
      final directory = Directory.systemTemp.createTempSync('motion-composer-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final still = _smallJpeg();
      final motion = _motionJpeg(still);
      expect(motion.length, greaterThan(_limit));
      final source = File('${directory.path}/PXL.MP.jpg')
        ..writeAsBytesSync(motion);
      FlutterSecureStorage.setMockInitialValues({});
      _mockChannel(
          'plugins.flutter.io/path_provider', (_) async => directory.path);
      Map<dynamic, dynamic>? selection;
      _mockChannel('plugins.flutter.io/image_picker', (call) async {
        selection = call.arguments as Map;
        return switch (call.method) {
          'pickMultiImage' => [source.path],
          'pickImage' => source.path,
          _ => throw StateError('Unexpected picker method: ${call.method}'),
        };
      });
      final uploaded = <Uint8List>[];
      final writes = <String, Map<String, String>>{};
      final actions = PostActionsApi(
        getJson: (uri) async => {
          'ok': 1,
          'data': uri.path == '/api/config'
              ? {'uid': '7', 'login': true, 'st': 'synthetic'}
              : {'idstr': '7', 'mbrank': 1, 'mbtype': 1},
        },
        postForm: (uri, fields) async {
          writes[uri.path] = fields;
          return {'ok': 1};
        },
        uploadPostPhoto: (file, _) async {
          uploaded.add(file.readAsBytesSync());
          return {'ok': 1, 'pic_id': 'still_id'};
        },
      );
      final isPost = mode == 'post';
      await tester.pumpWidget(_app(Builder(builder: (context) {
        return Scaffold(
            body: TextButton(
          onPressed: () {
            if (isPost) {
              Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => ActionComposer(
                  title: 'Post',
                  original: const OriginalPostDraft(),
                  store:
                      OriginalPostDraftStore(const FlutterSecureStorage(), '7'),
                  checkPhotoAccess: actions.checkPhotoAccess,
                  sendOriginal: (draft) => actions.publish(draft.text,
                      photos: draft.photos,
                      originalPhotos: draft.originalPhotos),
                ),
              ));
            } else {
              openInteractionComposer(
                context,
                actions: actions,
                title: mode,
                allowEmpty: mode == 'repost',
                sendWithPhotoOptions: (text, file, originalPhotos) =>
                    mode == 'comment'
                        ? actions.comment('123', text,
                            photo: file, originalPhotos: originalPhotos)
                        : actions.repost('123', text,
                            photo: file, originalPhotos: originalPhotos),
              );
            }
          },
          child: const Text('打开'),
        ));
      })));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加图片'));
      await _pumpUntil(
          tester, () => find.text(_converted).evaluate().isNotEmpty);
      expect(find.text(_converted), findsOneWidget);
      expect(selection?['maxWidth'], isNull);
      expect(selection?['maxHeight'], isNull);
      expect(selection?['imageQuality'], isNull);
      await tester.tap(find.byKey(const Key('composer-send')));
      await tester.pumpAndSettle();
      await _pumpUntil(tester, () => writes.isNotEmpty);
      expect(uploaded.single, orderedEquals(still));
      expect(source.lengthSync(), motion.length);
      expect(
          writes[switch (mode) {
            'post' => '/api/statuses/update',
            'comment' => '/api/comments/create',
            _ => '/api/statuses/repost',
          }]?['picId'],
          'still_id');

      final image = await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(uploaded.single);
        try {
          return (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      });
      expect((image!.width, image.height), (8, 8));
      image.dispose();
    });
  }

  test('ordinary JPEG staging enforces the 5 MiB and 25 MiB limits', () async {
    final directory = await Directory.systemTemp.createTemp('large-still-');
    addTearDown(() => directory.delete(recursive: true));
    final tooLarge = throwsA(isA<FeedException>().having(
      (error) => error.displayMessage,
      'message',
      Copy.composerPhotoTooLarge,
    ));
    const limit = OriginalPostDraft.maxPhotoBytes;
    const stagingLimit = OriginalPostDraft.maxOriginalPhotoBytes;
    for (final size in [
      limit,
      limit + 1024,
      stagingLimit,
      stagingLimit + 1024
    ]) {
      final source = await File('${directory.path}/normal.jpg')
          .writeAsBytes(_jpegAtSize(size));
      final picked = XFile(source.path);
      await expectLater(
        OriginalPostDraftStore.stagePhoto(picked, directory),
        tooLarge,
      );
      for (final preserveOriginal in [false, true]) {
        final staged = OriginalPostDraftStore.stagePhoto(picked, directory,
            maxBytes: stagingLimit, preserveOriginal: preserveOriginal);
        if (size >= stagingLimit) {
          await expectLater(staged, tooLarge);
        } else {
          expect(await (await staged).length(), size);
        }
      }
    }
  });

  test('ftyp-only and metadata-only Motion Photos yield the same still',
      () async {
    final directory = await Directory.systemTemp.createTemp('motion-variants-');
    addTearDown(() => directory.delete(recursive: true));
    final still = _smallJpeg();
    final source = File('${directory.path}/no-motion-suffix.jpg');
    for (final bytes in [
      _motionJpeg(still, hasXmp: false, movie: 32),
      [0xff, 0xd8, ..._motionXmp, ...still.skip(2)],
    ]) {
      await source.writeAsBytes(bytes);
      var converted = false;
      final staged = await OriginalPostDraftStore.stagePhoto(
          XFile(source.path), directory,
          onMotionPhotoStripped: () => converted = true);
      expect(await staged.readAsBytes(), orderedEquals(still));
      expect(converted, isTrue);
    }
  });

  test('ordinary XMP and embedded ftyp in a JPEG segment are preserved',
      () async {
    final directory = await Directory.systemTemp.createTemp('normal-jpeg-');
    addTearDown(() => directory.delete(recursive: true));
    final still = <int>[
      0xff,
      0xd8,
      ..._xmp('<rdf:Description dc:description="ordinary metadata"/>'),
      ..._segment(0xfe, ascii.encode('ftypisom')),
      ..._smallJpeg().skip(2),
    ];
    final source =
        await File('${directory.path}/normal.jpg').writeAsBytes(still);
    final staged = await OriginalPostDraftStore.stagePhoto(
        XFile(source.path), directory,
        onMotionPhotoStripped: () => fail('Plain JPEG was marked as motion'));
    expect(await staged.readAsBytes(), orderedEquals(still));
  });

  test('the retained JPEG size excludes the motion XMP and movie', () async {
    final directory = await Directory.systemTemp.createTemp('motion-limit-');
    addTearDown(() => directory.delete(recursive: true));
    final still = _jpegAtSize(_limit - 1);
    final source = await File('${directory.path}/near-limit.MP.jpg')
        .writeAsBytes(_motionJpeg(still, movie: 32));
    final staged =
        await OriginalPostDraftStore.stagePhoto(XFile(source.path), directory);
    expect(await staged.readAsBytes(), orderedEquals(still));
  });

  test('a large still passes after linked extended XMP is removed', () async {
    final directory = await Directory.systemTemp.createTemp('motion-xmp-');
    addTearDown(() => directory.delete(recursive: true));
    const id = '1234567890ABCDEF1234567890ABCDEF';
    final still = _jpegAtSize(_limit - 1);
    final main = _xmp('<rdf:Description xmpNote:HasExtendedXMP="$id" '
        'Camera:MotionPhoto="1"/>');
    final extension = _segment(0xe1, [
      ...ascii.encode('http://ns.adobe.com/xmp/extension/\x00$id'),
      0,
      0,
      4,
      0,
      0,
      0,
      0,
      0,
      ...Uint8List(1024),
    ]);
    final source =
        await File('${directory.path}/extended.MP.jpg').writeAsBytes([
      0xff,
      0xd8,
      ...extension,
      ...main,
      ...still.skip(2),
    ]);
    final staged =
        await OriginalPostDraftStore.stagePhoto(XFile(source.path), directory);
    expect(await staged.readAsBytes(), orderedEquals(still));
  });

  test('edit rejects a conflicting desktop snapshot of existing Live pids',
      () async {
    const original = {
      'idstr': '123',
      'user': {'idstr': '7'},
      'text_raw': '原文',
      'visible': {'type': 0},
      'pic_ids': ['livePid', 'normalPid'],
      'pics': [
        {
          'pid': 'livePid',
          'type': 'livephoto',
          'url': 'https://wx1.sinaimg.cn/large/live.jpg',
          'videoSrc': 'https://video.weibo.com/live.mp4',
        },
      ],
    };
    final actions = PostActionsApi(
      getJson: (uri) async => {
        'ok': 1,
        'data': uri.path == '/api/config'
            ? {'uid': '7', 'login': true, 'st': 'synthetic'}
            : original,
      },
      postForm: (_, __) async => fail('Unexpected mobile write'),
      desktopGetJson: (uri) async => uri.path == '/ajax/statuses/config'
          ? {'ok': 1, 'data': '7'}
          : {
              'ok': 1,
              'status': {
                'idstr': '123',
                'text_raw': '原文',
                'pic_ids': ['normalPid']
              },
            },
      desktopPostForm: (_, __) async => fail('Unexpected desktop write'),
    );
    await expectLater(
      actions.prepareEdit('123', expectedUid: '7'),
      throwsA(isA<FeedException>().having(
        (error) => error.displayMessage,
        'message',
        Copy.postEditUnavailable,
      )),
    );
  });

  for (final kind in ['desktop live', 'mobile live', 'ordinary']) {
    testWidgets(
        'edit $kind keeps the exact pid and shows only applicable warning',
        (tester) async {
      final isLive = kind != 'ordinary';
      const pid = 'original-Pid_123';
      const still = 'https://wx1.sinaimg.cn/large/original.jpg';
      const video = 'https://video.weibo.com/live.mp4';
      final original = <String, dynamic>{
        'idstr': '123',
        'user': {'idstr': '7', 'screen_name': '作者'},
        'text_raw': '原文',
        'visible': {'type': 6},
        'pic_ids': [pid, 'secondPid'],
        if (kind == 'mobile live')
          'pics': [
            {'pid': pid, 'url': still, 'type': 'livephoto', 'videoSrc': video}
          ],
      };
      final checked = <String, dynamic>{
        'idstr': '123',
        'text_raw': '原文',
        'pic_infos': {
          pid: {
            'type': kind == 'desktop live' ? 'livephoto' : 'pic',
            'large': {'url': still},
            if (kind == 'desktop live') 'video': video,
          },
        },
      };
      final writes = <(String, Map<String, String>)>[];
      var uploads = 0;
      final actions = PostActionsApi(
        getJson: (uri) async => {
          'ok': 1,
          'data': uri.path == '/api/config'
              ? {'uid': '7', 'login': true, 'st': 'synthetic'}
              : original,
        },
        postForm: (_, __) async => throw StateError('unexpected mobile write'),
        uploadPostPhoto: (_, __) async {
          uploads++;
          return {'ok': 1, 'pic_id': 'new_pid'};
        },
        desktopGetJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '7'}
            : {'ok': 1, 'status': checked},
        desktopPostForm: (uri, fields) async {
          writes.add((uri.path, fields));
          return {'ok': 1};
        },
      );
      final detail = PostDetailApi(
          getJson: (uri) async => {
                'ok': 1,
                'data': uri.path == '/statuses/show'
                    ? original
                    : {'data': [], 'max_id': 0},
              });

      await tester.pumpWidget(PostActions(
          api: actions,
          child: _app(
            PostDetailPage(initial: WeiboPost.fromJson(original), api: detail),
          )));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑微博'));
      await tester.pumpAndSettle();
      expect(find.byType(ActionComposer), findsOneWidget);
      expect(find.text(_editWarning), isLive ? findsOneWidget : findsNothing);
      expect(find.byIcon(Icons.add_photo_alternate_outlined), findsNothing);
      await tester.enterText(find.byType(TextField), '修改正文');
      await tester.tap(find.byKey(const Key('composer-send')));
      await tester.pumpAndSettle();
      expect(writes.single.$1, '/ajax/statuses/modify');
      expect(writes.single.$2['pic_id'],
          '[{"pid":"original-Pid_123"},{"pid":"secondPid"}]');
      expect(writes.single.$2['content'], '修改正文');
      expect(uploads, 0);
    });
  }
}
