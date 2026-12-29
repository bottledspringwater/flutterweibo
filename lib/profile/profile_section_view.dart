import '../feed/media_save_button.dart';
import '../feed/media_viewer_surface.dart';
import '../reading/cached_image.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../detail/post_detail_api.dart';
import '../detail/post_detail_page.dart';
import '../emoji/safe_emoji_text.dart';
import '../feed/feed_data.dart';
import '../feed/image_viewer.dart';
import '../feed/live_photo_indicator.dart';
import '../feed/post_card.dart';
import '../feed/post_embed_cards.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../messages/chat_links.dart' show isWeiboShortenerUri;
import '../session/content_web_page.dart';
import '../supertopics/supertopic_link.dart';
import '../widgets/auto_pagination.dart';
import 'profile_sections.dart';
import 'profile_section_controller.dart';
import 'profile_cache.dart';
import '../reading/reading_history.dart';
import '../reading/reading_position.dart';
import '../ui/app_ui.dart';

enum _AlbumPreviewAction { original, fullImage }

final _containerIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,300}$');

void _openAlbumPost(NavigatorState navigator, String id, ProfileJson getJson) {
  if (!navigator.mounted) return;
  unawaited(navigator.push<void>(MaterialPageRoute(
      builder: (_) => PostDetailPage(
          initial: WeiboPost(id: id, author: '', text: ''),
          api: PostDetailApi(getJson: getJson)))));
}

void _openAlbumImage(NavigatorState navigator, List<PostImage> images,
    int index, ProfileJson getJson) {
  unawaited(navigator.push<void>(MediaViewerRoute(
      builder: (_) => ImageViewer(
          images: images,
          initialIndex: index,
          onOpenPost: (id) => _openAlbumPost(navigator, id, getJson)))));
}

Future<void> _previewAlbumImage(BuildContext context, List<PostImage> images,
    int index, ProfileJson getJson) async {
  final navigator = Navigator.of(context);
  final image = images[index];
  final id = image.originPostId;
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));
  unawaited(AppHaptics.medium(context));
  final action = await showAppBottomSheet<_AlbumPreviewAction>(context,
      builder: (sheet) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(appInputRadius),
                child: SizedBox(
                  width: double.infinity,
                  height: (MediaQuery.sizeOf(sheet).height * .34)
                      .clamp(100.0, 320.0),
                  child: LivePhotoIndicator(
                    image: image,
                    showGif: true,
                    child: CachedImage(
                      image.viewerUrl,
                      width: double.infinity,
                      height: double.infinity,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) =>
                          const Icon(Icons.broken_image_outlined),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              AppSection(children: [
                if (id != null)
                  AppRow(
                    icon: Icons.article_outlined,
                    title: strings.profileViewOriginalPost,
                    onTap: () =>
                        Navigator.of(sheet).pop(_AlbumPreviewAction.original),
                  ),
                AppRow(
                  icon: Icons.fullscreen_rounded,
                  title: strings.profileAlbumViewFull,
                  onTap: () =>
                      Navigator.of(sheet).pop(_AlbumPreviewAction.fullImage),
                ),
                MediaSaveButton(
                  url: image.fullUrl,
                  livePhotoVideoUrl:
                      image.isLivePhoto ? mediaUrl(image.liveVideoUrl) : null,
                  rowLabel: strings.profileAlbumSaveImage,
                ),
              ]),
            ]),
          ));
  if (!context.mounted) return;
  switch (action) {
    case _AlbumPreviewAction.original:
      if (id != null) _openAlbumPost(navigator, id, getJson);
    case _AlbumPreviewAction.fullImage:
      _openAlbumImage(navigator, images, index, getJson);
    case null:
      break;
  }
}

typedef ProfileJson = Future<Map<String, dynamic>> Function(Uri);

