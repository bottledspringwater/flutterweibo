import 'update/app_updater.dart';
import 'session/request_scheduler.dart';
import 'navigation/home_top_bar_glass_settings.dart';
import 'navigation/tab_swipe_settings.dart';
import 'navigation/top_tab_double_tap_settings.dart';
import 'onboarding/welcome_page.dart';
import 'settings/app_preferences_store.dart';
import 'settings/background_blur_settings.dart';
import 'settings/photo_exif_settings.dart';
import 'ui/background_blur_shield.dart';
import 'detail/detail_action_bar_settings.dart';
import 'detail/edit_history.dart' show EditHistoryStore;
import 'performance/background_work.dart';
import 'reading/reading_position_settings.dart';
import 'settings/official_profile_page.dart';
import 'feed/repost_grouping_settings.dart';
import 'feed/saved_image_tracker.dart';
import 'feed/feed_actions_settings.dart';
import 'feed/feed_refresh_settings.dart';
import 'feed/ip_location_settings.dart';
import 'feed/floating_video_overlay.dart';
import 'feed/media_system_control.dart';
import 'feed/media_viewer_surface.dart';
import 'feed/video_playback_settings.dart';
import 'feed/video_viewer.dart';
import 'feed/weibo_live_api.dart';
import 'supertopics/followed_supertopics_strip.dart';
import 'feed/post_embed_cards.dart';
import 'detail/article_reader_page.dart';
import 'detail/post_detail_page.dart';
import 'messages/chat_links.dart'
    show sharedWeiboPostId, sharedWeiboProfileId, unwrapWeiboRedirectUrl;
import 'session/content_web_page.dart';
import 'settings/official_preferences_settings.dart';
import 'settings/official_blocking.dart';
import 'settings/official_profile_settings.dart';
import 'settings/official_settings_page.dart';
import 'settings/official_profile_web_page.dart';
import 'sharing/share_menu.dart';
import 'sharing/chat_share_page.dart';
import 'messages/notifications/notification_runtime.dart';
import 'messages/notifications/notification_types.dart';
import 'messages/notifications/notification_platform.dart';
import 'messages/notifications/notification_settings_page.dart';
import 'messages/notifications/weibo_notification_settings.dart';
import 'navigation/tab_page_controller.dart';
import 'text/mention_profile_page.dart';
import 'text/mention_links.dart';
import 'supertopics/super_topics_page.dart';
import 'supertopics/supertopic_api.dart';
import 'supertopics/supertopic_actions.dart';
import 'supertopics/supertopic_cache.dart';
import 'supertopics/supertopic_link.dart'
    show SuperTopicLinkScope, superTopicContainerId;
import 'text/topic_links.dart' show TopicLinkScope, weiboTopicQueryFromUri;
import 'supertopics/device_timezone.dart';
import 'detail/original_post_draft.dart';
import 'session/account_switcher.dart';
import 'session/app_mutation_bus.dart';
import 'session/saved_accounts_store.dart';
import 'session/sso_session_renewer.dart';
import 'package:image_picker/image_picker.dart';
import 'reading/reading_text_settings.dart';
import 'feed/keyword_filters.dart';
import 'reading/reading_history.dart';
import 'reading/reading_store.dart';
import 'reading/offline_library_page.dart';
import 'l10n/app_localizations.dart';
import 'l10n/app_language.dart';
import 'l10n/ui_text.dart';
import 'dart:async';
import 'dart:convert';
import 'package:clock/clock.dart';
import 'profile/subscription_feed.dart';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, visibleForTesting;

import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart' as secure;
import 'detail/action_composer.dart';

import 'diagnostics/diagnostic_log.dart';
import 'diagnostics/native_diagnostics.dart';
import 'emoji/emoji_catalog_store.dart';
import 'emoji/emoji_text.dart';
import 'profile/profile_api.dart';
import 'profile/profile_cache.dart';
import 'detail/post_actions.dart';
import 'messages/messages_api.dart';
import 'messages/messages_page.dart';
import 'messages/message_cache.dart';
import 'messages/chat_api.dart';
import 'messages/chat_recall_settings.dart';
import 'messages/chat_remote_api.dart';
import 'messages/webim_transport.dart';
import 'messages/chat_attachment_loader.dart';
import 'messages/chat_pages.dart';
import 'messages/chat_draft_store.dart';
import 'messages/unread_counts.dart';
import 'messages/unread_freshness.dart';
import 'profile/profile_page.dart';
import 'profile/new_followers_page.dart';
import 'profile/new_followers_api.dart';
import 'profile/new_followers_seen_store.dart';
import 'profile/profile_people_page.dart';
import 'profile/weibo_official_filters.dart';
import 'profile/follow_groups.dart';
import 'profile/follow_groups_page.dart';
import 'profile/subscriptions_page.dart';
import 'profile/subscription_store.dart';
import 'navigation/client_shell.dart';
import 'navigation/glass_bottom_navigation.dart' show wrapWithAppLiquidGlass;
import 'navigation/app_theme.dart';
import 'ui/app_ui.dart';
import 'search/search_api.dart';
import 'search/search_history_store.dart';
import 'search/search_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'feed/feed_controller.dart';
import 'feed/home_boards.dart';
import 'feed/account_library_api.dart';
import 'feed/account_library_page.dart';
import 'detail/post_detail_api.dart';
import 'feed/feed_data.dart';
import 'feed/image_viewer.dart';
import 'feed/feed_list.dart';
import 'feed/timeline_image_settings.dart';
import 'feed/stream_muxer.dart' show registerStreamMuxerLicenses;
import 'feed/weibo_api.dart';
import 'feed/desktop_feed_api.dart';
import 'session/session_page.dart';
import 'session/guest_cookie_bootstrap.dart';
import 'session/login_sessions.dart';
import 'session/web_session.dart';
import 'session/weibo_transport.dart';
import 'session/account_session.dart';
import 'session/weibo_site.dart';
import 'identity/identity_display_settings.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show LiquidGlassWidgets;

Future<void> _loadSecondaryPreferences() => Future.wait([
      IdentityDisplaySettings.instance.restore(),
      AppHaptics.load(),
      RepostGroupingSettings.load(),
      FeedActionsSettings.load(),
      IpLocationSettings.load(),
      ReadingPositionSettings.load(),
      BackgroundBlurSettings.load(),
      PhotoExifSettings.load(),
      DetailActionBarSettings.load(),
      TabSwipeSettings.load(),
      TopTabDoubleTapSettings.load(),
      SystemLongPressTimeout.load(),
      VideoPlaybackSettings.load(),
    ]);

@visibleForTesting
void configureStartupImageCache() {
  if (defaultTargetPlatform == TargetPlatform.android) {
    PaintingBinding.instance.imageCache.maximumSizeBytes = 80 << 20;
    PaintingBinding.instance.imageCache.maximumSize = 400;
  }
}

@visibleForTesting
Duration startupPostFrameDelay(TargetPlatform platform) => switch (platform) {
      TargetPlatform.iOS => const Duration(milliseconds: 420),
      TargetPlatform.android => const Duration(milliseconds: 250),
      _ => Duration.zero,
    };

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  configureStartupImageCache();
  registerStreamMuxerLicenses();
  await AppPreferencesStore.instance.preload();
  await SavedImageTracker.instance.preload();
  final loadedSecondaryEarly = AppPreferencesStore.instance.hasPersistedFile;
  final shellPreferences = ClientShellPreferences.load();
  await Future.wait([
    AppLanguage.instance.restore(),
    AppTheme.instance.restore(),
    HomeTopBarGlassSettings.load(),
    FeedRefreshSettings.load(),
    ChatRecallSettings.load(),
    if (loadedSecondaryEarly) _loadSecondaryPreferences(),
  ]);
  final notifications = NotificationRuntime();
  runApp(WeiboProbeApp(
      notifications: notifications, shellPreferences: await shellPreferences));
  WidgetsBinding.instance.addPostFrameCallback((_) {
    scheduleStartupTask(
      startupPostFrameDelay(defaultTargetPlatform),
      () {
        unawaited(RuntimeDiagnostics.app.start());
        // WebView callback URLs can contain session tokens, even in debug builds.
        PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
        DiagnosticLog.app
            .record(DiagnosticEvent.startup, DiagnosticOutcome.started);
        unawaited(_initializeGlass());
        if (!loadedSecondaryEarly) {
          unawaited(_loadSecondaryPreferences().whenComplete(() =>
              unawaited(AppPreferencesStore.instance.flushLegacyChecks())));
        }
        MediaSystemControl.ensureInitialized();
        unawaited(notifications.initialize().catchError((Object _) {
          DiagnosticLog.app.record(
              DiagnosticEvent.notificationCheck, DiagnosticOutcome.unavailable,
              target: DiagnosticTarget.coldStart);
        }));
        unawaited(_openDiagnosticCache());
        unawaited(openNativeDiagnosticArchive());
      },
    );
  });
}

Future<void> _initializeGlass() async {
  try {
    // Release still uses adaptive quality. The debug monitor treats synthetic
    // and software-rendered frames as real-device performance failures.
    await LiquidGlassWidgets.initialize(enablePerformanceMonitor: false);
  } catch (_) {
    DiagnosticLog.app
        .record(DiagnosticEvent.startup, DiagnosticOutcome.unavailable);
  }
}

Future<void> _openDiagnosticCache() async {
  try {
    final directory = await getApplicationCacheDirectory();
    await DiagnosticLog.app
        .attach(File('${directory.path}/weibo-diagnostics.json'));
    await DiagnosticLog.app.importFile(
        File('${directory.path}/weibo-diagnostics-background.json'));
  } catch (_) {
    // In-memory diagnostics remain available if the platform cache is unavailable.
  }
}

Future<T?> runWithCancelableLoading<T>(
  BuildContext context,
  Future<T> Function() work, {
  String? message,
}) async {
  final nav = Navigator.of(context);
  var cancelled = false;
  var dismissedByCaller = false;
  var dialogOpen = true;
  final colors = Theme.of(context).colorScheme;
  final dialogFuture = showAppDialog<void>(
    context,
    barrierDismissible: true,
    builder: (dialogContext) => PopScope(
      canPop: true,
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.inverseSurface,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: colors.onInverseSurface,
                  ),
                ),
                if (message != null && message.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  Text(
                    message,
                    style:
                        TextStyle(color: colors.onInverseSurface, fontSize: 14),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  ).then((_) {
    dialogOpen = false;
    if (!dismissedByCaller) cancelled = true;
  });
  try {
    final result = await work();
    if (dialogOpen && nav.mounted) {
      dismissedByCaller = true;
      dialogOpen = false;
      nav.pop();
    }
    await dialogFuture;
    if (!context.mounted || cancelled) return null;
    return result;
  } catch (_) {
    if (dialogOpen && nav.mounted) {
      dismissedByCaller = true;
      dialogOpen = false;
      nav.pop();
    }
    await dialogFuture;
    return null;
  }
}

Future<void> showUnplayableLinkDialog(
  BuildContext context, {
  required Uri uri,
  WeiboLiveRoom? liveRoom,
  Future<bool> Function(Uri)? openExternal,
}) async {
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('zh'));
  final (title, message) = switch (liveRoom) {
    WeiboLiveRoom(
      state: WeiboLiveState.ended,
      title: final roomTitle,
      :final message
    ) =>
      (
        strings.liveEndedTitle,
        '${roomTitle.isNotEmpty && roomTitle != '微博直播' ? '「$roomTitle」\n' : ''}'
            '${message ?? strings.liveEndedNoReplayMessage}',
      ),
    WeiboLiveRoom(state: WeiboLiveState.restricted, :final message) => (
        strings.liveUnavailableTitle,
        message ?? strings.liveRestrictedMessage,
      ),
    WeiboLiveRoom(state: WeiboLiveState.unavailable, :final message) => (
        strings.unrecognizedLinkTitle,
        message ?? strings.liveUnavailableMessage,
      ),
    _ => (strings.unrecognizedLinkTitle, strings.unrecognizedLinkMessage),
  };
  final confirmed = await showAppConfirmDialog(
    context,
    title: title,
    message: message,
    cancelLabel: strings.linkDialogClose,
    confirmLabel: strings.openInSystemBrowser,
  );
  if (!confirmed) return;
  try {
    final opened = await (openExternal ??
        (target) =>
            launchUrl(target, mode: LaunchMode.externalApplication))(uri);
    if (opened) return;
  } catch (_) {
    // Show the same error whether the launcher declines or throws.
  }
  if (context.mounted) {
    showAppToast(context, ui(context, Copy.unableToOpenTheWeiboWebsite),
        tone: AppToastTone.error);
  }
}

class WeiboProbeApp extends StatefulWidget {
  const WeiboProbeApp({super.key, this.notifications, this.shellPreferences});
  final ClientShellPreferences? shellPreferences;
  final NotificationRuntime? notifications;
  @override
  State<WeiboProbeApp> createState() => _WeiboProbeAppState();
}

class _WeiboProbeAppState extends State<WeiboProbeApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _feedPageKey = GlobalKey<_FeedProbePageState>();
  late final RequestScope _mobileRequests = RequestScope.persistent(
      () => _mobileSession.loginFingerprint,
      scopePrefix: 'mobile');
  late final RequestScope _desktopRequests = RequestScope.persistent(
      () => _desktopSession.loginFingerprint,
      scopePrefix: 'desktop');
  late final WebSession _mobileSession =
      WebSession(requestScope: _mobileRequests);
  final _draftsBox = DraftsBoxStore(_FeedProbePageState._draftStorage);
  final _emojiStore = EmojiCatalogStore();
  late final ReadingStore _reading =
      ReadingStore(attachmentFetch: _chatAttachments.fetch);
  final _readingText = ReadingTextSettings();
  final _timelineImages = TimelineImageSettings();
  final _keywordFilters = KeywordFilters();
  late final _desktopSession =
      WebSession(site: WeiboSite.desktop, requestScope: _desktopRequests);
  late final _blockTransport =
      WeiboTransport(_desktopSession, diagnostics: DiagnosticLog.app);
  late final _liveApi = WeiboLiveApi(getDesktopJson: _blockTransport.getJson);
  late final ChatAttachmentLoader _chatAttachments = ChatAttachmentLoader(
      session: _desktopSession,
      verifyWebIm: (uid) async {
        final transport = WebImTransport(
            session: _desktopSession, owner: () => _reading.owner.value);
        try {
          await transport.verifyAccount(uid);
        } finally {
          transport.dispose();
        }
      },
      owner: () => _reading.owner.value,
      getJson: _blockTransport.getJson);

  Timer? _storageStartup;
  Timer? _deferredServices;

  @override
  void initState() {
    super.initState();
    AppLanguage.instance.addListener(_notificationLanguageChanged);
    _notificationLanguageChanged();
    _deferredServices = scheduleStartupTask(
      defaultTargetPlatform == TargetPlatform.iOS
          ? const Duration(milliseconds: 450)
          : Duration.zero,
      () {
        if (!mounted) return;
        _timelineImages.start();
        unawaited(_readingText.initialize());
        unawaited(_keywordFilters.initialize());
        unawaited(_emojiStore.initialize());
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _storageStartup =
          scheduleStartupTask(const Duration(milliseconds: 2800), () {
        if (mounted) {
          unawaited(_reading.initializeStorage().catchError((Object _) {}));
        }
      });
    });
  }

  void _notificationLanguageChanged() {
    final runtime = widget.notifications;
    if (runtime != null)
      unawaited(runtime
          .setLanguage(AppLanguage.instance.selection)
          .catchError((Object _) {}));
  }

  late final _actionTransport =
      WeiboTransport(_mobileSession, diagnostics: DiagnosticLog.app);
  Future<T> _profileWrite<T>(Uri uri, Future<T> Function() write) async {
    final owner = _feedPageKey.currentState?._account.uid;
    try {
      return await write();
    } finally {
      ProfileMemoryCache.invalidate(owner);
      if (owner != null &&
          (uri.path.contains('friendships') ||
              uri.path.contains('block') ||
              uri.path.contains('blacklist'))) {
        SpecialFollowCache.invalidate(owner);
      }
    }
  }

  late final _actions = PostActionsApi(
      getJson: _actionTransport.getJson,
      postForm: (uri, fields) =>
          _profileWrite(uri, () => _actionTransport.postForm(uri, fields)),
      uploadPostPhoto: _actionTransport.uploadPostPhoto,
      uploadPreparedPostPhoto: _actionTransport.uploadPostPhoto,
      uploadDesktopPhoto: _blockTransport.uploadDesktopPostPhoto,
      uploadChatPhoto: _actionTransport.uploadChatPhoto,
      desktopGetJson: _blockTransport.getJson,
      desktopPostForm: (uri, fields) =>
          _profileWrite(uri, () => _blockTransport.postForm(uri, fields)),
      desktopPostJson: (uri, fields) =>
          _profileWrite(uri, () => _blockTransport.postJson(uri, fields)),
      guardedDesktopPost: (uri, fields, check) => _profileWrite(
          uri, () => _blockTransport.postForm(uri, fields, beforeSend: check)),
      desktopGeneration: () => _desktopSession.generation,
      generation: () => _mobileSession.generation);
  @override
  void dispose() {
    _deferredServices?.cancel();
    _storageStartup?.cancel();
    _draftsBox.dispose();
    AppLanguage.instance.removeListener(_notificationLanguageChanged);
    if (widget.notifications case final runtime?) unawaited(runtime.dispose());
    _timelineImages.dispose();
    _keywordFilters.dispose();
    _blockTransport.close();
    _desktopSession.dispose();
    _readingText.dispose();
    _reading.dispose();
    _emojiStore.dispose();
    _actionTransport.close();
    _mobileSession.dispose();
    super.dispose();
  }

  late final _draftIdentity =
      Listenable.merge([_mobileSession, _desktopSession, _reading.owner]);
  late final _embedSessions =
      Listenable.merge([_mobileSession, _desktopSession]);

  int _embedGeneration() =>
      _mobileSession.generation + _desktopSession.generation;

  Future<void> _openContentWeb(BuildContext context, Uri target) async {
    final generation = _embedGeneration();
    final WebSession session;
    if (target.host == 'weibo.cn' || target.host.endsWith('.weibo.cn')) {
      session = _mobileSession;
    } else {
      session = _desktopSession;
    }
    await session.restore();
    if (!context.mounted || generation != _embedGeneration()) return;
    if (session.restoreFailed ||
        !_mobileSession.canOpenContent ||
        !_desktopSession.canOpenContent) {
      showAppToast(context, ui(context, Copy.unableToOpenTheWeiboWebsite),
          tone: AppToastTone.error);
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ContentWebPage(
        target: target,
        openedGeneration: generation,
        sessionGeneration: _embedGeneration,
        sessionChanges: _embedSessions,
      ),
    ));
  }

  Future<T?> _runWithCancelableLoading<T>(
    BuildContext context,
    Future<T> Function() work, {
    String? message,
  }) =>
      runWithCancelableLoading(context, work, message: message);

  Future<void> _openWeiboLive(
    BuildContext context,
    String liveId, {
    required Uri fallbackUri,
  }) async {
    final generation = _embedGeneration();
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    final room = await _runWithCancelableLoading<WeiboLiveRoom>(
      context,
      () => _liveApi.fetchRoom(liveId, originalUri: fallbackUri),
      message: strings.liveLoading,
    );
    if (room == null || !context.mounted || generation != _embedGeneration()) {
      return;
    }
    if (room.canPlayNatively) {
      FloatingVideoManager.instance.close();
      await Navigator.of(context).push<void>(
        MediaViewerRoute<void>(
          builder: (_) => VideoViewer(
            video: room.toPostVideo(),
            refresh: () async {
              final fresh = await _liveApi.fetchRoom(
                liveId,
                originalUri: fallbackUri,
              );
              return fresh.canPlayNatively ? fresh.toPostVideo() : null;
            },
            onOpenWebFallback: (viewerContext) async {
              await _openContentWeb(viewerContext, fallbackUri);
            },
          ),
        ),
      );
      return;
    }
    await showUnplayableLinkDialog(context, uri: fallbackUri, liveRoom: room);
  }

  bool _isShortLink(Uri uri) {
    final host = uri.host.toLowerCase();
    return host == 't.cn' ||
        (const {'weibo.cn', 'm.weibo.cn'}.contains(host) &&
            uri.path.toLowerCase().startsWith('/sinaurl'));
  }

  Future<Uri?> _resolveShortLink(Uri target) async {
    var current = target;
    if (unwrapWeiboRedirectUrl(current.toString()) case final unwrapped?) {
      final parsed = Uri.tryParse(unwrapped);
      if (parsed != null) current = parsed;
    }
    if (_isShortLink(current)) {
      final expanded = await _liveApi.resolveShortLinkRedirect(current);
      if (expanded != null) {
        current = expanded;
        if (unwrapWeiboRedirectUrl(current.toString()) case final unwrapped?) {
          final parsed = Uri.tryParse(unwrapped);
          if (parsed != null) current = parsed;
        }
      } else {
        return current == target ? null : current;
      }
    }
    return current;
  }

  Future<void> _openPostEmbedWeb(BuildContext context, Uri target) async {
    if (webUrl(target.toString()) == null && !isWeiboLiveUri(target)) return;
    final generation = _embedGeneration();
    var resolved = target;
    if (unwrapWeiboRedirectUrl(resolved.toString()) case final unwrapped?) {
      final parsed = Uri.tryParse(unwrapped);
      if (parsed != null) resolved = parsed;
    }
    if (_isShortLink(resolved)) {
      final expanded = await _runWithCancelableLoading<Uri>(
        context,
        () async => await _resolveShortLink(resolved) ?? resolved,
      );
      if (expanded == null ||
          !context.mounted ||
          generation != _embedGeneration()) {
        return;
      }
      resolved = expanded;
      if (_isShortLink(resolved)) {
        await showUnplayableLinkDialog(context, uri: resolved);
        return;
      }
    }
    if (unwrapWeiboInlineRedirectUrl(resolved.toString())
        case final unwrapped?) {
      final parsed = Uri.tryParse(unwrapped);
      if (parsed != null) resolved = parsed;
    }
    if (isPostImageUrl(resolved)) {
      final url = resolved.toString();
      await Navigator.of(context).push<void>(
        MediaViewerRoute<void>(
          builder: (_) => ImageViewer(
            images: [
              PostImage(thumbnailUrl: url, fullUrl: url).withLargeFallback(),
            ],
            initialIndex: 0,
          ),
        ),
      );
      return;
    }
    if (extractWeiboPicIdFromUri(resolved) case final picId?) {
      if (weiboImageFromPicId(picId) case final pic?) {
        await Navigator.of(context).push<void>(
          MediaViewerRoute<void>(
            builder: (_) => ImageViewer(images: [pic], initialIndex: 0),
          ),
        );
        return;
      }
    }
    if (weiboLiveIdFromUri(resolved) case final liveId?) {
      await _openWeiboLive(context, liveId, fallbackUri: resolved);
      return;
    }
    if (isWeiboLiveUri(resolved)) {
      await showUnplayableLinkDialog(
        context,
        uri: resolved,
        liveRoom: WeiboLiveRoom(
          liveId: '',
          state: WeiboLiveState.unavailable,
          pageUrl: resolved.toString(),
        ),
      );
      return;
    }
    if (sharedWeiboPostId(resolved.toString()) case final postId?) {
      final feed = _feedPageKey.currentState;
      if (feed != null) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => PostDetailPage(
              initial: WeiboPost(
                id: postId,
                author: ui(context, Copy.weiboUser),
                text: '',
              ),
              api: feed._detailApi,
            ),
          ),
        );
        return;
      }
    }
    if (sharedWeiboProfileId(resolved.toString()) case final uid?) {
      final feed = _feedPageKey.currentState;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ProfilePage(
            uid: uid,
            getJson: feed?._getJson ?? _actionTransport.getJson,
          ),
        ),
      );
      return;
    }
    if (superTopicContainerId(resolved.toString()) case final cid?) {
      final feed = _feedPageKey.currentState;
      if (feed != null) {
        await feed._openSuperTopics(containerId: cid);
        return;
      }
    }
    if (articleIdFromUrl(resolved) case final articleId?) {
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(const Locale('zh'));
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (readerContext) => ArticleReaderPage(
            article: PostArticle(
              title: strings.articleCardLabel,
              id: articleId,
              url: resolved.toString(),
            ),
            loadArticle: _blockTransport.getArticleHtml,
            sessionGeneration: _embedGeneration,
            openedGeneration: generation,
            sessionChanges: _embedSessions,
            onOpenWeb: (uri) => _openContentWeb(readerContext, uri),
          ),
        ),
      );
      return;
    }
    if (weiboTopicQueryFromUri(resolved) case final topicQuery?) {
      final feed = _feedPageKey.currentState;
      if (feed != null) {
        feed._openSearch(topicQuery, false);
        return;
      }
    }
    if (!isWeiboContentUri(resolved)) {
      try {
        if (await launchUrl(resolved, mode: LaunchMode.externalApplication)) {
          return;
        }
      } catch (_) {
        // A failed handoff uses the standard link-opening feedback.
      }
      if (context.mounted) {
        showAppToast(context, ui(context, Copy.unableToOpenTheWeiboWebsite),
            tone: AppToastTone.error);
      }
      return;
    }
    await _openContentWeb(context, resolved);
  }

  final _presentation =
      Listenable.merge([AppLanguage.instance, AppTheme.instance]);
  Widget _buildContentScopes(BuildContext context, Widget? child) {
    Widget content = ShareScope(
      onSendToChat: (context, text) =>
          _feedPageKey.currentState?._shareToChat(context, text) ??
          Future<void>.value(),
      child: child!,
    );
    content = PostActions(api: _actions, child: content);
    content = FollowGroupsScope(
      resolveGroups: () => _feedPageKey.currentState?._followGroups,
      child: content,
    );
    content = ProfileDirectMessageScope(
      onOpen: (context, uid, name, avatar) =>
          _feedPageKey.currentState
              ?._openDirectMessage(context, uid, name, avatar) ??
          Future<void>.value(),
      child: content,
    );
    content = DraftsBoxScope(
      store: _draftsBox,
      owner: () => _feedPageKey.currentState?._draftOwner,
      sessionChanges: _draftIdentity,
      child: content,
    );
    content = ReadingTextScope(settings: _readingText, child: content);
    content = KeywordFilterScope(filters: _keywordFilters, child: content);
    content = EmojiScope(store: _emojiStore, child: content);
    content = ReadingScope(store: _reading, child: content);
    content = TimelineImageScope(settings: _timelineImages, child: content);
    content = SuperTopicLinkScope(
      onOpen: (id) =>
          _feedPageKey.currentState?._openSuperTopics(containerId: id),
      child: content,
    );
    content = TopicLinkScope(
      onOpen: (topic) => _feedPageKey.currentState?._openSearch(topic, false),
      child: content,
    );
    content = MentionLinkScope(
      onOpen: (target) => _feedPageKey.currentState?._openMention(target),
      child: content,
    );
    return PostEmbedScope(
      loadArticle: _blockTransport.getArticleHtml,
      onOpenWeb: _openPostEmbedWeb,
      onOpenArticleWeb: _openContentWeb,
      resolveShortLink: _resolveShortLink,
      sessionGeneration: _embedGeneration,
      sessionChanges: _embedSessions,
      child: content,
    );
  }

  @override
  Widget build(BuildContext context) => wrapWithAppLiquidGlass(
        ListenableBuilder(
          listenable: _presentation,
          builder: (context, _) => MaterialApp(
            navigatorKey: _navigatorKey,
            restorationScopeId: 'weibo',
            locale: AppLanguage.instance.locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localeResolutionCallback: (locale, supported) =>
                resolveAppLocale(locale),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            onGenerateTitle: (context) => ui(context, Copy.weibo),
            builder: (context, child) => _buildContentScopes(
              context,
              BackgroundBlurShield(
                child: FloatingVideoHost(
                  navigatorKey: _navigatorKey,
                  child: child!,
                ),
              ),
            ),
            debugShowCheckedModeBanner: false,
            theme: buildAppTheme(Brightness.light),
            darkTheme: buildAppTheme(
              Brightness.dark,
              pureBlack: AppTheme.instance.pureBlack,
            ),
            themeMode: AppTheme.instance.mode,
            home: FeedProbePage(
              key: _feedPageKey,
              notifications: widget.notifications,
              shellPreferences: widget.shellPreferences,
              filters: _keywordFilters,
              session: _mobileSession,
              desktopSession: _desktopSession,
              reading: _reading,
              draftsBox: _draftsBox,
              emojiStore: _emojiStore,
              themeMode: AppTheme.instance.mode,
              onThemeChanged: AppTheme.instance.select,
              pureBlackDark: AppTheme.instance.pureBlack,
              onPureBlackChanged: AppTheme.instance.setPureBlack,
            ),
          ),
        ),
      );
}

