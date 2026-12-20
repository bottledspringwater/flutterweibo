import 'package:material_ui/material_ui.dart';

import '../detail/post_detail_api.dart';
import '../l10n/ui_text.dart';
import '../reading/cached_image.dart';
import 'feed_data.dart';
import 'floating_video_overlay.dart';
import 'media_viewer_surface.dart';
import '../ui/app_theme_data.dart' show appCapsuleRadius, appInputRadius;
import 'video_viewer.dart';

PostVideo? _matchVideo(WeiboPost post, PostVideo target, bool standalone) {
  return post.videos.where(target.matches).firstOrNull ??
      post.retweet?.videos.where(target.matches).firstOrNull ??
      (standalone && post.videos.length == 1
          ? post.videos.single
          : standalone && (post.retweet?.videos.length ?? 0) == 1
              ? post.retweet!.videos.single
              : null);
}

Future<PostVideo?> refreshPostVideo(
  Future<Map<String, dynamic>> Function(Uri) getJson,
  String postId,
  PostVideo video, {
  bool standalone = false,
}) async {
  PostVideo? mobileMatch;
  try {
    final detail = await PostDetailApi(getJson: getJson)
        .fetchPost(postId, skipDesktop: true);
    mobileMatch = _matchVideo(detail.post, video, standalone);
  } catch (error) {
    if (stopsFetch(error)) rethrow;
    mobileMatch = null;
  }

  final mobileCandidates =
      mobileMatch?.effectiveStreamCandidates ?? const <String>[];
  final needsDesktopFallback = mobileMatch == null ||
      mobileCandidates.isEmpty ||
      (mobileCandidates.length == 1 &&
          mobileCandidates.single == video.streamUrl &&
          isVideoStreamUrlExpired(mobileCandidates.single));
  if (!needsDesktopFallback) {
    return mobileMatch;
  }

  PostVideo? desktopMatch;
  try {
    final response = await getJson(
      Uri.https('weibo.com', '/ajax/statuses/show', {'id': postId}),
    );
    final row = response.containsKey('id') || response.containsKey('idstr')
        ? response
        : asMap(response['data']);
    if ('${row['idstr'] ?? row['id'] ?? ''}' == postId) {
      desktopMatch = _matchVideo(WeiboPost.fromJson(row), video, standalone);
    }
  } catch (error) {
    if (stopsFetch(error)) rethrow;
    desktopMatch = null;
  }

  if (mobileMatch != null && desktopMatch != null) {
    final mobileUsable = mobileCandidates.isNotEmpty &&
        !isVideoStreamUrlExpired(mobileCandidates.first);
    return mobileUsable
        ? mobileMatch.withFallback(desktopMatch)
        : desktopMatch.withFallback(mobileMatch);
  }
  return desktopMatch ?? mobileMatch;
}

class PostVideos extends StatelessWidget {
  const PostVideos(
      {super.key,
      required this.videos,
      this.postId,
      this.getJson,
      this.top = 12});
  final double top;
  final List<PostVideo> videos;
  final String? postId;
  final Future<Map<String, dynamic>> Function(Uri)? getJson;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: top),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final video in videos)
              ClipRRect(
                borderRadius: BorderRadius.circular(appInputRadius),
                child: Material(
                  child: Tooltip(
                    message: ui(context, Copy.playVideo),
                    child: InkWell(
                      onTap: () {
                        FloatingVideoManager.instance.close();
                        Navigator.of(context).push(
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
                        );
                      },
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
                  borderRadius:
                      BorderRadius.all(Radius.circular(appCapsuleRadius)),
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
