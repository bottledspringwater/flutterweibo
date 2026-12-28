import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/composer/composer_state.dart';
import 'package:flutterweibo/detail/composer_preferences.dart';
import 'package:flutterweibo/detail/detail_order_settings.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/detail/page/detail_controller_state.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/sub_comments/reply_cache.dart';
import 'package:flutterweibo/emoji/emoji_catalog_store.dart';
import 'package:flutterweibo/emoji/emoji_picker.dart';
import 'package:flutterweibo/emoji/emoji_picker_preferences.dart';
import 'package:flutterweibo/feed/keyword_filters.dart';
import 'package:flutterweibo/feed/models/post_video_model.dart';
import 'package:flutterweibo/feed/timeline_image_settings.dart';
import 'package:flutterweibo/feed/video/video_controls_overlay.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/identity/identity_display_settings.dart';
import 'package:flutterweibo/l10n/app_language.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/chat/chat_conversation_prefs.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/notifications/notification_settings.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/navigation/app_theme.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/profile/subscription_store.dart';
import 'package:flutterweibo/reading/reading_text_settings.dart';
import 'package:flutterweibo/search/hot_search_api.dart';
import 'package:flutterweibo/search/hot_search_preferences.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:flutterweibo/session/web_dark_mode.dart';
import 'package:flutterweibo/settings/app_preferences_store.dart';
import 'package:flutterweibo/settings/backup/backup_payload.dart';
import 'package:flutterweibo/settings/backup/backup_settings.dart';
import 'package:flutterweibo/sharing/post_share_page.dart';
import 'package:flutterweibo/sharing/post_share_poster.dart';
import 'package:flutterweibo/supertopics/super_topic_preferences.dart';
import 'package:flutterweibo/supertopics/super_topics_page.dart';
import 'package:flutterweibo/supertopics/supertopic_api.dart';

import 'post_share_poster_test.dart' show app, detail, hotResponse, post;
import 'stage_j_features_test.dart' show backupFixture, stageJChat;
import 'video_viewer_test.dart' show TestVideoPlatform;

const _poster = (
  background: PosterBackground.paper,
  stackImages: true,
  showImages: false,
  showCounts: false,
  showQr: true,
  includeHotComments: true,
);

void _reset() {
  PosterOptionsSettings.resetForTest();
  VideoPlaybackSettings.resetForTest();
  DetailOrderSettings.resetForTest();
  WebDarkModeSettings.resetForTest();
  ComposerPreferences.resetForTest();
  HotSearchPreferences.resetForTest();
  SuperTopicPreferences.resetForTest();
  EmojiPickerPreferences.resetForTest();
  AppPreferencesStore.instance.resetForTest();
  FlutterSecureStorage.setMockInitialValues({});
}

Widget _localized(Widget home) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    );

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

