import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutterweibo/settings/photo_exif_settings.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/detail/photo_upload_processor.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/feed/feed_data.dart';

void main() {
  test(
      'missing chat send acknowledgement is unconfirmed rather than a normal retryable rejection',
      () async {
    final dir = await Directory.systemTemp.createTemp('chat-ack-');
    addTearDown(() => dir.delete(recursive: true));
    final photo =
        await File('${dir.path}/p.gif').writeAsBytes('GIF89a'.codeUnits);
    final api = PostActionsApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {'login': true, 'uid': '1', 'st': 't'}
            },
        uploadChatPhoto: (_, __, ___, {required bool group}) async => {
              'ok': 1,
              'data': {'fids': 'fid'}
            },
        postForm: (_, __) async => {});
    await expectLater(
        api.sendChat('2', '', group: false, photo: photo, expectedUid: '1'),
        throwsA(isA<FeedException>().having((e) => e.displayMessage,
            'unconfirmed', Copy.deliveryCouldNotBeConfirmedRefreshThe)));
  });

  test('chat image-only sends omit content and invalid photos never upload',
      () async {
    final dir = await Directory.systemTemp.createTemp('chat-image-only-');
    addTearDown(() => dir.delete(recursive: true));
    final photo =
        await File('${dir.path}/image.gif').writeAsBytes('GIF89a'.codeUnits);
    var uploads = 0;
    final sent = <Map<String, String>>[];
    final api = PostActionsApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {'login': true, 'uid': '1', 'st': 'token'}
            },
        uploadChatPhoto: (file, token, target, {required bool group}) async {
          uploads++;
          return {
            'ok': 1,
            'data': {'fids': 'fid'}
          };
        },
        postForm: (_, data) async {
          sent.add(data);
          return {'ok': 1};
        });
    await api.sendChat('2', '', group: false, photo: photo, expectedUid: '1');
    expect(sent.single.containsKey('content'), false);
    final oversized = await File('${dir.path}/large.jpg')
        .writeAsBytes(List.filled(5 * 1024 * 1024, 0));
    await expectLater(
        api.sendChat('2', '', group: false, photo: oversized, expectedUid: '1'),
        throwsA(isA<FeedException>()));
    final wrong = await File('${dir.path}/invalid.webp').writeAsBytes([1]);
    await expectLater(
        api.sendChat('2', '', group: false, photo: wrong, expectedUid: '1'),
        throwsA(isA<FeedException>()));
    await expectLater(
        api.sendChat('2', '', group: false, photo: photo, expectedUid: '3'),
        throwsA(isA<FeedException>()));
    expect(uploads, 1);
  });

  for (final group in [false, true]) {
    test(
        'chat photo uses private upload and fids without a post membership check (group=$group)',
        () async {
      final dir = await Directory.systemTemp.createTemp('chat-photo-action-');
      addTearDown(() => dir.delete(recursive: true));
      final photo = await File('${dir.path}/photo.png')
          .writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10]);
      var uploads = 0;
      final writes = <Map<String, String>>[];
      final api = PostActionsApi(getJson: (uri) async {
        expect(uri.path, '/api/config');
        return {
          'ok': 1,
          'data': {'login': true, 'uid': '1', 'st': 'token'}
        };
      }, uploadChatPhoto: (file, token, target, {required bool group}) async {
        expect(file.path, photo.path);
        expect(token, 'token');
        expect(target, '2');
        uploads++;
        return {
          'ok': 1,
          'data': {'fids': 'file-id'}
        };
      }, postForm: (uri, fields) async {
        expect(uri.path, group ? '/api/groupchat/send' : '/api/chat/send');
        writes.add(fields);
        return {'ok': 1};
      });
      await api.sendChat('2', ' caption ',
          group: group, photo: photo, expectedUid: '1');
      expect(uploads, 1);
      expect(writes.single, {
        group ? 'gid' : 'uid': '2',
        'content': 'caption',
        'media_type': '1',
        'fids': 'file-id',
        'st': 'token'
      });
    });
  }
  test(
      'chat rejects a missing file id and an account change after upload before sending',
      () async {
    final dir = await Directory.systemTemp.createTemp('chat-photo-guard-');
    addTearDown(() => dir.delete(recursive: true));
    final photo = await File('${dir.path}/a.jpg').writeAsBytes([255, 216, 255]);
    var generation = 0, mode = 0, writes = 0;
    final api = PostActionsApi(
        generation: () => generation,
        getJson: (_) async => {
              'ok': 1,
              'data': {'login': true, 'uid': '1', 'st': 'token'}
            },
        uploadChatPhoto: (file, token, target, {required bool group}) async {
          if (mode == 1) generation++;
          return {
            'ok': 1,
            'data': {if (mode == 1) 'fids': 'fid'}
          };
        },
        postForm: (_, __) async {
          writes++;
          return {'ok': 1};
        });
    await expectLater(
        api.sendChat('2', '', group: false, photo: photo, expectedUid: '1'),
        throwsA(isA<FeedException>()));
    mode = 1;
    await expectLater(
        api.sendChat('2', '', group: false, photo: photo, expectedUid: '1'),
        throwsA(isA<FeedException>()));
    expect(writes, 0);
  });

  test(
      'Weibo blocking requires matching signed-in accounts and blocks all three categories',
      () async {
    var desktopUid = '456';
    final writes = <Map<String, String>>[];
    final api = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': true, 'uid': '123'}
      },
      postForm: (_, __) async =>
          throw StateError('Mobile cannot write a desktop block'),
      desktopGetJson: (_) async => {'ok': 1, 'data': desktopUid},
      desktopPostForm: (uri, body) async {
        expect(uri.host, 'weibo.com');
        expect(uri.path, '/ajax/statuses/filterUser');
        writes.add(body);
        return {'ok': 1};
      },
    );
    await expectLater(api.blockUser('999'), throwsA(isA<FeedException>()));
    expect(writes, isEmpty);

    desktopUid = '123';
    await expectLater(api.blockUser('123'), throwsA(isA<FeedException>()));
    expect(writes, isEmpty);

    await api.blockUser('999');
    expect(writes.single,
        {'uid': '999', 'status': '1', 'interact': '1', 'follow': '1'});
  });

  test('writes exact endpoint fields with current csrf token', () async {
    final calls = <(String, Map<String, String>)>[];
    final api = PostActionsApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {'login': true, 'st': 'synthetic'}
            },
        postForm: (uri, body) async {
          calls.add((uri.path, body));
          return {'ok': 1};
        });
    await api.comment('123', ' hello ');
    await api.repost('123', '');
    await api.setLiked('123', true);
    await api.setLiked('123', false);
    expect(calls.map((c) => c.$1), [
      '/api/comments/create',
      '/api/statuses/repost',
      '/api/attitudes/create',
      '/api/attitudes/destroy'
    ]);
    expect(
        calls.first.$2, {'mid': '123', 'content': 'hello', 'st': 'synthetic'});
    expect(calls[1].$2['content'], '转发微博');
    expect(calls[2].$2['attitude'], 'heart');
  });
  test('publish sends original text without a target post ID', () async {
    final api = PostActionsApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {'login': true, 'st': 'synthetic'}
            },
        postForm: (uri, body) async {
          expect(uri.path, '/api/statuses/update');
          expect(body, {'content': '正文', 'st': 'synthetic'});
          return {'ok': 1};
        });
    await api.publish(' 正文 ');
  });

  test('uploads in attachment order and sets the requested audience', () async {
    final uploads = <String>[];
    final writes = <Map<String, String>>[];
    final api = PostActionsApi(
      getJson: (uri) async => uri.path == '/api/users/show'
          ? {
              'ok': 1,
              'data': {'id': 123, 'mbrank': 1, 'mbtype': 2}
            }
          : {
              'ok': 1,
              'data': {'login': true, 'uid': '123', 'st': 'synthetic'}
            },
      uploadPostPhoto: (file, token) async {
        expect(token, 'synthetic');
        uploads.add(file.path);
        return {'pic_id': 'photo_${uploads.length}'};
      },
      postForm: (uri, body) async {
        expect(uri.path, '/api/statuses/update');
        expect(uploads, ['first.png', 'second.jpg']);
        writes.add(body);
        return {'ok': 1};
      },
    );
    await api.publish('  ',
        photos: [File('first.png'), File('second.jpg')],
        visibility: PostVisibility.onlyMe,
        expectedUid: '123');
    expect(writes.single, {
      'content': '分享图片',
      'picId': 'photo_1,photo_2',
      'visible': '1',
      'st': 'synthetic'
    });
  });

  for (final (label, requestOriginal, member, desktopMode) in [
    (
      'desktop UID mismatch sends photos only to mobile',
      false,
      false,
      'mismatch'
    ),
    ('original photos use desktop upload', true, true, 'success'),
    ('small member photos prefer desktop', false, true, 'success'),
    ('non-member photos work with mobile alone', false, false, 'absent'),
    (
      'desktop expiry allows posts but preserves the comment VIP error',
      false,
      false,
      'expired'
    ),
    (
      'small originals survive expired desktop sessions',
      true,
      false,
      'expired'
    ),
    ('non-member photos use desktop upload', false, false, 'success'),
  ]) {
    test(label, () async {
      final desktop = desktopMode == 'success';
      final directory = await Directory.systemTemp.createTemp('post-upload-');
      addTearDown(() => directory.delete(recursive: true));
      final bytes = base64Decode(
          'R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7');
      final photo =
          await File('${directory.path}/image.gif').writeAsBytes(bytes);
      var membershipChecks = 0;
      var ownershipChecks = 0;
      var desktopAttempts = 0;
      final writes = <Map<String, String>>[];
      final api = PostActionsApi(
        getJson: (uri) async {
          if (uri.path == '/api/users/show') {
            membershipChecks++;
            return {
              'ok': 1,
              'data': {
                'id': 123,
                'mbrank': member ? 1 : 0,
                'mbtype': member ? 2 : 0
              },
            };
          }
          return {
            'ok': 1,
            'data': {'login': true, 'uid': '123', 'st': 'token'},
          };
        },
        desktopGetJson: (uri) async {
          expect(uri.path, '/ajax/statuses/config');
          expect(uri.queryParameters, {'type': 'uid'});
          ownershipChecks++;
          return {'ok': 1, 'data': desktopMode == 'mismatch' ? 456 : 123};
        },
        postForm: (_, fields) async {
          writes.add(fields);
          return {'ok': 1};
        },
        uploadPreparedPostPhoto: (file, token,
            {preparedBytes, preparedFormat}) async {
          expect(desktop, isFalse);
          expect(file.path, photo.path);
          expect(token, 'token');
          expect(preparedBytes, orderedEquals(bytes));
          expect(preparedFormat, 'gif');
          return {'pic_id': 'mobile_pid'};
        },
        uploadDesktopPhoto: desktopMode == 'absent'
            ? null
            : (
                file, {
                required uid,
                original = false,
                preparedBytes,
                preparedFormat,
                maxBytes = 0,
              }) async {
                desktopAttempts++;
                if (!desktop)
                  throw const FeedException(Copy.logInToContinue,
                      needsSession: true);
                expect(file.path, photo.path);
                expect(uid, '123');
                expect(original, requestOriginal);
                expect(preparedBytes, orderedEquals(bytes));
                expect(preparedFormat, 'gif');
                expect(maxBytes, 25 * 1024 * 1024);
                return {'pic_id': 'desktop_pid'};
              },
      );
      await api.checkPhotoAccess(expectedUid: '123');
      expect(membershipChecks, 0);
      await api.publish('Draft',
          photos: [photo, photo], originalPhotos: requestOriginal);
      final pid = desktop ? 'desktop_pid' : 'mobile_pid';
      expect(writes.single['picId'], '$pid,$pid');
      expect(membershipChecks, 0);
      expect(ownershipChecks, desktopMode == 'absent' ? 0 : 1);
      expect(desktopAttempts, desktop || desktopMode == 'expired' ? 2 : 0);
      if (desktopMode == 'expired' && !requestOriginal) {
        await expectLater(
            api.comment('456', 'hi', photo: photo),
            throwsA(isA<FeedException>().having((e) => e.displayMessage,
                'mobile VIP failure', Copy.composerPhotoMembersOnly)));
        expect(desktopAttempts, 3);
        expect(membershipChecks, 1);
        expect(writes, hasLength(1));
      }
      if (desktopMode == 'absent') {
        await expectLater(api.checkPhotoAccess(commentAttachment: true),
            throwsA(isA<FeedException>()));
        await expectLater(api.comment('456', 'hi', photo: photo),
            throwsA(isA<FeedException>()));
        expect(membershipChecks, 2);
        expect(writes, hasLength(1));
      }
    });
  }

  test('desktop rejection retries oversized non-original as mobile JPEG',
      () async {
    final directory = await Directory.systemTemp.createTemp('post-retry-');
    addTearDown(() => directory.delete(recursive: true));
    final bytes = Uint8List(PhotoUploadProcessor.defaultMobileLimitBytes)
      ..setAll(0, [137, 80, 78, 71, 13, 10, 26, 10]);
    final photo = await File('${directory.path}/image.png').writeAsBytes(bytes);
    final jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]);
    final events = <String>[];
    NativePhotoCompressor.compressOverride =
        (_, {required maxLongEdge, required targetBytes}) async {
      events.add('compress');
      if (events.length == 1) return null;
      return (bytes: jpeg, format: 'jpg', width: 1, height: 1);
    };
    addTearDown(() {
      NativePhotoCompressor.compressOverride = null;
    });
    final api = PostActionsApi(
      getJson: (uri) async {
        expect(uri.path, '/api/config');
        return {
          'ok': 1,
          'data': {'login': true, 'uid': '123', 'st': 'token'}
        };
      },
      uploadDesktopPhoto: (_,
          {required uid,
          original = false,
          preparedBytes,
          preparedFormat,
          maxBytes = 0}) async {
        events.add('desktop');
        expect(preparedBytes!.length, bytes.length);
        return {'ok': 0, 'pid': 'rejected'};
      },
      uploadPreparedPostPhoto: (_, __, {preparedBytes, preparedFormat}) async {
        events.add('mobile');
        expect(preparedBytes, orderedEquals(jpeg));
        expect(preparedFormat, 'jpg');
        return {'pid': 'mobile'};
      },
      postForm: (_, fields) async {
        events.add('publish');
        expect(fields['picId'], 'mobile');
        return {'ok': 1};
      },
    );
    await api.publish('Draft', photos: [photo]);
    expect(events, ['compress', 'desktop', 'compress', 'mobile', 'publish']);
  });

  for (final scenario in ['large original', 'rate limit', 'session change']) {
    test('desktop failure prevents mobile retry on $scenario', () async {
      final directory = await Directory.systemTemp.createTemp('post-guard-');
      addTearDown(() => directory.delete(recursive: true));
      PhotoExifSettings.resetForTest(enabled: false);
      addTearDown(() => PhotoExifSettings.resetForTest());
      final bytes =
          Uint8List(scenario == 'large original' ? 5 * 1024 * 1024 : 32)
            ..setAll(0, ascii.encode('GIF89a'));
      final photo =
          await File('${directory.path}/photo.gif').writeAsBytes(bytes);
      var generation = 0;
      var desktopCalls = 0;
      var mobileCalls = 0;
      final api = PostActionsApi(
        desktopGeneration: () => generation,
        getJson: (_) async => {
          'ok': 1,
          'data': {'login': true, 'uid': '123', 'st': 'token'}
        },
        postForm: (_, __) async => fail('Unexpected post'),
        uploadDesktopPhoto: (_,
            {required uid,
            original = false,
            preparedBytes,
            preparedFormat,
            maxBytes = 0}) async {
          desktopCalls++;
          if (scenario == 'session change') generation++;
          throw FeedException(Copy.logInToContinue,
              needsSession: true, rateLimited: scenario == 'rate limit');
        },
        uploadPreparedPostPhoto: (_, __,
            {preparedBytes, preparedFormat}) async {
          mobileCalls++;
          return {'pid': 'mobile'};
        },
      );
      await expectLater(
          api.publish('Draft',
              photos: [photo], originalPhotos: scenario == 'large original'),
          throwsA(isA<FeedException>().having(
              (e) => e.displayMessage,
              'message',
              scenario == 'session change'
                  ? Copy.yourLoginHasChangedTryAgain
                  : Copy.logInToContinue)));
      expect(desktopCalls, 1);
      expect(mobileCalls, 0);
    });
  }

  test('failed uploads and account changes prevent publishing', () async {
    var uploads = 0;
    final api = PostActionsApi(
      getJson: (uri) async => uri.path == '/api/users/show'
          ? {
              'ok': 1,
              'data': {'id': 123, 'mbrank': 1, 'mbtype': 2}
            }
          : {
              'ok': 1,
              'data': {'login': true, 'uid': '123', 'st': 'synthetic'}
            },
      uploadPostPhoto: (file, token) async {
        uploads++;
        return uploads == 1 ? {'pic_id': 'photo_1'} : {'ok': 0};
      },
      postForm: (_, __) async => fail('No post should have been submitted'),
    );
    await expectLater(
        api.publish('Draft', photos: [File('first.png')], expectedUid: '456'),
        throwsA(isA<FeedException>()));
    expect(uploads, 0);
    await expectLater(
        api.publish('Draft',
            photos: [File('first.png'), File('second.jpg')],
            visibility: PostVisibility.friends,
            expectedUid: '123'),
        throwsA(isA<FeedException>()));
    expect(uploads, 2);
  });

  test('member attaches one photo to comments, replies and reposts', () async {
    final writes = <(String, Map<String, String>)>[];
    final api = PostActionsApi(
      getJson: (uri) async => uri.path == '/api/users/show'
          ? {
              'ok': 1,
              'data': {'idstr': '123', 'mbrank': 1, 'mbtype': 2}
            }
          : {
              'ok': 1,
              'data': {'login': true, 'uid': '123', 'st': 'token'}
            },
      uploadPostPhoto: (_, __) async => {'pic_id': 'photo_1'},
      postForm: (uri, body) async {
        writes.add((uri.path, body));
        return {'ok': 1};
      },
    );
    final photo = File('photo.jpg');
    await api.comment('456', '', photo: photo);
    await api.reply('456', '789', '', photo: photo);
    await api.repost('456', '', photo: photo);
    expect(writes.map((item) => item.$1), [
      '/api/comments/create',
      '/api/comments/reply',
      '/api/statuses/repost',
    ]);
    expect(writes[0].$2,
        {'mid': '456', 'content': '图片评论', 'picId': 'photo_1', 'st': 'token'});
    expect(writes[1].$2['cid'], '789');
    expect(writes[1].$2['picId'], 'photo_1');
    expect(writes[2].$2['content'], '转发微博');
    expect(writes[2].$2['picId'], 'photo_1');
  });

  test('non-members can send text but cannot attach comment photos', () async {
    var writes = 0;
    final api = PostActionsApi(
      getJson: (uri) async => uri.path == '/api/users/show'
          ? {
              'ok': 1,
              'data': {'id': 123, 'mbrank': 0, 'mbtype': 0}
            }
          : {
              'ok': 1,
              'data': {'login': true, 'uid': '123', 'st': 'token'}
            },
      uploadPostPhoto: (_, __) async => fail('Non-member must not upload'),
      postForm: (_, __) async {
        writes++;
        return {'ok': 1};
      },
    );
    await expectLater(api.comment('456', 'hi', photo: File('photo.jpg')),
        throwsA(isA<FeedException>()));
    expect(writes, 0);
    await api.comment('456', 'hi');
    expect(writes, 1);
  });

  test('guest or changed session cannot write', () async {
    var writes = 0;
    var version = 0;
    final api = PostActionsApi(
        generation: () => version,
        getJson: (_) async {
          version++;
          return {
            'ok': 1,
            'data': {'login': true, 'st': 'synthetic'}
          };
        },
        postForm: (_, __) async {
          writes++;
          return {'ok': 1};
        });
    await expectLater(api.setLiked('123', true), throwsA(isA<FeedException>()));
    expect(writes, 0);
    final guest = PostActionsApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {'login': false}
            },
        postForm: (_, __) async {
          writes++;
          return {'ok': 1};
        });
    await expectLater(
        guest.comment('123', 'test'), throwsA(isA<FeedException>()));
    expect(writes, 0);
  });
  test('no repeated write while pending and no automatic retry on failure',
      () async {
    var writes = 0;
    final gate = Completer<Map<String, dynamic>>();
    final api = PostActionsApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {'login': true, 'st': 'synthetic'}
            },
        postForm: (_, __) {
          writes++;
          return gate.future;
        });
    final pending = api.comment('123', 'test');
    await Future<void>.delayed(Duration.zero);
    await expectLater(
        api.comment('123', 'test'), throwsA(isA<FeedException>()));
    gate.complete({'ok': 0, 'msg': 'blocked'});
    await expectLater(pending, throwsA(isA<FeedException>()));
    expect(writes, 1);
  });
}
