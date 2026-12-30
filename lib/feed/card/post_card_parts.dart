import 'package:material_ui/material_ui.dart';

import '../../detail/post_detail_api.dart';
import '../../emoji/safe_emoji_text.dart';
import '../../identity/user_name.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../profile/profile_navigation.dart';
import '../feed_data.dart';
import '../post_snapshot.dart';
import '../post_videos.dart';
import 'post_media_grid.dart';

/// Own vs quoted attachments of a post card after de-duplicating media,
/// articles, polls and live cards the repost wrapper copied from the original.
typedef PostCardContent = ({
  List<PostMedia> ownMedia,
  List<PostMedia> quotedMedia,
  PostArticle? ownArticle,
  PostArticle? quotedArticle,
  PostPoll? ownPoll,
  PostPoll? quotedPoll,
  PostLive? ownLive,
  PostLive? quotedLive,
});

PostCardContent splitPostCardContent(WeiboPost post) {
  final quotedMedia = [...?post.retweet?.mediaItems];
  final ownMedia = <PostMedia>[];
  for (final item in post.mediaItems) {
    if (!post.hasStructuredMedia && item is PostMediaVideo) {
      final match = quotedMedia.indexWhere((quoted) =>
          quoted is PostMediaVideo && item.video.matches(quoted.video));
      if (match >= 0) {
        final quoted = quotedMedia[match] as PostMediaVideo;
        quotedMedia[match] =
            PostMediaVideo(quoted.video.withFallback(item.video));
        continue;
      }
    }
    ownMedia.add(item);
  }
  var ownArticle = post.article;
  var quotedArticle = post.retweet?.article;
  if (ownArticle != null &&
      quotedArticle != null &&
      ownArticle.matches(quotedArticle)) {
    quotedArticle = quotedArticle.withFallback(ownArticle);
    ownArticle = null;
  }
  var ownPoll = post.poll;
  var quotedPoll = post.retweet?.poll;
  if (ownPoll != null && quotedPoll != null && ownPoll.matches(quotedPoll)) {
    quotedPoll = quotedPoll.withFallback(ownPoll);
    ownPoll = null;
  }
  var ownLive = post.live;
  var quotedLive = post.retweet?.live;
  if (ownLive != null && quotedLive != null && ownLive.matches(quotedLive)) {
    quotedLive = quotedLive.withFallback(ownLive);
    ownLive = null;
  }
  return (
    ownMedia: ownMedia,
    quotedMedia: quotedMedia,
    ownArticle: ownArticle,
    quotedArticle: quotedArticle,
    ownPoll: ownPoll,
    quotedPoll: quotedPoll,
    ownLive: ownLive,
    quotedLive: quotedLive,
  );
}

String? postVisibilityScope(
    AppLocalizations strings, WeiboPost post, WeiboPost? fallback) {
  final visibility = post.visibilityType ?? fallback?.visibilityType;
  return switch (visibility) {
    0 => null,
    1 => strings.postVisibilityOnlyMe,
    6 => strings.postVisibilityFriendsOnly,
    9 => strings.postVisibilityPaidMembersOnly,
    10 => strings.postVisibilityFollowersOnly,
    _ => post.visibilityLabel ??
        (post.visibilityType == null ? fallback?.visibilityLabel : null),
  };
}

Widget postCardLabel(BuildContext context, IconData icon, String label) {
  final theme = Theme.of(context);
  final color = theme.colorScheme.onSurfaceVariant;
  return Row(mainAxisSize: MainAxisSize.min, children: [
    Icon(icon, size: 15, color: color),
    const SizedBox(width: 5),
    Text(label,
        style: theme.textTheme.labelSmall
            ?.copyWith(fontSize: 12, height: 1.25, color: color)),
  ]);
}

Widget postRetweetHeader(
  BuildContext context,
  WeiboPost retweet, {
  required bool edited,
  required VoidCallback? onAuthorTap,
}) {
  final theme = Theme.of(context);
  final author = GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onAuthorTap,
    child: UserName(
      name: '@${retweet.author}',
      identity: retweet.identity,
      style: TextStyle(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
          fontSize: 13),
    ),
  );
  if (!edited) return author;
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('zh'));
  return Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    runSpacing: 2,
    children: [
      author,
      SafeEmojiText(
        [
          if (retweet.rawTime.isNotEmpty)
            ui(context,
                formatWeiboTime(retweet.rawTime, parsed: retweet.createdAt)),
          strings.postEdited,
        ].join(' · '),
        style:
            TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
      ),
    ],
  );
}

Widget postMetadataLine(
  BuildContext context, {
  required String metadata,
  required TextStyle? style,
  required bool showEditedBadge,
  required VoidCallback onOpenEditHistory,
}) {
  final theme = Theme.of(context);
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('zh'));
  return Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 6,
    runSpacing: 2,
    children: [
      if (metadata.isNotEmpty)
        SafeEmojiText(
          metadata,
          style: style,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      if (showEditedBadge)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onOpenEditHistory,
          child: Text(
            strings.postEdited,
            key: const ValueKey('detail-post-edited-badge'),
            style: (style ?? const TextStyle(fontSize: 11)).copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
    ],
  );
}

Future<WeiboPost?> fetchHydratedPostMedia(WeiboPost target,
    Future<Map<String, dynamic>> Function(Uri) getJson) async {
  final api = PostDetailApi(getJson: getJson, canReadDesktopMedia: () => true);
  final detail = await api.fetchPost(target.id, initial: target);
  return detail.post;
}