class FeedProbePage extends StatefulWidget {
  const FeedProbePage(
      {super.key,
      required this.session,
      this.desktopSession,
      this.emojiStore,
      this.reading,
      this.draftsBox,
      this.savedAccounts,
      this.ssoVault,
      this.ssoRenewer,
      this.themeMode = ThemeMode.system,
      this.pureBlackDark = false,
      this.onPureBlackChanged,
      this.notifications,
      this.shellPreferences,
      this.filters,
      this.onThemeChanged});
  final NotificationRuntime? notifications;
  final ClientShellPreferences? shellPreferences;
  final KeywordFilters? filters;
  final WebSession session;
  final WebSession? desktopSession;
  final ReadingStore? reading;
  final DraftsBoxStore? draftsBox;
  final SavedAccountsStore? savedAccounts;
  final SsoCookieVault? ssoVault;
  final SilentSsoRenewer? ssoRenewer;
  final EmojiCatalogStore? emojiStore;
  final ThemeMode themeMode;
  final bool pureBlackDark;
  final Future<void> Function(bool)? onPureBlackChanged;
  final Future<void> Function(ThemeMode)? onThemeChanged;
  @override
  State<FeedProbePage> createState() => _FeedProbePageState();
}

class _FeedProbePageState extends State<FeedProbePage>
    with WidgetsBindingObserver {
  bool _openingNotification = false;
  void _notificationTapChanged() {
    unawaited(_openQueuedNotification().catchError((Object _) {
      DiagnosticLog.app.record(
          DiagnosticEvent.notificationCheck, DiagnosticOutcome.failed,
          target: DiagnosticTarget.foreground);
    }));
  }

  Future<void> _openQueuedNotification() async {
    final runtime = widget.notifications,
        uid = _account.uid,
        fingerprint = _session.loginFingerprint;
    if (runtime == null ||
        _openingNotification ||
        !mounted ||
        !_landingReady ||
        _restoring ||
        _changingSession ||
        _welcomeOpen ||
        !_account.isLoggedIn ||
        uid == null ||
        fingerprint == null) return;
    _openingNotification = true;
    try {
      await runtime.dispatchTap(
          verifiedUid: uid,
          verifiedFingerprint: fingerprint,
          current: () =>
              mounted &&
              _account.isLoggedIn &&
              _account.uid == uid &&
              _session.loginFingerprint == fingerprint,
          open: (kind) {
            final route = _openNotificationTarget(kind);
            unawaited(route.catchError((Object _) {
              DiagnosticLog.app.record(
                  DiagnosticEvent.notificationCheck, DiagnosticOutcome.failed,
                  target: DiagnosticTarget.foreground);
            }));
          });
    } finally {
      _openingNotification = false;
      if (mounted && runtime.pendingTap.value != null)
        _notificationTapChanged();
    }
  }

  void _bindNotificationIdentity() {
    final runtime = widget.notifications;
    if (runtime == null || _changingSession) return;
    final uid = _account.uid, fingerprint = _session.loginFingerprint;
    if (_account.isLoggedIn && uid != null && fingerprint != null) {
      final identity = NotificationIdentity(
          uid: uid,
          fingerprint: fingerprint,
          userAgent: _session.snapshot.userAgent);
      unawaited(runtime.bindVerifiedOwner(identity).then((_) {
        if (mounted) _notificationTapChanged();
      }).catchError((Object _) {
        DiagnosticLog.app.record(
            DiagnosticEvent.notificationCheck, DiagnosticOutcome.unavailable,
            target: DiagnosticTarget.identity);
      }));
    } else if (_account.status == AccountStatus.guest ||
        _account.status == AccountStatus.expired) {
      unawaited(runtime.suspend().catchError((Object _) {}));
    }
  }

  void _openNotificationSettings() {
    final runtime = widget.notifications;
    if (runtime == null) return;
    Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => NotificationSettingsPage(
            settings: runtime.settings,
            official: _officialNotificationSettings,
            openSystemSettings: runtime.delivery is NotificationPlatform
                ? (runtime.delivery as NotificationPlatform).openSettings
                : null)));
  }

  UnreadCounts _unread = const UnreadCounts();
  late final _officialNotificationSettings = WeiboNotificationSettings(
      owner: () =>
          !_changingSession && _account.isLoggedIn && _account.uid != null
              ? (_account.uid!, _session.generation, _desktopSession.generation)
              : null,
      getJson: _getJson);
  (String, int, int)? get _officialOwner =>
      !_changingSession && _account.isLoggedIn && _account.uid != null
          ? (_account.uid!, _session.generation, _desktopSession.generation)
          : null;
  bool get _hasDesktopCredential => _desktopSession.loginFingerprint != null;

  late final _officialFilters = WeiboOfficialFilters(
      owner: () => _officialOwner,
      hasDesktopCredential: () => _hasDesktopCredential,
      getJson: _getJson);
  late final _followGroups = FollowGroups(
      owner: () => _officialOwner,
      hasDesktopCredential: () => _hasDesktopCredential,
      getJson: _getJson,
      guardedPostJson: (uri, fields, beforeSend) =>
          _desktopTransport.postJson(uri, fields, beforeSend: beforeSend),
      guardedPostForm: (uri, fields, beforeSend) =>
          _desktopTransport.postForm(uri, fields, beforeSend: beforeSend),
      invalidateDirectory: _invalidateDirectory,
      onGroupsChanged: () {
        if (mounted) {
          unawaited(_discoverBoards(force: true, directoryInvalidated: true));
        }
      });

  Future<void> _openFollowGroups() async {
    if (_followGroups.owner == null) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => FollowGroupsPage(
              groups: _followGroups,
              readingStore: widget.reading,
              timelineRefreshPageLimit: _timelinePageLimit.value,
              detailApi: _detailApi,
            )));
    if (mounted) unawaited(_discoverBoards(force: true));
  }

  late final _officialPreferences = OfficialPreferencesSettings(
      owner: () => _officialOwner, getJson: _getJson);
  late final _officialBlocking = OfficialBlockingSettings(
      onRulesChanged: () {
        ProfileMemoryCache.invalidate(_officialOwner?.$1);
        unawaited(_officialFilters.refresh(supersede: true));
      },
      owner: () => _officialOwner,
      getJson: _getJson,
      guardedPostJson: (uri, fields, beforeSend) =>
          _desktopTransport.postJson(uri, fields, beforeSend: beforeSend),
      guardedPostForm: (uri, fields, beforeSend) =>
          _desktopTransport.postForm(uri, fields, beforeSend: beforeSend));
  late final _officialProfile = OfficialProfileSettings(
      owner: () => _officialOwner,
      getJson: _getJson,
      guardedPostJson: (uri, fields, beforeSend) =>
          _desktopTransport.postJson(uri, fields, beforeSend: beforeSend));
  void _officialAccountChanged() {
    _followGroups.accountChanged();
    if (!_startupServicesPending && widget.filters != null) {
      unawaited(_officialFilters.syncAccount());
    }
    _officialPreferences.accountChanged();
    _officialBlocking.accountChanged();
    _officialProfile.accountChanged();
  }

  void _openOfficialSettings() {
    Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) =>
            OfficialSettingsPage(preferences: _officialPreferences)));
  }

  Future<void> _openOfficialProfile() async {
    final owner = _officialOwner;
    if (owner == null) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => OfficialProfilePage(
        settings: _officialProfile,
        onOpenOfficialEditor: _openOfficialProfileWeb,
      ),
    ));
    ProfileMemoryCache.invalidate(owner.$1, owner.$1);
    if (mounted && _officialOwner == owner) await _account.refreshProfile();
  }

  Future<void> _openOfficialProfileWeb() async {
    final owner = _officialOwner;
    if (owner == null) return;
    final identity = await _getJson(
        Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
    requireSuccess(identity);
    if (!mounted || _officialOwner != owner) return;
    if ('${identity['data']}' != owner.$1) {
      throw const FeedException(Copy.yourDesktopLoginBelongsToADifferent);
    }
    await _desktopSession.restore();
    if (!mounted || _officialOwner != owner || _desktopSession.restoreFailed)
      return;
    if (!_desktopSession.isReadyForRequests) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => OfficialProfileWebPage(
            identity: Listenable.merge([_account, _session, _desktopSession]),
            isCurrent: () => mounted && _officialOwner == owner,
            userAgent: _desktopSession.snapshot.userAgent)));
    if (mounted && _officialOwner == owner) await _officialProfile.refresh();
  }

  void _officialNotificationChanged() {
    if (mounted) setState(() {});
  }

  final _followerSeenStore = NewFollowersSeenStore();
  NewFollowersSeenSession? _followerSeen;
  final _newFollowersUnread = ValueNotifier<int?>(null);
  Timer? _unreadTimer;
  var _freshUnread = UnreadFreshness();
  int _unreadLifecycleRevision = 0;
  int _unreadRevision = 0;
  // Rapid category switches coalesce their reminder-clear POST and unread
  // re-read into a single batch after a short quiet period.
  Timer? _reminderClearTimer;
  UnreadCounts? _pendingReminderMask;
  static const _reminderClearDebounce = Duration(milliseconds: 2500);

  void _cancelReminderClear() {
    _reminderClearTimer?.cancel();
    _reminderClearTimer = null;
    _pendingReminderMask = null;
  }

  UnreadCounts _mergeReminderMask(UnreadCounts? a, UnreadCounts b) {
    if (a == null) return b;
    int bit(int? x, int? y) => (x ?? 0) != 0 || (y ?? 0) != 0 ? 1 : 0;
    return UnreadCounts(
        comments: bit(a.comments, b.comments),
        likes: bit(a.likes, b.likes),
        mentions: bit(a.mentions, b.mentions),
        mentionPosts: bit(a.mentionPosts, b.mentionPosts),
        mentionComments: bit(a.mentionComments, b.mentionComments));
  }

  int _chatReadRevision = 0;
  int _chatSyncRevision = 0;
  int _unreadFailures = 0;
  DateTime? _unreadRetryAfter;
  bool _markingNotificationsRead = false;
  (String, int)? _readingUnread;

  UnreadCounts get _visibleUnread =>
      _unread.withFollowers(_followerSeen?.visibleCount);

  NewFollowersSeenSession _followerSeenFor(String uid, int generation) {
    final existing = _followerSeen;
    if (existing != null && existing.isCurrent()) return existing;
    late final NewFollowersSeenSession seen;
    seen = NewFollowersSeenSession(_followerSeenStore, uid,
        isCurrent: () =>
            mounted &&
            !_changingSession &&
            identical(_followerSeen, seen) &&
            _account.isLoggedIn &&
            _account.uid == uid &&
            _session.generation == generation);
    return _followerSeen = seen;
  }

  void _resumeUnread() {
    _unreadTimer?.cancel();
    unawaited(_refreshUnread(automatic: true));
    _unreadTimer = Timer.periodic(const Duration(seconds: 60),
        (_) => _refreshUnread(automatic: true, polling: true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final runtime = widget.notifications;
    if (runtime != null) {
      final active = state == AppLifecycleState.resumed;
      final recent = active ? Duration.zero : _freshUnread.handoff;
      final grace = state == AppLifecycleState.inactive &&
              useBackgroundWork &&
              recent < const Duration(seconds: 5)
          ? const Duration(seconds: 5)
          : recent;
      unawaited(runtime
          .setForeground(active, grace: grace)
          .catchError((Object _) {}));
    }
    if (state != AppLifecycleState.resumed) {
      _unreadLifecycleRevision++;
      _resumeWork.cancel();
      _unreadTimer?.cancel();
      return;
    }
    unawaited(SystemLongPressTimeout.load());
    if (_changingSession) return;
    final attempt = _restoreAttempt;
    bool current() =>
        mounted &&
        attempt == _restoreAttempt &&
        !_changingSession &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _resumeWork.start(
      recheck: () async {
        if (!current() || _restoring) return;
        _foregroundRecheck = true;
        try {
          await _account.recheck(DiagnosticTarget.foreground);
        } finally {
          _foregroundRecheck = false;
        }
      },
      unread: () {
        if (current() &&
            !_startupServicesPending &&
            !_welcomeOpen &&
            _account.isLoggedIn) {
          _resumeUnread();
        }
      },
      notificationSettings: () {
        if (current() && !_startupServicesPending) {
          unawaited(_officialNotificationSettings.refresh());
        }
      },
      discoverBoards: () {
        if (current() && !_restoring && !_welcomeOpen) {
          unawaited(_discoverBoards());
          if (FeedRefreshSettings.autoRefreshOnResume.value) {
            unawaited(_ensureLoaded(allowStaleRefresh: true));
          }
        }
      },
    );
  }

  void _onChatConversationRead(
      String uid, int generation, ChatConversation chat, int cleared) {
    if (!mounted ||
        _changingSession ||
        !_account.isLoggedIn ||
        _account.verifiedUid != uid ||
        _session.generation != generation) return;
    setState(() {
      _unreadRevision++;
      _unread = chat.group
          ? _unread.withGroups(math.max(0, (_unread.groups ?? 0) - cleared))
          : _unread.withDirect(math.max(0, (_unread.direct ?? 0) - cleared));
    });
    unawaited(_refreshUnread());
  }

  void _onNotificationCategorySynced(MessageKind kind, Enum category) {
    if (!mounted ||
        _changingSession ||
        !_account.isLoggedIn ||
        _markingNotificationsRead) return;
    final uid = _account.uid;
    final mobile = _session.generation;
    final desktop = _desktopSession.generation;
    final fingerprint = _session.loginFingerprint;
    if (uid == null) return;

    final update = switch ((kind, category)) {
      (MessageKind.comments, CommentCategory.received)
          when (_unread.comments ?? 0) > 0 =>
        (
          cleared: _unread.withCommentsRead(),
          mask: const UnreadCounts(
              comments: 1,
              likes: 0,
              mentions: 0,
              mentionPosts: 0,
              mentionComments: 0)
        ),
      (MessageKind.likes, _) when (_unread.likes ?? 0) > 0 => (
          cleared: _unread.withLikesRead(),
          mask: const UnreadCounts(
              comments: 0,
              likes: 1,
              mentions: 0,
              mentionPosts: 0,
              mentionComments: 0)
        ),
      (MessageKind.reposts, MentionCategory.posts)
          when !_unread.completeMentions ||
              (_unread.mentionPosts ?? _unread.mentions ?? 0) > 0 =>
        (
          cleared: _unread.withMentionPostsRead(),
          mask: const UnreadCounts(
              comments: 0,
              likes: 0,
              mentions: 1,
              mentionPosts: 1,
              mentionComments: 0)
        ),
      (MessageKind.reposts, MentionCategory.comments)
          when !_unread.completeMentions ||
              (_unread.mentionComments ?? _unread.mentions ?? 0) > 0 =>
        (
          cleared: _unread.withMentionCommentsRead(),
          mask: const UnreadCounts(
              comments: 0,
              likes: 0,
              mentions: 1,
              mentionPosts: 0,
              mentionComments: 1)
        ),
      _ => null,
    };
    if (update == null) return;
    final revision = ++_unreadRevision;
    setState(() => _unread = update.cleared);

    bool current() =>
        mounted &&
        !_changingSession &&
        !_markingNotificationsRead &&
        _account.isLoggedIn &&
        _account.verifiedUid == uid &&
        _session.generation == mobile &&
        _session.loginFingerprint == fingerprint;
    void observe(UnreadCounts counts) {
      if (widget.notifications case final runtime? when fingerprint != null) {
        unawaited(runtime
            .observeForeground(counts,
                uid: uid,
                fingerprint: fingerprint,
                isCurrent: () =>
                    revision == _unreadRevision &&
                    _canReadNotificationBaseline(uid, fingerprint, mobile))
            .catchError((Object _) {}));
      }
    }

    Future<void> flush(UnreadCounts mask) async {
      if (_desktopSession.isReadyForRequests &&
          _desktopSession.hasCookies &&
          _desktopSession.generation == desktop &&
          !_desktopTransport.isRateLimited) {
        try {
          await _messagesApi.clearNotificationReminders(
              (uri, fields) => _desktopTransport.postForm(uri, {
                    for (final e in fields.entries) e.key: '${e.value}'
                  }, beforeSend: () {
                    if (!current() || _desktopSession.generation != desktop) {
                      throw const FeedException(Copy.yourAccountHasChanged);
                    }
                  }),
              current: mask);
        } catch (_) {}
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!current() || revision != _unreadRevision || _transport.isRateLimited)
        return;
      try {
        final refreshed = await UnreadCounts.fetch(
            (uri) => _transport.getJson(uri, background: true), uid);
        if (!current() || revision != _unreadRevision) return;
        final seen = _followerSeenFor(uid, mobile);
        await seen.ready;
        if (!current() || revision != _unreadRevision || !seen.isCurrent())
          return;
        observe(_applyUnreadCounts(refreshed, seen));
      } catch (_) {}
    }

    // The badge clears immediately; network work is debounced and merged.
    observe(update.cleared);
    _pendingReminderMask =
        _mergeReminderMask(_pendingReminderMask, update.mask);
    _reminderClearTimer?.cancel();
    _reminderClearTimer = Timer(_reminderClearDebounce, () {
      _reminderClearTimer = null;
      final mask = _pendingReminderMask;
      _pendingReminderMask = null;
      if (mask == null || !current() || revision != _unreadRevision) return;
      unawaited(flush(mask));
    });
  }

  UnreadCounts _applyUnreadCounts(
      UnreadCounts result, NewFollowersSeenSession seen) {
    final uid = _account.uid;
    if (uid != null)
      _freshUnread.observe(uid, _session.generation, _unreadRevision, result);
    final merged = result.groups == null && _unread.groups != null
        ? result.withGroups(_unread.groups)
        : result;
    setState(() {
      seen.observeCount(merged.followers);
      _unread = merged;
    });
    _newFollowersUnread.value = seen.visibleCount;
    return merged;
  }

  Future<void> _refreshUnread(
      {bool automatic = false, bool polling = false}) async {
    final uid = _account.uid;
    final generation = _session.generation;
    final fingerprint = _session.loginFingerprint;
    final lifecycleRevision = _unreadLifecycleRevision;
    final unreadRevision = _unreadRevision;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final now = DateTime.now();
    if (!mounted ||
        _readingUnread == (uid, generation) ||
        _markingNotificationsRead ||
        _changingSession ||
        _transport.isRateLimited ||
        (_unreadRetryAfter != null && now.isBefore(_unreadRetryAfter!)) ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed) ||
        !_account.isLoggedIn ||
        uid == null) return;
    if (automatic &&
        _freshUnread.recent(uid, generation, unreadRevision,
                polling: polling) !=
            null) return;
    final request = (uid, generation);
    final seen = _followerSeenFor(uid, generation);
    _readingUnread = request;
    try {
      final runtime = widget.notifications;
      final epoch = await runtime?.store
          .read()
          .then<String?>((prefs) => prefs.epoch, onError: (Object _) => null);
      if (!seen.isCurrent() ||
          unreadRevision != _unreadRevision ||
          lifecycleRevision != _unreadLifecycleRevision) return;
      final result = await UnreadCounts.fetch(
          (uri) => _transport.getJson(uri, background: true), uid);
      if (!seen.isCurrent()) return;
      _unreadFailures = 0;
      _unreadRetryAfter = null;
      await seen.ready;
      if (seen.isCurrent() && unreadRevision == _unreadRevision) {
        final merged = _applyUnreadCounts(result, seen);
        if (runtime != null && fingerprint != null && epoch != null)
          unawaited(runtime
              .observeForeground(merged,
                  uid: uid,
                  fingerprint: fingerprint,
                  expectedEpoch: epoch,
                  isCurrent: () =>
                      unreadRevision == _unreadRevision &&
                      lifecycleRevision == _unreadLifecycleRevision &&
                      _canReadNotificationBaseline(
                          uid, fingerprint, generation))
              .catchError((Object _) {}));
      }
    } catch (_) {
      if (seen.isCurrent()) {
        _unreadFailures++;
        final backoffMinutes = 1 << (_unreadFailures - 1).clamp(0, 3);
        _unreadRetryAfter =
            DateTime.now().add(Duration(minutes: backoffMinutes));
      }
    } finally {
      if (_readingUnread == request) _readingUnread = null;
    }
  }

  Future<bool> _zeroCachedChatSnapshot(
      MessageSnapshot<ChatConversation> snapshot) async {
    try {
      final items = await snapshot.read();
      var changed = false;
      final updated = [
        for (final item in items)
          if (item.unread > 0)
            () {
              changed = true;
              return (
                id: item.id,
                group: item.group,
                request: item.request,
                title: item.title,
                preview: item.preview,
                unread: 0,
                avatar: item.avatar,
                ext: item.ext,
              );
            }()
          else
            item,
      ];
      if (changed) {
        await snapshot.write(updated);
      }
      return changed;
    } catch (_) {
      return false;
    }
  }

  Future<void> _clearCachedChatUnread(String uid) async {
    await Future.wait([
      _zeroCachedChatSnapshot(_messageCache.conversations(uid, false)),
      _zeroCachedChatSnapshot(_messageCache.conversations(uid, true)),
    ]);
  }

  Future<({bool attempted, bool clearedDirect, bool clearedGroups})>
      _clearChatUnread({
    required String uid,
    required UnreadCounts previous,
    required bool desktopReady,
    required bool Function() current,
    required int desktopGeneration,
    required List<ChatConversation> cachedInbox,
    required List<ChatConversation> cachedRequests,
  }) async {
    final cachedHasUnread = cachedInbox.any((c) => c.unread > 0) ||
        cachedRequests.any((c) => c.unread > 0);
    if (!previous.hasChatsUnread &&
        previous.direct != null &&
        previous.groups != null &&
        !cachedHasUnread) {
      return (attempted: false, clearedDirect: true, clearedGroups: true);
    }

    final chatApi = ChatApi(
      uid: uid,
      getJson: _getJson,
      sendText: (_, __) async {},
      isCurrent: current,
    );
    final merged = <(bool, String), ChatConversation>{};
    try {
      final page1 = await chatApi.conversations(1);
      if (!current()) {
        return (attempted: true, clearedDirect: false, clearedGroups: false);
      }
      for (final chat in page1.items) {
        if (chat.unread > 0) merged[(chat.group, chat.id)] = chat;
      }
      if (page1.items.isNotEmpty &&
          page1.items.every((chat) => chat.unread > 0) &&
          page1.more) {
        try {
          final page2 = await chatApi.conversations(2);
          if (!current()) {
            return (
              attempted: true,
              clearedDirect: false,
              clearedGroups: false
            );
          }
          for (final chat in page2.items) {
            if (chat.unread > 0) merged[(chat.group, chat.id)] = chat;
          }
        } catch (_) {}
      }
    } catch (_) {}

    for (final chat in [...cachedInbox, ...cachedRequests]) {
      if (chat.unread > 0)
        merged.putIfAbsent((chat.group, chat.id), () => chat);
    }
    if (!current()) {
      return (attempted: true, clearedDirect: false, clearedGroups: false);
    }

    final unreadList = merged.values.toList();
    final hasUnreadRequests = cachedRequests.any((c) => c.unread > 0) ||
        unreadList.any((c) => !c.group && c.request);
    final hasUnreadGroups = unreadList.any((c) => c.group);
    final clearRequests = (previous.direct ?? 1) > 0 || hasUnreadRequests;
    final clearGroupNotices = (previous.groups ?? 1) > 0 || hasUnreadGroups;

    ({
      int attempted,
      int cleared,
      bool rateLimited,
      bool needsSession
    })? remoteResult;
    if (desktopReady && _desktopSession.generation == desktopGeneration) {
      final remote = ChatRemoteApi(
        uid: uid,
        isCurrent: () =>
            current() && _desktopSession.generation == desktopGeneration,
        get: (_, __) async => throw StateError('unused'),
        post: (path, fields) => _webIm.post(
          path,
          fields,
          uid,
          allowCachedIdentity: true,
        ),
      );
      try {
        remoteResult = await remote.clearUnreadConversations(
          conversations: unreadList,
          clearRequests: clearRequests,
          clearGroupNotices: clearGroupNotices,
          maxConversations: 12,
        );
      } catch (_) {}
      if (!current()) {
        return (attempted: true, clearedDirect: false, clearedGroups: false);
      }
    }

    final needMobileFallback = remoteResult == null ||
        remoteResult.needsSession ||
        (remoteResult.cleared == 0 &&
            unreadList.any((c) => !c.requiresExplicitHistoryRead));
    var mobileCleared = false;
    var mobileRateLimited = false;
    if (needMobileFallback && remoteResult?.rateLimited != true) {
      final fallbackChats = unreadList
          .where((c) => !c.requiresExplicitHistoryRead)
          .take(6)
          .toList();
      for (var i = 0; i < fallbackChats.length; i += 2) {
        final batch = fallbackChats.skip(i).take(2).toList();
        await Future.wait([
          for (final chat in batch)
            () async {
              try {
                final uri = Uri.https(
                  'm.weibo.cn',
                  chat.group ? '/api/groupchat/list' : '/api/chat/list',
                  {
                    if (chat.group) 'gid': chat.id else 'uid': chat.id,
                    if (!chat.group) 'unfollowing': chat.request ? '1' : '0',
                    'count': '1',
                  },
                );
                await _getJson(uri);
                mobileCleared = true;
              } on FeedException catch (error) {
                if (error.rateLimited) mobileRateLimited = true;
              } catch (_) {}
            }(),
        ]);
        if (!current() || mobileRateLimited) break;
      }
      if (current() && clearRequests && !mobileRateLimited) {
        try {
          await chatApi.conversations(1, requests: true);
        } catch (_) {}
      }
    }

    await _clearCachedChatUnread(uid);
    final remoteSucceeded = remoteResult != null &&
        !remoteResult.needsSession &&
        !remoteResult.rateLimited &&
        (remoteResult.cleared > 0 || remoteResult.attempted == 0);
    final fallbackSucceeded = mobileCleared && !mobileRateLimited;
    final hadDirect = (previous.direct ?? 0) > 0 ||
        unreadList.any((c) => !c.group) ||
        cachedRequests.any((c) => c.unread > 0);
    final hadGroups = (previous.groups ?? 0) > 0 || hasUnreadGroups;
    final clearedGroups = !hadGroups || remoteSucceeded || fallbackSucceeded;
    final clearedDirect = !hadDirect || remoteSucceeded || fallbackSucceeded;
    return (
      attempted: true,
      clearedDirect: clearedDirect,
      clearedGroups: clearedGroups,
    );
  }

  Future<bool?> _markNotificationsRead() async {
    final uid = _account.verifiedUid;
    final mobile = _session.generation;
    final desktop = _desktopSession.generation;
    final fingerprint = _session.loginFingerprint;
    if (uid == null || fingerprint == null || _markingNotificationsRead) {
      return null;
    }
    bool current() =>
        mounted &&
        !_changingSession &&
        _account.isLoggedIn &&
        _account.verifiedUid == uid &&
        _session.generation == mobile &&
        _session.loginFingerprint == fingerprint;
    if (!current()) return null;

    final previous = _unread;
    _unreadRevision++;
    _cancelReminderClear();
    _markingNotificationsRead = true;
    try {
      final cachedBatches = await Future.wait([
        _messageCache
            .conversations(uid, false)
            .read()
            .catchError((Object _) => const <ChatConversation>[]),
        _messageCache
            .conversations(uid, true)
            .read()
            .catchError((Object _) => const <ChatConversation>[]),
      ]);
      if (!current()) return null;
      final cachedInbox = cachedBatches[0];
      final cachedRequests = cachedBatches[1];

      setState(() {
        _unread = previous.withAllMessagesRead();
        _chatReadRevision++;
      });
      unawaited(_clearCachedChatUnread(uid));

      final desktopReady =
          await _verifyDesktopOwner(uid).catchError((Object _) => false);
      if (!current()) return null;
      void checkWriteOwner() {
        if (!current() || _desktopSession.generation != desktop) {
          throw const FeedException(Copy.yourAccountHasChanged);
        }
      }

      late ({
        bool attempted,
        bool clearedDirect,
        bool clearedGroups
      }) chatOutcome;
      await Future.wait([
        () async {
          if (!desktopReady) return;
          try {
            checkWriteOwner();
            await _messagesApi.clearNotificationReminders(
              (uri, fields) => _desktopTransport.postForm(
                uri,
                {for (final entry in fields.entries) entry.key: '${entry.value}'},
                beforeSend: checkWriteOwner,
              ),
              current: previous,
            );
          } catch (_) {
            if (!current()) rethrow;
          }
        }(),
        () async {
          chatOutcome = await _clearChatUnread(
            uid: uid,
            previous: previous,
            desktopReady: desktopReady,
            current: current,
            desktopGeneration: desktop,
            cachedInbox: cachedInbox,
            cachedRequests: cachedRequests,
          );
        }(),
      ]);
      if (!current()) return null;
      var confirmed = await UnreadCounts.fetch(_getJson, uid);
      if (!current()) return null;
      if (!confirmed.notificationsRead) {
        // Verify the mobile clears before visiting any remaining desktop
        // inbox. A successful page read alone does not prove the badge cleared.
        await _messagesApi.clearUnreadCategories(confirmed,
            getMobile: _getJson);
        if (!current()) return null;
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (!current()) return null;
        confirmed = await UnreadCounts.fetch(_getJson, uid);
        if (!current()) return null;
        if (!confirmed.notificationsRead && desktopReady) {
          await _messagesApi.clearUnreadCategories(confirmed,
              getDesktop: _desktopTransport.getJson);
          await Future<void>.delayed(const Duration(milliseconds: 300));
          if (!current()) return null;
          confirmed = await UnreadCounts.fetch(_getJson, uid);
          if (!current()) return null;
        }
      }
      if (confirmed.groups == null &&
          (chatOutcome.clearedGroups || previous.groups == 0)) {
        confirmed = confirmed.withGroups(0);
      }
      final chatsConfirmed = confirmed.chatsRead &&
          (confirmed.groups != null ||
              chatOutcome.clearedGroups ||
              (previous.groups ?? 0) == 0) &&
          (confirmed.direct != null ||
              chatOutcome.clearedDirect ||
              (previous.direct ?? 0) == 0);
      final seen = _followerSeenFor(uid, mobile);
      await seen.ready;
      if (!current()) return null;
      setState(() {
        seen.observeCount(confirmed.followers);
        _unread = confirmed;
        if (!chatsConfirmed) _chatSyncRevision++;
      });
      _newFollowersUnread.value = seen.visibleCount;
      final notifications = widget.notifications;
      if (notifications != null) {
        unawaited(
          notifications
              .observeForeground(confirmed,
                  uid: uid,
                  fingerprint: fingerprint,
                  afterMarkRead: true,
                  isCurrent: current)
              .timeout(const Duration(seconds: 3))
              .catchError((Object _) {
            DiagnosticLog.app.record(
                DiagnosticEvent.notificationCheck, DiagnosticOutcome.failed,
                target: DiagnosticTarget.foreground);
          }),
        );
      }
      return current() ? (confirmed.notificationsRead && chatsConfirmed) : null;
    } catch (_) {
      // Never restore the previous account's badges after a session change.
      if (!current()) return null;
      setState(() {
        _unread = previous;
        _chatSyncRevision++;
      });
      return false;
    } finally {
      _markingNotificationsRead = false;
    }
  }

  bool _canReadNotificationBaseline(
      String uid, String fingerprint, int generation) {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return mounted &&
        !_changingSession &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
        _account.isLoggedIn &&
        _account.verifiedUid == uid &&
        _session.generation == generation &&
        _session.loginFingerprint == fingerprint;
  }

  Future<({UnreadCounts counts, bool Function() isCurrent})?>
      _loadNotificationBaseline(NotificationIdentity identity) async {
    final generation = _session.generation;
    final unreadRevision = _unreadRevision;
    bool current() =>
        !_markingNotificationsRead &&
        unreadRevision == _unreadRevision &&
        _canReadNotificationBaseline(
            identity.uid, identity.fingerprint, generation);
    if (!current()) return null;
    var counts =
        _freshUnread.recent(identity.uid, generation, unreadRevision) ??
            await UnreadCounts.fetch(_getJson, identity.uid);
    if (counts.groups == null && current()) {
      final runtime = widget.notifications;
      final prefs = await runtime?.store.read().then<NotificationPreferences?>(
          (v) => v,
          onError: (Object _) => null);
      if (prefs != null &&
          prefs.kinds.contains(NotificationKind.groups) &&
          current()) {
        try {
          final msglist = await _getJson(
              Uri.https('m.weibo.cn', '/message/msglist', {'page': '1'}));
          final groupTotal = ChatApi.parseGroupUnreadTotal(msglist);
          if (groupTotal != null) {
            counts = counts.withGroups(groupTotal);
          }
        } catch (_) {
          // Best-effort baseline for group unread counts.
        }
      }
    }
    return (counts: counts, isCurrent: current);
  }

  WebSession get _session => widget.session;
  late final _desktopSession =
      widget.desktopSession ?? WebSession(site: WeiboSite.desktop);
  late final _loginSessions = LoginSessions([_session, _desktopSession]);
  late final _ssoVault =
      widget.ssoVault ?? widget.ssoRenewer?.ssoVault ?? SsoCookieVault();
  SilentSsoRenewer? _ownedSsoRenewer;
  late final _ssoRenewer = widget.ssoRenewer ??
      (_ownedSsoRenewer = SilentSsoRenewer(
          mobileSession: _session,
          desktopSession: _desktopSession,
          ssoVault: _ssoVault));
  late final _savedAccounts = widget.savedAccounts ?? SavedAccountsStore();
  late final _draftsBox = widget.draftsBox ?? DraftsBoxStore(_draftStorage);
  late final _draftSessionChanges = Listenable.merge([_session, _account]);
  String? get _draftOwner =>
      _changingSession ? null : _account.verifiedUid ?? _messageUid;
  ({
    String uid,
    int generation,
    String fingerprint,
    Future<bool> verified
  })? _desktopAccountCheck;

  Future<bool> _verifyDesktopOwner(String uid) {
    final fingerprint = _desktopSession.loginFingerprint;
    if (fingerprint == null) return Future.value(false);
    final generation = _desktopSession.generation;
    final cached = _desktopAccountCheck;
    if (cached != null &&
        cached.uid == uid &&
        cached.generation == generation &&
        cached.fingerprint == fingerprint) {
      return cached.verified;
    }
    late final Future<bool> verified;
    verified = _desktopTransport
        .getJson(
      Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}),
      restoreSession: false,
    )
        .then((json) {
      requireSuccess(json);
      final ok = '${json['data']}' == uid &&
          _desktopSession.loginFingerprint == fingerprint &&
          _desktopSession.generation == generation;
      if (ok) _desktopSession.requestScope?.verified(uid);
      if (!ok && identical(_desktopAccountCheck?.verified, verified)) {
        _desktopAccountCheck = null;
      }
      return ok;
    }, onError: (Object error, StackTrace stack) {
      if (identical(_desktopAccountCheck?.verified, verified)) {
        _desktopAccountCheck = null;
      }
      Error.throwWithStackTrace(error, stack);
    });
    _desktopAccountCheck = (
      uid: uid,
      generation: generation,
      fingerprint: fingerprint,
      verified: verified
    );
    return verified;
  }

  final _desktopRenewals = <String, Future<bool>>{};
  bool _reverifyingDesktop = false;

  Future<bool> _renewDesktopSession(String uid) {
    final mobile = _session.generation;
    bool current() =>
        mounted &&
        !_restoring &&
        !_changingSession &&
        _account.isLoggedIn &&
        _account.verifiedUid == uid &&
        _session.generation == mobile;
    if (!current()) return Future.value(false);
    return _desktopRenewals.putIfAbsent(uid, () async {
      try {
        if (!await _ssoRenewer.renewDesktop(uid) || !current()) return false;
        await _desktopVerified(uid);
        return current();
      } finally {
        _desktopRenewals.remove(uid);
      }
    });
  }

  Future<void> _desktopVerified(String uid) async {
    _desktopSession.requestScope?.verified(uid);
    _desktopAccountCheck = null;
    _verifiedTimelineSession = null;
    await _desktopSession.requests.clearRateLimit();
    if (mounted && !_changingSession && _account.verifiedUid == uid)
      _refreshSavedAccount();
  }

  Future<void> _reverifyDesktopForWebIm(String uid) async {
    final mobile = _session.generation;
    bool current() =>
        mounted &&
        !_changingSession &&
        _account.verifiedUid == uid &&
        _session.generation == mobile;
    if (_reverifyingDesktop || !current()) return;
    _reverifyingDesktop = true;
    try {
      _ssoRenewer.resetCooldown();
      final renewed = await _renewDesktopSession(uid);
      var desktopAlreadyValid = renewed && current();
      if (!desktopAlreadyValid &&
          current() &&
          _desktopSession.loginFingerprint != null) {
        try {
          desktopAlreadyValid = await _verifyDesktopOwner(uid);
        } catch (_) {
          desktopAlreadyValid = false;
        }
      }
      if (desktopAlreadyValid && current()) {
        try {
          await _webIm.verifyAccount(uid);
          return;
        } on FeedException catch (error) {
          if (!error.needsSession) return;
        } on Object catch (_) {
          return;
        }
      }
      if (!current()) return;
      await _ssoVault.restoreToNative();
      if (!current()) return;
      final route = MaterialPageRoute<bool>(
          builder: (_) => SessionPage(
              session: _desktopSession,
              expectedUid: uid,
              autoReturn: true,
              verifyWebIm: desktopAlreadyValid));
      final completed = await Navigator.of(context).push(route);
      await route.completed;
      if (completed != true || !current()) return;
      await _ssoVault.captureFromNative();
      if (!current()) return;
      await _desktopSession.restore();
      if (current() &&
          !_desktopSession.restoreFailed &&
          _desktopSession.loginFingerprint != null) await _desktopVerified(uid);
    } finally {
      _reverifyingDesktop = false;
    }
  }

  Future<void> _reverifyDesktopForBoard(String uid, int index) async {
    final mobile = _session.generation;
    bool current() =>
        mounted &&
        !_changingSession &&
        _account.verifiedUid == uid &&
        _session.generation == mobile;
    if (_reverifyingDesktop || !current()) return;
    _reverifyingDesktop = true;
    try {
      _ssoRenewer.resetCooldown();
      final renewed = await _renewDesktopSession(uid);
      var verified = renewed && current();
      if (!verified && current() && _desktopSession.loginFingerprint != null) {
        try {
          verified = await _verifyDesktopOwner(uid);
        } catch (_) {
          verified = false;
        }
      }
      if (!verified && current()) {
        await _ssoVault.restoreToNative();
        if (!current()) return;
        final route = MaterialPageRoute<bool>(
            builder: (_) => SessionPage(
                session: _desktopSession, expectedUid: uid, autoReturn: true));
        final completed = await Navigator.of(context).push(route);
        await route.completed;
        if (completed != true || !current()) return;
        await _ssoVault.captureFromNative();
        if (!current()) return;
        await _desktopSession.restore();
        if (current() &&
            !_desktopSession.restoreFailed &&
            _desktopSession.loginFingerprint != null) {
          await _desktopVerified(uid);
          verified = true;
        }
      }
      if (verified && current()) {
        unawaited(_boardFeed(index).refresh());
        unawaited(_discoverBoards(force: true));
      }
    } finally {
      _reverifyingDesktop = false;
    }
  }

  Future<void> _clearLoginPauses() async {
    await Future.wait([
      _session.requests.clearRateLimit(),
      _desktopSession.requests.clearRateLimit()
    ]);
  }

  Future<SavedAccount?> _saveCurrentAccount(
      {bool duringHandoff = false}) async {
    final uid = _account.verifiedUid;
    final fingerprint = _session.loginFingerprint;
    final mobile = _session.generation, desktop = _desktopSession.generation;
    if (uid == null || fingerprint == null) return null;
    bool current() =>
        mounted &&
        (!_changingSession || duringHandoff) &&
        _account.verifiedUid == uid &&
        _session.generation == mobile &&
        _desktopSession.generation == desktop &&
        _session.loginFingerprint == fingerprint;
    if (!current()) return null;

    var desktopVerified = false;
    try {
      desktopVerified = await _verifyDesktopOwner(uid);
    } catch (_) {
      // A cold-start desktop failure can be retried after the next restore.
      if (_desktopAccountCheck?.generation == desktop) {
        _desktopAccountCheck = null;
      }
      final saved = await _savedAccounts.load().catchError((Object error) {
        if (!duringHandoff) throw error;
        return <SavedAccount>[];
      });
      final existing = saved.where((account) => account.uid == uid).firstOrNull;
      final desktopFingerprint = _desktopSession.loginFingerprint;
      desktopVerified = desktopFingerprint != null &&
          existing != null &&
          WebSession.fingerprint(existing.desktopCookies) == desktopFingerprint;
    }
    if (!current()) return null;
    final account = SavedAccount(
      uid: uid,
      screenName: _account.name ?? '',
      avatarUrl: _account.profile?.avatar,
      mobileCookies: _session.exportCookies(),
      desktopCookies: desktopVerified ? _desktopSession.exportCookies() : [],
      ssoCookies: await _ssoVault.captureFromNative(),
      loginFingerprint: fingerprint,
      updatedAt: DateTime.now(),
    );
    try {
      await _savedAccounts.upsert(account, isCurrent: current);
    } catch (_) {
      if (!duringHandoff) rethrow;
      // A verified in-memory snapshot can still restore a cancelled handoff.
    }
    return current() ? account : null;
  }

  Future<SavedAccount?> _saveHandoffAccount() async {
    try {
      final saved = await _saveCurrentAccount(duringHandoff: true);
      if (saved != null) return saved;
      final fingerprint = _session.loginFingerprint;
      final uid = _offlineMessageFingerprint != null &&
              _offlineMessageFingerprint == fingerprint
          ? _offlineMessageUid
          : null;
      if (uid != null && fingerprint != null && _session.hasCookies) {
        final accounts = await _savedAccounts.load();
        final existing = accounts
            .where((a) => a.uid == uid && a.loginFingerprint == fingerprint)
            .firstOrNull;
        if (existing != null) return existing;
        return SavedAccount(
          uid: uid,
          screenName: _account.name ?? '',
          avatarUrl: _account.profile?.avatar,
          mobileCookies: _session.exportCookies(),
          desktopCookies: _desktopSession.exportCookies(),
          ssoCookies: await _ssoVault.readStored(),
          loginFingerprint: fingerprint,
          updatedAt: DateTime.now(),
        );
      }
      return null;
    } catch (_) {
      // A missing or unserializable backup must not interrupt authentication.
      return null;
    }
  }

  void _refreshSavedAccount() {
    if (!_restoring && !_changingSession && _account.isLoggedIn) {
      unawaited(
          _saveCurrentAccount().then<void>((_) {}, onError: (Object _) {}));
    }
  }

  late final _guestCookies = GuestCookieBootstrap(_session);
  late final _transport =
      WeiboTransport(_session, diagnostics: DiagnosticLog.app);
  late final _desktopTransport =
      WeiboTransport(_desktopSession, diagnostics: DiagnosticLog.app);
  late final _desktopApi = DesktopFeedApi(getJson: _desktopTransport.getJson);
  final _subscriptionStores = <String, SubscriptionStore>{};
  late final _libraryApi = AccountLibraryApi(
      getJson: _desktopTransport.getJson,
      postForm: _desktopTransport.postForm,
      generation: () => _desktopSession.generation);
  late final _webIm =
      WebImTransport(session: _desktopSession, owner: () => _messageUid);
  late final _detailApi = PostDetailApi(
      getJson: _getJson,
      canReadDesktopMedia: () =>
          _account.isLoggedIn &&
          _desktopSession.loginFingerprint != null &&
          !_desktopTransport.isRateLimited);
  late final _api = WeiboApi(getJson: _getJson);
  ({int generation, String? serverUid, bool needsSession})? _lastAccountConfig;
  late final _account = AccountSession(
      session: _session,
      silentRenew: (expectedUid) => _ssoRenewer.renewMobile(expectedUid),
      knownUid: () => _offlineMessageUid != null &&
              (_session.loginFingerprint == null ||
                  _session.loginFingerprint == _offlineMessageFingerprint)
          ? _offlineMessageUid
          : null,
      getJson: (uri) async {
        final generation = _session.generation;
        try {
          final json = await _transport.getJson(uri,
              restoreSession: false, bypassCache: true);
          if (_session.generation == generation) {
            final ok = json['ok'];
            final data = asMap(json['data']);
            final login = data['login'];
            final serverUid = (ok == 1 || ok == true) &&
                    (login == true || login == 1 || login == '1')
                ? '${data['uid'] ?? ''}'
                : null;
            _lastAccountConfig = (
              generation: generation,
              serverUid: RegExp(r'^[1-9]\d*$').hasMatch(serverUid ?? '')
                  ? serverUid
                  : null,
              needsSession: ok == -100 || ok == '-100',
            );
          }
          return json;
        } on FeedException catch (error) {
          if (_session.generation == generation &&
              error.needsSession &&
              !error.rateLimited) {
            _lastAccountConfig = (
              generation: generation,
              serverUid: null,
              needsSession: true,
            );
          }
          rethrow;
        }
      },
      diagnostics: DiagnosticLog.app,
      fetchProfile: _loadAccountProfile);

  Future<UserProfile> _loadAccountProfile(String uid) async {
    final reading = widget.reading;
    final cache = reading == null ? null : ProfileCache(reading, uid, uid);
    try {
      return await ProfileApi(getJson: _getJson).fetch(uid);
    } catch (_) {
      final cached = await cache?.loadProfile();
      if (cached != null) return cached;
      rethrow;
    }
  }

  late final _messagesApi = MessagesApi(
      getJson: _getJson,
      getDesktopJson: _desktopTransport.getJson,
      expectedUid: () => _account.uid,
      sessionGeneration: () =>
          (_session.generation, _desktopSession.generation),
      diagnostics: DiagnosticLog.app);
  // Each transport uses the session and request allowlist for its own host.
  Future<Map<String, dynamic>> _getJson(Uri uri) => uri.host == 'weibo.com'
      ? _desktopTransport.getJson(uri)
      : _transport.getJson(uri);

  String? _displayedUid;
  late final _messageCache = MessageCache(reading: widget.reading);
  static const _messageIdentity = 'message_cache_owner';
  String? _offlineMessageUid, _offlineMessageFingerprint;
  Future<void> _messageIdentityWrites = Future.value();

  String? get _messageUid => _changingSession
      ? null
      : _account.isLoggedIn
          ? _account.uid
          : (_account.status == AccountStatus.unavailable ||
                      _account.status == AccountStatus.expired ||
                      _account.status == AccountStatus.restoring) &&
                  _offlineMessageFingerprint != null &&
                  _offlineMessageFingerprint == _session.loginFingerprint
              ? _offlineMessageUid
              : null;

  Future<void> _saveMessageOwner(String? uid, {bool ignoreFailure = true}) {
    final fingerprint = uid == null ? null : _session.loginFingerprint;
    _offlineMessageUid = uid;
    _offlineMessageFingerprint = fingerprint;
    final operation = _messageIdentityWrites.then((_) async {
      if (uid == null || fingerprint == null) {
        await _draftStorage.delete(key: _messageIdentity);
      } else {
        await _draftStorage.write(
            key: _messageIdentity, value: '$uid:$fingerprint');
      }
    });
    _messageIdentityWrites = operation.catchError((Object _) {});
    return ignoreFailure ? _messageIdentityWrites : operation;
  }

  FeedController _feed(
    DiagnosticTarget target,
    DiagnosticSource source,
    Future<FeedPage> Function(FeedCursor?) load,
  ) =>
      FeedController(
          load: load,
          diagnostics: DiagnosticLog.app,
          diagnosticTarget: target,
          readingStore:
              target == DiagnosticTarget.latest ? widget.reading : null,
          diagnosticSource: source);

  late final _feeds = [
    _feed(DiagnosticTarget.recommended, DiagnosticSource.mobile,
        (cursor) => _loadPublicFeed(FeedKind.recommended, cursor)),
    _feed(DiagnosticTarget.hot, DiagnosticSource.mobile,
        (cursor) => _loadPublicFeed(FeedKind.hot, cursor)),
    _feed(DiagnosticTarget.following, DiagnosticSource.desktop, _loadFollowing),
    _feed(DiagnosticTarget.latest, DiagnosticSource.desktop, _loadLatest),
  ]..asMap().forEach(_trackHomeRefresh);

  void _trackHomeRefresh(int index, FeedController feed) {
    final scope = 'home:$index';
    final bus = AppMutationBus.instance;
    var refreshing = false;
    feed.addListener(() {
      final finished = refreshing && !feed.loading;
      refreshing = feed.refreshing;
      if (!feed.attempted) {
        // A reset ends the previous session's backoff for this board.
        bus.recordSuccess(scope);
      } else if (finished) {
        if (feed.error?.rateLimited == true) {
          bus.recordRateLimit(scope);
        } else if (feed.error == null) {
          bus.recordSuccess(scope);
        }
      }
    });
  }

  Future<FeedPage> _loadFollowing(FeedCursor? cursor) async {
    if (cursor != null && !cursor.parameters.containsKey('list_id')) {
      return _api.fetchFeed(FeedKind.following, cursor);
    }
    try {
      return await _desktopApi.fetchFeed(latest: false, cursor: cursor);
    } catch (desktopError) {
      final isAccountChanged = desktopError is FeedException &&
          (desktopError.effectiveKind == FeedErrorKind.accountChanged ||
              desktopError.displayMessage == Copy.yourAccountHasChanged);
      if (cursor == null &&
          !_changingSession &&
          _account.isLoggedIn &&
          _session.hasCookies &&
          !_transport.isRateLimited &&
          !isAccountChanged) {
        try {
          return await _api.fetchFeed(FeedKind.following, null);
        } catch (_) {
          // Preserve the primary desktop failure details when mobile fallback also fails.
        }
      }
      throw desktopError;
    }
  }

  Future<FeedPage> _loadLatest(FeedCursor? cursor) async {
    final uid = _account.uid;
    final mobile = _session.generation;
    if (widget.reading == null) {
      return _desktopApi.fetchFeed(latest: true, cursor: cursor);
    }
    if (!_account.isLoggedIn || uid == null || _changingSession) {
      throw const FeedException(Copy.logInToViewYourFollowingFeed,
          needsSession: true);
    }
    Future<FeedPage> fetchDesktop() async {
      final desktop = _desktopSession.generation;
      bool current() =>
          mounted &&
          !_changingSession &&
          _account.isLoggedIn &&
          _account.uid == uid &&
          _session.generation == mobile &&
          _desktopSession.generation == desktop;
      if (_verifiedTimelineSession != (uid, mobile, desktop)) {
        final identity = await _desktopTransport.getJson(
            Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
        requireSuccess(identity);
        if ('${identity['data']}' != uid || !current()) {
          throw const FeedException(Copy.yourDesktopLoginBelongsToADifferent,
              needsSession: true);
        }
        _desktopSession.requestScope?.verified(uid);
        _verifiedTimelineSession = (uid, mobile, desktop);
      }
      final page = await _desktopApi.fetchFeed(latest: true, cursor: cursor);
      if (!current()) {
        throw const FeedException(Copy.yourAccountHasChanged,
            needsSession: true);
      }
      return page;
    }

    try {
      try {
        return await fetchDesktop();
      } on FeedException catch (error) {
        if (!error.needsSession ||
            error.rateLimited ||
            error.effectiveKind == FeedErrorKind.accountChanged ||
            error.displayMessage == Copy.yourAccountHasChanged ||
            _session.generation != mobile ||
            !await _renewDesktopSession(uid)) rethrow;
        return await fetchDesktop();
      }
    } catch (error) {
      final changed = error is FeedException &&
          (error.effectiveKind == FeedErrorKind.accountChanged ||
              error.displayMessage == Copy.yourAccountHasChanged);
      if (cursor == null &&
          !changed &&
          mounted &&
          !_changingSession &&
          _account.isLoggedIn &&
          _account.uid == uid &&
          _session.generation == mobile &&
          _session.hasCookies &&
          !_transport.isRateLimited) {
        try {
          return await _api.fetchFeed(FeedKind.following, null);
        } catch (_) {
          // Preserve the desktop error if both sources fail.
        }
      }
      rethrow;
    }
  }

  final _timelinePageLimit = ValueNotifier(1);
  Future<void> _limitWrite = Future.value();
  static const _pageLimitKey = 'reading.timeline.pages';

  void _applyTimelinePageLimit(int value) {
    _feeds[3].timelineRefreshPageLimit = value;
    for (final feed in _boardFeeds.values) {
      feed.timelineRefreshPageLimit = value;
    }
  }

  Future<void> _restoreTimelineLimit() async {
    try {
      final value = int.tryParse(await AppPreferencesStore.instance
              .read(_pageLimitKey, legacy: _draftStorage) ??
          '');
      if (mounted &&
          value != null &&
          const [1, 3, 5].contains(value) &&
          !_selectedTimelineLimit) {
        _applyTimelinePageLimit(value);
        _timelinePageLimit.removeListener(_saveTimelineLimit);
        _timelinePageLimit.value = value;
        _timelinePageLimit.addListener(_saveTimelineLimit);
      }
    } catch (_) {
      // The default still allows manual continuation of a gap.
    }
  }

  bool _selectedTimelineLimit = false;
  void _saveTimelineLimit() {
    _selectedTimelineLimit = true;
    final value = _timelinePageLimit.value;
    _applyTimelinePageLimit(value);
    _limitWrite = _limitWrite
        .then((_) => AppPreferencesStore.instance
            .write(_pageLimitKey, '$value', legacy: _draftStorage))
        .catchError((Object _) {});
  }

  Future<void> _restoreBackupPageLimit(int value) async {
    final write = _limitWrite.then(
      (_) => AppPreferencesStore.instance
          .write(_pageLimitKey, '$value', legacy: _draftStorage),
    );
    _limitWrite = write.catchError((Object _) {});
    await write;
    if (!mounted) return;
    _selectedTimelineLimit = true;
    _applyTimelinePageLimit(value);
    _timelinePageLimit.removeListener(_saveTimelineLimit);
    _timelinePageLimit.value = value;
    _timelinePageLimit.addListener(_saveTimelineLimit);
  }

  (String, int, int)? _verifiedTimelineSession;

  late final _boardsApi = HomeBoardsApi(_getJson);
  Map<int, HomeBoard> _boards = homeBoards;
  bool _boardCatalogResolved = false;
  final _boardIds = <String, int>{};
  final _boardFeeds = <int, FeedController>{};
  int _boardDiscovery = 0;
  DateTime? _lastBoardDiscovery;
  bool _discovering = false;

  Iterable<FeedController> get _allFeeds => [..._feeds, ..._boardFeeds.values];

  bool _usesTimelinePersistence(int id) {
    if (id == 3) return true;
    final board = _boards[id];
    return board != null &&
        board.needsLogin &&
        id != subscriptionsHomeBoardId &&
        id != superTopicHomeBoardId;
  }

  FeedController _boardFeed(int id) {
    if (id < 4) return _feeds[id];
    return _boardFeeds.putIfAbsent(id, () {
      final persistent = _usesTimelinePersistence(id);
      final boardKey = _boards[id]?.key ?? 'board_$id';
      final controller = FeedController(
          keepCursorOnOverlap: id == superTopicHomeBoardId,
          readingStore: persistent ? widget.reading : null,
          readingKey: boardKey,
          load: (cursor) async {
            final board = _boards[id];
            if (board == null)
              throw const FeedException(Copy.thisHomeFeedIsNoLongerAvailable);
            final owner = (_account.uid, _session.generation);
            final (uid, mobile) = owner;
            var desktop = _desktopSession.generation;
            var enforceDesktopGeneration = board.usesDesktop &&
                (cursor == null ||
                    cursor.parameters.containsKey('list_id') ||
                    !cursor.parameters.containsKey('gid'));
            void checkOwner() {
              if (!mounted ||
                  _changingSession ||
                  owner != (_account.uid, _session.generation) ||
                  (enforceDesktopGeneration &&
                      desktop != _desktopSession.generation)) {
                throw const FeedException(Copy.yourAccountHasChanged,
                    needsSession: true, kind: FeedErrorKind.accountChanged);
              }
            }

            checkOwner();
            final api = id == superTopicHomeBoardId
                ? HomeBoardsApi((uri) async {
                    checkOwner();
                    final result = await _getJson(uri);
                    checkOwner();
                    return result;
                  })
                : _boardsApi;
            Future<FeedPage> fetch() async {
              checkOwner();
              final page = await api.fetch(board, cursor, uid: uid);
              checkOwner();
              return page;
            }

            try {
              try {
                return await fetch();
              } on FeedException catch (error) {
                if (!enforceDesktopGeneration ||
                    uid == null ||
                    !await _renewDesktopRead(error, uid, mobile)) rethrow;
                desktop = _desktopSession.generation;
                return await fetch();
              }
            } catch (error) {
              final changed = error is FeedException &&
                  (error.effectiveKind == FeedErrorKind.accountChanged ||
                      error.displayMessage == Copy.yourAccountHasChanged ||
                      error.displayMessage ==
                          Copy.yourDesktopLoginBelongsToADifferent);
              if (board.usesDesktop &&
                  board.key != 'super-topic' &&
                  cursor == null &&
                  !changed &&
                  mounted &&
                  !_changingSession &&
                  _account.isLoggedIn &&
                  uid != null &&
                  _account.uid == uid &&
                  _session.generation == mobile &&
                  _session.hasCookies &&
                  !_transport.isRateLimited) {
                enforceDesktopGeneration = false;
                try {
                  final page =
                      await api.fetchMobileFallback(board, null, uid: uid);
                  checkOwner();
                  return page;
                } catch (_) {
                  // Preserve the desktop error if mobile fallback also fails.
                }
              }
              rethrow;
            }
          });
      if (persistent) {
        controller.timelineRefreshPageLimit = _timelinePageLimit.value;
      }
      _trackHomeRefresh(id, controller);
      return controller;
    });
  }

  static const _boardAutoRefreshInterval = Duration(minutes: 5);

  final _feedScrolls = <int, ScrollController>{};

  bool _isBoardNearTop(int id) {
    final scroll = _feedScrolls[id];
    if (scroll == null || !scroll.hasClients) return true;
    final position = scroll.position;
    if (!position.hasPixels) return true;
    final leadingEdge =
        position.hasContentDimensions ? position.minScrollExtent : 0.0;
    return position.pixels - leadingEdge <= 120;
  }

  void _invalidateDirectory() {
    _transport.invalidateDirectory();
    _desktopTransport.invalidateDirectory();
    _api.clearChannels();
  }

  Future<void> _discoverBoards(
      {bool force = false, bool directoryInvalidated = false}) async {
    if (_changingSession) return;
    final uid = _account.isLoggedIn ? _account.uid : null;
    if (uid == null) return;
    final canReadDesktop = _desktopSession.hasCookies;
    if (!force &&
        (_discovering ||
            (_boards.length > homeBoards.length &&
                BoardCatalogCache.fresh(_lastBoardDiscovery)))) return;
    if (force && !directoryInvalidated) _invalidateDirectory();
    final request = ++_boardDiscovery;
    final mobile = _session.generation, desktop = _desktopSession.generation;
    bool current() =>
        mounted &&
        request == _boardDiscovery &&
        mobile == _session.generation &&
        desktop == _desktopSession.generation &&
        uid == _account.uid &&
        !_changingSession;
    _discovering = true;
    try {
      if (!force && _lastBoardDiscovery == null) {
        final cached = await BoardCatalogCache.read(uid);
        if (!current()) return;
        if (cached != null) {
          final restored = {...homeBoards};
          for (final board in cached.boards) {
            restored[_boardIds.putIfAbsent(
                board.key, () => 100 + _boardIds.length)] = board;
          }
          setState(() {
            _boards = restored;
            _lastBoardDiscovery = cached.at;
            _boardCatalogResolved = true;
          });
          return;
        }
      }
      if (force) {
        _lastBoardDiscovery = null;
        await BoardCatalogCache.clear(uid);
        if (!current()) return;
      }
      await _fetchBoards(uid, canReadDesktop, force, current);
    } finally {
      if (request == _boardDiscovery) _discovering = false;
    }
  }

  Future<void> _fetchBoards(String uid, bool canReadDesktop, bool force,
      bool Function() current) async {
    Future<List<HomeBoard>?> read(
        Future<List<HomeBoard>> Function() fetch) async {
      try {
        return await fetch();
      } catch (_) {
        return null;
      }
    }

    final api = force
        ? _boardsApi
        : HomeBoardsApi((uri) => uri.host == 'weibo.com'
            ? _desktopTransport.getJson(uri, background: true)
            : _transport.getJson(uri, background: true));
    final results = await Future.wait([
      read(() => api.discoverMobile(signedIn: true)),
      if (canReadDesktop) read(() => api.discoverDesktop(uid)),
    ]);
    if (!current()) return;
    final mobileBoards = results.first;
    final desktopBoards = results.length == 2 ? results.last : null;
    final merged = <int, HomeBoard>{...homeBoards};
    final seenTargets = <String>{};
    final seenLabels = <String>{};
    void addUnique(HomeBoard board) {
      final target = board.target.trim();
      final label = board.label.trim();
      if ((target.isNotEmpty && !seenTargets.add(target)) ||
          (label.isNotEmpty && !seenLabels.add(label))) {
        return;
      }
      final id = _boardIds.putIfAbsent(board.key, () => 100 + _boardIds.length);
      merged[id] = board;
    }

    // Prefer desktop custom groups first so mobile/desktop never duplicate
    // the same Weibo follow group under different key prefixes.
    if (desktopBoards != null) {
      for (final board in desktopBoards) {
        addUnique(board);
      }
    } else if (canReadDesktop) {
      for (final board
          in _boards.values.where((b) => b.key.startsWith('desktop-group:'))) {
        addUnique(board);
      }
    }
    if (mobileBoards != null) {
      for (final board in mobileBoards) {
        addUnique(board);
      }
    } else {
      for (final board
          in _boards.values.where((b) => b.key.startsWith('mobile-group:'))) {
        addUnique(board);
      }
    }
    setState(() {
      _boards = merged;
      _boardCatalogResolved = true;
    });
    if (mobileBoards != null || desktopBoards != null) {
      final at = clock.now();
      _lastBoardDiscovery = at;
      await BoardCatalogCache.write(
          uid,
          at,
          merged.values.where((board) =>
              board.key.startsWith('mobile-group:') ||
              board.key.startsWith('desktop-group:')));
    }
  }

  bool _boardHasSession(int index) {
    final board = _boards[index]!;
    if (board.needsLogin && !_account.isLoggedIn) return false;
    if (_account.isLoggedIn && _session.hasCookies) return true;
    return (index == 2 || index == 3 || board.usesDesktop
            ? _desktopSession
            : _session)
        .hasCookies;
  }

  bool _boardAllowsGuest(int index) => index < 2 && _canBootstrapGuest;

  int _defaultHomeFeed = 1;
  bool _landingReady = false;
  int _homeNavigationRequest = 0;
  int _shellNavigationId = 0;
  ShellNavigationRequest? _shellNavigationRequest;
  final _notificationSyncRevisions = <MessageKind, int>{};
  int _homeFeedSessionRevision = 0;
  int? _activeFeed;
  bool _coldStartFeedPending = true;
  int? _skippedColdStartFeed;
  int _restoreAttempt = 0;
  bool _changingSession = false;

  bool get _canBootstrapGuest =>
      !_restoring &&
      !_changingSession &&
      _account.status == AccountStatus.guest;

  Future<FeedPage> _loadPublicFeed(FeedKind kind, FeedCursor? cursor) async {
    if (_restoring || _changingSession) {
      throw const FeedException(Copy.restoringYourLoginPleaseWait);
    }
    final generation = _session.generation;
    if (_canBootstrapGuest && !_session.hasCookies)
      await _guestCookies.prepare();
    if (_changingSession || !mounted || generation != _session.generation) {
      throw const FeedException(Copy.updatingYourLoginPleaseWait);
    }
    return _api.fetchFeed(kind, cursor);
  }

  int _sessionGeneration = 0;
  int _desktopGeneration = 0;
  String? _sessionFingerprint;
  String? _desktopCredentialsFingerprint;
  bool _restoring = true;
  Future<void>? _restoreFuture;
  bool _startupServicesPending = true;
  final _startupTimers = <Timer>[];
  final _resumeWork = ForegroundResumeWork();
  bool _foregroundRecheck = false;
  bool _welcomeOpen = false;
  bool _welcomeChecked = false;
  bool _pendingWelcomeOnStartup = false;
  bool _pendingWelcomeCheck = false;
  bool _deferredLandingServices = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_appUpdater.maybeCheckInBackground());
      widget.filters?.bindOfficial(_officialFilters);
    });
    _officialNotificationSettings.addListener(_officialNotificationChanged);
    WidgetsBinding.instance.addObserver(this);
    widget.notifications?.pendingTap.addListener(_notificationTapChanged);
    widget.notifications?.loadForegroundBaseline = _loadNotificationBaseline;
    _sessionFingerprint = _session.loginFingerprint;
    _session.addListener(_onSessionChanged);
    _desktopSession.addListener(_onDesktopSessionChanged);
    _account.addListener(_onAccountChanged);
    _syncEmojiDesktopLoader();
    _session.onAuthenticationRejected = () {
      if (mounted && !_restoring && !_changingSession) {
        unawaited(_account.recheck(DiagnosticTarget.requestRejected));
      }
    };
    _desktopSession.onAuthenticationRejected = () {
      final uid = _account.verifiedUid;
      if (uid != null) unawaited(_renewDesktopSession(uid));
      _desktopAccountCheck = null;
      _verifiedTimelineSession = null;
      DiagnosticLog.app.record(
          DiagnosticEvent.sessionCheck, DiagnosticOutcome.needsSession,
          target: DiagnosticTarget.requestRejected,
          source: DiagnosticSource.desktop);
    };
    _timelinePageLimit.addListener(_saveTimelineLimit);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Future<void> startRestore() async {
        if (widget.reading != null) await _restoreTimelineLimit();
        if (mounted) await _restore();
        if (mounted &&
            (!_welcomeChecked || _pendingWelcomeCheck) &&
            !_changingSession) {
          unawaited(_maybeShowWelcome());
        }
      }

      if (defaultTargetPlatform == TargetPlatform.iOS && useBackgroundWork) {
        _startupTimers.add(Timer(const Duration(milliseconds: 380), () {
          if (mounted) unawaited(startRestore());
        }));
      } else {
        unawaited(startRestore());
      }
    });
  }

  Future<bool> _hasLocalCredentials() async {
    if (_session.loginFingerprint != null || _offlineMessageUid != null) {
      return true;
    }
    try {
      final saved = await _savedAccounts.load();
      if (saved.isNotEmpty) return true;
    } catch (_) {
      // Ignore storage errors when checking saved accounts.
    }
    return false;
  }

  Future<void> _maybeShowWelcome({bool alreadyConfirmed = false}) async {
    if (_welcomeOpen) return;
    if (_changingSession || ModalRoute.of(context)?.isCurrent != true) {
      _pendingWelcomeCheck = true;
      return;
    }
    var shouldShow = alreadyConfirmed;
    if (!shouldShow) {
      final hasCredentials = await _hasLocalCredentials();
      if (!mounted || _welcomeOpen) return;
      if (_changingSession || ModalRoute.of(context)?.isCurrent != true) {
        _pendingWelcomeCheck = true;
        return;
      }
      shouldShow = await WelcomeOnboarding.shouldShow(
        isLoggedIn: _account.isLoggedIn,
        hasLocalCredentials: hasCredentials,
      );
      _welcomeChecked = true;
    }
    if (!shouldShow || !mounted || _welcomeOpen) return;
    if (_changingSession || ModalRoute.of(context)?.isCurrent != true) {
      _pendingWelcomeCheck = true;
      return;
    }
    await _openWelcomeWizard();
  }

  Future<void> _openWelcomeWizard({bool fromSettings = false}) async {
    if (!mounted || _welcomeOpen) return;
    if (!fromSettings &&
        (_changingSession || ModalRoute.of(context)?.isCurrent != true)) {
      _pendingWelcomeCheck = true;
      return;
    }
    _welcomeOpen = true;
    _pendingWelcomeOnStartup = false;
    _pendingWelcomeCheck = false;
    final notifications = widget.notifications;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => WelcomePage(
            isLoggedIn: () => _account.isLoggedIn,
            onLogin: _openSession,
            fromSettings: fromSettings,
            checkNotificationPermission: notifications == null
                ? null
                : () => notifications.delivery.granted(),
            requestNotificationPermission: notifications == null
                ? null
                : () => notifications.delivery.requestPermission(),
            checkNotificationEnabled: notifications == null
                ? null
                : () async {
                    final prefs = notifications.settings.preferences ??
                        await notifications.store.read();
                    return prefs.enabled;
                  },
            enableNotifications: notifications == null
                ? null
                : () => notifications.settings.setEnabled(true),
            openNotificationSettings: notifications?.delivery
                    is NotificationPlatform
                ? (notifications!.delivery as NotificationPlatform).openSettings
                : null,
          ),
        ),
      );
    } finally {
      _welcomeOpen = false;
      _pendingWelcomeOnStartup = false;
    }
    if (!mounted) return;
    final landing = switch (_account.status) {
      AccountStatus.authenticated => 3,
      AccountStatus.guest => 1,
      _ => _messageUid == null ? _defaultHomeFeed : 3,
    };
    final shouldShowShell = !_landingReady;
    final shouldStartServices = _deferredLandingServices;
    _deferredLandingServices = false;
    if (shouldShowShell || landing != _defaultHomeFeed) {
      setState(() {
        _defaultHomeFeed = landing;
        if (shouldShowShell) {
          _landingReady = true;
          _homeFeedSessionRevision++;
        }
      });
    }
    if (shouldStartServices && !_restoring && !_changingSession) {
      _startLandingServices(_restoreAttempt);
    }
    _bindNotificationIdentity();
    if (notifications != null && !_account.isLoggedIn && !_changingSession) {
      unawaited(notifications.reconcile().catchError((Object _) {}));
    }
  }

  Future<void> _restore(
      {bool returnToHome = false, bool reuseAccount = false}) async {
    if (!mounted || _changingSession) return;
    final operation =
        _restoreSession(returnToHome: returnToHome, reuseAccount: reuseAccount);
    _restoreFuture = operation;
    try {
      await operation;
    } finally {
      if (identical(_restoreFuture, operation)) _restoreFuture = null;
    }
  }

  Future<void> _restoreSession(
      {required bool returnToHome, required bool reuseAccount}) async {
    final attempt = ++_restoreAttempt;
    final span = DiagnosticLog.app.begin(DiagnosticEvent.sessionRestore);
    if (!_restoring) setState(() => _restoring = true);
    final identity = _offlineMessageUid == null
        ? _readMessageOwner(attempt)
        : Future<void>.value();
    final welcomeFlags = _welcomeChecked ? null : WelcomeOnboarding.readFlags();
    if (reuseAccount) {
      await identity;
    } else {
      final account = _account.restore(
          reason: !_landingReady
              ? DiagnosticTarget.coldStart
              : returnToHome
                  ? DiagnosticTarget.loginCompleted
                  : DiagnosticTarget.manualCheck,
          onLocalRestored: () =>
              _prepareOfflineLanding(attempt, identity, welcomeFlags),
          matchesSavedAccount: () =>
              _offlineMessageFingerprint != null &&
              _offlineMessageFingerprint == _session.loginFingerprint);
      await Future.wait([
        account,
        _desktopSession.restore(),
        identity,
      ]);
    }
    if (!mounted || attempt != _restoreAttempt) {
      span.finish(DiagnosticOutcome.cancelled);
      return;
    }
    final uid = _messageUid;
    widget.reading?.owner.value = uid;
    final landing = switch (_account.status) {
      AccountStatus.authenticated => 3,
      AccountStatus.guest => 1,
      _ => uid == null ? _defaultHomeFeed : 3,
    };
    span.finish(
        switch (_account.status) {
          AccountStatus.authenticated => DiagnosticOutcome.authenticated,
          AccountStatus.guest => DiagnosticOutcome.guest,
          AccountStatus.expired => DiagnosticOutcome.expired,
          _ => DiagnosticOutcome.unavailable,
        },
        target: landing == 3 ? DiagnosticTarget.latest : DiagnosticTarget.hot);
    setState(() {
      if (returnToHome && _account.isLoggedIn && !_welcomeOpen) {
        _homeNavigationRequest++;
      }
      _defaultHomeFeed = landing;
      if (!_welcomeOpen && !_pendingWelcomeOnStartup) {
        _landingReady = true;
      }
      _restoring = false;
      _homeFeedSessionRevision++;
    });
    if (_account.isLoggedIn &&
        (_offlineMessageUid != uid ||
            _offlineMessageFingerprint != _session.loginFingerprint)) {
      unawaited(_saveMessageOwner(uid));
    }
    _officialNotificationSettings.accountChanged();
    _officialAccountChanged();
    _bindNotificationIdentity();
    _refreshSavedAccount();
    _syncEmojiDesktopLoader();
    if (!_welcomeOpen && !_pendingWelcomeOnStartup) {
      _startLandingServices(attempt);
    } else {
      _deferredLandingServices = true;
    }
  }

  void _startLandingServices(int attempt) {
    final uid = _messageUid;
    if (uid != null &&
        widget.shellPreferences?.needsHomeBoardCatalog(uid) == true &&
        !_boardCatalogResolved) {
      if (_account.isLoggedIn) {
        unawaited(_discoverBoards());
      } else {
        setState(() => _boardCatalogResolved = true);
      }
    }
    if (!_startupServicesPending) {
      unawaited(_discoverBoards());
      _startLandingUnread();
      _refreshLandingEmoji();
      return;
    }
    for (final timer in _startupTimers) {
      timer.cancel();
    }
    _startupTimers.clear();

    void schedule(int milliseconds, VoidCallback work) {
      final timer =
          scheduleStartupTask(Duration(milliseconds: milliseconds), () {
        if (mounted && attempt == _restoreAttempt && !_changingSession) work();
      });
      if (timer != null) _startupTimers.add(timer);
    }

    schedule(1200, () {
      final currentUid = _messageUid;
      if (currentUid == null ||
          widget.shellPreferences?.needsHomeBoardCatalog(currentUid) == true ||
          _boards.length <= homeBoards.length) {
        unawaited(_discoverBoards());
      }
    });
    schedule(2500, _startLandingUnread);
    schedule(6000, () {
      if (widget.filters != null) unawaited(_officialFilters.syncAccount());
    });
    schedule(7500, () => unawaited(_officialNotificationSettings.refresh()));
    schedule(9000, () {
      _startupServicesPending = false;
      _startupTimers.clear();
      if (_unreadTimer?.isActive != true) _startLandingUnread();
      _syncEmojiDesktopLoader();
    });
  }

  void _startLandingUnread() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (_account.isLoggedIn &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed)) {
      _resumeUnread();
    } else {
      _unreadTimer?.cancel();
    }
  }

  void _syncEmojiDesktopLoader() {
    final emojiStore = widget.emojiStore;
    if (emojiStore == null) return;
    if (_account.isLoggedIn && _desktopSession.hasCookies) {
      emojiStore.desktopLoader = () => _desktopTransport.getJson(
            Uri.https('weibo.com', '/ajax/statuses/config'),
            backgroundDecode: true,
          );
    } else {
      emojiStore.desktopLoader = null;
    }
  }

  void _refreshLandingEmoji() {
    _syncEmojiDesktopLoader();
    final emojiStore = widget.emojiStore;
    if (emojiStore != null && emojiStore.desktopLoader != null) {
      unawaited(emojiStore.ensureDesktopFresh());
    }
  }

  Future<void> _prepareOfflineLanding(int attempt, Future<void> identity,
      Future<({bool seen, bool inProgress})?>? welcomeFlags) async {
    await identity;
    if (!mounted ||
        attempt != _restoreAttempt ||
        _changingSession ||
        _account.status != AccountStatus.restoring) return;
    final uid = _messageUid;
    // The saved owner must match the restored credential. Cookie presence alone
    // does not prove login: visitors can have cookies too. This only chooses a
    // landing page and cache owner; requests still require server verification.
    if (uid != null) widget.reading?.owner.value = uid;
    if (!_welcomeChecked) {
      final flags = welcomeFlags == null ? null : await welcomeFlags;
      if (!mounted ||
          attempt != _restoreAttempt ||
          _changingSession ||
          _account.status != AccountStatus.restoring) return;
      var shouldShow = false;
      if (flags != null && !flags.seen) {
        if (flags.inProgress) {
          shouldShow = true;
        } else {
          final hasCredentials = _account.isLoggedIn ||
              _session.loginFingerprint != null ||
              _offlineMessageUid != null ||
              await _hasLocalCredentials();
          if (!mounted ||
              attempt != _restoreAttempt ||
              _changingSession ||
              _account.status != AccountStatus.restoring) return;
          if (hasCredentials) {
            unawaited(WelcomeOnboarding.markSeen());
          } else {
            shouldShow = true;
            unawaited(WelcomeOnboarding.markInProgress());
          }
        }
      }
      _welcomeChecked = true;
      if (shouldShow) {
        _pendingWelcomeOnStartup = true;
        unawaited(_maybeShowWelcome(alreadyConfirmed: true));
        return;
      }
    }
    if (_welcomeOpen || _pendingWelcomeOnStartup) return;
    if (uid != null || (!_session.hasCookies && !_session.restoreFailed)) {
      setState(() {
        if (!_landingReady || uid != null) {
          final landing = uid == null ? 1 : 3;
          _defaultHomeFeed = landing;
          _landingReady = true;
        }
      });
    }
  }

  Future<void> _readMessageOwner(int attempt) async {
    try {
      await _messageIdentityWrites;
      final saved = await _draftStorage.read(key: _messageIdentity);
      final owner =
          RegExp(r'^([1-9]\d*):([a-f0-9]{64})$').firstMatch(saved ?? '');
      if (mounted &&
          attempt == _restoreAttempt &&
          !_changingSession &&
          _offlineMessageUid == null &&
          owner != null) {
        setState(() {
          _offlineMessageUid = owner.group(1);
          _offlineMessageFingerprint = owner.group(2);
        });
      }
    } catch (_) {
      // Offline access requires an owner previously verified on this device.
    }
  }

  void _onDesktopSessionChanged() {
    _officialNotificationSettings.accountChanged();
    _officialAccountChanged();
    if (_desktopGeneration != _desktopSession.generation) {
      _resumeWork.cancel();
      _desktopGeneration = _desktopSession.generation;
      _verifiedTimelineSession = null;
      _lastBoardDiscovery = null;
      _feeds[2].reset();
      _feeds[3].reset();
      for (final entry in _boardFeeds.entries) {
        if (_boards[entry.key]?.usesDesktop == true) entry.value.reset();
      }
    }
    final fingerprint = _desktopSession.loginFingerprint;
    if (_desktopCredentialsFingerprint != fingerprint) {
      _desktopCredentialsFingerprint = fingerprint;
      _refreshSavedAccount();
    }
    _syncEmojiDesktopLoader();
    if (_account.isLoggedIn &&
        _desktopSession.hasCookies &&
        !_startupServicesPending &&
        !_changingSession) {
      _refreshLandingEmoji();
    }
    if (mounted) setState(() {});
  }

  void _onAccountChanged() {
    if (_account.isLoggedIn && _account.uid != null)
      _session.requestScope?.verified(_account.uid!);
    _officialNotificationSettings.accountChanged();
    _officialAccountChanged();
    if (!_startupServicesPending && !_foregroundRecheck && !_changingSession) {
      unawaited(_officialNotificationSettings.refresh());
    }
    _bindNotificationIdentity();
    final readingOwner = widget.reading?.owner.value;
    if (readingOwner != _messageUid) {
      if (_messageUid != null && _account.isLoggedIn && !_restoring) {
        widget.reading?.owner.value = _messageUid;
      } else if (readingOwner != null) {
        widget.reading!.owner.value = null;
        _feeds[3].reset();
      }
    }
    if (!_changingSession &&
        _account.isLoggedIn &&
        (_offlineMessageUid != _account.uid ||
            _offlineMessageFingerprint != _session.loginFingerprint)) {
      unawaited(_saveMessageOwner(_account.uid));
    }
    if (_displayedUid != _account.uid) {
      _resumeWork.cancel();
      _unreadTimer?.cancel();
      final previousUid = _displayedUid;
      _displayedUid = _account.uid;
      if (!_changingSession && previousUid != null) {
        FloatingVideoManager.instance.close();
      }
      if (!_changingSession || _displayedUid != null) {
        _resetEditHistoryOwner(_displayedUid, previousUid);
      }
      _boardDiscovery++;
      _discovering = false;
      _lastBoardDiscovery = null;
      _boards = homeBoards;
      _boardCatalogResolved = false;
      _freshUnread = UnreadFreshness();
      _unread = const UnreadCounts();
      _unreadFailures = 0;
      _unreadRetryAfter = null;
      _followerSeen = null;
      _newFollowersUnread.value = null;
      for (final feed in _allFeeds) {
        if (feed.readingOwner != null && feed.readingOwner == _messageUid)
          continue;
        feed.reset();
      }
      _api.clearChannels();
    }
    if (!_account.isLoggedIn) {
      _unreadTimer?.cancel();
    } else if (!_restoring &&
        !_foregroundRecheck &&
        !_startupServicesPending &&
        !_changingSession &&
        _unreadTimer?.isActive != true) {
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle == null || lifecycle == AppLifecycleState.resumed) {
        _resumeUnread();
      }
    }
    _refreshSavedAccount();
    _syncEmojiDesktopLoader();
    if (mounted) setState(() {});
  }

  void _onSessionChanged() {
    _officialNotificationSettings.accountChanged();
    _officialAccountChanged();
    if (_sessionGeneration != _session.generation) {
      _resumeWork.cancel();
      _sessionGeneration = _session.generation;
      _followerSeen = null;
      _newFollowersUnread.value = null;
      _freshUnread = UnreadFreshness();
      _unread = const UnreadCounts();
      _verifiedTimelineSession = null;
      _lastBoardDiscovery = null;
      for (final feed in _allFeeds) {
        feed.reset();
      }
      _api.clearChannels();
    }
    final fingerprint = _session.loginFingerprint;
    if (_sessionFingerprint != fingerprint) {
      _sessionFingerprint = fingerprint;
      if (_account.isLoggedIn &&
          !_restoring &&
          !_changingSession &&
          fingerprint != null) {
        _bindNotificationIdentity();
        unawaited(_saveMessageOwner(_account.uid));
        _refreshSavedAccount();
      }
    }
    if (mounted) setState(() {});
  }

  final _timelineRestores =
      <int, ({String uid, int revision, Future<void> future})>{};

  Future<void> _restoreTimelineFor(int index, String uid) {
    if (widget.reading == null || !_usesTimelinePersistence(index)) {
      return Future.value();
    }
    final feed = _boardFeed(index);
    if (feed.readingOwner == uid) return Future.value();
    final pending = _timelineRestores[index];
    if (pending != null &&
        pending.uid == uid &&
        pending.revision == feed.readingRevision) {
      return pending.future;
    }
    final operation = feed.restoreTimeline(uid).catchError((Object _) {});
    late final Future<void> tracked;
    tracked = operation.whenComplete(() {
      if (identical(_timelineRestores[index]?.future, tracked)) {
        _timelineRestores.remove(index);
      }
    });
    _timelineRestores[index] =
        (uid: uid, revision: feed.readingRevision, future: tracked);
    return tracked;
  }

  Future<void> _ensureLoaded({required bool allowStaleRefresh}) async {
    final index = _activeFeed;
    if (_changingSession ||
        index == null ||
        index == subscriptionsHomeBoardId ||
        !_boards.containsKey(index)) return;
    final uid = _messageUid;
    if (_usesTimelinePersistence(index) &&
        uid != null &&
        widget.reading != null) {
      await _restoreTimelineFor(index, uid);
      if (!mounted || _activeFeed != index || uid != _messageUid) return;
    }
    if (_restoring || _changingSession) return;
    final feed = _boardFeed(index);
    if (!(_boardHasSession(index) || _boardAllowsGuest(index))) return;
    final newestFirst =
        FeedRefreshSettings.refreshOrder.value == FeedRefreshOrder.newestFirst;
    if (!feed.attempted) {
      if (_coldStartFeedPending) {
        _coldStartFeedPending = false;
        if (!FeedRefreshSettings.autoRefreshOnColdStart.value) {
          _skippedColdStartFeed = index;
          return;
        }
        _skippedColdStartFeed = null;
        await feed.refresh(
            snapToNewestIfAtTop: newestFirst && _isBoardNearTop(index));
      } else if (_skippedColdStartFeed == index) {
        return;
      } else {
        _skippedColdStartFeed = null;
        await feed.refresh(
            snapToNewestIfAtTop: newestFirst && _isBoardNearTop(index));
      }
    } else {
      if (_skippedColdStartFeed == index) _skippedColdStartFeed = null;
      if (allowStaleRefresh &&
          !AppMutationBus.instance.isBackedOff('home:$index') &&
          !feed.loading &&
          feed.isRefreshStale(_boardAutoRefreshInterval) &&
          _isBoardNearTop(index)) {
        await feed.refresh(snapToNewest: newestFirst);
      }
    }
  }

  Future<void> _showAccountSwitcher() async {
    if (_changingSession || _restoring) return;
    try {
      final accounts = await _savedAccounts.load();
      if (!mounted || _changingSession || _restoring) return;
      final choice = await showAccountSwitcher(context,
          accounts: accounts,
          activeUid: _account.isLoggedIn ? _account.uid : null);
      if (!mounted || choice == null) return;
      if (choice.account case final account?) {
        if (!_account.isLoggedIn || _account.uid != account.uid) {
          await _switchAccount(account);
        }
      } else {
        await _openSession();
      }
    } catch (_) {
      _showAccountSwitchError();
    }
  }

  void _showAccountSwitchError() {
    if (mounted && !_welcomeOpen) {
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(Localizations.localeOf(context));
      showAppToast(context, strings.accountSwitchFailed,
          tone: AppToastTone.error);
    }
  }

  void _resetEditHistoryOwner(String? uid, String? previousUid) {
    final store = EditHistoryStore.instance;
    if (uid == null) {
      // The store adopts legacy archives on first assignment. Associate them
      // with the outgoing owner before clearing them for a signed-out viewer.
      store.resetForOwner(previousUid ?? 'unverified');
    }
    store.resetForOwner(uid ?? 'signed-out');
  }

  Future<void> _prepareAccountHandoff() {
    final previousUid = _displayedUid;
    FloatingVideoManager.instance.close();
    _resetEditHistoryOwner(null, previousUid);
    _resumeWork.cancel();
    _coldStartFeedPending = false;
    _skippedColdStartFeed = null;
    widget.reading?.owner.value = null;
    AppMutationBus.instance.reset();
    _restoreAttempt++;
    _account.invalidate();
    _messageCache.invalidate();
    return Future.wait<void>([
      _guestCookies.stop(),
      _ssoVault.clear(),
      _saveMessageOwner(null),
      _suspendNotificationsForLogout(),
      for (final uid in _pendingLogoutCacheOwners.toList())
        _deleteLogoutOwnerCaches(uid),
    ]);
  }

  Future<void> _activateSavedAccount(SavedAccount account,
      {Future<void>? beforeClear}) async {
    _ssoRenewer.resetCooldown();
    await _loginSessions.activate(
      [account.mobileCookies, account.desktopCookies],
      beforeClear: beforeClear,
    );
    if (!mounted) return;
    await _ssoVault.restoreToNative(account.ssoCookies);
    if (!mounted) return;
    // Verify the UID again on the server before any account state is exposed.
    await _account.restore(expectedUid: account.uid);
    if (!_account.isLoggedIn ||
        _account.uid != account.uid ||
        _session.loginFingerprint == null) {
      throw const FeedException(Copy.loginIdentityNotVerified);
    }
    await _desktopSession.restore();
    await _pairSelectedDesktop(account.uid);
    await _clearLoginPauses();
  }

  Future<void> _pairSelectedDesktop(String uid) async {
    if (_desktopSession.loginFingerprint == null) return;
    final bool verified;
    try {
      verified = await _verifyDesktopOwner(uid);
    } catch (_) {
      // Preserve existing desktop credentials across transient network/HTTP
      // failures; only wipe them on a confirmed UID mismatch.
      return;
    }
    if (verified) return;
    // Keep the verified mobile login when the desktop credential cannot be
    // associated with the selected user.
    await _loginSessions.activate([_session.exportCookies(), []]);
    await Future.wait([
      _account.restore(expectedUid: uid),
      _desktopSession.restore(),
    ]);
    if (!_account.isLoggedIn) {
      throw const FeedException(Copy.loginIdentityNotVerified);
    }
  }

  Future<void> _switchAccount(SavedAccount target) async {
    if (_changingSession || _restoring) return;
    _changingSession = true;
    _cancelReminderClear();
    SavedAccount? outgoing;
    var handoffStarted = false;
    var switched = false;
    try {
      outgoing = await _saveHandoffAccount();
      if (!mounted) return;
      handoffStarted = true;
      final preparation = _prepareAccountHandoff();
      await _activateSavedAccount(target, beforeClear: preparation);
      switched = true;
    } catch (_) {
      if (handoffStarted) await _recoverAccountHandoff(outgoing);
      _showAccountSwitchError();
    } finally {
      _changingSession = false;
    }
    if (mounted && handoffStarted) {
      await _restore(returnToHome: switched, reuseAccount: _account.isLoggedIn);
    }
    if (mounted && _pendingWelcomeCheck && !_changingSession) {
      unawaited(_maybeShowWelcome());
    }
  }

  Future<void> _recoverAccountHandoff(SavedAccount? outgoing) async {
    if (!mounted) return;
    if (outgoing != null) {
      try {
        await _loginSessions.activate(
          [outgoing.mobileCookies, outgoing.desktopCookies],
        );
        if (!mounted) return;
        _ssoRenewer.resetCooldown();
        await _ssoVault.restoreToNative(outgoing.ssoCookies);
        if (!mounted) return;
        final restored = await Future.wait([
          _session.restore(),
          _desktopSession.restore(),
        ]);
        if (!mounted) return;
        final mobileRestored = restored[0] &&
            !_session.restoreFailed &&
            _session.loginFingerprint != null;
        final desktopRestored = !_desktopSession.restoreFailed &&
            (outgoing.desktopCookies.isEmpty || restored[1]);
        if (mobileRestored && desktopRestored) {
          _lastAccountConfig = null;
          await _account.restore(expectedUid: outgoing.uid);
          if (!mounted) return;
          if (_account.isLoggedIn &&
              _account.uid == outgoing.uid &&
              _session.loginFingerprint != null) {
            await _pairSelectedDesktop(outgoing.uid);
            return;
          }
          final probe = _lastAccountConfig;
          final rejected = probe != null &&
              probe.generation == _session.generation &&
              (probe.needsSession ||
                  (probe.serverUid != null && probe.serverUid != outgoing.uid));
          if (_account.status == AccountStatus.unavailable && !rejected) {
            if (outgoing.loginFingerprint == _session.loginFingerprint) {
              await _saveMessageOwner(outgoing.uid);
            }
            return;
          }
        }
      } catch (_) {
        // The secure snapshot remains available in the switcher.
      }
    }
    await _ssoVault.clear().catchError((Object _) {});
    await Future.wait([_session.clear(), _desktopSession.clear()])
        .catchError((Object _) => <void>[]);
  }

  Future<void> _openSession() async {
    if (_changingSession) return;
    _changingSession = true;
    _cancelReminderClear();
    var completedLogin = false;
    var handoffStarted = false;
    SavedAccount? outgoing;
    final span = DiagnosticLog.app
        .begin(DiagnosticEvent.login, source: DiagnosticSource.mobile);
    try {
      outgoing = await _saveHandoffAccount();
      if (!mounted) return;
      handoffStarted = true;
      final preparation = _prepareAccountHandoff();
      await _loginSessions.replace(() async {
        if (!mounted) return;
        final route = MaterialPageRoute<bool>(
          builder: (_) => SessionPage(
            session: _session,
            desktopFallback: _desktopSession,
          ),
        );
        completedLogin = await Navigator.of(context).push(route) == true;
        await route.completed;
      }, beforeClear: preparation);
      if (!mounted) return;
      if (completedLogin) {
        _ssoRenewer.resetCooldown();
        await _ssoVault.captureFromNative();
        await _account.restore();
        await _desktopSession.restore();
        final uid = _account.verifiedUid;
        if (uid == null) {
          throw const FeedException(Copy.loginIdentityNotVerified);
        }
        await _pairSelectedDesktop(uid);
        await _clearLoginPauses();
        await _saveHandoffAccount();
      } else {
        await _recoverAccountHandoff(outgoing);
      }
      span.finish(completedLogin
          ? DiagnosticOutcome.authenticated
          : DiagnosticOutcome.cancelled);
    } catch (_) {
      completedLogin = false;
      if (handoffStarted) await _recoverAccountHandoff(outgoing);
      span.finish(DiagnosticOutcome.failed);
      _showAccountSwitchError();
    } finally {
      _changingSession = false;
    }
    if (mounted && handoffStarted) {
      _api.clearChannels();
      await _restore(
          returnToHome: completedLogin, reuseAccount: _account.isLoggedIn);
      final uid = _account.verifiedUid;
      if (completedLogin &&
          uid != null &&
          _desktopSession.loginFingerprint == null) {
        unawaited(_renewDesktopSession(uid));
      }
    }
    if (mounted && _pendingWelcomeCheck && !_changingSession) {
      unawaited(_maybeShowWelcome());
    }
  }

  Future<void> _openMention(MentionTarget target) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => target.uid != null
            ? ProfilePage(
                uid: target.uid!, initialName: target.name, getJson: _getJson)
            : MentionProfilePage(
                target: target,
                getJson: _getJson,
                searchJson: _searchJson,
                buildSearchPage: (query) => _searchForCurrentAccount(query,
                    showHotSearch: false, initialKind: SearchKind.users),
                generation: () => _session.generation,
                onOpenSession: _openSession)));
  }

  final _myCommentsScroll = ScrollController();
  int _myProfileRefreshRevision = 0;

  /// The unified self-profile shown on the 「我的」 destination.
  Widget _buildMyProfile(BuildContext context, ScrollController scroll,
      VoidCallback openSettings) {
    final uid = _account.uid;
    if (_changingSession || uid == null || !_account.isLoggedIn) {
      return const SizedBox.shrink();
    }
    final strings = AppLocalizations.of(context)!;
    final store = widget.reading;
    return ProfilePage(
      key: ValueKey((
        'me',
        uid,
        _session.generation,
        _desktopSession.generation,
        widget.reading?.owner.value,
      )),
      uid: uid,
      getJson: _getJson,
      initialName: _account.profile?.name,
      initialAvatar: _account.profile?.avatar,
      scrollController: scroll,
      onOpenPeople: _openMyPeople,
      onSwitchAccount: _showAccountSwitcher,
      onOpenSettings: openSettings,
      onEditProfile: _openOfficialProfile,
      onFollowGroups: _openFollowGroups,
      newFollowers: _visibleUnread.followers ?? 0,
      refreshRevision: _myProfileRefreshRevision,
      selfTabs: [
        ProfileSelfTab(id: ProfileSelfTab.posts, label: strings.meTabPosts),
        ProfileSelfTab(
            id: 'comments',
            label: strings.meTabComments,
            builder: (context, _) => _notificationFeed(
                context,
                MessageKind.comments,
                _myCommentsScroll,
                CommentCategory.sent.index,
                enableReturnToReading: false)),
        ProfileSelfTab(
            id: 'likes',
            label: strings.meTabLikes,
            builder: (context, _) => AccountLibraryPage(
                uid: uid,
                api: _libraryApi,
                detailApi: _detailApi,
                onLogin: _openSession,
                embeddedTab: AccountLibraryTab.likes)),
        ProfileSelfTab(
            id: 'favorites',
            label: strings.meTabFavorites,
            builder: (context, _) => AccountLibraryPage(
                uid: uid,
                api: _libraryApi,
                detailApi: _detailApi,
                onLogin: _openSession,
                embeddedTab: AccountLibraryTab.favorites)),
        ProfileSelfTab(id: ProfileSelfTab.album, label: strings.meTabAlbum),
        if (store != null)
          ProfileSelfTab(
              id: 'history',
              label: strings.meTabHistory,
              builder: (context, active) => ReadingHistoryPage(
                  store: store,
                  uid: uid,
                  api: _detailApi,
                  active: active,
                  embedded: true)),
      ],
    );
  }

  Future<void> _openMyProfile() async {
    final uid = _account.uid;
    if (uid == null) {
      await _openSession();
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ProfilePage(
            uid: uid, getJson: _getJson, onOpenPeople: _openMyPeople)));
  }

  static const _draftStorage = secure.FlutterSecureStorage(
    aOptions: secure.AndroidOptions(
        resetOnError: false, storageNamespace: 'weibo_drafts'),
    iOptions: secure.IOSOptions(
        accountName: 'weibo_drafts',
        accessibility: secure.KeychainAccessibility.first_unlock_this_device),
  );
  bool _composerOpen = false;

  Future<bool> _openComposer({DraftEntry? entry}) async {
    if (_composerOpen || _restoring || _changingSession) return false;
    final actions = PostActions.maybeOf(context);
    if (actions == null) return false;
    _composerOpen = true;
    final uid = _draftOwner;
    final generation = _session.generation;
    bool current() =>
        mounted &&
        !_changingSession &&
        _session.generation == generation &&
        _draftOwner == uid;
    void requireCurrent() {
      if (!current()) {
        throw const FeedException(Copy.yourLoginHasChangedReopenTheComposer);
      }
    }

    DraftEntry? pickedInteraction;
    var cleanupFailed = false;
    var emptyExit = false;
    try {
      if (entry?.target case final target?) {
        final repost = entry!.kind == DraftKind.repost;
        final sent = await openInteractionComposer(
          context,
          actions: actions,
          title: repost
              ? Copy.repost
              : target.commentId != null
                  ? CopyMessage(Copy.replyTo, [target.quote?.author ?? ''])
                  : Copy.comment,
          target: target,
          draftEntry: entry,
          onDraftCleanupFailure: () => cleanupFailed = true,
          quoteBelow: repost,
          allowEmpty: repost,
          sendWithPhotoOptions: (text, photo, originalPhotos) {
            requireCurrent();
            if (uid == null) {
              throw const FeedException(Copy.logInToContinue,
                  needsSession: true);
            }
            if (repost)
              return actions.repost(target.postId, text,
                  photo: photo,
                  originalPhotos: originalPhotos,
                  expectedUid: uid);
            if (target.commentId case final commentId?) {
              return actions.reply(target.postId, commentId, text,
                  photo: photo, originalPhotos: originalPhotos);
            }
            return actions.comment(target.postId, text,
                photo: photo, originalPhotos: originalPhotos, expectedUid: uid);
          },
        );
        if (sent == true && !cleanupFailed && current()) {
          showAppToast(
              context,
              ui(
                  context,
                  repost
                      ? Copy.reposted
                      : target.commentId != null
                          ? Copy.replySent
                          : Copy.commentSent),
              tone: AppToastTone.success);
        }
        return false;
      }

      final store = _draftsBox.pickerStore(uid);
      var recoveredMotionPhoto = false;
      if (entry == null) {
        try {
          final recovered = await store.recoverPicker(ImagePicker());
          final photos = <File>[];
          for (final photo in recovered.take(OriginalPostDraft.maxPhotos)) {
            if (!current()) return false;
            try {
              photos.add(await store.savePhoto(photo,
                  maxBytes: OriginalPostDraft.maxOriginalPhotoBytes,
                  onMotionPhotoStripped: () => recoveredMotionPhoto = true));
            } catch (_) {
              // Restore the usable files.
            }
          }
          if (photos.isNotEmpty && current()) {
            entry = await _draftsBox.save(uid,
                kind: DraftKind.post,
                content: OriginalPostDraft(photos: photos));
          }
        } catch (_) {
          // Other drafts remain available if Android has no picker result.
        }
      }
      if (!mounted || !current()) return false;
      final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (composerContext) => ActionComposer(
          title: Copy.newPost,
          onEmptyExit: () => emptyExit = true,
          original: const OriginalPostDraft(),
          recoveredMotionPhoto: recoveredMotionPhoto,
          store: store,
          draftsBox: _draftsBox,
          draftOwner: uid,
          draftEntry: entry,
          onDraftCleanupFailure: () => cleanupFailed = true,
          onPickInteractionDraft: (draft) {
            pickedInteraction = draft;
            Navigator.of(composerContext).pop();
          },
          isCurrent: current,
          sessionChanges: _draftSessionChanges,
          checkPhotoAccess: uid == null
              ? null
              : () => actions.checkPhotoAccess(expectedUid: uid),
          getEntitySuggestions: uid == null
              ? null
              : (uri) async {
                  requireCurrent();
                  final result = await actions.getJson(uri);
                  requireCurrent();
                  return result;
                },
          sendOriginal: (draft) async {
            requireCurrent();
            if (uid == null || !_account.isLoggedIn) {
              throw const FeedException(Copy.logInToContinue,
                  needsSession: true);
            }
            await actions.publish(draft.text,
                photos: draft.photos,
                originalPhotos: draft.originalPhotos,
                visibility: draft.visibility,
                expectedUid: uid);
            if (mounted) {
              setState(() => _myProfileRefreshRevision++);
            }
          },
        ),
      ));
      if (sent == true && !cleanupFailed && current()) {
        showAppToast(context, ui(context, Copy.postPublished),
            tone: AppToastTone.success);
      }
    } catch (_) {
      if (current()) {
        showAppToast(context, ui(context, Copy.unableToOpenDraftsTryAgainLater),
            tone: AppToastTone.error);
      }
    } finally {
      _composerOpen = false;
    }
    if (pickedInteraction != null && current()) {
      await _openComposer(entry: pickedInteraction);
      return false;
    }
    return emptyExit && current();
  }

  Future<void> _openMyPeople(
      [ProfilePeopleKind initialKind = ProfilePeopleKind.following]) async {
    if (!_account.isLoggedIn) await _openSession();
    final uid = _account.uid;
    if (!mounted || !_account.isLoggedIn || uid == null) return;
    final mobile = _session.generation;
    final desktop = _desktopSession.generation;
    final seen = _followerSeenFor(uid, mobile);
    bool current() => seen.isCurrent() && desktop == _desktopSession.generation;
    Future<Map<String, dynamic>> getJson(Uri uri) async {
      await seen.ready;
      void check() {
        if (!current()) throw const FeedException(Copy.yourAccountHasChanged);
      }

      check();
      final json = await _getJson(uri);
      check();
      return json;
    }

    final api = NewFollowersApi(
        uid: uid,
        readUnreadCount: () => current() ? _unread.followers : null,
        getJson: getJson);
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => ListenableBuilder(
              listenable:
                  Listenable.merge([_account, _session, _desktopSession]),
              builder: (_, __) {
                if (!current()) {
                  return Scaffold(
                    appBar:
                        AppBar(title: const UiText(Copy.followingAndFollowers)),
                    body:
                        const Center(child: UiText(Copy.yourAccountHasChanged)),
                  );
                }
                return ProfilePeoplePage(
                  uid: uid,
                  getJson: getJson,
                  initialKind: initialKind,
                  newFollowersUnread: _newFollowersUnread,
                  newFollowersBuilder: (_, active) => NewFollowersPage(
                    api: api,
                    embedded: true,
                    active: active,
                    refreshOnActivate: (_newFollowersUnread.value ?? 0) > 0,
                    onFirstPageLoaded: (result) {
                      if (!current()) return;
                      setState(() => seen.observeFirstPage(result.followerIds));
                      _newFollowersUnread.value = seen.visibleCount;
                    },
                    onFirstPageViewed: (result) {
                      if (!current()) return;
                      setState(() => seen.markViewed(result.followerIds,
                          requestedUnreadCount: result.requestedUnreadCount));
                      _newFollowersUnread.value = seen.visibleCount;
                    },
                  ),
                );
              },
            )));
    await _refreshUnread();
  }

  final _subscriptionsTab = TabPageController();

  SubscriptionsPage? _subscriptionsPage({
    ScrollController? scrollController,
    double topContentInset = 0,
    double bottomContentInset = 0,
    bool autoRefreshOnInit = true,
  }) {
    final uid = _account.uid;
    if (!mounted || _changingSession || uid == null || !_account.isLoggedIn) {
      return null;
    }
    final mobile = _session.generation;
    final desktop = _desktopSession.generation;
    bool current() =>
        mounted &&
        !_changingSession &&
        _account.uid == uid &&
        _account.isLoggedIn &&
        _session.generation == mobile &&
        _desktopSession.generation == desktop;
    void checkSession() {
      if (!current()) {
        throw const FeedException(Copy.yourAccountHasChanged);
      }
    }

    return SubscriptionsPage(
      reading: widget.reading,
      key: ValueKey((uid, mobile, desktop)),
      embedded: scrollController != null,
      scrollController: scrollController,
      topContentInset: topContentInset,
      bottomContentInset: bottomContentInset,
      tabController: scrollController == null ? null : _subscriptionsTab,
      isCurrentSession: current,
      store: _subscriptionStores.putIfAbsent(
          uid, () => SubscriptionStore(uid: uid)),
      detailApi: _detailApi,
      autoRefreshOnInit: autoRefreshOnInit,
      api: SubscriptionsApi(
        uid: uid,
        getJson: (uri) async {
          checkSession();
          final result =
              await SpecialFollowCache.read(uid, uri, (request) async {
            checkSession();
            final json = await _getJson(request);
            checkSession();
            return json;
          });
          checkSession();
          return result;
        },
        post: (uri, fields) async {
          checkSession();
          final result = await _desktopTransport.postForm(uri, fields);
          SpecialFollowCache.invalidate(uid);
          ProfileMemoryCache.invalidate(uid);
          checkSession();
          return result;
        },
      ),
    );
  }

  Future<void> _openSubscriptions() async {
    final page = _subscriptionsPage();
    if (page == null) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => ListenableBuilder(
              listenable:
                  Listenable.merge([_session, _desktopSession, _account]),
              builder: (context, _) => page.isCurrentSession!()
                  ? page
                  : Scaffold(
                      appBar: AppBar(
                          title: Text(
                              AppLocalizations.of(context)!.subscriptions))),
            )));
  }

  Future<void> _openAccountLibrary() async {
    if (_restoring || _changingSession) return;
    if (!_account.isLoggedIn) {
      await _openSession();
      if (!mounted || !_account.isLoggedIn) return;
    }
    final uid = _account.uid!;
    final mobileGeneration = _session.generation;
    final desktopGeneration = _desktopSession.generation;
    var reopenAfterLogin = false;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (routeContext) => ListenableBuilder(
        listenable: Listenable.merge([_session, _desktopSession]),
        builder: (context, _) {
          if (_session.generation != mobileGeneration ||
              _desktopSession.generation != desktopGeneration) {
            return Scaffold(
              appBar: AppBar(title: const UiText(Copy.bookmarksAndLikes)),
              body: const Center(
                  child: UiText(Copy.yourLoginHasChangedGoBackAnd)),
            );
          }
          return AccountLibraryPage(
            uid: uid,
            api: _libraryApi,
            detailApi: _detailApi,
            onLogin: () {
              reopenAfterLogin = true;
              Navigator.of(routeContext).pop();
            },
          );
        },
      ),
    ));
    if (mounted && reopenAfterLogin) {
      await _openSession();
      if (mounted && _account.isLoggedIn) await _openAccountLibrary();
    }
  }

  Widget? _createSuperTopicsPage({String? containerId}) {
    if (_restoring || _changingSession || !mounted) return null;
    final uid = _account.uid;
    final mobile = _session.generation;
    final desktop = _desktopSession.generation;
    final language = Localizations.localeOf(context).languageCode == 'zh'
        ? 'zh-CN'
        : 'en-US';
    final postActions = PostActions.maybeOf(context);
    bool current() =>
        mounted &&
        !_changingSession &&
        _account.uid == uid &&
        _session.generation == mobile &&
        _desktopSession.generation == desktop;
    void requireCurrent() {
      if (!current()) throw const FeedException(Copy.yourAccountHasChanged);
    }

    late final timezone = deviceTimezone();
    final api = SuperTopicApi(
        expectedUid: () => _account.uid,
        getJson: (uri) async {
          requireCurrent();
          final json = await _getJson(uri);
          requireCurrent();
          return json;
        });
    final actions = uid == null || postActions == null
        ? null
        : SuperTopicActionsApi(
            postActions: postActions,
            loadTimezone: () => timezone,
            platform: 'MacIntel',
            userAgent: WeiboSite.desktopUserAgent,
            language: language);
    final cache =
        widget.reading == null ? null : SuperTopicCache(widget.reading!);
    OriginalPostDraftStore draftStore(String id) =>
        OriginalPostDraftStore(_draftStorage, uid!, scope: 'topic-$id');
    final page = containerId == null
        ? SuperTopicsPage(
            api: api,
            uid: uid,
            generation: () =>
                (_account.uid, _session.generation, _desktopSession.generation),
            detailApi: _detailApi,
            actions: actions,
            cache: cache,
            draftStoreForTopic: uid == null ? null : draftStore)
        : SuperTopicDetailPage(
            containerId: containerId,
            api: api,
            uid: uid,
            generation: () =>
                (_account.uid, _session.generation, _desktopSession.generation),
            detailApi: _detailApi,
            actions: actions,
            cache: cache,
            draftStoreForTopic: uid == null ? null : draftStore);
    return ListenableBuilder(
        listenable: Listenable.merge([_session, _desktopSession, _account]),
        builder: (context, _) => current()
            ? page
            : Scaffold(
                appBar: AppBar(title: const UiText(Copy.superTopics)),
                body: const Center(
                    child: UiText(Copy.yourLoginHasChangedGoBackAnd))));
  }

  Future<void> _openSuperTopics({String? containerId}) async {
    final page = _createSuperTopicsPage(containerId: containerId);
    if (!mounted || page == null) return;
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => page));
  }

  int _followedTopicsRevision = 0;
  ((String, int, int), int)? _followedTopicsRequestKey;
  Future<SuperTopicListPage>? _followedTopicsRequest;

  bool _hasFollowedTopicsHeader(int index) =>
      _boards[index]?.key == 'super-topic' &&
      _account.isLoggedIn &&
      !_restoring &&
      !_changingSession;

  void _refreshFollowedTopics(int index) {
    if (_hasFollowedTopicsHeader(index)) {
      setState(() => _followedTopicsRevision++);
    }
  }

  Widget? _followedTopicsHeader(int index) {
    if (!_hasFollowedTopicsHeader(index) || _account.uid == null) return null;
    final session =
        (_account.uid!, _session.generation, _desktopSession.generation);
    bool current() =>
        mounted &&
        _hasFollowedTopicsHeader(index) &&
        session ==
            (_account.uid, _session.generation, _desktopSession.generation);
    final requestKey = (session, _followedTopicsRevision);
    return FollowedSuperTopicsStrip(
      session: session,
      isCurrent: current,
      refreshRevision: _followedTopicsRevision,
      load: () {
        if (_followedTopicsRequestKey == requestKey)
          return _followedTopicsRequest!;
        final api = SuperTopicApi(
          expectedUid: () => current() ? session.$1 : null,
          getJson: (uri) async {
            if (!current())
              throw const FeedException(Copy.yourAccountHasChanged);
            final data = await _getJson(uri);
            if (!current())
              throw const FeedException(Copy.yourAccountHasChanged);
            return data;
          },
        );
        _followedTopicsRequestKey = requestKey;
        return _followedTopicsRequest = api.followed();
      },
      onOpenSuperTopic: (id) {
        if (current()) unawaited(_openSuperTopics(containerId: id));
      },
      onOpenAll: () {
        if (current()) unawaited(_openSuperTopics());
      },
    );
  }

  final _searchHistory = SearchHistoryStore();

  Widget _buildSearchTab(BuildContext context, TabPageController controller,
          bool showHotSearch) =>
      _searchForCurrentAccount('',
          showHotSearch: showHotSearch, tabController: controller);

  void _openSearch(String query, bool showHotSearch) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) =>
              _searchForCurrentAccount(query, showHotSearch: showHotSearch)));

  Widget _searchForCurrentAccount(String query,
      {required bool showHotSearch,
      SearchKind? initialKind,
      TabPageController? tabController}) {
    final reading = widget.reading;
    return ListenableBuilder(
        listenable:
            Listenable.merge([_account, _desktopSession, reading?.owner]),
        builder: (_, __) => _searchPage(query,
            reading: reading,
            uid: reading?.owner.value,
            initialKind: initialKind,
            showHotSearch: showHotSearch,
            tabController: tabController));
  }

  Future<bool> _renewDesktopRead(
      FeedException error, String uid, int mobile) async {
    if (!error.needsSession ||
        error.rateLimited ||
        error.effectiveKind == FeedErrorKind.accountChanged ||
        error.displayMessage == Copy.yourAccountHasChanged ||
        !mounted ||
        _changingSession ||
        _account.uid != uid ||
        _session.generation != mobile) return false;
    return _renewDesktopSession(uid);
  }

  Future<Map<String, dynamic>> _searchJson(Uri uri) async {
    if (uri.path != '/ajax/statuses/search') return _getJson(uri);
    final uid = _account.uid;
    final mobile = _session.generation;
    var desktop = _desktopSession.generation;
    if (!_account.isLoggedIn || uid == null || _changingSession) {
      throw const FeedException(Copy.logInToViewYourFollowingFeed,
          needsSession: true);
    }
    void checkAccount() {
      if (_changingSession ||
          _account.uid != uid ||
          _session.generation != mobile ||
          _desktopSession.generation != desktop) {
        throw const FeedException(Copy.yourAccountHasChanged,
            needsSession: true);
      }
    }

    Future<Map<String, dynamic>> fetch() async {
      checkAccount();
      final identity = await _desktopTransport.getJson(
          Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
      requireSuccess(identity);
      checkAccount();
      if ('${identity['data']}' != uid) {
        throw const FeedException(Copy.yourDesktopLoginBelongsToADifferent,
            needsSession: true);
      }
      final result = await _getJson(uri);
      checkAccount();
      return result;
    }

    try {
      return await fetch();
    } on FeedException catch (error) {
      if (!await _renewDesktopRead(error, uid, mobile)) rethrow;
      desktop = _desktopSession.generation;
      return fetch();
    }
  }

  SearchPage _searchPage(String query,
      {ReadingStore? reading,
      String? uid,
      required bool showHotSearch,
      SearchKind? initialKind,
      TabPageController? tabController}) {
    final historyUid = _account.verifiedUid;
    final mobile = _session.generation;
    final desktop = _desktopSession.generation;
    final hasOwner =
        historyUid != null || _account.status == AccountStatus.guest;
    bool current() =>
        mounted &&
        !_changingSession &&
        _account.verifiedUid == historyUid &&
        _session.generation == mobile &&
        _desktopSession.generation == desktop;
    return SearchPage(
        key: ValueKey((uid, historyUid, hasOwner, mobile, desktop)),
        embedded: tabController != null,
        tabController: tabController,
        initialQuery: query,
        initialKind: initialKind,
        showHotSearch: showHotSearch,
        historyUid: historyUid,
        historyStore: hasOwner ? _searchHistory : null,
        isCurrentSession: current,
        onOpenSuperTopic: (id) => _openSuperTopics(containerId: id),
        api: SearchApi(
            getJson: _searchJson,
            getSearchHtml: _desktopTransport.getSearchHtml),
        detailApi: _detailApi,
        onOpenSession: _openSession,
        onOpenUser: (uid) => Navigator.of(context).push<void>(MaterialPageRoute(
            builder: (_) => ProfilePage(uid: uid, getJson: _getJson))),
        sessionGeneration: () =>
            _session.generation + _desktopSession.generation);
  }

  Widget _buildChats(
    BuildContext context,
    ScrollController? scroll,
    List<Widget> leadingItems,
  ) =>
      ListenableBuilder(
        listenable: _account,
        builder: (context, _) => _chatInbox(context, scroll, leadingItems),
      );

  Widget _chatInbox(
    BuildContext context,
    ScrollController? scroll,
    List<Widget> leadingItems, {
    Future<void> Function(ChatConversation, ChatApi)? onSelected,
  }) {
    Widget withLeadingItems(Widget child) => leadingItems.isEmpty
        ? child
        : ListView(controller: scroll, children: [...leadingItems, child]);
    final uid = _messageUid;
    if (uid == null &&
        (_restoring ||
            _account.status == AccountStatus.restoring ||
            _changingSession)) {
      return withLeadingItems(const Center(child: CircularProgressIndicator()));
    }
    final actions = PostActions.maybeOf(context);
    if (uid == null || actions == null) {
      return withLeadingItems(Center(
        child: FilledButton(
          onPressed: _openSession,
          child: const UiText(Copy.logInToViewMessages),
        ),
      ));
    }
    final services = _chatServices(context)!;
    final generation = services.generation;
    final fingerprint = _session.loginFingerprint;
    return ChatInbox(
      onOpenSession: _openSession,
      onRenewWebIm: () => _renewDesktopSession(uid),
      onReverifyWebIm: () => _reverifyDesktopForWebIm(uid),
      key: ValueKey((uid, generation)),
      markReadRevision: _chatReadRevision,
      syncRevision: _chatSyncRevision,
      sessionListenable: _account,
      isSessionVerified: _isMessageSessionVerified,
      onSelected: onSelected,
      onConversationRead: (chat, cleared) =>
          _onChatConversationRead(uid, generation, chat, cleared),
      onGroupUnreadObserved: (count) {
        if (!mounted ||
            _changingSession ||
            !_account.isLoggedIn ||
            _account.verifiedUid != uid ||
            _session.generation != generation ||
            _session.loginFingerprint != fingerprint) {
          return;
        }
        if (_unread.groups != count) {
          setState(() => _unread = _unread.withGroups(count));
        }
        final runtime = widget.notifications;
        if (runtime != null && fingerprint != null) {
          unawaited(runtime
              .observeForeground(
                UnreadCounts(groups: count),
                uid: uid,
                fingerprint: fingerprint,
                isCurrent: () =>
                    _canReadNotificationBaseline(uid, fingerprint, generation),
              )
              .catchError((Object _) {}));
        }
      },
      cache: _messageCache,
      draftStorage: _draftStorage,
      remote: services.remote,
      scroll: scroll,
      leadingItems: leadingItems,
      api: services.api,
    );
  }

  ({ChatApi api, ChatRemoteApi remote, int generation})? _chatServices(
      BuildContext context) {
    final uid = _messageUid;
    final actions = PostActions.maybeOf(context);
    if (uid == null || actions == null) return null;
    final generation = _session.generation;
    void checkSession() {
      if (!mounted || _session.generation != generation || _messageUid != uid) {
        throw const FeedException(
            Copy.yourAccountHasChangedReturnToNotifications,
            needsSession: true);
      }
    }

    return (
      generation: generation,
      remote: ChatRemoteApi(
        uid: uid,
        isCurrent: () =>
            mounted && _session.generation == generation && _messageUid == uid,
        get: (path, params) async {
          checkSession();
          final result = await _webIm.get(path, params, uid);
          checkSession();
          return result;
        },
        post: (path, fields) async {
          checkSession();
          final result = await _webIm.post(path, fields, uid);
          checkSession();
          return result;
        },
      ),
      api: ChatApi(
        uid: uid,
        sendFile: (chat, file, name, text) async {
          checkSession();
          final fid = await _webIm.uploadFile(file, uid,
              target: chat.id, group: chat.group, displayName: name);
          checkSession();
          await _webIm.post(
              chat.group
                  ? '/webim/groupchat/send_message.json'
                  : '/webim/2/direct_messages/new.json',
              {
                if (chat.group) ...{
                  'id': chat.id,
                  'content': text.isEmpty ? name : text,
                  'return_detail': '1',
                  'annotations': jsonEncode(
                      {'video_pic_fid': '', 'webchat': 1, 'clientid': ''}),
                } else ...{
                  'uid': chat.id,
                  'text': text.isEmpty ? name : text,
                  'extensions':
                      jsonEncode({'clientid': '', 'video_pic_fid': ''}),
                },
                'fids': fid,
                'media_type': '5',
              },
              uid);
          checkSession();
        },
        isCurrent: () =>
            mounted && _session.generation == generation && _messageUid == uid,
        sendPhoto: (chat, file, text) async {
          checkSession();
          if (!_account.isLoggedIn)
            throw const FeedException(Copy.logInToContinue, needsSession: true);
          await actions.sendChat(chat.id, text,
              group: chat.group, photo: file, expectedUid: uid);
        },
        getJson: (uri) async {
          checkSession();
          await _verifyMessageIdentity();
          checkSession();
          final result = await _transport.getJson(uri);
          checkSession();
          return result;
        },
        sendText: (chat, text) async {
          checkSession();
          if (!_account.isLoggedIn) {
            throw const FeedException(Copy.connectToTheInternetToVerifyYour,
                needsSession: true);
          }
          await actions.sendChat(chat.id, text,
              group: chat.group, expectedUid: uid);
        },
      ),
    );
  }

  Future<void> _openDirectMessage(
      BuildContext context, String uid, String name, String? avatar) async {
    if (!_account.isLoggedIn) {
      await _openSession();
      if (!mounted || !context.mounted || !_account.isLoggedIn) return;
    }
    final services = _chatServices(context);
    if (services == null || !context.mounted) return;
    final ChatConversation chat = (
      id: uid,
      group: false,
      request: false,
      title: name,
      preview: '',
      unread: 0,
      avatar: avatar,
      ext: null,
    );
    await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => ChatThread(
            onOpenSession: _openSession,
            onRenewWebIm: () => _renewDesktopSession(services.api.uid),
            onReverifyWebIm: () => _reverifyDesktopForWebIm(services.api.uid),
            api: services.api,
            chat: chat,
            cache: _messageCache,
            drafts: ChatDraftStore(_draftStorage, services.api.uid, chat),
            remote: services.remote)));
  }

  Future<void> _shareToChat(BuildContext sourceContext, String text) async {
    final strings = AppLocalizations.of(sourceContext)!;
    final target = await Navigator.of(sourceContext)
        .push<({ChatConversation chat, ChatApi api})>(MaterialPageRoute(
            builder: (pageContext) => Scaffold(
                appBar: AppBar(title: Text(strings.shareChooseChat)),
                body: ListenableBuilder(
                    listenable: _account,
                    builder: (_, __) => _chatInbox(pageContext, null, const [],
                            onSelected: (chat, api) async {
                          Navigator.of(pageContext).pop((chat: chat, api: api));
                        })))));
    if (!sourceContext.mounted || target == null) return;
    final sent = await Navigator.of(sourceContext).push<bool>(MaterialPageRoute(
        builder: (_) =>
            ChatSharePage(api: target.api, chat: target.chat, text: text)));
    if (sourceContext.mounted && sent == true)
      showAppToast(sourceContext, strings.shareSent,
          tone: AppToastTone.success);
  }

  Widget _buildNotificationFeed(
    BuildContext context,
    MessageKind kind,
    ScrollController scroll,
    int category,
  ) =>
      _notificationFeed(context, kind, scroll, category);

  Widget _notificationFeed(
    BuildContext context,
    MessageKind kind,
    ScrollController scroll,
    int category, {
    bool enableReturnToReading = true,
  }) {
    if (_messageUid == null && (_restoring || _changingSession)) {
      return const Center(child: CircularProgressIndicator());
    }
    return _notificationPage(kind,
        mentions: kind == MessageKind.reposts,
        scroll: scroll,
        category: category,
        enableReturnToReading: enableReturnToReading);
  }

  bool _isMessageSessionVerified() => _account.isLoggedIn;

  Future<void> _verifyMessageIdentity() async {
    if (_changingSession || !mounted) {
      throw const FeedException(Copy.yourAccountHasChanged, needsSession: true);
    }
    if (_account.isLoggedIn) return;
    if (_restoring) await _restoreFuture;
    if (mounted && !_account.isLoggedIn && !_changingSession) {
      // A reconnect or manual refresh may follow a failed check immediately.
      await _account.recheck(DiagnosticTarget.identity, force: true);
    }
    if (!mounted || _changingSession || !_account.isLoggedIn) {
      throw FeedException(
          _account.status == AccountStatus.expired
              ? Copy.loginHasExpired
              : Copy.connectToTheInternetToVerifyYour2,
          needsSession: true);
    }
  }

  Widget _notificationPage(MessageKind kind,
      {required bool mentions,
      ScrollController? scroll,
      int? category,
      int? initialCategory,
      ValueChanged<int>? onCategoryChanged,
      bool enableReturnToReading = true}) {
    final uid = _messageUid;
    return MessagesPage(
      key: ValueKey(
          (kind, uid, _session.generation, _desktopSession.generation)),
      kind: kind,
      mentionsOnly: mentions,
      embeddedCategory: category,
      initialCategory: initialCategory,
      onCategoryChanged: onCategoryChanged,
      enableReturnToReading: enableReturnToReading,
      onSynced: (category) => _onNotificationCategorySynced(kind, category),
      syncRevision: _notificationSyncRevisions[kind] ?? 0,
      unreadCount: switch (kind) {
        MessageKind.reposts => _unread.mentions ?? 0,
        MessageKind.comments => _unread.comments ?? 0,
        MessageKind.likes => _unread.likes ?? 0,
      },
      api: _messagesApi,
      allowRelogin: !_changingSession &&
          (_account.status == AccountStatus.guest ||
              _account.status == AccountStatus.expired),
      onLogin: () async {
        if (_account.status == AccountStatus.guest ||
            _account.status == AccountStatus.expired) {
          await _openSession();
        }
      },
      sessionGeneration: () => _session.generation + _desktopSession.generation,
      embedded: scroll != null,
      scroll: scroll,
      cache: _messageCache,
      cacheUid: uid,
      sessionListenable: _account,
      isSessionVerified: _isMessageSessionVerified,
      verifyIdentity: uid == null
          ? null
          : () async {
              await _verifyMessageIdentity();
              if (!mounted || _account.uid != uid) {
                throw const FeedException(Copy.yourAccountHasChanged,
                    needsSession: true);
              }
            },
    );
  }

  void _openShellMessages(MessageKind? kind) {
    if (!mounted) return;
    setState(() {
      _shellNavigationRequest = ShellNavigationRequest.messages(
        ++_shellNavigationId,
        messageKind: kind,
      );
      if (kind == null) {
        _chatSyncRevision++;
      } else {
        _notificationSyncRevisions[kind] =
            (_notificationSyncRevisions[kind] ?? 0) + 1;
      }
    });
  }

  Future<void> _openNotificationTarget(NotificationKind kind) async {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    switch (kind) {
      case NotificationKind.comments:
        _openShellMessages(MessageKind.comments);
      case NotificationKind.likes:
        _openShellMessages(MessageKind.likes);
      case NotificationKind.mentions:
        _openShellMessages(MessageKind.reposts);
      case NotificationKind.direct:
      case NotificationKind.groups:
        _openShellMessages(null);
      case NotificationKind.followers:
        setState(() {
          _shellNavigationRequest =
              ShellNavigationRequest.account(++_shellNavigationId);
        });
        await _openMyPeople(ProfilePeopleKind.newFollowers);
    }
    unawaited(_refreshUnread());
  }

  final _pendingLogoutCacheOwners = <String>{};

  Future<void> _deleteLogoutOwnerCaches(String uid) async {
    ProfileMemoryCache.invalidate(uid);
    SpecialFollowCache.invalidate(uid);
    await Future.wait([
      _searchHistory.clear(uid),
      _followerSeenStore.clear(uid),
      BoardCatalogCache.clear(uid),
      _followGroups.clearCache(uid),
      _officialFilters.clearCache(uid),
      _messageCache.clear(owner: uid),
      if (widget.reading case final store?) store.clearAccount(uid),
    ]);
    _pendingLogoutCacheOwners.remove(uid);
  }

  Future<void> _clearSession() async {
    if (_changingSession) return;
    final fingerprint = _session.loginFingerprint;
    final settingsUid = _account.verifiedUid ??
        _messageUid ??
        (fingerprint != null && fingerprint == _offlineMessageFingerprint
            ? _offlineMessageUid
            : null);
    _changingSession = true;
    _cancelReminderClear();
    var handoffStarted = false;
    try {
      if (settingsUid != null) {
        await _savedAccounts.remove(settingsUid);
        _pendingLogoutCacheOwners.add(settingsUid);
      }
      if (!mounted) return;
      handoffStarted = true;
      final preparation = _prepareAccountHandoff();
      await Future.wait([
        _session.clear(beforeClear: preparation),
        _desktopSession.clear(beforeClear: preparation),
      ]);
      if (mounted)
        showAppToast(context, ui(context, Copy.youHaveBeenLoggedOutLocalFeed),
            tone: AppToastTone.success);
    } catch (_) {
      if (mounted)
        showAppToast(context, ui(context, Copy.unableToClearYourLoginPleaseTry),
            tone: AppToastTone.error);
    } finally {
      _changingSession = false;
    }
    if (mounted && handoffStarted) await _restore();
    if (mounted && _pendingWelcomeCheck && !_changingSession) {
      unawaited(_maybeShowWelcome());
    }
  }

  Future<void> _suspendNotificationsForLogout() async {
    try {
      await widget.notifications
          ?.suspend(waitForPlatform: false)
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      DiagnosticLog.app.record(
          DiagnosticEvent.notificationCheck, DiagnosticOutcome.unavailable,
          target: DiagnosticTarget.identity);
      rethrow;
    }
  }

  @override
  void dispose() {
    _appUpdater.dispose();
    _myCommentsScroll.dispose();
    _resumeWork.cancel();
    for (final timer in _startupTimers) {
      timer.cancel();
    }
    widget.notifications?.pendingTap.removeListener(_notificationTapChanged);
    widget.notifications?.loadForegroundBaseline = null;
    widget.emojiStore?.desktopLoader = null;
    _officialNotificationSettings.removeListener(_officialNotificationChanged);
    _officialNotificationSettings.dispose();
    _officialPreferences.dispose();
    _officialBlocking.dispose();
    _officialFilters.dispose();
    _followGroups.dispose();
    _searchHistory.dispose();
    _officialProfile.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _timelinePageLimit.dispose();
    _unreadTimer?.cancel();
    _cancelReminderClear();
    unawaited(_guestCookies.stop().catchError((Object _) {}));
    for (final feed in _allFeeds) {
      feed.dispose();
    }
    _transport.close();
    _desktopTransport.close();
    _webIm.dispose();
    for (final store in _subscriptionStores.values) {
      store.dispose();
    }
    _newFollowersUnread.dispose();
    if (widget.draftsBox == null) _draftsBox.dispose();
    _ownedSsoRenewer?.dispose();
    _account.dispose();
    _session.onAuthenticationRejected = null;
    _session.removeListener(_onSessionChanged);
    _desktopSession.removeListener(_onDesktopSessionChanged);
    _desktopSession.onAuthenticationRejected = null;
    if (widget.desktopSession == null) _desktopSession.dispose();
    super.dispose();
  }

  final _appUpdater = AppUpdateController();

  @override
  Widget build(BuildContext context) => !_landingReady
      ? const Scaffold(body: Center(child: CircularProgressIndicator()))
      : ClientShell(
          appUpdater: _appUpdater,
          preferences: widget.shellPreferences,
          themeMode: widget.themeMode,
          onThemeChanged: widget.onThemeChanged,
          accountRestoring:
              _account.status == AccountStatus.restoring || _restoring,
          accountUnavailable: _account.status == AccountStatus.unavailable,
          onRetryVerify: () =>
              unawaited(_restore(returnToHome: false, reuseAccount: false)),
          accountStatus: switch (_account.status) {
            AccountStatus.restoring => Copy.restoringLogin,
            AccountStatus.authenticated => Copy.loggedIn,
            AccountStatus.expired => Copy.loginHasExpired,
            AccountStatus.guest => Copy.logInToSeePostsFromPeople,
            AccountStatus.unavailable => Copy.unableToVerifyLoginYourSavedLogin,
          },
          authenticated: !_changingSession && _account.isLoggedIn,
          accountName: _account.name,
          accountProfile: _account.isLoggedIn ? _account.profile : null,
          defaultHomeFeed: _defaultHomeFeed,
          homeNavigationRequest: _homeNavigationRequest,
          navigationRequest: _shellNavigationRequest,
          homeFeedSessionRevision: _homeFeedSessionRevision,
          boards: _boards,
          homeFeedOwner: _messageUid,
          homeBoardCatalogPending: !_boardCatalogResolved,
          onFeedSelected: (index) {
            final previous = _activeFeed;
            _activeFeed = index;
            if (previous != null && index != null && previous != index) {
              _coldStartFeedPending = false;
              _skippedColdStartFeed = null;
            }
            if (index == subscriptionsHomeBoardId && _coldStartFeedPending) {
              _coldStartFeedPending = false;
              if (!FeedRefreshSettings.autoRefreshOnColdStart.value) {
                _skippedColdStartFeed = subscriptionsHomeBoardId;
              }
            }
            unawaited(_ensureLoaded(allowStaleRefresh: previous != index));
          },
          onLogin: _openSession,
          onSearch: _openSearch,
          searchBuilder: _buildSearchTab,
          onMessages: _openShellMessages,
          pureBlackDark: widget.pureBlackDark,
          onPureBlackChanged: widget.onPureBlackChanged,
          onOfficialSettings:
              _account.isLoggedIn ? _openOfficialSettings : null,
          onEditProfile: _account.isLoggedIn ? _openOfficialProfile : null,
          officialBlocking: _account.isLoggedIn ? _officialBlocking : null,
          backgroundNotifications: widget.notifications?.settings,
          onClearSearchHistory: _searchHistory.clearAll,
          onNotificationSettings:
              widget.notifications == null ? null : _openNotificationSettings,
          onOpenSetupWizard: () =>
              unawaited(_openWelcomeWizard(fromSettings: true)),
          notificationFeedBuilder: _buildNotificationFeed,
          chatsBuilder: _buildChats,
          onMentions: () => _openShellMessages(MessageKind.reposts),
          unread: _visibleUnread,
          onMarkNotificationsRead: _markNotificationsRead,
          notificationPreferences: _officialNotificationSettings.preferences,
          onAccountLibrary: _openAccountLibrary,
          timelinePageLimit: widget.reading == null ? null : _timelinePageLimit,
          onRestoreTimelinePageLimit: _restoreBackupPageLimit,
          backupSessionGeneration: () => _session.generation,
          backupSubscriptions: _messageUid == null
              ? null
              : _subscriptionStores.putIfAbsent(
                  _messageUid!, () => SubscriptionStore(uid: _messageUid!)),
          readingStore: widget.reading,
          onOfflineLibrary: widget.reading?.owner.value == null
              ? null
              : () {
                  final store = widget.reading!;
                  final uid = store.owner.value;
                  if (uid == null) return;
                  Navigator.of(context).push<void>(MaterialPageRoute(
                      builder: (_) => OfflineLibraryPage(
                          store: store,
                          uid: uid,
                          api: _detailApi,
                          includeHistory: true)));
                },
          onPeople: _openMyPeople,
          onFollowGroups: _openFollowGroups,
          onBoardPanelOpened: () => unawaited(_discoverBoards(force: true)),
          onSubscriptions: _openSubscriptions,
          onNewPost: _openComposer,
          onSwitchAccount: _showAccountSwitcher,
          accountPageBuilder: _buildMyProfile,
          onProfile: _openMyProfile,
          onClearSession: _clearSession,
          onRefreshPage: (index) async {
            if (_restoring || _changingSession) return;
            if (index == null) {
              if (!_account.isLoggedIn ||
                  _account.status != AccountStatus.authenticated) {
                await _restore();
              } else {
                setState(() {
                  _chatSyncRevision++;
                  _myProfileRefreshRevision++;
                });
              }
            } else if (index == subscriptionsHomeBoardId) {
              if (_skippedColdStartFeed == index) _skippedColdStartFeed = null;
              await _subscriptionsTab.refresh();
            } else {
              if (_skippedColdStartFeed == index) _skippedColdStartFeed = null;
              final uid = _messageUid;
              if (_usesTimelinePersistence(index) &&
                  uid != null &&
                  widget.reading != null) {
                await _restoreTimelineFor(index, uid);
                if (!mounted || uid != _messageUid || _changingSession) return;
              }
              _refreshFollowedTopics(index);
              final newestFirst = FeedRefreshSettings.refreshOrder.value ==
                  FeedRefreshOrder.newestFirst;
              await _boardFeed(index).refresh(snapToNewest: newestFirst);
            }
          },
          feedBuilder: (index, scroll) {
            _feedScrolls[index] = scroll;
            return Builder(builder: (feedContext) {
              final topContentInset =
                  ClientShell.homeFeedTopInsetOf(feedContext);
              final bottomContentInset =
                  ClientShell.homeFeedBottomInsetOf(feedContext);
              if (index == subscriptionsHomeBoardId) {
                final page = _subscriptionsPage(
                  scrollController: scroll,
                  topContentInset: topContentInset,
                  bottomContentInset: bottomContentInset,
                  autoRefreshOnInit: FeedRefreshSettings
                          .autoRefreshOnColdStart.value ||
                      (!_coldStartFeedPending &&
                          _skippedColdStartFeed != subscriptionsHomeBoardId),
                );
                if (page != null) return page;
              }
              return FeedList(
                topContentInset: topContentInset,
                header: _followedTopicsHeader(index),
                onRefresh: () async {
                  if (index == subscriptionsHomeBoardId) return false;
                  if (_skippedColdStartFeed == index)
                    _skippedColdStartFeed = null;
                  final uid = _messageUid;
                  if (_usesTimelinePersistence(index) &&
                      uid != null &&
                      widget.reading != null) {
                    await _restoreTimelineFor(index, uid);
                    if (!mounted || uid != _messageUid || _changingSession) {
                      return false;
                    }
                  }
                  _refreshFollowedTopics(index);
                  return true;
                },
                bottomOverlayClearance: bottomContentInset,
                showFullTextLink: true,
                scrollController: scroll,
                controller: _boardFeed(index),
                detailApi: _detailApi,
                storageKey: 'feed-$_messageUid-$index',
                sessionPending: _restoring || _changingSession,
                canStartGuestSession: _boardAllowsGuest(index),
                hasSession: index != subscriptionsHomeBoardId &&
                    _boardHasSession(index),
                onOpenSession: () {
                  final uid = _account.verifiedUid;
                  if (_account.isLoggedIn &&
                      uid != null &&
                      (index == 2 ||
                          index == 3 ||
                          (_boards[index]?.usesDesktop ?? false))) {
                    unawaited(_reverifyDesktopForBoard(uid, index));
                    return;
                  }
                  unawaited(_openSession());
                },
              );
            });
          },
        );
}

