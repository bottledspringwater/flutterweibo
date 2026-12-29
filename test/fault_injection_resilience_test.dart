import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/media_saver.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/reading/offline_database.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/settings/official_profile_page.dart';
import 'package:flutterweibo/settings/official_profile_settings.dart';

import 'official_profile_test.dart' show profileFixture;

const _jpeg = [255, 216, 255, 217];
const _desktopIdentity = {'ok': 1, 'data': '1'};

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: home,
    );

Future<Directory> _tempDirectory() async {
  final directory = await Directory.systemTemp.createTemp('weibo-fault-');
  addTearDown(() => directory.delete(recursive: true));
  return directory;
}

void main() {
  for (final kind in [MessageKind.comments, MessageKind.likes]) {
    testWidgets('R02 ${kind.name}: timed-out source does not report empty',
        (tester) async {
      final timeout = Completer<Map<String, dynamic>>();
      var desktopCalls = 0, mobileCalls = 0;
      final api = MessagesApi(
        getJson: (_) async {
          mobileCalls++;
          return {'ok': 1, 'data': []};
        },
        getDesktopJson: (uri) async {
          if (uri.path == '/ajax/statuses/config') return _desktopIdentity;
          if (++desktopCalls == 1) return timeout.future;
          expect(uri.queryParameters['max_id'], isNull);
          return {
            'ok': 1,
            'data': {
              'next_cursor': 0,
              kind == MessageKind.comments ? 'comments' : 'attitudes': [
                {
                  'id': '8',
                  'text': 'Recovered notification',
                  'user': {'id': '2', 'screen_name': 'Source'}
                }
              ]
            }
          };
        },
      );
      await tester.pumpWidget(_app(MessagesPage(
        kind: kind,
        api: api,
        onLogin: () async {},
        sessionGeneration: () => 0,
      )));
      await tester.pump();
      expect((mobileCalls, desktopCalls), (0, 1));
      timeout.completeError(TimeoutException('desktop response lost'));
      await tester.pumpAndSettle();

      expect(find.text('No notifications yet'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      final callsAfterTimeout = (mobileCalls, desktopCalls);
      expect(callsAfterTimeout.$2, 1);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Recovered notification'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(desktopCalls, 2);
      expect(mobileCalls, callsAfterTimeout.$1);
    });
  }

  testWidgets(
      'R02 a partial page retains rows and retries only the failed source',
      (tester) async {
    var mobileCalls = 0, desktopCalls = 0;
    Map<String, dynamic> note(String id, String text) => {
          'id': id,
          'text': text,
          'user': {'id': '2', 'screen_name': 'Source'}
        };
    final api = MessagesApi(
      getJson: (_) async {
        mobileCalls++;
        return {
          'ok': 1,
          'data': {
            'maxPage': 1,
            'data': [note('7', 'Loaded notification')]
          },
        };
      },
      getDesktopJson: (uri) async {
        if (uri.path == '/ajax/statuses/config') return _desktopIdentity;
        if (++desktopCalls <= 2) {
          throw const FeedException(Copy.requestTimedOutCheckYourConnectionAnd);
        }
        return {
          'ok': 1,
          'data': {
            'attitudes': [note('8', 'Recovered notification')],
            'next_cursor': 0
          }
        };
      },
    );
    await tester.pumpWidget(_app(MessagesPage(
      kind: MessageKind.likes,
      api: api,
      onLogin: () async {},
      sessionGeneration: () => 0,
    )));
    await tester.pumpAndSettle();
    expect(find.text('Loaded notification'), findsOneWidget);
    expect(find.text('No notifications yet'), findsNothing);
    expect((mobileCalls, desktopCalls), (1, 2));
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Loaded notification'), findsOneWidget);
    expect(find.text('Recovered notification'), findsOneWidget);
    expect((mobileCalls, desktopCalls), (1, 3));
  });

  for (final publish in [true, false]) {
    testWidgets(
        'R03 ${publish ? 'publish' : 'comment'}: timed-out submission preserves input and sends once',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      const secure = FlutterSecureStorage();
      final draftStore = OriginalPostDraftStore(secure, '1');
      final result = Completer<Map<String, dynamic>>();
      final requests = <({String path, String? text})>[];
      final api = PostActionsApi(
        getJson: (_) async => {
          'ok': 1,
          'data': {'login': true, 'uid': '1', 'st': 'synthetic'}
        },
        postForm: (uri, fields) {
          requests.add((path: uri.path, text: fields['content']));
          return result.future;
        },
      );
      await tester.pumpWidget(_app(ActionComposer(
        title: 'Compose',
        interaction: !publish,
        original: publish ? const OriginalPostDraft() : null,
        store: publish ? draftStore : null,
        onDraftChanged: publish ? draftStore.save : null,
        sendOriginal: publish
            ? (draft) => api.publish(draft.text, expectedUid: '1')
            : null,
        send: publish ? null : (text) => api.comment('2', text),
      )));
      const text = 'Keep this input';
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
      final send = find.byKey(const ValueKey('composer-send'));
      await tester.tap(send);
      await tester.pump();
      final path = publish ? '/api/statuses/update' : '/api/comments/create';
      expect(requests, [(path: path, text: text)]);

      // While the transport is pending, another tap cannot send again.
      await tester.tap(send);
      await tester.pump();
      result.completeError(TimeoutException('result lost after submit'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 35));
      expect(requests, [(path: path, text: text)]);
      expect(find.text('Sending failed. Check the result before trying again.'),
          findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
          text);
      if (publish) {
        expect((await secure.readAll()).values.single, contains(text));
      }
    });
  }

  testWidgets('R08 profile timeout keeps edit and blocks resend until refresh',
      (tester) async {
    final result = Completer<Map<String, dynamic>>();
    final writes = <Map<String, dynamic>>[];
    final settings = OfficialProfileSettings(
      owner: () => ('1', 1, 2),
      getJson: (uri) async => uri.path == '/ajax/statuses/config'
          ? _desktopIdentity
          : profileFixture(),
      guardedPostJson: (_, fields, beforeSend) {
        beforeSend();
        writes.add(Map.of(fields));
        return result.future;
      },
    );
    addTearDown(settings.dispose);
    await tester.pumpWidget(_app(OfficialProfilePage(settings: settings)));
    await tester.pumpAndSettle();
    final edit = find.byKey(const ValueKey('profile-edit-description'));
    await tester.tap(edit);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Keep this biography');
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(writes.single['description'], 'Keep this biography');

    result.completeError(TimeoutException('result lost after submit'));
    await tester.pumpAndSettle();
    expect(settings.writeUnconfirmed, isTrue);
    await tester.tap(edit, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Keep this biography');
    expect(writes, hasLength(1));
  });

  test('R11 disk-full promotion removes staged bytes and keeps SQLite intact',
      () async {
    final directory = await _tempDirectory();
    final store = _FullDiskAtCommit(directory)..owner.value = '1';
    addTearDown(store.close);
    await store.initializeStorage();
    const snapshot = {'text': 'Existing offline data'};
    await store.saveFeatureSnapshot('1', 'existing', snapshot);
    final cache = MediaCache(store,
        fetch: (_) async => MediaResponse(
              bytes: Stream.value(_jpeg),
              contentType: 'image/jpeg',
              length: _jpeg.length,
            ));
    const url = 'https://wx1.sinaimg.cn/large/fault.jpg';

    await expectLater(
        cache.obtain('1', url), throwsA(isA<FileSystemException>()));
    expect(store.rejectedSize, _jpeg.length);
    expect(await store.rejected!.exists(), isFalse);
    expect(await cache.cached('1', url), isNull);
    expect(await store.loadFeatureSnapshot('1', 'existing'), snapshot);
    final database = OfflineDatabase('${directory.path}/offline-v2/content.db');
    addTearDown(database.close);
    expect(await (await database.database).rawQuery('PRAGMA integrity_check'), [
      {'integrity_check': 'ok'}
    ]);

    store.full = false;
    final recovered = await cache.obtain('1', url, protect: true);
    expect(await recovered!.readAsBytes(), _jpeg);
    expect((await cache.cached('1', url))!.path, recovered.path);
    expect(await store.loadFeatureSnapshot('1', 'existing'), snapshot);
    final leftovers = await directory
        .list(recursive: true)
        .where((f) => f.path.endsWith('.tmp'))
        .toList();
    expect(leftovers, isEmpty);
  });

  for (final fail in [false, true]) {
    test('R06 share holds the temporary file until callback (failure=$fail)',
        () async {
      final directory = await _tempDirectory();
      final store = ReadingStore(
          directory: () async => directory,
          attachmentFetch: (_, __) async => MediaResponse(
                bytes: Stream.value(_jpeg),
                contentType: 'image/jpeg',
                length: _jpeg.length,
              ))
        ..owner.value = '1';
      addTearDown(store.close);
      const url = 'https://attachment.api.weibo.com/2/mss/msget?fid=synthetic';
      final delivered = Completer<File>();
      final callback = Completer<void>();
      final saver = MediaSaver(directory: () async => directory, store: store);
      final share = saver.withDownloadedFile(url, (file, mime) {
        expect(mime, 'image/jpeg');
        delivered.complete(file);
        return callback.future;
      });
      final file = await delivered.future;
      expect(await file.readAsBytes(), _jpeg);
      expect(await file.parent.exists(), isTrue);
      if (fail) {
        final outcome = expectLater(share, throwsA(isA<PlatformException>()));
        callback
            .completeError(PlatformException(code: 'synthetic_share_failure'));
        await outcome;
      } else {
        callback.complete();
        await share;
      }
      expect(await file.exists(), isFalse);
      expect(await file.parent.exists(), isFalse);
      expect(await (await store.media.cached('1', url))!.readAsBytes(), _jpeg);
    });
  }
}

class _FullDiskAtCommit extends ReadingStore {
  _FullDiskAtCommit(Directory root) : super(directory: () async => root);
  bool full = true;
  File? rejected;
  int? rejectedSize;

  @override
  Future<File> commitMedia(
    String uid,
    String url,
    File temporary,
    String job,
    int generation, {
    required bool video,
    bool attachment = false,
    bool Function()? isActive,
    void Function(File)? onCommit,
  }) async {
    if (full) {
      rejected = temporary;
      rejectedSize = await temporary.length();
      throw FileSystemException('Synthetic failed write', temporary.path,
          const OSError('No space left on device', 28));
    }
    return super.commitMedia(uid, url, temporary, job, generation,
        video: video,
        attachment: attachment,
        isActive: isActive,
        onCommit: onCommit);
  }
}
