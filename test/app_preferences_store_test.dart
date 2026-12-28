import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/detail/detail_action_bar_settings.dart';
import 'package:flutterweibo/feed/feed_actions_settings.dart';
import 'package:flutterweibo/feed/feed_refresh_settings.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/feed/ip_location_settings.dart';
import 'package:flutterweibo/feed/keyword_filters.dart';
import 'package:flutterweibo/feed/live_photo_hint.dart';
import 'package:flutterweibo/feed/models/post_video_tracks.dart';
import 'package:flutterweibo/feed/repost_grouping_settings.dart';
import 'package:flutterweibo/feed/timeline_image_settings.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutterweibo/identity/identity_display_settings.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/l10n/app_language.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/messages/notification_category_selector.dart';
import 'package:flutterweibo/navigation/app_theme.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/home_top_bar_glass_settings.dart';
import 'package:flutterweibo/navigation/top_tab_double_tap_settings.dart';
import 'package:flutterweibo/onboarding/welcome_page.dart';
import 'package:flutterweibo/profile/new_followers_seen_store.dart';
import 'package:flutterweibo/navigation/tab_swipe_settings.dart';
import 'package:flutterweibo/profile/subscription_store.dart';
import 'package:flutterweibo/reading/reading_position_settings.dart';
import 'package:flutterweibo/reading/reading_text_settings.dart';
import 'package:flutterweibo/search/search_history_store.dart';
import 'package:flutterweibo/settings/app_preferences_store.dart';
import 'package:flutterweibo/settings/background_blur_settings.dart';
import 'package:flutterweibo/ui/app_haptics.dart';

class _FailingSecureStorage extends FlutterSecureStorage {
  const _FailingSecureStorage();

  Never _fail() => throw PlatformException(
        code: 'Unexpected security result code',
        message: 'Code: -34018, Message: A required entitlement isn\'t present.',
        details: -34018,
      );

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _fail();

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _fail();

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _fail();

  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _fail();
}

