import 'package:material_ui/material_ui.dart';

import '../detail/post_detail_api.dart';
import '../l10n/ui_text.dart';
import '../reading/cached_image.dart';
import 'feed_data.dart';
import 'media_viewer_surface.dart';
import 'video_viewer.dart';

Future<PostVideo?> refreshPostVideo(
  Future<Map<String, dynamic>> Function(Uri) getJson,
  String postId,
  PostVideo video, {
  bool standalone = false,
}) async {
  final refreshed =
      (await PostDetailApi(getJson: getJson).fetchPost(postId)).post.videos;
  return refreshed.where(video.matches).firstOrNull ??
      (standalone && refreshed.length == 1 ? refreshed.single : null);
}

class PostVideos extends StatelessWidget {
  const PostVideos(
      {super.key, required this.videos, this.postId, this.getJson});
  final List<PostVideo> videos;
  final String? postId;
  final Future<Map<String, dynamic>> Function(Uri)? getJson;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final video in videos)
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Material(
                  child: Tooltip(
                    message: ui(context, Copy.playVideo),
                    child: InkWell(
                      onTap: () => Navigator.of(context).push(
                        MediaViewerRoute<void>(
                          builder: (_) => VideoViewer(
                            video: video,
                            refresh: getJson == null || postId == null
                                ? null
                                : () => refreshPostVideo(
                                    getJson!, postId!, video,
                                    standalone: videos.length == 1),
                          ),
                        ),
                      ),
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: PostVideoCover(video: video),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}

class PostVideoCover extends StatelessWidget {
  const PostVideoCover({
    super.key,
    required this.video,
    this.cover,
    this.compact = false,
  });

  final PostVideo video;
  final Widget? cover;
  final bool compact;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: Stack(fit: StackFit.expand, children: [
          if (cover != null)
            cover!
          else if (video.coverUrl case final url?)
            CachedImage(url,
                fit: BoxFit.cover,
                cacheWidth: 900,
                errorBuilder: (_, __, ___) => const SizedBox()),
          Center(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: Colors.black54,
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: EdgeInsets.all(compact ? 5 : 8),
                child: Icon(Icons.play_arrow_rounded,
                    color: Colors.white, size: compact ? 23 : 36),
              ),
            ),
          ),
          if (video.duration case final duration?)
            Positioned(
              right: compact ? 5 : 8,
              bottom: compact ? 5 : 8,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.all(Radius.circular(20)),
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  child: Text(
                    videoTime(duration).padLeft(5, '0'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontFeatures: [FontFeature.tabularFigures()],
                      fontSize: 11,
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
}
