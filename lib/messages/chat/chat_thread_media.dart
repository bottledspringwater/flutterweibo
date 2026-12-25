import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../detail/post_detail_api.dart';
import '../../detail/post_detail_page.dart';
import '../../emoji/emoji_text.dart';
import '../../emoji/safe_emoji_text.dart';
import '../../feed/feed_data.dart';
import '../../feed/floating_video_overlay.dart';
import '../../feed/image_viewer.dart';
import '../../feed/media_viewer_surface.dart';
import '../../feed/post_embed_cards.dart';
import '../../feed/video_viewer.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../reading/cached_image.dart';
import '../../reading/media_cache.dart';
import '../../reading/reading_history.dart';
import '../../reading/reading_store.dart';
import '../../ui/app_theme_data.dart' show appCapsuleRadius, appInputRadius;
import '../../ui/app_ui.dart';
import '../chat_api.dart';
import '../chat_attachment_viewer.dart';
import '../chat_file_attachment.dart';
import '../chat_files.dart';
import '../chat_links.dart';
import '../chat_media_bubbles.dart';
import 'chat_shared_helpers.dart';
import 'chat_thread_controller.dart';

/// One media session per thread page, shared by history and search tiles.
class ChatThreadMedia {
  ChatThreadMedia(this.context, this.controller);
  final BuildContext context;
  final ChatThreadController controller;
  bool get mounted => controller.mounted;
  void reset() {
    unawaited(_voice.stop());
    clearPreviews();
    _shortLinkResolutions.clear();
  }

  void dispose() => _voice.dispose();
  void forgetLink(ChatLink link) {
    _shortLinkResolutions.remove(unwrapWeiboRedirectUrl(link.url) ?? link.url);
    _removePreview(sharedWeiboPostId(link.url));
  }

  WeiboPost? resolvedPost(String id) => _resolvedPosts[id];
  final _voice = ChatVoicePlayback();
  late final _detail = PostDetailApi(getJson: controller.config.api.getJson);
  final _previews = <String, Future<WeiboPost?>>{};
  final _resolvedPosts = <String, WeiboPost>{};
  final _shortLinkResolutions = <String, Future<Uri?>>{};
  // Automatic shared-post preview fetches are capped per opened chat view.
  static const _maxAutoPreviewFetches = 3;
  final _autoFetchedPreviewIds = <String>{};

  void clearPreviews() {
    _autoFetchedPreviewIds.clear();
    _previews.clear();
    _resolvedPosts.clear();
  }

  void _removePreview(String? id) {
    _previews.remove(id);
    _resolvedPosts.remove(id);
  }

  Future<WeiboPost?> _preview(String id) {
    final scope = ReadingScope.of(context)?.owner.value;
    final cached = scope == null || scope.isEmpty
        ? null
        : PostDetailCache.shared.detail(scope, id)?.post;
    if (cached != null) {
      _resolvedPosts[id] = cached;
      return Future.value(cached);
    }
    late final Future<WeiboPost?> request;
    request =
        _detail.fetchPost(id, skipDesktop: true).then<WeiboPost?>((detail) {
      if (mounted && identical(_previews[id], request)) {
        _resolvedPosts[id] = detail.post;
      }
      return detail.post;
    }, onError: (Object _) => null);
    return request;
  }

  bool _isExpandableShortLink(Uri? uri) {
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    return host == 't.cn' ||
        (const {'weibo.cn', 'm.weibo.cn'}.contains(host) &&
            uri.path.toLowerCase().startsWith('/sinaurl'));
  }