Future<void> openProfileSectionLink(BuildContext context, String uid,
    ProfileSectionLink link, ProfileJson getJson) async {
  try {
    final uri = Uri.parse(link.url);
    final topic = superTopicContainerId(link.url);
    final open = SuperTopicLinkScope.maybeOf(context);
    if (topic != null && open != null) {
      open(topic);
      return;
    }
    final container = uri.queryParameters['containerid'];
    if (['m.weibo.cn', 'weibo.com', 'www.weibo.com'].contains(uri.host) &&
        ['http', 'https'].contains(uri.scheme) &&
        uri.userInfo.isEmpty &&
        (!uri.hasPort || uri.port == (uri.scheme == 'https' ? 443 : 80)) &&
        container != null &&
        _containerIdPattern.hasMatch(container)) {
      await Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => ProfileSectionPageView(
              uid: uid,
              section: ProfileSection(
                  id: 'container:$container',
                  label: link.title.isEmpty
                      ? (AppLocalizations.of(context) ??
                              lookupAppLocalizations(
                                  Localizations.localeOf(context)))
                          .profileSectionMore
                      : link.title,
                  container: container,
                  desktopName: uri.path == '/ajax/profile/getAlbumDetail'
                      ? 'albumDetail'
                      : null),
              getJson: getJson)));
    } else if (['https', 'http'].contains(uri.scheme) && uri.userInfo.isEmpty) {
      if (isWeiboContentUri(uri) || isWeiboShortenerUri(uri)) {
        final embed = context.getInheritedWidgetOfExactType<PostEmbedScope>();
        if (embed != null) {
          embed.onOpenWeb(context, uri);
          return;
        }
      }
      final opened = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
      if (!opened)
        throw const FeedException(Copy.noUsableContentReturnedTryAgainLater);
    }
  } catch (_) {
    if (context.mounted)
      showAppToast(
          context, ui(context, Copy.noUsableContentReturnedTryAgainLater),
          tone: AppToastTone.error);
  }
}

List<Widget> profileSectionSlivers(BuildContext context,
    {required String uid,
    required ProfileSectionController state,
    required ProfileJson getJson,
    required ProfileSection section,
    ReadingViewport? reading,
    String keyPrefix = ''}) {
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));
  return [
    if (state.data.links.isNotEmpty)
      SliverToBoxAdapter(
          key: const ValueKey('profile-subalbum-menu'),
          child: SizedBox(
              height: 52,
              child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  itemCount: state.data.links.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final link = state.data.links[index];
                    final scheme = Theme.of(context).colorScheme;
                    final pill = AppPressable(
                        borderRadius: BorderRadius.circular(appCapsuleRadius),
                        onPressed: () =>
                            openProfileSectionLink(context, uid, link, getJson),
                        child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                            decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest,
                                borderRadius:
                                    BorderRadius.circular(appCapsuleRadius)),
                            child: SafeEmojiText(
                                link.title.isEmpty
                                    ? strings.profileSectionMore
                                    : link.title,
                                maxLines: 1,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelLarge
                                    ?.copyWith(color: scheme.onSurface))));
                    return pill;
                  }))),
    SliverList.builder(
        key: ValueKey('profile-section-posts-$keyPrefix'),
        itemCount: state.data.posts.length,
        itemBuilder: (context, index) {
          final post = state.data.posts[index];
          void open(WeiboPost p) =>
              Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => PostDetailPage(
                      initial: p, api: PostDetailApi(getJson: getJson))));
          final card = PostCard(
              key: ValueKey(post.id),
              post: post,
              getJson: getJson,
              onOpen: () => open(post),
              onOpenRetweet: open);
          return post.id.isNotEmpty
              ? (reading?.item('post:${post.id}', card) ?? card)
              : card;
        }),
    if (state.data.images.isNotEmpty)
      SliverPadding(
          padding: const EdgeInsets.all(12),
          sliver: SliverGrid.builder(
              key: ValueKey('profile-section-grid-$keyPrefix'),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 180,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6),
              itemCount: state.data.images.length,
              itemBuilder: (context, index) {
                final images = state.data.images;
                final image = images[index];
                final tile = AppPressable(
                    borderRadius: BorderRadius.circular(appMediaThumbRadius),
                    onPressed: () => _openAlbumImage(
                        Navigator.of(context), images, index, getJson),
                    onLongPress: () =>
                        _previewAlbumImage(context, images, index, getJson),
                    child: ClipRRect(
                        borderRadius:
                            BorderRadius.circular(appMediaThumbRadius),
                        child: LivePhotoIndicator(
                            image: image,
                            showGif: true,
                            child: CachedImage(image.thumbnailUrl,
                                fit: BoxFit.cover,
                                cacheWidth: 360,
                                errorBuilder: (_, __, ___) =>
                                    const Icon(Icons.broken_image_outlined)))));
                return image.fullUrl.isNotEmpty
                    ? (reading?.item('image:${image.fullUrl}', tile) ?? tile)
                    : tile;
              })),
    SliverToBoxAdapter(
        child: PaginationFooter(
            loading: state.loading,
            hasMore: state.hasMore,
            error: state.error,
            diagnosticTag: state.errorDiagnosticTag,
            onLoadMore: state.more,
            onRetry: state.retry,
            showEnd: state.attempted,
            endLabel: state.data.posts.isEmpty &&
                    state.data.images.isEmpty &&
                    state.data.links.isEmpty
                ? Copy.noPostsAvailable
                : Copy.youReAllCaughtUp)),
    SliverToBoxAdapter(
        child: Center(
            child: TextButton.icon(
                icon: const Icon(Icons.open_in_new),
                label: Text(strings.profileSectionOpenWeb),
                onPressed: () => openProfileSectionLink(
                    context,
                    uid,
                    ProfileSectionLink(
                        title: section.label,
                        url: profileSectionWebUri(uid, section).toString()),
                    getJson)))),
  ];
}