final _qualities = [
  for (final id in ['1080p', '720p', '360p'])
    PostVideoQualityOption(
        id: id,
        label: id,
        displayLabel: id,
        urls: ['https://example.org/$id.mp4']),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  void configure() => AppPreferencesStore.instance
      .configureForTest(directory: () async => tempDir);
  setUp(() async {
    _reset();
    tempDir = await Directory.systemTemp.createTemp('preference-memory-');
    configure();
  });
  tearDown(() async {
    _reset();
    await tempDir.delete(recursive: true);
  });

  test('all six poster fields survive restart and malformed data falls back',
      () async {
    await PosterOptionsSettings.save(_poster);
    PosterOptionsSettings.resetForTest();
    configure();
    await PosterOptionsSettings.load();
    expect(PosterOptionsSettings.current, _poster);
    for (final raw in [
      '{',
      jsonEncode({
        ...PosterOptionsSettings.encodeOptions(_poster),
        'background': 'unknown'
      }),
      jsonEncode({...PosterOptionsSettings.encodeOptions(_poster), 'showQr': 1})
    ]) {
      PosterOptionsSettings.resetForTest(_poster);
      await AppPreferencesStore.instance
          .write('weibo.sharing.poster_options', raw);
      await PosterOptionsSettings.load();
      expect(PosterOptionsSettings.current, defaultPosterOptions);
    }
  });

  testWidgets(
      'poster reopen fetches top comments once and silently handles empty results',
      (tester) async {
    await tester.runAsync(() => PosterOptionsSettings.save(_poster));
    for (final empty in [true, false]) {
      var calls = 0;
      PosterOptionsSettings.resetForTest();
      await tester.runAsync(PosterOptionsSettings.load);
      await tester.pumpWidget(app(PostSharePage(
          initial: post,
          getJson: (uri) async {
            if (uri.path != '/comments/hotflow') return detail();
            calls++;
            return empty
                ? {
                    'ok': 1,
                    'data': {'data': []}
                  }
                : hotResponse();
          })));
      await tester.pump();
      expect(find.textContaining('No top comments', findRichText: true),
          findsNothing);
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.textContaining('No top comments', findRichText: true),
          findsNothing);
      expect(find.text('Top comment 0', findRichText: true),
          empty ? findsNothing : findsOneWidget);
      await _close(tester);
    }
  });

  test('quality round trips independently of per-video tier resolution',
      () async {
    for (final (raw, saved, resolved) in [
      ('1080P', '1080p', '1080p'),
      ('900p', '900p', '720p'),
      ('240p', '240p', '360p'),
      ('auto', null, null)
    ]) {
      await VideoPlaybackSettings.setPreferredQuality(raw);
      VideoPlaybackSettings.resetForTest(preferredQuality: '360p');
      configure();
      await VideoPlaybackSettings.load();
      expect(VideoPlaybackSettings.preferredQuality.value, saved);
      expect(
          PostVideoQualityOption.resolvePreferredId(raw, _qualities), resolved);
    }
  });

  testWidgets('quality exhaustion falls back only for the current player',
      (tester) async {
    VideoPlaybackSettings.resetForTest(autoPlayVideo: false);
    final previous = VideoPlayerPlatform.instance;
    addTearDown(() => VideoPlayerPlatform.instance = previous);
    final platform = TestVideoPlatform();
    VideoPlayerPlatform.instance = platform;
    await tester
        .runAsync(() => VideoPlaybackSettings.setPreferredQuality('720p'));
    final video = PostVideo(
        title: 'Sample',
        streamUrl: _qualities.first.urls.single,
        streamCandidates: _qualities.first.urls,
        qualities: _qualities);
    await tester.pumpWidget(app(MediaVideoPlayback(video: video)));
    await tester.pumpAndSettle();
    final playback = tester
        .widget<VideoControlsOverlay>(find.byType(VideoControlsOverlay))
        .playback;
    expect(playback.selectedQualityId, '720p');
    expect(platform.sources.first.uri, _qualities[1].urls.single);
    playback.onPlaybackQualityExhausted();
    expect(playback.selectedQualityId, isNull);
    expect(playback.resolvePlaybackCandidates().first,
        _qualities.first.urls.single);
    expect(VideoPlaybackSettings.preferredQuality.value, '720p');
    await tester.pump(const Duration(seconds: 5));
    await _close(tester);
  });

  test('new detail and reply states inherit independent saved orders',
      () async {
    const entry = DetailEntry(id: '1', author: 'Author', text: 'Comment');
    for (final (comment, reply) in [
      (DetailOrder.time, DetailOrder.hot),
      (DetailOrder.hot, DetailOrder.time)
    ]) {
      await DetailOrderSettings.setCommentOrder(comment);
      await DetailOrderSettings.setReplyOrder(reply);
      DetailOrderSettings.resetForTest();
      configure();
      await DetailOrderSettings.load();
      expect(DetailOrderSettings.commentOrder.value, comment);
      expect(DetailOrderSettings.replyOrder.value, reply);
      expect(DetailEntryState().order, comment);
      expect(SubCommentCacheSnapshot.empty(entry).order, reply);
    }
  });

  test('web original colors survive light theme and a new controller',
      () async {
    final controller = WebDarkModeController();
    addTearDown(controller.dispose);
    final dark = ThemeData.dark();
    Never detached(Color _) => throw StateError('No web view attached');
    expect(controller.effectiveDark(dark), isTrue);
    controller.toggle(dark, detached);
    expect(WebDarkModeSettings.enabled.value, isFalse);
    controller.syncTheme(ThemeData.light(), detached);
    controller.syncTheme(dark, detached);
    expect(controller.useOriginalColors, isTrue);
    await AppPreferencesStore.instance.preload();
    WebDarkModeSettings.resetForTest();
    configure();
    await WebDarkModeSettings.load();
    expect(WebDarkModeSettings.enabled.value, isFalse);
    final reopened = WebDarkModeController();
    addTearDown(reopened.dispose);
    expect(reopened.useOriginalColors, !WebDarkModeSettings.enabled.value);
    expect(reopened.effectiveDark(dark), isFalse);
  });

  testWidgets('composer loads photo and profile defaults for a fresh draft',
      (tester) async {
    await tester.runAsync(() async {
      await ComposerPreferences.setOriginalPhotos(true);
      await ComposerPreferences.setSuperTopicSyncToProfile(false);
      ComposerPreferences.resetForTest();
      configure();
      await ComposerPreferences.load();
    });
    expect(ComposerPreferences.originalPhotos.value, isTrue);
    expect(ComposerPreferences.superTopicSyncToProfile.value, isFalse);
    await tester.pumpWidget(app(ActionComposer(
        title: 'Compose',
        original: const OriginalPostDraft(),
        sendOriginal: (_) async {})));
    await tester.pumpAndSettle();
    expect(
        tester
            .state<ComposerStateBase>(find.byType(ActionComposer))
            .originalPhotos,
        isTrue);
    await _close(tester);
  });

  test('unset messages and unavailable direct messages open mentions',
      () async {
    final prefs = await ClientShellPreferences.load();
    expect(prefs.lastMessagesTab, isNull);
    const mentions = (showChats: false, kind: MessageKind.reposts);
    expect(
        ClientShellPreferences.decodeMessagesTab(prefs.lastMessagesTab,
            hasChats: true),
        mentions);
    expect(ClientShellPreferences.decodeMessagesTab('direct', hasChats: false),
        mentions);
    expect(
        ClientShellPreferences.decodeMessagesTab('direct', hasChats: true)
            .showChats,
        isTrue);
  });

  testWidgets('messages remembers the selected sub-tab across shell remounts',
      (tester) async {
    Future<void> open(ClientShellPreferences prefs) async {
      await tester.pumpWidget(_localized(ClientShell(
        preferences: prefs,
        feedBuilder: (_, scroll) => ListView(controller: scroll),
        onFeedSelected: (_) {},
        accountStatus: '已登录',
        authenticated: true,
        onLogin: () {},
        onSearch: (_, __) {},
        onProfile: () {},
        onClearSession: () async {},
        notificationFeedBuilder: (_, kind, scroll, category) =>
            ListView(controller: scroll, children: [Text('feed-${kind.name}')]),
      )));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.descendant(
          of: find.byType(GlassBottomNavigation),
          matching: find.bySemanticsLabel('消息'))));
      await tester.pumpAndSettle();
    }

    final prefs = (await tester.runAsync(ClientShellPreferences.load))!;
    await open(prefs);
    expect(find.text('feed-reposts'), findsOneWidget);
    await tester.tap(find.text('评论'));
    await tester.pumpAndSettle();
    expect(prefs.lastMessagesTab, 'comments');
    expect(find.text('feed-comments'), findsOneWidget);
    // Alternate real file I/O with fake-time microtasks until the queued
    // shell write has committed, then remount from an empty memory cache.
    for (var i = 0;
        i < 200 && !AppPreferencesStore.instance.hasPersistedFile;
        i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump();
    }
    expect(AppPreferencesStore.instance.hasPersistedFile, isTrue);
    await _close(tester);
    configure();
    final restored = (await tester.runAsync(ClientShellPreferences.load))!;
    expect(restored.lastMessagesTab, 'comments');
    await open(restored);
    expect(find.text('feed-comments'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('search reopens on the saved technology board', (tester) async {
    await tester.runAsync(() async {
      await HotSearchPreferences.setBoard(HotSearchBoard.technology);
      HotSearchPreferences.resetForTest();
      configure();
      await HotSearchPreferences.load();
    });
    expect(HotSearchPreferences.board.value, HotSearchBoard.technology);
    for (var i = 0; i < 2; i++) {
      final paths = <String>[];
      await tester.pumpWidget(app(SearchPage(
          api: SearchApi(getJson: (uri) async {
            paths.add(uri.path);
            return {
              'ok': 1,
              'data': {
                'band_list': [
                  {'word': 'Sample trend'}
                ]
              }
            };
          }),
          detailApi: PostDetailApi(getJson: (_) async => {}),
          showHotSearch: true)));
      await tester.pumpAndSettle();
      expect(paths, ['/ajax/statuses/technology']);
      expect(find.text('Sample trend'), findsOneWidget);
      await _close(tester);
    }
  });

  testWidgets('topics directory reopens directly on followed topics',
      (tester) async {
    await tester.runAsync(() async {
      await SuperTopicPreferences.setFollowedTab(true);
      SuperTopicPreferences.resetForTest();
      configure();
      await SuperTopicPreferences.load();
    });
    expect(SuperTopicPreferences.followedTab.value, isTrue);
    for (var i = 0; i < 2; i++) {
      final paths = <String>[];
      await tester.pumpWidget(
          app(SuperTopicsPage(api: SuperTopicApi(getJson: (uri) async {
        paths.add(uri.path);
        return {
          'ok': 1,
          'data': {'list': []}
        };
      }))));
      await tester.pumpAndSettle();
      expect(paths, ['/ajax/profile/topicContent']);
      await _close(tester);
    }
  });

  testWidgets('picker reopens on themes and empty recent falls back to popular',
      (tester) async {
    final store = EmojiCatalogStore(supportDirectory: () async => tempDir);
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    addTearDown(store.dispose);
    await tester.runAsync(store.initialize);
    for (final tab in [EmojiPickerTab.themes, EmojiPickerTab.recent]) {
      await tester.runAsync(() async {
        await EmojiPickerPreferences.setTab(tab);
        EmojiPickerPreferences.resetForTest();
        configure();
        await EmojiPickerPreferences.load();
      });
      expect(EmojiPickerPreferences.tab.value, tab);
      await tester.pumpWidget(_localized(Scaffold(
          body: EmojiPickerPanel(
              store: store, controller: controller, onChanged: (_) {}))));
      await tester.pumpAndSettle();
      if (tab == EmojiPickerTab.themes) {
        expect(
            find.byKey(const ValueKey(EmojiPickerTab.themes)), findsOneWidget);
      } else {
        expect(
            find.byKey(const ValueKey(EmojiPickerTab.popular)), findsOneWidget);
      }
      await _close(tester);
    }
  });

  _backupTests(() => tempDir);
}

class _Delivery implements NotificationDelivery {
  bool allowed = true;
  int requests = 0;
  @override
  Future<bool> granted() async => allowed;
  @override
  Future<bool> requestPermission() async {
    requests++;
    return allowed;
  }

  @override
  Future<void> cancel(int id) async {}
  @override
  Future<void> show(NotificationNotice notice) async {}
  @override
  Future<bool> sendTestNotification() async => false;
}

const BackupNotificationPreferences _alerts = (
  enabled: true,
  inAppBadges: false,
  mutedChatBadge: MutedChatBadgeStyle.hidden,
  kinds: {NotificationKind.likes, NotificationKind.groups},
  wifiOnly: true,
  keepAlive: true,
  hideDetails: true,
  quietHours: true,
);
const BackupChatConversations _chats =
    (pinnedAtMs: {'dm:2': 42}, mutedKeys: {'dm:2'});
const BackupChatConversations _localChats =
    (pinnedAtMs: {'group:3': 17}, mutedKeys: {'group:3'});

class _BackupContext {
  _BackupContext(Directory dir)
      : store = NotificationStore(path: '${dir.path}/notifications.db');
  final NotificationStore store;
  final delivery = _Delivery();
  late final notifications =
      NotificationSettings(store: store, delivery: delivery);
  final live = ChatConversationPrefs('1');
  final subscriptions = SubscriptionStore(uid: '1');
  final filters = KeywordFilters();
  final reading = ReadingTextSettings();
  final images = TimelineImageSettings();
  final theme = AppTheme();
  final language = AppLanguage();
  final identity = IdentityDisplaySettings();
  BackupBoards boards =
      (pins: ['latest'], order: ['latest'], defaultBoard: 'latest');
  int pages = 1, limit = 64;
  Set<NavigationOption> navigation = defaultNavigation;
  bool compose = false;
  Map<String, int> categories = {'comments': 1};
  String? tab = 'mentions';
  bool failAfterChatWrite = false;
  int chatWrites = 0;

  late final service = BackupSettings(
    subscriptions: subscriptions,
    filters: filters,
    readingText: reading,
    images: images,
    theme: theme,
    language: language,
    identity: identity,
    readBoards: () => boards,
    writeBoards: (v) async {
      boards = v;
    },
    readPageLimit: () => pages,
    writePageLimit: (v) async {
      pages = v;
    },
    isCurrent: () => true,
    shell: BackupShellBridge(
      readNavigationOptions: () => navigation,
      writeNavigationOptions: (v) async {
        navigation = v;
      },
      readLongPressToCompose: () => compose,
      writeLongPressToCompose: (v) async {
        compose = v;
      },
      readNotificationCategories: () => categories,
      writeNotificationCategories: (v) async {
        categories = v;
      },
      readLastMessagesTab: () => tab,
      writeLastMessagesTab: (v) async {
        tab = v;
      },
    ),
    readStorageLimitMb: () => limit,
    writeStorageLimitMb: (v) async {
      limit = v;
    },
    notifications: notifications,
    readChatConversations: () => ChatConversationPrefs.exportForBackup('1'),
    writeChatConversations: (v) async {
      await ChatConversationPrefs.restoreFromBackup('1', v);
      chatWrites++;
      if (failAfterChatWrite) {
        failAfterChatWrite = false;
        throw StateError('Late chat write failure');
      }
    },
  );

  Future<BackupPayload> seed() async {
    navigation = {
      NavigationOption.hideBarsOnScroll,
      NavigationOption.bottomDoubleTapTopOnly
    };
    compose = true;
    categories = {'reposts': 1};
    tab = 'likes';
    limit = 512;
    await PosterOptionsSettings.save(_poster);
    await VideoPlaybackSettings.setPreferredQuality('720p');
    await DetailOrderSettings.setCommentOrder(DetailOrder.time);
    await DetailOrderSettings.setReplyOrder(DetailOrder.time);
    await WebDarkModeSettings.setEnabled(false);
    await ComposerPreferences.setOriginalPhotos(true);
    await ComposerPreferences.setSuperTopicSyncToProfile(false);
    await HotSearchPreferences.setBoard(HotSearchBoard.technology);
    await SuperTopicPreferences.setFollowedTab(true);
    await EmojiPickerPreferences.setTab(EmojiPickerTab.themes);
    await notifications.restoreBackupPreferences(_alerts);
    await ChatConversationPrefs.restoreFromBackup('1', _chats);
    final captured = await service.capture();
    final encoded = captured.encode();
    expect(encoded, isNot(contains('hiddenTokens')));
    final decoded = BackupPayload.decode(encoded);
    expect(decoded.toJson(), captured.toJson());
    return decoded;
  }

  Future<void> dispose() async {
    for (final item in [
      live,
      subscriptions,
      filters,
      reading,
      images,
      theme,
      language,
      identity,
      notifications
    ]) {
      item.dispose();
    }
    await store.close();
  }
}

void _backupTests(Directory Function() directory) {
  Future<_BackupContext> create() async {
    final context = _BackupContext(directory());
    addTearDown(context.dispose);
    await context.live.hideConversation(stageJChat);
    await ChatConversationPrefs.restoreFromBackup('1', _localChats);
    final initial = await context.service.capture();
    addTearDown(() async {
      context.failAfterChatWrite = false;
      await context.service.restore(initial, BackupRestoreMode.overwrite);
    });
    return context;
  }

  for (final mode in BackupRestoreMode.values) {
    test(
        'portable settings, SQLite notifications and live chats round trip via ${mode.name}',
        () async {
      final c = await create();
      final local = await c.service.capture();
      final incoming = await c.seed();
      await c.service.restore(local, BackupRestoreMode.overwrite);
      expect(c.live.isPinned(stageJChat), isFalse);
      expect(c.live.isMuted(stageJChat), isFalse);
      expect(c.live.isHidden(stageJChat), isTrue);
      expect((await c.service.capture()).toJson(), local.toJson());
      await c.service.restore(incoming, mode);
      final merged = mode == BackupRestoreMode.merge;
      expect(c.navigation, {
        NavigationOption.hideBarsOnScroll,
        NavigationOption.bottomDoubleTapTopOnly
      });
      expect(c.compose, isTrue);
      expect(c.categories, {'reposts': 1, if (merged) 'comments': 1});
      expect(c.tab, 'likes');
      expect(c.limit, 512);
      expect(PosterOptionsSettings.current, _poster);
      expect(VideoPlaybackSettings.preferredQuality.value, '720p');
      expect(DetailOrderSettings.commentOrder.value, DetailOrder.time);
      expect(DetailOrderSettings.replyOrder.value, DetailOrder.time);
      expect(WebDarkModeSettings.enabled.value, isFalse);
      expect(ComposerPreferences.originalPhotos.value, isTrue);
      expect(ComposerPreferences.superTopicSyncToProfile.value, isFalse);
      expect(HotSearchPreferences.board.value, HotSearchBoard.technology);
      expect(SuperTopicPreferences.followedTab.value, isTrue);
      expect(EmojiPickerPreferences.tab.value, EmojiPickerTab.themes);
      expect(c.live.pinnedAt(stageJChat), 42);
      expect(c.live.isMuted(stageJChat), isTrue);
      expect(c.live.isHidden(stageJChat), isTrue);
      final after = await c.service.capture();
      expect(after.chatConversations!.pinnedAtMs,
          {'dm:2': 42, if (merged) 'group:3': 17});
      expect(
          after.chatConversations!.mutedKeys, {'dm:2', if (merged) 'group:3'});
      expect(
          after.toJson()['notifications'], encodeBackupNotifications(_alerts));
      expect(c.notifications.preferences!.enabled, isTrue);
      expect(c.delivery.requests, 0);
    });
  }

  test(
      'denied permission restores every notification choice except enabling delivery',
      () async {
    final c = await create();
    final local = await c.service.capture();
    final incoming = await c.seed();
    await c.service.restore(local, BackupRestoreMode.overwrite);
    c.delivery.allowed = false;
    await c.service.restore(incoming, BackupRestoreMode.overwrite);
    expect(c.delivery.requests, 0);
    expect(c.notifications.preferences!.enabled, isFalse);
    expect((await c.store.read()).enabled, isFalse);
    expect(
        encodeBackupNotifications(
            await c.notifications.readBackupPreferences()),
        {...encodeBackupNotifications(_alerts), 'enabled': false});
  });

  test(
      'failure after chat persistence rolls back every bridge and live preference',
      () async {
    final c = await create();
    final incoming = await c.service.capture();
    final before = await c.seed();
    final writes = c.chatWrites;
    c.failAfterChatWrite = true;
    await expectLater(
        c.service.restore(incoming, BackupRestoreMode.overwrite),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', 'Late chat write failure')));
    expect(c.chatWrites, writes + 2);
    expect((await c.service.capture()).toJson(), before.toJson());
    expect(c.live.pinnedAt(stageJChat), 42);
    expect(c.live.isMuted(stageJChat), isTrue);
    expect(c.live.isHidden(stageJChat), isTrue);
    expect(c.notifications.preferences!.enabled, isTrue);
    expect(
        encodeBackupNotifications(
            await c.notifications.readBackupPreferences()),
        encodeBackupNotifications(_alerts));
  });

  for (final mode in BackupRestoreMode.values) {
    test(
        'v1.47 JSON ${mode.name} preserves settings absent from legacy bridges',
        () async {
      final c = await create();
      final before = await c.seed();
      final legacy = BackupPayload.decode(jsonEncode(backupFixture()));
      await c.service.restore(legacy, mode);
      final after = await c.service.capture();
      expect(c.pages, 3);
      expect(c.filters.value, contains('example'));
      expect(c.limit, 512);
      expect(c.navigation, {
        NavigationOption.hideBarsOnScroll,
        NavigationOption.bottomDoubleTapTopOnly
      });
      expect(c.compose, isTrue);
      expect(c.categories, {'reposts': 1});
      expect(c.tab, 'likes');
      for (final key in ['notifications', 'chatConversations']) {
        expect(after.toJson()[key], before.toJson()[key]);
      }
      expect(c.live.isHidden(stageJChat), isTrue);
      if (mode == BackupRestoreMode.merge) {
        final prior = encodeBackupPreferences(before.preferences);
        final restored = encodeBackupPreferences(after.preferences);
        for (final key in prior.keys.where((k) =>
            !encodeBackupPreferences(legacy.preferences).containsKey(k))) {
          expect(restored[key], prior[key], reason: key);
        }
      }
    });
  }

  test(
      'invalid extended fields fail independently in otherwise valid legacy JSON',
      () {
    final fixture = backupFixture();
    BackupPayload.decode(jsonEncode(fixture));
    for (final (key, value) in <(String, Object)>[
      ('storageLimitMb', -1),
      ('storageLimitMb', 65),
      ('lastMessagesTab', 'unknown'),
      ('notificationCategories', {'likes': 0}),
      ('notificationCategories', {'reposts': 999}),
      (
        'chatConversations',
        {
          'pinnedAtMs': {'dm:2': -1},
          'mutedKeys': []
        }
      ),
      (
        'chatConversations',
        {
          'pinnedAtMs': {},
          'mutedKeys': ['invalid']
        }
      ),
      (
        'posterOptions',
        {
          ...PosterOptionsSettings.encodeOptions(_poster),
          'background': 'unknown'
        }
      ),
      (
        'posterOptions',
        {...PosterOptionsSettings.encodeOptions(_poster), 'showImages': 0}
      ),
      ('videoPreferredQuality', '720p!'),
      ('videoPreferredQuality', 'auto'),
    ]) {
      final invalid = {
        ...fixture,
        if (key == 'chatConversations')
          key: value
        else
          'preferences': {...fixture['preferences'] as Map, key: value}
      };
      expect(() => BackupPayload.decode(jsonEncode(invalid)),
          throwsFormatException,
          reason: '$key $value');
    }
  });
}