WeiboPost applyHydratedMedia(WeiboPost post, Map<String, WeiboPost> cache) {
  if (cache.isEmpty) return post;
  if (post.hasTruncatedMedia && cache.containsKey(post.id)) {
    post = reconcilePostMedia(post, cache[post.id]);
  }
  final quote = post.retweet;
  if (quote == null ||
      !quote.hasTruncatedMedia ||
      !cache.containsKey(quote.id)) {
    return post;
  }
  return postFromSnapshot({
    ...postToSnapshot(post),
    'retweet': postToSnapshot(reconcilePostMedia(quote, cache[quote.id])),
  }, createdAt: post.createdAt);
}

Widget postCardMedia(
  WeiboPost value,
  List<PostMedia> media, {
  required double top,
  required int totalCount,
  required Future<List<PostMedia>?> Function()? loadFullMedia,
  required bool detailLayout,
  required bool timelineImages,
  required Future<Map<String, dynamic>> Function(Uri)? getJson,
}) {
  if (media case [PostMediaVideo(:final video)]) {
    return PostVideos(
        top: top, videos: [video], postId: value.id, getJson: getJson);
  }
  return Padding(
    padding: EdgeInsets.only(top: top),
    child: media.any((item) => item is PostMediaVideo)
        ? PostMediaGrid(
            media: media,
            totalCount: totalCount,
            loadFullMedia: loadFullMedia,
            detailLayout: detailLayout,
            timelineImages: timelineImages,
            refresh: getJson == null
                ? null
                : (video) => refreshPostVideo(getJson, value.id, video),
          )
        : PostImages(
            images: [
              for (final PostMediaImage(:image)
                  in media.whereType<PostMediaImage>())
                image
            ],
            totalCount: totalCount,
            loadFullMedia: loadFullMedia,
            detailLayout: detailLayout,
            timelineImages: timelineImages,
          ),
  );
}

Widget postAvatarFallback(BuildContext context, WeiboPost post) =>
    SafeEmojiText(
        post.author.isEmpty
            ? ui(context, Copy.w)
            : post.author.characters.first,
        style:
            TextStyle(color: Theme.of(context).colorScheme.onPrimaryContainer));

class ProfileLikedPostsTapScope extends InheritedWidget {
  const ProfileLikedPostsTapScope(
      {super.key, required this.onTap, required super.child});
  final VoidCallback onTap;

  static VoidCallback? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ProfileLikedPostsTapScope>()
      ?.onTap;

  @override
  bool updateShouldNotify(ProfileLikedPostsTapScope oldWidget) =>
      onTap != oldWidget.onTap;
}

Widget? buildPostCardTopBadges(
  BuildContext context, {
  required WeiboPost post,
  required WeiboPost? fallback,
  required bool pinned,
  required String? scope,
  required AppLocalizations strings,
  required String? ownerUid,
  required Future<Map<String, dynamic>> Function(Uri)? getJson,
}) {
  var feedContext = post.feedContext ?? fallback?.feedContext;
  final isProfileLikedCard =
      ProfileLikedPostsTapScope.maybeOf(context) != null &&
          (feedContext?.label?.contains('赞') ?? false);
  if (scope != null ||
      (ownerUid != null && post.authorUid == ownerUid && !isProfileLikedCard) ||
      (pinned && feedContext?.label == strings.postPinned)) {
    feedContext = null;
  }
  if (!pinned && scope == null && feedContext == null) return null;
  return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(spacing: 12, runSpacing: 4, children: [
        if (pinned)
          postCardLabel(context, Icons.push_pin_outlined, strings.postPinned),
        if (scope != null) postCardLabel(context, Icons.lock_outline, scope),
        if (feedContext != null)
          _contextBadge(context, post.id, feedContext, strings, getJson),
      ]));
}

Widget _contextBadge(
    BuildContext context,
    String id,
    PostFeedContext info,
    AppLocalizations strings,
    Future<Map<String, dynamic>> Function(Uri)? getJson) {
  final label = info.label ??
      switch (info.kind) {
        PostFeedContextKind.unfollowedInFollowing =>
          strings.postUnfollowedRecommendedTip,
        PostFeedContextKind.socialContext ||
        PostFeedContextKind.recommended =>
          strings.postRecommendedTip,
      };
  final theme = Theme.of(context);
  final color = theme.colorScheme.onSurfaceVariant;
  final social =
      info.kind == PostFeedContextKind.socialContext || info.targetUid != null;
  final badge = Row(
      key: ValueKey('post-feed-context-$id'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
            (info.label ?? '').contains('赞')
                ? Icons.favorite_border_rounded
                : social
                    ? Icons.people_outline_rounded
                    : Icons.auto_awesome_outlined,
            size: 15,
            color: color),
        const SizedBox(width: 5),
        Flexible(
            child: SafeEmojiText(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall
                    ?.copyWith(fontSize: 12, height: 1.25, color: color))),
      ]);
  if (info.targetUid == null) {
    final openLiked = (info.label ?? '').contains('赞过')
        ? ProfileLikedPostsTapScope.maybeOf(context)
        : null;
    if (openLiked == null) return badge;
    return GestureDetector(
        behavior: HitTestBehavior.opaque,
        key: ValueKey('post-context-likes-$id'),
        onTap: openLiked,
        child: badge);
  }
  return GestureDetector(
      behavior: HitTestBehavior.opaque,
      key: ValueKey('post-context-link-$id'),
      onTap: profileTap(context,
          uid: info.targetUid,
          name: info.targetName ?? '',
          avatar: null,
          getJson: getJson),
      child: badge);
}