class ProfileSectionPageView extends StatefulWidget {
  const ProfileSectionPageView(
      {super.key,
      required this.uid,
      required this.section,
      required this.getJson});
  final String uid;
  final ProfileSection section;
  final ProfileJson getJson;
  @override
  State<ProfileSectionPageView> createState() => _ProfileSectionPageViewState();
}

class _ProfileSectionPageViewState extends State<ProfileSectionPageView> {
  ProfileCache? _cache;
  String get _cacheKey =>
      '${widget.section.id}|${widget.section.container}|${widget.section.desktopName}';
  late final _state = ProfileSectionController(
      restore: () async => _cache?.loadSection(_cacheKey),
      save: (page) async => _cache?.saveSection(_cacheKey, page),
      load: (cursor) => ProfileSectionsApi(getJson: widget.getJson)
          .fetch(widget.uid, widget.section, cursor: cursor));
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_state.refresh());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = ReadingScope.of(context),
        owner = ReadingScope.of(context)?.owner.value;
    if (store != null && owner != null)
      _cache ??= ProfileCache(store, owner, widget.uid);
  }

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _cache == null
      ? _body(context)
      : ValueListenableBuilder(
          valueListenable: _cache!.store.owner,
          builder: (_, owner, __) => owner == _cache!.owner
              ? _body(context)
              : Scaffold(appBar: AppPageBar()));

  Widget _body(BuildContext context) => Scaffold(
      appBar:
          AppPageBar(title: Text(profileSectionLabel(context, widget.section))),
      body: AnimatedBuilder(
          animation: _state,
          builder: (context, _) => AppRefreshIndicator(
              onRefresh: _state.refresh,
              child: AutoPagination(
                  enabled:
                      !_state.loading && _state.hasMore && _state.error == null,
                  progress: (
                    _state.pages,
                    _state.data.next?.parameters.toString()
                  ),
                  onLoadMore: _state.more,
                  child: CustomScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        ...profileSectionSlivers(context,
                            uid: widget.uid,
                            state: _state,
                            getJson: widget.getJson,
                            section: widget.section),
                        SliverToBoxAdapter(
                            child: SizedBox(
                                height:
                                    24 + MediaQuery.paddingOf(context).bottom)),
                      ])))));
}

String profileSectionLabel(BuildContext context, ProfileSection section) {
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));
  return section.desktopName == 'videoLikes'
      ? strings.profileLikedVideos
      : section.label;
}
