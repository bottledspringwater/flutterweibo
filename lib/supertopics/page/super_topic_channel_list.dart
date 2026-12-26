import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../detail/post_detail_api.dart';
import '../../feed/feed_data.dart';
import '../../feed/image_viewer.dart';
import '../../feed/media_viewer_surface.dart';
import '../../feed/post_card.dart';
import '../../l10n/ui_text.dart';
import '../../reading/cached_image.dart';
import '../../ui/app_ui.dart';
import '../../widgets/auto_pagination.dart';

import 'topic_shared.dart';

class SuperTopicChannelList extends StatelessWidget {
  const SuperTopicChannelList({
    super.key,
    required this.container,
    required this.state,
    required this.active,
    required this.uid,
    required this.detailApi,
    required this.load,
    required this.onOpenPost,
  });

  final String container;
  final TopicFeedState state;
  final bool active;
  final String? uid;
  final PostDetailApi? detailApi;
  final Future<void> Function({bool reset}) load;
  final void Function(WeiboPost post) onOpenPost;

  @override
  Widget build(BuildContext context) {
    final posts = state.posts.values.toList();
    final images = state.images.values.toList();
    return Column(children: [
      if (state.offline) const OfflineBanner(),
      Expanded(
          child: AppRefreshIndicator(
        onRefresh: () => load(reset: true),
        child: AutoPagination(
          enabled: active &&
              !state.loading &&
              state.error == null &&
              state.next != null,
          progress: (container, posts.length, images.length, state.next),
          onLoadMore: load,
          child: ListView.builder(
            key: PageStorageKey('supertopic:${uid}:$container'),
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: posts.length + 1 + (images.isEmpty ? 0 : 1),
            itemBuilder: (context, index) {
              if (images.isNotEmpty && index == 0) {
                return GridView.builder(
                  primary: false,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(8),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      crossAxisSpacing: 4,
                      mainAxisSpacing: 4),
                  itemCount: images.length,
                  itemBuilder: (context, imageIndex) => InkWell(
                    key: ValueKey(
                        'supertopic-image-${images[imageIndex].fullUrl}'),
                    onTap: () => Navigator.of(context).push(
                        MediaViewerRoute<void>(
                            builder: (_) => ImageViewer(
                                images: images, initialIndex: imageIndex))),
                    child: CachedImage(images[imageIndex].thumbnailUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            const Icon(Icons.broken_image_outlined)),
                  ),
                );
              }
              final postIndex = index - (images.isEmpty ? 0 : 1);
              return postIndex == posts.length
                  ? PaginationFooter(
                      loading: state.loading,
                      hasMore: state.next != null,
                      error: state.error,
                      diagnosticTag: state.errorDiagnosticTag,
                      onLoadMore: load,
                      onRetry: () => load(reset: state.retryReset),
                      endLabel: posts.isEmpty && images.isEmpty
                          ? Copy.noPostsYet
                          : Copy.youReAllCaughtUp,
                    )
                  : PostCard(
                      key: ValueKey(posts[postIndex].id),
                      post: posts[postIndex],
                      timelineImages: true,
                      getJson: detailApi?.getJson,
                      onOpen: detailApi == null
                          ? null
                          : () => onOpenPost(posts[postIndex]),
                      onOpenRetweet:
                          detailApi == null ? null : onOpenPost,
                    );
            },
          ),
        ),
      )),
    ]);
  }
}
