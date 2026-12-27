import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../detail/article_reader_page.dart';
import '../detail/original_post_draft.dart';
import '../detail/post_actions.dart';
import '../detail/post_detail_page.dart';
import '../diagnostics/diagnostic_log.dart';
import '../emoji/emoji_catalog_store.dart';
import '../emoji/emoji_text.dart';
import '../feed/feed_data.dart';
import '../feed/floating_video_overlay.dart';
import '../feed/image_viewer.dart';
import '../feed/keyword_filters.dart';
import '../feed/media_viewer_surface.dart';
import '../feed/post_embed_cards.dart';
import '../feed/timeline_image_settings.dart';
import '../feed/video_viewer.dart';
import '../feed/weibo_live_api.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../messages/chat_attachment_loader.dart';
import '../messages/chat_links.dart'
    show sharedWeiboPostId, sharedWeiboProfileId, unwrapWeiboRedirectUrl;
import '../messages/webim_transport.dart';
import '../profile/follow_groups.dart';
import '../profile/profile_api.dart';
import '../profile/profile_page.dart';
import '../profile/subscription_feed.dart';
import '../reading/reading_history.dart';
import '../reading/reading_store.dart';
import '../reading/reading_text_settings.dart';
import '../session/content_web_page.dart';
import '../session/request_scheduler.dart';
import '../session/web_session.dart';
import '../session/weibo_site.dart';
import '../session/weibo_transport.dart';
import '../sharing/share_menu.dart';
import '../supertopics/supertopic_link.dart'
    show SuperTopicLinkScope, superTopicContainerId;
import '../text/mention_links.dart';
import '../text/topic_links.dart' show TopicLinkScope, weiboTopicQueryFromUri;
import '../ui/app_ui.dart';
import '../ui/responsive_reading_layout.dart';
import 'feed_probe_page.dart';
import 'feed_probe_state.dart';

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

