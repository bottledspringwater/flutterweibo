import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/detail/post_action_button.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/keyword_filters.dart';
import 'package:flutterweibo/feed/timeline_image_settings.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_language.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/messages/chat_media_bubbles.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/navigation/app_theme.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/tab_swipe_settings.dart';
import 'package:flutterweibo/profile/subscription_store.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/reading/reading_text_settings.dart';
import 'package:flutterweibo/sharing/share_menu.dart';
import 'package:flutterweibo/settings/backup/backup_payload.dart';
import 'package:flutterweibo/settings/backup/backup_provider.dart';
import 'package:flutterweibo/settings/backup/backup_settings.dart';
import 'package:flutterweibo/ui/app_ui.dart';

import 'video_viewer_test.dart' show TestVideoPlatform;

Widget stageJApp(Widget home, {double scale = 1, bool pureBlack = false}) =>
    MaterialApp(
      theme: buildAppTheme(pureBlack ? Brightness.dark : Brightness.light,
          pureBlack: pureBlack),
      locale: const Locale('zh'),
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
          accessibleNavigation: true,
        ),
        child: child!,
      ),
      home: home,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('backup schema rejects secrets, malformed values and future versions',
      () {
    final fixture = backupFixture();
    expect(jsonDecode(BackupPayload.fromJson(fixture).encode()), fixture);
    for (final invalid in [
      {...fixture, 'schemaVersion': 2},
      {...fixture, 'cookie': 'SUB=private'},
      {
        ...fixture,
        'preferences': {...fixture['preferences'] as Map, 'timelinePages': 9}
      },
      {
        ...fixture,
        'boards': {
          'pins': ['../../file'],
          'order': [],
          'default': null
        }
      },
      {
        ...fixture,
        'subscriptions': {
          'includeSpecial': false,
          'users': [
            {'id': '8', 'name': 'Example', 'token': 'secret'}
          ]
        }
      },
    ]) {
      expect(() => BackupPayload.fromJson(invalid), throwsFormatException);
    }
  });

  test(
      'merge keeps existing collections and overwrite uses snapshot collections',
      () {
    final current = BackupPayload.fromJson(backupFixture(word: 'local'));
    final imported = BackupPayload.fromJson(backupFixture(word: 'incoming'));
    expect(current.merge(imported).filters.words, ['local', 'incoming']);
    expect(imported.filters.words, ['incoming']);
  });

  test('iCloud round-trips typed payload and reports Files fallback', () async {
    const channel = MethodChannel('weibo/cloud_backup');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final data = <String, String>{};
    const id = '20261203T120000000Z-1234abcd';
    var available = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map?;
      return switch (call.method) {
        'checkAvailability' => available,
        'save' => () {
            data[id] = args!['json'] as String;
            return {'id': id, 'createdAt': 1796299200000};
          }(),
        'list' => [
            if (data.containsKey(id)) {'id': id, 'createdAt': 1796299200000}
          ],
        'load' => data[args!['id']],
        'delete' => data.remove(args!['id']) != null,
        _ => throw UnsupportedError(call.method),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const provider = ICloudBackupProvider();
    expect(await provider.checkAvailability(), BackupAvailability.available);
    final snapshot =
        await provider.saveSnapshot(BackupPayload.fromJson(backupFixture()));
    expect((await provider.listSnapshots()).single.id, snapshot.id);
    expect((await provider.loadSnapshot(id)).filters.words, ['example']);
    await provider.deleteSnapshot(id);
    expect(await provider.listSnapshots(), isEmpty);
    available = false;
    expect(
        await provider.checkAvailability(), BackupAvailability.filesFallback);
  });

  test('local backup file round-trips JSON and rejects invalid keys', () async {
    final folder = await Directory.systemTemp.createTemp('stage-j-backup-');
    addTearDown(() => folder.delete(recursive: true));
    final provider = LocalFileBackupProvider(directory: () async => folder);
    final snapshot =
        await provider.saveSnapshot(BackupPayload.fromJson(backupFixture()));
    expect(await provider.checkAvailability(), BackupAvailability.available);
    expect((await provider.listSnapshots()).single.id, snapshot.id);
    expect(
        (await provider.loadSnapshot(snapshot.id)).filters.words, ['example']);
    await expectLater(
        provider.loadSnapshot('../outside'), throwsFormatException);
    await provider.deleteSnapshot(snapshot.id);
    expect(await provider.listSnapshots(), isEmpty);
  });

  test('Files export and import release temporary copies', () async {
    const files = MethodChannel('weibo/chat_files');
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final folder = await Directory.systemTemp.createTemp('stage-j-files-');
    addTearDown(() => folder.delete(recursive: true));
    messenger.setMockMethodCallHandler(paths, (_) async => folder.path);
    addTearDown(() {
      messenger.setMockMethodCallHandler(paths, null);
      messenger.setMockMethodCallHandler(files, null);
    });
    final picked = File('${folder.path}/picker-copy.json');
    final payload = BackupPayload.fromJson(backupFixture());
    String? exportPath;
    messenger.setMockMethodCallHandler(files, (call) async {
      if (call.method == 'export') {
        final args = call.arguments as Map;
        exportPath = args['path'] as String;
        expect(args['name'], endsWith('.json'));
        await picked.writeAsString(await File(exportPath!).readAsString());
        return true;
      }
      expect(call.method, 'pick');
      expect(call.arguments, {'type': 'json'});
      return {'path': picked.path, 'name': 'backup.json'};
    });
    const provider = LocalFileBackupProvider();
    expect(await provider.exportDocument(payload), isTrue);
    expect(await File(exportPath!).exists(), isFalse);
    expect((await provider.importDocument())?.toJson(), payload.toJson());
    expect(await picked.exists(), isFalse);
  });

  test(
      'restore applies live settings, keeps secrets out, and rolls back failures',
      () async {
    const storage = FlutterSecureStorage();
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.session.cookies': 'SUB=SECRET'});
    final subscriptions = SubscriptionStore(uid: '1');
    final filters = KeywordFilters();
    final images = TimelineImageSettings();
    final reading = ReadingTextSettings();
    final theme = AppTheme();
    final language = AppLanguage();
    addTearDown(() {
      subscriptions.dispose();
      filters.dispose();
      images.dispose();
      reading.dispose();
      theme.dispose();
      language.dispose();
    });
    await subscriptions.setSubscribed((
      id: '99',
      name: 'Local author',
      avatar: 'https://wx1.sinaimg.cn/avatar.png?token=SECRET',
      special: null,
      identity: const UserIdentity(),
    ), true);
    await filters.add('local');
    var boards = (
      pins: ['latest'],
      order: ['latest'],
      defaultBoard: 'latest' as String?
    );
    var pages = 1;
    var failNextLimit = false;
    final service = BackupSettings(
      subscriptions: subscriptions,
      filters: filters,
      readingText: reading,
      images: images,
      readBoards: () => boards,
      writeBoards: (value) async {
        boards = value;
      },
      readPageLimit: () => pages,
      writePageLimit: (value) async {
        if (failNextLimit) {
          failNextLimit = false;
          throw StateError('Disk write failed');
        }
        pages = value;
      },
      isCurrent: () => true,
      theme: theme,
      language: language,
    );
    await TabSwipeSettings.setEnabled(true);
    addTearDown(() => TabSwipeSettings.setEnabled(true));
    final captured = await service.capture();
    expect(captured.encode(), isNot(contains('SECRET')));
    expect(captured.preferences.tabHorizontalSwipe, isTrue);
    expect(captured.encode(), contains('"tabHorizontalSwipe":true'));
    final legacy = backupFixture(word: 'imported');
    final incoming = BackupPayload.fromJson({
      ...legacy,
      'preferences': {
        ...legacy['preferences'] as Map,
        'videoSubtitleMode': 'translated',
        'homeHorizontalSwipe': false,
        'messagesHorizontalSwipe': true,
        'profileHorizontalSwipe': true,
      },
    });
    failNextLimit = true;
    await expectLater(service.restore(incoming, BackupRestoreMode.overwrite),
        throwsStateError);
    expect((await service.capture()).toJson(), captured.toJson());
    expect(subscriptions.users.single.avatar, endsWith('token=SECRET'));
    await service.restore(incoming, BackupRestoreMode.merge);
    expect(filters.value, ['local', 'imported']);
    expect(subscriptions.users.map((user) => user.id), ['99', '8']);
    expect(boards.defaultBoard, 'following');
    expect(pages, 3);
    expect(theme.pureBlack, isTrue);
    expect(reading.value, ReadingTextSize.large);
    expect(language.selection, 'zh');
    expect(TabSwipeSettings.enabled.value, isFalse);
    await service.restore(
        BackupPayload.fromJson(legacy), BackupRestoreMode.merge);
    expect(TabSwipeSettings.enabled.value, isFalse);
    expect((await service.capture()).preferences.videoSubtitleMode?.name,
        'translated');
    await service.restore(incoming, BackupRestoreMode.overwrite);
    expect((await service.capture()).toJson(), {
      ...incoming.toJson(),
      'preferences': {
        ...captured.toJson()['preferences'] as Map,
        ...incoming.toJson()['preferences'] as Map,
      },
    });
    expect(await storage.read(key: 'weibo.session.cookies'), 'SUB=SECRET');
  });

  test('opaque attachment cache is opened with a typed playback copy',
      () async {
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final folder =
        await Directory.systemTemp.createTemp('stage-j-typed-media-');
    messenger.setMockMethodCallHandler(paths, (_) async => folder.path);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(paths, null);
      await folder.delete(recursive: true);
    });
    final source =
        await File('${folder.path}/cache.bin').writeAsBytes([17, 24, 31]);
    var releases = 0;
    final lease = await prepareChatPlaybackFile(
      MediaFileLease(source, () => releases++),
      'm4a',
      () => true,
    );
    expect(lease.file.path, endsWith('.m4a'));
    expect(await lease.file.readAsBytes(), [17, 24, 31]);
    expect(releases, 1);
    lease.release();
    for (var attempt = 0;
        attempt < 10 && await lease.file.exists();
        attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(await lease.file.exists(), isFalse);
    expect(await source.exists(), isTrue);
  });

  test(
      'one chat voice player is active and unsupported audio releases its file',
      () async {
    final platform = TestVideoPlatform();
    final original = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = platform;
    final first = ChatVoicePlayback(), second = ChatVoicePlayback();
    var releases = 0;
    addTearDown(() async {
      await first.stop();
      await second.stop();
      first.dispose();
      second.dispose();
      VideoPlayerPlatform.instance = original;
      for (final stream in platform.streams.values) {
        await stream.close();
      }
    });
    Future<MediaFileLease> load(bool Function() current) async {
      expect(current(), isTrue);
      return MediaFileLease(File('/tmp/voice.m4a'), () => releases++);
    }

    await first.toggle('a', store: null, current: () => true, load: load);
    expect(first.isPlaying('a'), isTrue);
    await second.toggle('b', store: null, current: () => true, load: load);
    expect(first.isPlaying('a'), isFalse);
    expect(second.isPlaying('b'), isTrue);
    expect(releases, 1);
    await second.toggle('b', store: null, current: () => true, load: load);
    expect(second.isPlaying('b'), isFalse);
    platform.fail = true;
    await first.toggle('amr', store: null, current: () => true, load: load);
    expect(first.failed('amr'), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(releases, 3);
    expect(
        platform.sources
            .every((source) => source.sourceType == DataSourceType.file),
        isTrue);
  });

  testWidgets('image viewer opens Weibo QR posts and copies or translates OCR',
      (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const vision = MethodChannel('weibo/image_vision');
    const translation = MethodChannel('weibo/translation');
    var copied = '', translated = '';
    messenger.setMockMethodCallHandler(vision, (call) async {
      expect(call.arguments, {'path': '/tmp/stage-j.png'});
      return switch (call.method) {
        'scanBarcodes' => ['https://m.weibo.cn/detail/123'],
        'recognizeText' => '图片中的文字',
        _ => throw UnsupportedError(call.method),
      };
    });
    messenger.setMockMethodCallHandler(translation, (call) async {
      translated = call.arguments as String;
      return true;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData')
        copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() {
      for (final channel in [vision, translation, SystemChannels.platform]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
    });
    await tester.pumpWidget(stageJApp(
      PostActions(
        api: PostActionsApi(
            getJson: (_) async => {'ok': 0},
            postForm: (_, __) async => {'ok': 0}),
        child: ImageViewer(
          images: const [
            PostImage(
                thumbnailUrl: 'https://wx1.sinaimg.cn/stage-j.png',
                fullUrl: 'https://wx1.sinaimg.cn/stage-j.png')
          ],
          initialIndex: 0,
          visionFile: (_) async => File('/tmp/stage-j.png'),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.tap(find.text('识别图中二维码'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.widgetWithText(SelectableText, 'https://m.weibo.cn/detail/123'),
        findsOneWidget);
    await tester.tap(find.text('打开微博正文'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(
        tester.widget<PostDetailPage>(find.byType(PostDetailPage)).initial.id,
        '123');
    await tester.tap(find.descendant(
        of: find.byType(PostDetailPage), matching: find.byType(BackButton)));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.longPressAt(tester.getCenter(find.byType(PageView)));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.tap(find.text('提取图中文字'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.widgetWithText(SelectableText, '图片中的文字'), findsOneWidget);
    await tester.tap(find.text('复制全文'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(copied, '图片中的文字');
    await tester.tap(find.text('翻译'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(translated, '图片中的文字');
  });

  testWidgets('voice sheet starts, samples, and cancels the same recording',
      (tester) async {
    const channel = MethodChannel('weibo/audio_recorder');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final directory = Directory.systemTemp.createTempSync('stage-j-voice-');
    final recording = File('${directory.path}/voice.m4a');
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'start') recording.writeAsBytesSync([1, 2, 3]);
      if (call.method == 'cancel' && recording.existsSync())
        recording.deleteSync();
      return call.method == 'status' ? {'elapsedMs': 2100, 'peak': .6} : null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      directory.deleteSync(recursive: true);
    });
    await tester.pumpWidget(stageJApp(ChatThread(
      api: ChatApi(
        uid: '1',
        getJson: (_) async => {
          'ok': 1,
          'data': {'msgs': []}
        },
        sendText: (_, __) async {},
        sendFile: (_, __, ___, ____) async =>
            fail('Canceled voice must not send'),
      ),
      chat: stageJChat,
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chat-attachment-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('录制语音'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始录音'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('00:02'), findsOneWidget);
    expect(recording.existsSync(), isTrue);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.method),
        containsAllInOrder(['start', 'status', 'cancel']));
    expect(calls.map((call) => (call.arguments as Map)['session']).toSet(),
        hasLength(1));
    expect(recording.existsSync(), isFalse);
  });

  testWidgets(
      'recorded AAC uses the file send path and keeps an unconfirmed draft',
      (tester) async {
    const channel = MethodChannel('weibo/audio_recorder');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final folder = Directory.systemTemp.createTempSync('stage-j-voice-send-');
    final file = File('${folder.path}/voice.m4a');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'start') file.writeAsBytesSync([10, 20, 30]);
      return call.method == 'stop'
          ? {'path': file.path, 'elapsedMs': 800}
          : null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      folder.deleteSync(recursive: true);
    });
    var sends = 0;
    await tester.pumpWidget(stageJApp(ChatThread(
      chat: stageJChat,
      api: ChatApi(
        uid: '1',
        sendText: (_, __) async =>
            fail('Voice must use the attachment transport'),
        sendFile: (chat, audio, name, caption) async {
          expect(chat.id, '2');
          expect(audio.readAsBytesSync(), [10, 20, 30]);
          expect(name, endsWith('.m4a'));
          expect(caption, '配文');
          sends++;
          throw StateError('Unconfirmed');
        },
        getJson: (_) async => {
          'ok': 1,
          'data': {'msgs': []}
        },
      ),
    )));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '配文');
    await tester.tap(find.byKey(const Key('chat-attachment-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('录制语音'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始录音'));
    await tester.pump();
    await tester.tap(find.text('发送'));
    await tester.pumpAndSettle();
    expect(sends, 1);
    expect(find.text('发送未确认，请刷新聊天记录后再试'), findsOneWidget);
    expect(file.existsSync(), isTrue);
    await tester.runAsync(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      for (var attempt = 0; attempt < 10 && file.existsSync(); attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(file.existsSync(), isFalse);
  });

  testWidgets('thread renders audio MIME as voice and opens video fullscreen',
      (tester) async {
    await tester.pumpWidget(stageJApp(
        ChatThread(
          chat: stageJChat,
          api: ChatApi(
            uid: '1',
            sendText: (_, __) async {},
            getJson: (_) async => {
              'ok': 1,
              'data': {
                'msgs': [
                  {
                    'id': '1',
                    'text': '[语音]',
                    'attachment': {
                      'url':
                          'https://attachment.api.weibo.com/2/mss/msget?fid=10',
                      'filename': 'voice.bin',
                      'mime_type': 'audio/mpeg',
                      'soundtime': 8
                    }
                  },
                  {
                    'id': '2',
                    'text': '[视频]',
                    'attachment': {
                      'url':
                          'https://attachment.api.weibo.com/2/mss/msget?fid=11',
                      'filename': 'sample.mov',
                      'extension': 'mov',
                      'soundtime': 43
                    }
                  },
                ]
              },
            },
          ),
        ),
        scale: 1.8));
    await tester.pumpAndSettle();
    expect(find.byType(ChatVoiceBubble), findsOneWidget);
    expect(find.text('00:08'), findsOneWidget);
    expect(find.byType(ChatVideoBubble), findsOneWidget);
    await tester.tap(find.byType(ChatVideoBubble));
    await tester.pumpAndSettle();
    expect(find.byType(VideoViewerPage), findsOneWidget);
  });

  testWidgets('timeline has three actions and detail retains share',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final post = WeiboPost(id: '123', author: '作者', text: '测试正文');
    await tester.pumpWidget(stageJApp(
        Scaffold(body: PostCard(post: post, showMetrics: true)),
        scale: 2));
    await tester.pumpAndSettle();
    expect(find.byType(PostActionButton), findsNWidgets(3));
    expect(find.byType(ShareButton), findsNothing);
    final centers = [
      for (final action in PostAction.values)
        tester.getCenter(find.byKey(ValueKey('action-${action.name}'))),
    ];
    expect(centers.map((point) => point.dy).toSet(), hasLength(1));
    expect(centers[1].dx - centers[0].dx,
        closeTo(centers[2].dx - centers[1].dx, 1));
    await tester.longPress(find.text('测试正文'));
    await tester.pumpAndSettle();
    expect(find.text('生成长图'), findsNothing);
    await tester.tap(find.text('分享'));
    await tester.pumpAndSettle();
    expect(find.text('生成长图'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(stageJApp(PostDetailPage(
      initial: post,
      api: PostDetailApi(getJson: (_) async => {'ok': 0}),
    )));
    await tester.pumpAndSettle();
    expect(find.byType(ShareButton), findsOneWidget);
    await tester.tap(find.byType(ShareButton));
    await tester.pumpAndSettle();
    expect(find.text('生成长图'), findsOneWidget);
  });

  testWidgets('notification filter stays in the toolbar at large text size',
      (tester) async {
    tester.view.physicalSize = const Size(360, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues(
      {'weibo.appearance.message_layout': 'notifications'},
    );
    await tester.pumpWidget(stageJApp(
      ClientShell(
        feedBuilder: (_, __) => const SizedBox.shrink(),
        onFeedSelected: (_) {},
        accountStatus: '',
        authenticated: true,
        onLogin: () {},
        onSearch: (_, __) {},
        onProfile: () {},
        onClearSession: () async {},
        notificationFeedBuilder: (_, kind, __, category) => Align(
          alignment: Alignment.topCenter,
          child: Text('${kind.name}:$category'),
        ),
        chatsBuilder: (_, __, ___) => const Align(
          alignment: Alignment.topCenter,
          child: Text('chat-content'),
        ),
      ),
      scale: 2,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.notifications_outlined).hitTestable());
    await tester.pumpAndSettle();
    final top = tester.getTopLeft(find.text('reposts:0')).dy;
    await tester.tap(find.byTooltip('@我的微博'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('原创微博'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('reposts:2')).dy, top);
    await tester.tap(find.text('评论').hitTestable().first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('收到的评论'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('发出的评论'));
    await tester.pumpAndSettle();
    expect(
        tester
            .getTopLeft(find.text('comments:${CommentCategory.sent.index}'))
            .dy,
        top);
    await tester.ensureVisible(find.text('赞'));
    await tester.tap(find.text('赞').hitTestable());
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('likes:0')).dy, top);
    await tester.tap(find.text('私信').hitTestable());
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('chat-content')).dy, top);
    expect(tester.takeException(), isNull);
  });
}

Map<String, Object?> backupFixture({String word = 'example'}) => {
      'schemaVersion': 1,
      'subscriptions': {
        'includeSpecial': true,
        'users': [
          {'id': '8', 'name': 'Example'}
        ]
      },
      'filters': {
        'words': [word],
        'accounts': {'23': 'Muted'},
        'types': ['reposts'],
        'showPlaceholder': true
      },
      'boards': {
        'pins': ['latest', 'following'],
        'order': ['following', 'latest'],
        'default': 'following'
      },
      'preferences': {
        'theme': 'dark',
        'pureBlack': true,
        'language': 'zh',
        'readingText': 'large',
        'homeGlass': true,
        'haptics': 'tiered',
        'groupReposts': false,
        'readingHome': true,
        'readingProfile': false,
        'readingPrompt': true,
        'imagesWifi': true,
        'imagesMobile': false,
        'squareImage': false,
        'timelinePages': 3,
      },
    };

const ChatConversation stageJChat = (
  id: '2',
  group: false,
  request: false,
  title: '私信',
  preview: '',
  unread: 0,
  avatar: null,
  ext: null,
);