Future<void> _resetAllPreferenceSingletons() async {
  AppPreferencesStore.instance.resetForTest();
  FlutterSecureStorage.setMockInitialValues({});
  await Future.wait([
    AppTheme.instance.restoreAppearance(ThemeMode.system, false),
    AppLanguage.instance.select('system'),
    HomeTopBarGlassSettings.load(),
    IdentityDisplaySettings.instance.setShowMembership(true),
    AppHaptics.load(),
    RepostGroupingSettings.load(),
    FeedActionsSettings.load(),
    IpLocationSettings.load(),
    ReadingPositionSettings.load(),
    BackgroundBlurSettings.load(),
    DetailActionBarSettings.load(),
    TabSwipeSettings.load(),
    TopTabDoubleTapSettings.load(),
  ]);
  VideoPlaybackSettings.resetForTest();
  FeedRefreshSettings.resetForTest();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() async {
    await _resetAllPreferenceSingletons();
  });

  test('non-secret settings survive Keychain wipe and cold restart', () async {
    final tempDir = await Directory.systemTemp.createTemp('app-prefs-survive-');
    addTearDown(() => tempDir.delete(recursive: true));
    FlutterSecureStorage.setMockInitialValues({});
    AppPreferencesStore.instance.configureForTest(directory: () async => tempDir);

    await AppTheme.instance.select(ThemeMode.dark);
    await AppTheme.instance.setPureBlack(true);
    await AppLanguage.instance.select('en');
    await HomeTopBarGlassSettings.setEnabled(false);
    await IdentityDisplaySettings.instance.setShowMembership(false);
    await AppHaptics.setMode(AppHapticMode.minimal);
    await RepostGroupingSettings.setEnabled(false);
    await FeedActionsSettings.setEnabled(false);
    await FeedActionsSettings.setLongPressRepostComment(true);
    await FeedActionsSettings.setCommentReplyButtonOnly(true);
    await IpLocationSettings.setEnabled(false);
    await ReadingPositionSettings.setEnabled(ReadingPositionOption.home, false);
    await ReadingPositionSettings.setEnabled(
        ReadingPositionOption.profileRecording, false);
    await ReadingPositionSettings.setEnabled(
        ReadingPositionOption.profilePrompt, false);
    await BackgroundBlurSettings.setEnabled(true);
    await DetailActionBarSettings.setSide(DetailActionBarSide.left);
    await TabSwipeSettings.setEnabled(true);
    await TopTabDoubleTapSettings.setEnabled(false);
    expect(VideoPlaybackSettings.muteLiveStream.value, isFalse);
    await VideoPlaybackSettings.setAutoPlayVideo(false);
    await VideoPlaybackSettings.setMuteVideo(true);
    await VideoPlaybackSettings.setMuteLiveStream(true);
    await VideoPlaybackSettings.setMuteLivePhoto(true);
    await VideoPlaybackSettings.setLoopVideo(true);
    await VideoPlaybackSettings.setGesturesEnabled(false);
    await VideoPlaybackSettings.setBackgroundExitBehavior(
        VideoExitBehavior.audioOnly);
    await VideoPlaybackSettings.setPageExitBehavior(
        VideoExitBehavior.floatingWindow);
    await ClientShellPreferences.writeNotificationCategory(
        MessageKind.reposts, 3);
    await ClientShellPreferences.writeNotificationCategory(
        MessageKind.comments, 2);

    final readingText = ReadingTextSettings();
    final images = TimelineImageSettings();
    final filters = KeywordFilters();
    final subscriptions = SubscriptionStore(uid: '1001');
    final searchHistory = SearchHistoryStore();
    addTearDown(() {
      readingText.dispose();
      images.dispose();
      filters.dispose();
      subscriptions.dispose();
      searchHistory.dispose();
    });

    await readingText.select(ReadingTextSize.large);
    await images.setLoading(TimelineImageLoading.always);
    await images.setSquareSingleImage(true);
    await filters.add('spoiler');
    await filters.muteAccount('2002', 'MutedUser');
    await filters.setType(ContentFilterType.videos, true);
    await filters.setShowPlaceholder(false);
    await subscriptions.setSubscribed(
      (
        id: '3003',
        name: 'Creator',
        avatar: null,
        special: null,
        identity: const UserIdentity(),
      ),
      true,
    );
    await subscriptions.setIncludeSpecial(false);
    await WelcomeOnboarding.markSeen();
    await searchHistory.record('1001', 'flutter');
    await NewFollowersSeenStore().save(
      '1001',
      NewFollowersSeenState(
        seenUnreadCount: 4,
        latestSeenFollowerIds: const ['11', '22'],
        updatedAt: DateTime.utc(2026, 12, 8),
      ),
      isCurrent: () => true,
    );
    await LivePhotoHintStore(
      read: () => AppPreferencesStore.instance
          .read('weibo.ui.live_photo_hint_views'),
      write: (v) => AppPreferencesStore.instance
          .write('weibo.ui.live_photo_hint_views', v),
    ).claim();

    // Reset all in-memory state AND wipe Keychain (simulating Sideloadly update
    // where Keychain resets / changes signing team while Data Container remains).
    FlutterSecureStorage.setMockInitialValues({});
    AppPreferencesStore.instance.configureForTest(directory: () async => tempDir);
    await AppPreferencesStore.instance.preload();
    expect(AppPreferencesStore.instance.hasPersistedFile, isTrue);

    final freshTheme = AppTheme();
    final freshLanguage = AppLanguage();
    final freshIdentity = IdentityDisplaySettings();
    final freshReadingText = ReadingTextSettings();
    final freshImages = TimelineImageSettings();
    final freshFilters = KeywordFilters();
    final freshSubs = SubscriptionStore(uid: '1001');
    final freshSearch = SearchHistoryStore();
    addTearDown(() {
      freshTheme.dispose();
      freshLanguage.dispose();
      freshIdentity.dispose();
      freshReadingText.dispose();
      freshImages.dispose();
      freshFilters.dispose();
      freshSubs.dispose();
      freshSearch.dispose();
    });

    await Future.wait([
      freshTheme.restore(),
      freshLanguage.restore(),
      HomeTopBarGlassSettings.load(),
      freshIdentity.restore(),
      AppHaptics.load(),
      RepostGroupingSettings.load(),
      FeedActionsSettings.load(),
      IpLocationSettings.load(),
      ReadingPositionSettings.load(),
      BackgroundBlurSettings.load(),
      DetailActionBarSettings.load(),
      TabSwipeSettings.load(),
      TopTabDoubleTapSettings.load(),
      VideoPlaybackSettings.load(),
      freshReadingText.initialize(),
      freshImages.initializePreferences(),
      freshFilters.initialize(),
      freshSubs.initialize(),
    ]);

    expect(freshTheme.mode, ThemeMode.dark);
    expect(freshTheme.pureBlack, isTrue);
    expect(freshLanguage.selection, 'en');
    expect(HomeTopBarGlassSettings.enabled.value, isFalse);
    expect(freshIdentity.showMembership, isFalse);
    expect(AppHaptics.mode.value, AppHapticMode.minimal);
    expect(RepostGroupingSettings.enabled.value, isFalse);
    expect(FeedActionsSettings.enabled.value, isFalse);
    expect(FeedActionsSettings.longPressRepostComment.value, isTrue);
    expect(FeedActionsSettings.commentReplyButtonOnly.value, isTrue);
    expect(IpLocationSettings.enabled.value, isFalse);
    expect(
        ReadingPositionSettings.enabled(ReadingPositionOption.home).value, isFalse);
    expect(
        ReadingPositionSettings.enabled(ReadingPositionOption.profileRecording)
            .value,
        isFalse);
    expect(
        ReadingPositionSettings.enabled(ReadingPositionOption.profilePrompt)
            .value,
        isFalse);
    expect(BackgroundBlurSettings.enabled.value, isTrue);
    expect(DetailActionBarSettings.side.value, DetailActionBarSide.left);
    expect(TabSwipeSettings.enabled.value, isTrue);
    expect(TopTabDoubleTapSettings.enabled.value, isFalse);
    expect(VideoPlaybackSettings.autoPlayVideo.value, isFalse);
    expect(VideoPlaybackSettings.muteVideo.value, isTrue);
    expect(VideoPlaybackSettings.muteLiveStream.value, isTrue);
    expect(VideoPlaybackSettings.muteLivePhoto.value, isTrue);
    expect(VideoPlaybackSettings.loopVideo.value, isTrue);
    expect(VideoPlaybackSettings.gesturesEnabled.value, isFalse);
    expect(VideoPlaybackSettings.backgroundExitBehavior.value,
        VideoExitBehavior.audioOnly);
    expect(VideoPlaybackSettings.pageExitBehavior.value,
        VideoExitBehavior.floatingWindow);
    expect(VideoPlaybackSettings.backgroundPlayback.value, isTrue);
    expect(VideoPlaybackSettings.autoPipOnBackground.value, isFalse);
    expect(
        await ClientShellPreferences.readNotificationCategory(
            MessageKind.reposts),
        3);
    expect(
        await ClientShellPreferences.readNotificationCategory(
            MessageKind.comments),
        2);
    expect(freshReadingText.value, ReadingTextSize.large);
    expect(freshImages.enabled(TimelineImageNetwork.wifi), isTrue);
    expect(freshImages.enabled(TimelineImageNetwork.mobile), isTrue);
    expect(freshImages.squareSingleImage, isTrue);
    expect(freshFilters.value, ['spoiler']);
    expect(freshFilters.accounts, {'2002': 'MutedUser'});
    expect(freshFilters.types, {ContentFilterType.videos});
    expect(freshFilters.showPlaceholder, isFalse);
    expect(freshSubs.users.map((u) => u.id), ['3003']);
    expect(freshSubs.includeSpecial, isFalse);
    expect(await WelcomeOnboarding.shouldShow(isLoggedIn: false), isFalse);
    expect(await freshSearch.read('1001'), ['flutter']);
    final seen = await NewFollowersSeenStore().read('1001');
    expect(seen?.seenUnreadCount, 4);
    expect(seen?.latestSeenFollowerIds, ['11', '22']);
    expect(
      await AppPreferencesStore.instance.read('weibo.ui.live_photo_hint_views'),
      '1',
    );
  });

  testWidgets(
      'Messages @我的 and 评论 remember last selected filter sub-pages across restart',
      (tester) async {
    late Directory tempDir;
    await tester.runAsync(() async {
      tempDir = await Directory.systemTemp.createTemp('app-prefs-msg-filters-');
    });
    addTearDown(() => tempDir.delete(recursive: true));
    FlutterSecureStorage.setMockInitialValues({});
    AppPreferencesStore.instance.configureForTest(directory: () async => tempDir);

    Widget buildShell(ClientShellPreferences? prefs,
        List<({MessageKind kind, int category})> opened) {
      return MaterialApp(
        restorationScopeId: 'test',
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: ClientShell(
          preferences: prefs,
          boards: homeBoards,
          feedBuilder: (_, __) => const SizedBox.shrink(),
          onFeedSelected: (_) {},
          accountStatus: '已连接',
          authenticated: true,
          onLogin: () {},
          onSearch: (_, __) {},
          onProfile: () {},
          onClearSession: () async {},
          notificationFeedBuilder: (_, kind, __, category) {
            opened.add((kind: kind, category: category));
            return MessagesPage(
              key: ValueKey((kind, category)),
              kind: kind,
              embedded: true,
              embeddedCategory: category,
              api: MessagesApi(
                getJson: (_) async => {'ok': 1, 'data': []},
                getDesktopJson: (_) async => {'ok': 1, 'data': []},
              ),
              onLogin: () async {},
              sessionGeneration: () => 0,
            );
          },
        ),
      );
    }

    final initialOpened = <({MessageKind kind, int category})>[];
    late ClientShellPreferences initialPrefs;
    await tester.runAsync(() async {
      initialPrefs = await ClientShellPreferences.load();
    });
    await tester.pumpWidget(buildShell(initialPrefs, initialOpened));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('消息'));
    await tester.pumpAndSettle();
    // Switch @我的 filter from @我的微博 (0) to @我的评论 (3).
    await tester.tap(find.byType(NotificationCategorySelector));
    await tester.pumpAndSettle();
    await tester.tap(find.text('@我的评论'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('@我的评论'), findsOneWidget);

    // Switch 评论 filter from 收到的评论 (0) to 发出的评论 (2).
    await tester.tap(find.text('评论'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NotificationCategorySelector));
    await tester.pumpAndSettle();
    await tester.tap(find.text('发出的评论'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('发出的评论'), findsOneWidget);

    // Allow queued asynchronous disk writes to flush (alternating real OS I/O
    // with FakeAsync microtasks triggered by widget taps).
    var flushedToDisk = false;
    final prefsFile = File('${tempDir.path}/preferences_v1.json');
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump();
      final raw = await tester.runAsync<String>(() async =>
          await prefsFile.exists() ? await prefsFile.readAsString() : '');
      if (raw == null || raw.isEmpty) continue;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final values = decoded['values'] as Map<String, dynamic>?;
      final encodedCategories =
          values?['weibo.appearance.notification_categories'] as String?;
      if (encodedCategories == null) continue;
      final categories =
          jsonDecode(encodedCategories) as Map<String, dynamic>;
      if (categories['reposts'] == 3 &&
          categories['comments'] == 2 &&
          values?['weibo.appearance.last_messages_tab'] == 'comments') {
        flushedToDisk = true;
        break;
      }
    }
    expect(flushedToDisk, isTrue);

    // Unmount and wipe Keychain + reload from disk only.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    FlutterSecureStorage.setMockInitialValues({});
    AppPreferencesStore.instance.configureForTest(directory: () async => tempDir);

    // Case A: restarted with preloaded ClientShellPreferences.
    final preloadedOpened = <({MessageKind kind, int category})>[];
    late ClientShellPreferences reloadedPrefs;
    await tester.runAsync(() async {
      reloadedPrefs = await ClientShellPreferences.load();
    });
    expect(
      await tester.runAsync(() =>
          ClientShellPreferences.readNotificationCategory(MessageKind.reposts)),
      3,
    );
    expect(
      await tester.runAsync(() =>
          ClientShellPreferences.readNotificationCategory(MessageKind.comments)),
      2,
    );
    await tester.pumpWidget(buildShell(reloadedPrefs, preloadedOpened));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('消息'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('发出的评论'), findsOneWidget);
    expect(
        preloadedOpened
            .lastWhere((e) => e.kind == MessageKind.comments)
            .category,
        2);
    await tester.tap(find.text('@我的'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('@我的评论'), findsOneWidget);
    expect(
        preloadedOpened.lastWhere((e) => e.kind == MessageKind.reposts).category,
        3);

    // Case B: restarted without preferences prop (async _restorePreferences).
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    AppPreferencesStore.instance.configureForTest(directory: () async => tempDir);
    final deferredOpened = <({MessageKind kind, int category})>[];
    await tester.pumpWidget(buildShell(null, deferredOpened));
    await tester.tap(find.byTooltip('消息'));
    for (var i = 0; i < 40 && find.byTooltip('发出的评论').evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pumpAndSettle();
    }
    expect(find.byTooltip('发出的评论'), findsOneWidget);
    await tester.tap(find.text('@我的'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('@我的评论'), findsOneWidget);

    // Case C: standalone MessagesPage remembers initialCategory & fires onCategoryChanged.
    int? standaloneChanged;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: MessagesPage(
        kind: MessageKind.comments,
        initialCategory: 1,
        onCategoryChanged: (value) => standaloneChanged = value,
        api: MessagesApi(
          getJson: (_) async => {'ok': 1, 'data': []},
          getDesktopJson: (_) async => {'ok': 1, 'data': []},
        ),
        onLogin: () async {},
        sessionGeneration: () => 0,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byTooltip('关注人的评论'), findsOneWidget);
    await tester.tap(find.byType(NotificationCategorySelector));
    await tester.pumpAndSettle();
    await tester.tap(find.text('发出的评论'));
    await tester.pumpAndSettle();
    expect(standaloneChanged, 2);
  });

  test('transparently migrates legacy Keychain values into preferences_v1.json',
      () async {
    final tempDir =
        await Directory.systemTemp.createTemp('app-prefs-migrate-');
    addTearDown(() => tempDir.delete(recursive: true));
    FlutterSecureStorage.setMockInitialValues({
      'weibo.appearance.theme_mode': 'dark',
      'weibo.appearance.pure_black': 'true',
      'weibo.appearance.language': 'en',
      'wifi': 'true',
      'squareSingleImage': 'true',
      'weibo.feed.keyword_filters': jsonEncode(['legacy-word']),
      'weibo.appearance.notification_categories':
          jsonEncode({'reposts': 4, 'comments': 1}),
    });
    AppPreferencesStore.instance.configureForTest(directory: () async => tempDir);

    final theme = AppTheme();
    final language = AppLanguage();
    final images = TimelineImageSettings();
    final filters = KeywordFilters();
    addTearDown(() {
      theme.dispose();
      language.dispose();
      images.dispose();
      filters.dispose();
    });

    await Future.wait([
      theme.restore(),
      language.restore(),
      images.initializePreferences(),
      filters.initialize(),
      ClientShellPreferences.load(),
    ]);

    expect(theme.mode, ThemeMode.dark);
    expect(theme.pureBlack, isTrue);
    expect(language.selection, 'en');
    expect(images.enabled(TimelineImageNetwork.wifi), isTrue);
    expect(images.squareSingleImage, isTrue);
    expect(filters.value, ['legacy-word']);

    final persistedFile = File('${tempDir.path}/preferences_v1.json');
    expect(await persistedFile.exists(), isTrue);

    // After migration, wipe Keychain completely and reload from disk only.
    FlutterSecureStorage.setMockInitialValues({});
    AppPreferencesStore.instance.configureForTest(directory: () async => tempDir);

    final reloadedTheme = AppTheme();
    final reloadedLanguage = AppLanguage();
    final reloadedImages = TimelineImageSettings();
    final reloadedFilters = KeywordFilters();
    addTearDown(() {
      reloadedTheme.dispose();
      reloadedLanguage.dispose();
      reloadedImages.dispose();
      reloadedFilters.dispose();
    });
    await Future.wait([
      reloadedTheme.restore(),
      reloadedLanguage.restore(),
      reloadedImages.initializePreferences(),
      reloadedFilters.initialize(),
    ]);
    expect(reloadedTheme.mode, ThemeMode.dark);
    expect(reloadedTheme.pureBlack, isTrue);
    expect(reloadedLanguage.selection, 'en');
    expect(reloadedImages.enabled(TimelineImageNetwork.wifi), isTrue);
    expect(reloadedImages.squareSingleImage, isTrue);
    expect(reloadedFilters.value, ['legacy-word']);
    expect(
        await ClientShellPreferences.readNotificationCategory(
            MessageKind.reposts),
        4);
    expect(
        await ClientShellPreferences.readNotificationCategory(
            MessageKind.comments),
        1);
  });

  test('survives Keychain -34018 errors when preferences file store is active',
      () async {
    final tempDir =
        await Directory.systemTemp.createTemp('app-prefs-keychain-err-');
    addTearDown(() => tempDir.delete(recursive: true));
    AppPreferencesStore.instance.configureForTest(directory: () async => tempDir);
    const brokenKeychain = _FailingSecureStorage();

    expect(
      await AppPreferencesStore.instance
          .read('weibo.appearance.theme_mode', legacy: brokenKeychain),
      isNull,
    );
    await AppPreferencesStore.instance.write(
      'weibo.appearance.theme_mode',
      'dark',
      legacy: brokenKeychain,
    );
    expect(
      await AppPreferencesStore.instance
          .read('weibo.appearance.theme_mode', legacy: brokenKeychain),
      'dark',
    );
    await AppPreferencesStore.instance.delete(
      'weibo.appearance.theme_mode',
      legacy: brokenKeychain,
    );
    expect(
      await AppPreferencesStore.instance
          .read('weibo.appearance.theme_mode', legacy: brokenKeychain),
      isNull,
    );
  });

  test('deletion tombstones and deleteByPrefix prevent Keychain resurrection',
      () async {
    final tempDir =
        await Directory.systemTemp.createTemp('app-prefs-tombstone-');
    addTearDown(() => tempDir.delete(recursive: true));
    FlutterSecureStorage.setMockInitialValues({
      'weibo.search.recent.v1.guest': jsonEncode(['alpha', 'beta']),
      'weibo.search.recent.v1.uid.42': jsonEncode(['gamma']),
      'weibo.appearance.theme_mode': 'dark',
    });
    AppPreferencesStore.instance.configureForTest(directory: () async => tempDir);

    final search = SearchHistoryStore();
    addTearDown(search.dispose);
    await search.clearAll();

    // Even if legacy Keychain still holds old entries, tombstones keep them dead.
    FlutterSecureStorage.setMockInitialValues({
      'weibo.search.recent.v1.guest': jsonEncode(['alpha', 'beta']),
      'weibo.search.recent.v1.uid.42': jsonEncode(['gamma']),
    });
    expect(await search.read(null), isEmpty);
    expect(await search.read('42'), isEmpty);

    // Writing a key later clears its tombstone and persists cleanly.
    await search.record(null, 'fresh');
    expect(await search.read(null), ['fresh']);

    // Unrelated keys in Keychain still migrate cleanly.
    FlutterSecureStorage.setMockInitialValues({
      'weibo.appearance.theme_mode': 'dark',
    });
    expect(
      await AppPreferencesStore.instance.read(
        'weibo.appearance.theme_mode',
        legacy: const FlutterSecureStorage(),
      ),
      'dark',
    );
  });

  test(
      'recovers from corrupted preferences JSON and serializes concurrent writes cleanly',
      () async {
    final tempDir =
        await Directory.systemTemp.createTemp('app-prefs-corrupt-');
    addTearDown(() => tempDir.delete(recursive: true));
    final file = File('${tempDir.path}/preferences_v1.json');
    await file.writeAsString('{not-valid-json');

    AppPreferencesStore.instance.configureForTest(directory: () async => tempDir);
    await AppPreferencesStore.instance.preload();
    expect(AppPreferencesStore.instance.hasPersistedFile, isFalse);
    expect(await AppPreferencesStore.instance.read('k0'), isNull);

    await Future.wait([
      for (var i = 0; i < 20; i++)
        AppPreferencesStore.instance.write('k$i', 'v$i'),
    ]);

    AppPreferencesStore.instance.configureForTest(directory: () async => tempDir);
    for (var i = 0; i < 20; i++) {
      expect(await AppPreferencesStore.instance.read('k$i'), 'v$i');
    }
    final leftoverTemps = tempDir
        .listSync()
        .where((entity) => entity.path.contains('.tmp.'))
        .toList();
    expect(leftoverTemps, isEmpty);
  });

  test('security boundary: credential keys never enter preferences_v1.json',
      () async {
    final tempDir =
        await Directory.systemTemp.createTemp('app-prefs-boundary-');
    addTearDown(() => tempDir.delete(recursive: true));
    FlutterSecureStorage.setMockInitialValues({
      'weibo.cookies.v1.m.weibo.cn': '[{"name":"SUB","value":"SECRET"}]',
      'weibo.accounts.v1': '[{"uid":"1","loginFingerprint":"SECRET"}]',
    });
    AppPreferencesStore.instance.configureForTest(directory: () async => tempDir);

    await AppTheme.instance.select(ThemeMode.dark);
    final raw = await File('${tempDir.path}/preferences_v1.json').readAsString();
    expect(raw, isNot(contains('weibo.cookies.v1')));
    expect(raw, isNot(contains('weibo.accounts.v1')));
    expect(raw, isNot(contains('SECRET')));
  });

  test('tab swipe migrates only disabled Home or Messages preferences', () async {
    const key = 'weibo.navigation.tab_horizontal_swipe';
    for (final (legacy, enabled) in [
      (<String, String>{}, true),
      ({'weibo.appearance.profile_horizontal_swipe': 'false'}, true),
      ({'weibo.navigation.home_horizontal_swipe': 'false'}, false),
      ({'weibo.appearance.messages_horizontal_swipe': 'false'}, false),
      ({
        key: 'true',
        'weibo.navigation.messages_horizontal_swipe': 'false',
      }, true),
    ]) {
      FlutterSecureStorage.setMockInitialValues(legacy);
      await TabSwipeSettings.load();
      expect(TabSwipeSettings.enabled.value, enabled);
    }
  });

  test('Timeline refresh order persists and rejects unknown values', () async {
    addTearDown(FeedRefreshSettings.resetForTest);
    final dir = await Directory.systemTemp.createTemp('feed-order-');
    addTearDown(() => dir.delete(recursive: true));
    final store = AppPreferencesStore.instance;
    store.configureForTest(directory: () async => dir);
    await FeedRefreshSettings.load();
    final order = FeedRefreshSettings.refreshOrder;
    expect(order.value, FeedRefreshOrder.newestFirst);
    for (final value in [FeedRefreshOrder.oldestFirst, FeedRefreshOrder.newestFirst]) {
      await FeedRefreshSettings.setRefreshOrder(value);
      expect(order.value, value);
      store.configureForTest(directory: () async => dir);
      FeedRefreshSettings.resetForTest(refreshOrder: FeedRefreshOrder.values.firstWhere((v) => v != value));
      expect(order.value, isNot(value));
      await FeedRefreshSettings.load();
      expect(order.value, value);
    }
    await store.write('weibo.feed.refresh_order', 'unknown');
    FeedRefreshSettings.resetForTest(
        refreshOrder: FeedRefreshOrder.oldestFirst);
    await FeedRefreshSettings.load();
    expect(order.value, FeedRefreshOrder.newestFirst);
  });

  test('FeedRefreshSettings defaults off and persists explicit settings',
      () async {
    addTearDown(FeedRefreshSettings.resetForTest);
    final tempDir =
        await Directory.systemTemp.createTemp('app-prefs-cold-refresh-');
    addTearDown(() => tempDir.delete(recursive: true));
    AppPreferencesStore.instance
        .configureForTest(directory: () async => tempDir);

    await FeedRefreshSettings.load();
    expect(FeedRefreshSettings.autoRefreshOnColdStart.value, isFalse);
    expect(FeedRefreshSettings.autoRefreshOnResume.value, isFalse);
    await FeedRefreshSettings.setAutoRefreshOnResume(true);
    await FeedRefreshSettings.setAutoRefreshOnColdStart(true);
    FeedRefreshSettings.resetForTest(autoRefreshOnColdStart: false);
    await FeedRefreshSettings.load();
    expect(FeedRefreshSettings.autoRefreshOnColdStart.value, isTrue);
    expect(FeedRefreshSettings.autoRefreshOnResume.value, isTrue);
    await FeedRefreshSettings.setAutoRefreshOnResume(false);

    await FeedRefreshSettings.setAutoRefreshOnColdStart(false);
    expect(FeedRefreshSettings.autoRefreshOnColdStart.value, isFalse);

    FlutterSecureStorage.setMockInitialValues({});
    AppPreferencesStore.instance.configureForTest(directory: () async => tempDir);
    FeedRefreshSettings.resetForTest(autoRefreshOnColdStart: true);

    await FeedRefreshSettings.load();
    expect(FeedRefreshSettings.autoRefreshOnColdStart.value, isFalse);
  });

  test('subtitle choices survive a cold restart', () async {
    final dir = await Directory.systemTemp.createTemp('app-prefs-subtitles-');
    addTearDown(() => dir.delete(recursive: true));
    FlutterSecureStorage.setMockInitialValues({});
    final store = AppPreferencesStore.instance;
    store.configureForTest(directory: () async => dir);
    for (final mode in [
      VideoSubtitleMode.primary,
      VideoSubtitleMode.translated,
      VideoSubtitleMode.off
    ]) {
      await VideoPlaybackSettings.setSubtitleMode(mode);
      store.configureForTest(directory: () async => dir);
      VideoPlaybackSettings.resetForTest(
          subtitleMode: mode == VideoSubtitleMode.off
              ? VideoSubtitleMode.primary
              : VideoSubtitleMode.off);
      await VideoPlaybackSettings.load();
      expect(VideoPlaybackSettings.subtitleMode.value, mode);
    }
  });

  test('VideoPlaybackSettings restores the saved floating overlay position',
      () async {
    final tempDir =
        await Directory.systemTemp.createTemp('app-prefs-floating-');
    addTearDown(() => tempDir.delete(recursive: true));
    addTearDown(VideoPlaybackSettings.resetForTest);
    AppPreferencesStore.instance
        .configureForTest(directory: () async => tempDir);

    const position =
        FloatingOverlayPosition(dockedLeft: false, verticalFraction: .2345);
    final write = VideoPlaybackSettings.setFloatingPosition(position);
    expect(VideoPlaybackSettings.floatingPosition.value, position);
    await write;

    AppPreferencesStore.instance
        .configureForTest(directory: () async => tempDir);
    VideoPlaybackSettings.resetForTest();
    expect(VideoPlaybackSettings.floatingPosition.value,
        FloatingOverlayPosition.defaultPosition);
    await VideoPlaybackSettings.load();
    expect(VideoPlaybackSettings.floatingPosition.value, position);
  });

  test('VideoPlaybackSettings migrates legacy background/auto-pip flags cleanly',
      () async {
    AppPreferencesStore.instance.resetForTest();
    VideoPlaybackSettings.resetForTest();
    FlutterSecureStorage.setMockInitialValues({
      'weibo.media.auto_pip': 'true',
      'weibo.media.background_playback': 'true',
    });
    await VideoPlaybackSettings.load();
    expect(VideoPlaybackSettings.backgroundExitBehavior.value,
        VideoExitBehavior.floatingWindow);

    FlutterSecureStorage.setMockInitialValues({
      'weibo.media.background_playback': 'true',
    });
    await VideoPlaybackSettings.load();
    expect(VideoPlaybackSettings.backgroundExitBehavior.value,
        VideoExitBehavior.audioOnly);
  });
}