mixin ContentLinkRouter {
  final navigatorKey = GlobalKey<NavigatorState>();
  final feedPageKey = GlobalKey<FeedProbePageState>();
  late final RequestScope _mobileRequests = RequestScope.persistent(
      () => mobileSession.loginFingerprint,
      scopePrefix: 'mobile');
  late final RequestScope _desktopRequests = RequestScope.persistent(
      () => desktopSession.loginFingerprint,
      scopePrefix: 'desktop');
  late final WebSession mobileSession =
      WebSession(requestScope: _mobileRequests);
  final draftsBox = DraftsBoxStore(draftStorage);
  final emojiStore = EmojiCatalogStore();
  late final ReadingStore reading =
      ReadingStore(attachmentFetch: _chatAttachments.fetch);
  final readingText = ReadingTextSettings();
  final timelineImages = TimelineImageSettings();
  final keywordFilters = KeywordFilters();
  late final desktopSession =
      WebSession(site: WeiboSite.desktop, requestScope: _desktopRequests);
  late final blockTransport =
      WeiboTransport(desktopSession, diagnostics: DiagnosticLog.app);
  late final _liveApi = WeiboLiveApi(getDesktopJson: blockTransport.getJson);
  late final ChatAttachmentLoader _chatAttachments = ChatAttachmentLoader(
      session: desktopSession,
      verifyWebIm: (uid) async {
        final transport = WebImTransport(
            session: desktopSession, owner: () => reading.owner.value);
        try {
          await transport.verifyAccount(uid);
        } finally {
          transport.dispose();
        }
      },
      owner: () => reading.owner.value,
      getJson: blockTransport.getJson);

  late final actionTransport =
      WeiboTransport(mobileSession, diagnostics: DiagnosticLog.app);
  Future<T> _profileWrite<T>(Uri uri, Future<T> Function() write) async {
    final owner = feedPageKey.currentState?.accountSession.uid;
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
      getJson: actionTransport.getJson,
      postForm: (uri, fields) =>
          _profileWrite(uri, () => actionTransport.postForm(uri, fields)),
      uploadPostPhoto: actionTransport.uploadPostPhoto,
      uploadPreparedPostPhoto: actionTransport.uploadPostPhoto,
      uploadDesktopPhoto: blockTransport.uploadDesktopPostPhoto,
      uploadChatPhoto: actionTransport.uploadChatPhoto,
      desktopGetJson: blockTransport.getJson,
      desktopPostForm: (uri, fields) =>
          _profileWrite(uri, () => blockTransport.postForm(uri, fields)),
      desktopPostJson: (uri, fields) =>
          _profileWrite(uri, () => blockTransport.postJson(uri, fields)),
      guardedDesktopPost: (uri, fields, check) => _profileWrite(
          uri, () => blockTransport.postForm(uri, fields, beforeSend: check)),
      desktopGeneration: () => desktopSession.generation,
      generation: () => mobileSession.generation);

  late final _draftIdentity =
      Listenable.merge([mobileSession, desktopSession, reading.owner]);
  late final _embedSessions = Listenable.merge([mobileSession, desktopSession]);

  int _embedGeneration() =>
      mobileSession.generation + desktopSession.generation;

  Future<void> _openContentWeb(BuildContext context, Uri target) async {
    final generation = _embedGeneration();
    final WebSession session;
    if (target.host == 'weibo.cn' || target.host.endsWith('.weibo.cn')) {
      session = mobileSession;
    } else {
      session = desktopSession;
    }
    await session.restore();
    if (!context.mounted || generation != _embedGeneration()) return;
    if (session.restoreFailed ||
        !mobileSession.canOpenContent ||
        !desktopSession.canOpenContent) {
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

  /// Opens [post] inside the tablet detail pane when active, otherwise pushes.
  Future<void> openPost(BuildContext context, WeiboPost post) async {
    final feed = feedPageKey.currentState;
    if (feed == null) return;
    Widget detailBuilder(BuildContext _) =>
        PostDetailPage(initial: post, api: feed.detailApi);
    if (DetailPaneScope.maybeOpen(context, detailBuilder)) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: detailBuilder),
    );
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
      if (feedPageKey.currentState != null) {
        await openPost(
          context,
          WeiboPost(
            id: postId,
            author: ui(context, Copy.weiboUser),
            text: '',
          ),
        );
        return;
      }
    }
    if (sharedWeiboProfileId(resolved.toString()) case final uid?) {
      final feed = feedPageKey.currentState;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ProfilePage(
            uid: uid,
            getJson: feed?.getSessionJson ?? actionTransport.getJson,
          ),
        ),
      );
      return;
    }
    if (superTopicContainerId(resolved.toString()) case final cid?) {
      final feed = feedPageKey.currentState;
      if (feed != null) {
        await feed.openSuperTopics(containerId: cid);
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
            loadArticle: blockTransport.getArticleHtml,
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
      final feed = feedPageKey.currentState;
      if (feed != null) {
        feed.openSearch(topicQuery, false);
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

  Widget buildContentScopes(BuildContext context, Widget? child) {
    Widget content = ShareScope(
      onSendPhotoToChat: (context, file) =>
          feedPageKey.currentState?.sharePhotoToChat(context, file) ??
          Future<void>.value(),
      onSendToChat: (context, text) =>
          feedPageKey.currentState?.shareToChat(context, text) ??
          Future<void>.value(),
      child: child!,
    );
    content = PostActions(api: _actions, child: content);
    content = FollowGroupsScope(
      resolveGroups: () => feedPageKey.currentState?.followGroups,
      child: content,
    );
    content = ProfileDirectMessageScope(
      onOpen: (context, uid, name, avatar) =>
          feedPageKey.currentState
              ?.openDirectMessage(context, uid, name, avatar) ??
          Future<void>.value(),
      child: content,
    );
    content = DraftsBoxScope(
      store: draftsBox,
      owner: () => feedPageKey.currentState?.draftOwner,
      sessionChanges: _draftIdentity,
      child: content,
    );
    content = ReadingTextScope(settings: readingText, child: content);
    content = KeywordFilterScope(filters: keywordFilters, child: content);
    content = EmojiScope(store: emojiStore, child: content);
    content = ReadingScope(store: reading, child: content);
    content = TimelineImageScope(settings: timelineImages, child: content);
    content = SuperTopicLinkScope(
      onOpen: (id) =>
          feedPageKey.currentState?.openSuperTopics(containerId: id),
      child: content,
    );
    content = TopicLinkScope(
      onOpen: (topic) => feedPageKey.currentState?.openSearch(topic, false),
      child: content,
    );
    content = MentionLinkScope(
      onOpen: (target) => feedPageKey.currentState?.openMention(target),
      child: content,
    );
    return PostEmbedScope(
      loadArticle: blockTransport.getArticleHtml,
      onOpenWeb: _openPostEmbedWeb,
      onOpenArticleWeb: _openContentWeb,
      resolveShortLink: _resolveShortLink,
      sessionGeneration: _embedGeneration,
      sessionChanges: _embedSessions,
      child: content,
    );
  }
}