  Widget _sharedPostCard(String id, ChatLink link) {
    final resolved = _resolvedPosts[id];
    if (resolved == null &&
        !_previews.containsKey(id) &&
        _autoFetchedPreviewIds.length >= _maxAutoPreviewFetches) {
      return _linkButton(link);
    }
    if (!_previews.containsKey(id)) _autoFetchedPreviewIds.add(id);
    if (!_previews.containsKey(id) && _previews.length >= 128) {
      _removePreview(_previews.keys.first);
    }
    return FutureBuilder<WeiboPost?>(
      future: _previews.putIfAbsent(id, () => _preview(id)),
      builder: (context, snapshot) {
        final post = snapshot.data;
        if (post == null) return _linkButton(link);
        final image =
            post.images.firstOrNull ?? post.retweet?.images.firstOrNull;
        final avatarUrl =
            image == null ? (post.avatarUrl ?? post.retweet?.avatarUrl) : null;
        final previewUrl = image?.thumbnailUrl ?? avatarUrl;
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: TextButton(
            onPressed: () => _openSharedPost(post),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (previewUrl != null && previewUrl.isNotEmpty) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                        image != null ? appMediaThumbRadius : appCapsuleRadius),
                    child: CachedImage(previewUrl,
                        width: image != null ? 56 : 48,
                        height: image != null ? 56 : 48,
                        fit: BoxFit.cover,
                        cacheWidth: 168,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  ),
                  const SizedBox(width: 10),
                ],
                Flexible(
                    child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SafeEmojiText(post.author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (post.text.isNotEmpty)
                      SafeEmojiText(post.text,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall),
                  ],
                )),
              ],
            ),
          ),
        );
      },
    );
  }

  // Allocate the preview budget in list order, before lazy tile builds.
  List<Widget> linkCards(ChatMessage message) {
    if (message.deleted) return const [];
    final links = controller.effectiveLinks(message);
    if (links.isEmpty) return const [];
    final embed = PostEmbedScope.of(context);
    final showText = showMessageText(message, links);
    final trimmed = message.text.trim();
    final claimedBySource = <String, String>{};
    final emittedSyncKeys = <String>{};
    for (final link in links) {
      final normalized = unwrapWeiboRedirectUrl(link.url) ?? link.url;
      final syncKey = chatLinkDedupKey(normalized);
      final uri = Uri.tryParse(normalized);
      final willExpand = sharedWeiboPostId(normalized) == null &&
          embed?.resolveShortLink != null &&
          uri != null &&
          _isExpandableShortLink(uri);
      if (!willExpand) {
        claimedBySource.putIfAbsent(syncKey, () => 'sync:$syncKey');
      }
    }
    final cards = <Widget>[];
    for (var i = 0; i < links.length; i++) {
      final link = links[i];
      final normalized = unwrapWeiboRedirectUrl(link.url) ?? link.url;
      final syncKey = chatLinkDedupKey(normalized);
      if (!emittedSyncKeys.add(syncKey)) continue;
      cards.add(_sharedLink(link, embed,
          sourceTag: 'async:$i:$syncKey',
          claimedBySource: claimedBySource,
          inlineText:
              !showText && trimmed == link.title.trim() ? message.text : null));
    }
    return cards;
  }

  Widget _sharedLink(ChatLink link, PostEmbedScope? embed,
      {required String sourceTag,
      required Map<String, String> claimedBySource,
      String? inlineText}) {
    final normalized = unwrapWeiboRedirectUrl(link.url) ?? link.url;
    final id = sharedWeiboPostId(normalized);
    if (id != null) {
      return _sharedPostCard(id, (url: normalized, title: link.title));
    }
    final uri = Uri.tryParse(normalized);
    final resolver = embed?.resolveShortLink;
    if (resolver != null && uri != null && _isExpandableShortLink(uri)) {
      if (!_shortLinkResolutions.containsKey(normalized) &&
          _shortLinkResolutions.length >= 128) {
        _shortLinkResolutions.remove(_shortLinkResolutions.keys.first);
      }
      return FutureBuilder<Uri?>(
        future:
            _shortLinkResolutions.putIfAbsent(normalized, () => resolver(uri)),
        builder: (context, snapshot) {
          final resolved = snapshot.data;
          if (resolved == null) return _linkButton(link);
          final resolvedUrl = unwrapWeiboRedirectUrl(resolved.toString()) ??
              resolved.toString();
          if (isInlineChatReferenceLink(resolvedUrl, link.title)) {
            return inlineText == null
                ? const SizedBox.shrink()
                : EmojiText(inlineText);
          }
          final resolvedKey = chatLinkDedupKey(resolvedUrl);
          final owner =
              claimedBySource.putIfAbsent(resolvedKey, () => sourceTag);
          if (owner != sourceTag) return const SizedBox.shrink();
          final resolvedLink = (url: resolvedUrl, title: link.title);
          final resolvedPostId = sharedWeiboPostId(resolvedUrl);
          if (resolvedPostId != null) {
            return _sharedPostCard(resolvedPostId, resolvedLink);
          }
          return _linkButton(resolvedLink);
        },
      );
    }
    return _linkButton((url: normalized, title: link.title));
  }

  Future<void> _openSharedPost(WeiboPost post) async {
    if (!controller.current) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => PostDetailPage(initial: post, api: _detail)));
  }

  Future<void> openInlineUri(Uri uri) =>
      _openLink((url: uri.toString(), title: ''));

  Future<void> _openLink(ChatLink link) async {
    if (!controller.current) return;
    final resolvedUrl = unwrapWeiboRedirectUrl(link.url) ?? link.url;
    final id = sharedWeiboPostId(resolvedUrl);
    if (id != null) {
      await _openSharedPost(
          WeiboPost(id: id, author: ui(context, Copy.weiboUser), text: ''));
      return;
    }
    final uri = Uri.tryParse(resolvedUrl);
    final embed = PostEmbedScope.of(context);
    if (embed != null && uri != null) {
      embed.onOpenWeb(context, uri);
      return;
    }
    try {
      if (uri != null &&
          await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // The message stays readable when no browser is available.
    }
    if (mounted) {
      showAppToast(context, ui(context, Copy.unableToOpenLink),
          tone: AppToastTone.error);
    }
  }

  Widget _linkButton(ChatLink link) => TextButton.icon(
        onPressed: () => _openLink(link),
        icon: const Icon(Icons.link, size: 18),
        label: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SafeEmojiText(
                link.title.isEmpty ? ui(context, Copy.webLink) : link.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
            Text(link.url,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );

  Future<MediaFileLease?> _attachmentLease(
    ReadingStore? store,
    String uid,
    ChatFileAttachment attachment,
    bool Function() isActive, {
    bool forPlayback = true,
  }) async {
    if (store == null || store.owner.value != uid || !isActive()) return null;
    final lease = await store.media.obtainLease(
      uid,
      attachment.url,
      video: attachment.kind == ChatAttachmentKind.video,
      attachment: true,
      isActive: isActive,
    );
    if (lease == null || !forPlayback) return lease;
    return prepareChatPlaybackFile(lease, attachment.extension, isActive);
  }

  Future<void> _openAttachment(ChatFileAttachment attachment,
      {bool preview = true}) async {
    if (!controller.current) return;
    await _voice.stop();
    if (!mounted || !controller.current) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => ChatAttachmentViewer(
        attachment: attachment,
        uid: controller.config.api.uid,
        preview: preview,
      ),
    ));
  }

  Future<void> _openChatVideo(ChatFileAttachment attachment) async {
    if (!controller.current) return;
    await _voice.stop();
    if (!mounted || !controller.current) return;
    FloatingVideoManager.instance.close();
    final store = ReadingScope.of(context), uid = controller.config.api.uid;
    final thread = controller.threadIdentity, generation = store?.generation;
    bool active() =>
        mounted &&
        controller.current &&
        controller.threadIdentity == thread &&
        store?.generation == generation;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final filename = attachment.name.isEmpty
        ? 'video.${attachment.extension}'
        : attachment.name;
    await Navigator.of(context).push<void>(MediaViewerRoute(
      builder: (_) => VideoViewerPage(
        video: PostVideo(
          title: attachment.name.isEmpty
              ? strings.chatVideoMessage
              : attachment.name,
          duration: attachment.seconds == null
              ? null
              : Duration(seconds: attachment.seconds!),
        ),
        localSource: (available) => _attachmentLease(
          store,
          uid,
          attachment,
          () => active() && available(),
        ),
        onSave: (context) async {
          if (!active()) return;
          MediaFileLease? lease;
          try {
            lease = await _attachmentLease(store, uid, attachment, active,
                forPlayback: false);
            if (lease != null && active() && context.mounted) {
              await ChatFiles.export(lease.file, filename);
            }
          } catch (_) {
            if (context.mounted && active()) {
              showAppToast(
                  context, ui(context, Copy.unableToLoadPleaseTryAgainLater),
                  tone: AppToastTone.error);
            }
          } finally {
            lease?.release();
          }
        },
      ),
    ));
  }

  Widget attachmentBubble(ChatMessage message, ChatFileAttachment attachment) {
    final enabled = controller.current;
    final key = (message.id, attachment.url);
    return switch (attachment.kind) {
      ChatAttachmentKind.voice => ChatVoiceBubble(
          attachment: attachment,
          messageKey: key,
          playback: _voice,
          onPlay: !enabled
              ? null
              : () {
                  final store = ReadingScope.of(context),
                      uid = controller.config.api.uid;
                  final thread = controller.threadIdentity,
                      generation = store?.generation;
                  unawaited(_voice.toggle(
                    key,
                    store: store,
                    current: () =>
                        mounted &&
                        controller.current &&
                        controller.threadIdentity == thread &&
                        store?.generation == generation,
                    load: (active) =>
                        _attachmentLease(store, uid, attachment, active),
                  ));
                },
          onSave: !enabled
              ? null
              : () => _openAttachment(attachment, preview: false),
        ),
      ChatAttachmentKind.video => ChatVideoBubble(
          attachment: attachment,
          onOpen: !enabled ? null : () => _openChatVideo(attachment),
        ),
      ChatAttachmentKind.file => TextButton.icon(
          icon: const Icon(Icons.description_outlined),
          label: SafeEmojiText(
            attachment.name.isEmpty
                ? attachment.extension.toUpperCase()
                : attachment.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          onPressed: !enabled ? null : () => _openAttachment(attachment),
        ),
    };
  }

  Widget messageImage(PostImage image) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: GestureDetector(
          key: ValueKey('chat-image-${image.fullUrl}'),
          onTap: () {
            final gallery = [
              for (final m in controller.messages)
                if (!m.deleted && m.image != null) m.image!
            ];
            final idx = gallery.indexOf(image);
            Navigator.of(context).push<void>(MediaViewerRoute<void>(
                builder: (_) => ImageViewer(
                    images: gallery.isEmpty ? [image] : gallery,
                    initialIndex: idx < 0 ? 0 : idx)));
          },
          child: ClipRRect(
              borderRadius: BorderRadius.circular(appInputRadius),
              child: SizedBox(
                  width: 200,
                  height: 160,
                  child: CachedImage(image.thumbnailUrl,
                      fit: BoxFit.cover,
                      cacheWidth: 600,
                      errorBuilder: (_, __, ___) => const Center(
                          child: Icon(Icons.broken_image_outlined)))))));
}