/// Only discovered groups are persisted. Built-in boards come from the app.
abstract final class BoardCatalogCache {
  static const ttl = Duration(days: 7);
  static const _storage = secure.FlutterSecureStorage(
    aOptions: secure.AndroidOptions(resetOnError: false),
  );
  static String _key(String uid) => 'weibo.boards.catalog.$uid';
  static bool fresh(DateTime? at) {
    final now = clock.now();
    return at != null && !at.isAfter(now) && now.difference(at) < ttl;
  }

  static Future<({DateTime at, List<HomeBoard> boards})?> read(
      String uid) async {
    try {
      final raw =
          await AppPreferencesStore.instance.read(_key(uid), legacy: _storage);
      if (raw == null) return null;
      final data = asMap(jsonDecode(raw));
      final at = DateTime.tryParse('${data['at']}');
      if (at == null || !fresh(at) || data['uid'] != uid) return null;
      final boards = <HomeBoard>[];
      for (final item in data['groups'] as List) {
        final row = asMap(item);
        final id = row['id'] as String, label = row['label'] as String;
        if (!HomeBoardsApi.isGroupId(id) || label.trim().isEmpty) return null;
        final desktop = row['desktop'] as bool;
        boards.add(HomeBoard(
            '${desktop ? 'desktop' : 'mobile'}-group:$id',
            label,
            desktop ? HomeSource.desktopGroup : HomeSource.mobileGroup,
            id));
      }
      return boards.isEmpty ? null : (at: at, boards: boards);
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(
      String uid, DateTime at, Iterable<HomeBoard> boards) async {
    try {
      await AppPreferencesStore.instance.write(
          _key(uid),
          jsonEncode({
            'uid': uid,
            'at': at.toUtc().toIso8601String(),
            'groups': [
              for (final b in boards)
                {'id': b.target, 'label': b.label, 'desktop': b.usesDesktop}
            ]
          }),
          legacy: _storage);
    } catch (_) {
      // Storage failures must not block live discovery.
    }
  }

  static Future<void> clear(String uid) async {
    try {
      await AppPreferencesStore.instance.delete(_key(uid), legacy: _storage);
    } catch (_) {
      // Keep discovery available if storage is unavailable.
    }
  }
}
