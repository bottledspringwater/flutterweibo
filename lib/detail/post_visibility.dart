import '../feed/feed_data.dart';
import '../feed/post_snapshot.dart';
import '../l10n/app_localizations.dart';
import 'original_post_draft.dart';

String postVisibilityLabel(AppLocalizations strings, PostVisibility value) =>
    switch (value) {
      PostVisibility.everyone => strings.composerVisibilityPublic,
      PostVisibility.followers => strings.composerVisibilityFollowers,
      PostVisibility.friends => strings.composerVisibilityFriends,
      PostVisibility.onlyMe => strings.composerVisibilityPrivate,
    };

/// The modify endpoint uses 2 for friends; read/publish use 6.
String visibilityChangeCode(PostVisibility value) =>
    value == PostVisibility.friends ? '2' : '${value.code}';

class PostVisibilityPolicy {
  const PostVisibilityPolicy(this.current, this.targets);
  final PostVisibility? current;
  final List<PostVisibility> targets;
  factory PostVisibilityPolicy.fromJson(Map<String, dynamic> post) {
    final code = integer(asMap(post['visible'])['type']);
    final current =
        PostVisibility.values.where((v) => v.code == code).firstOrNull;
    final suffix = post['screen_name_suffix_new'];
    final fastRepost = suffix is List &&
        suffix.length == 4 &&
        (post['ori_mid'] != null &&
                '${post['ori_mid']}'.isNotEmpty &&
                '${post['ori_mid']}' != '0' ||
            integer(post['mblogtype']) == 512);
    if (current == null ||
        WeiboPost.fromJson(post).pinned == true ||
        weiboFlag(post['in_audit']) == true ||
        weiboFlag(post['is_paid']) == true ||
        fastRepost ||
        weiboFlag(post['showFastRepost'] ?? post['fast_repost']) == true) {
      return PostVisibilityPolicy(current, const []);
    }
    if (weiboFlag(post['after_audit']) == true && code != 0) {
      return PostVisibilityPolicy(current,
          code == 6 || code == 10 ? const [PostVisibility.onlyMe] : const []);
    }
    return PostVisibilityPolicy(
        current,
        List.unmodifiable(
            PostVisibility.values.where((value) => value != current)));
  }
}

/// A visibility-only update must not replace expanded text/media with a shorter
/// desktop response or retain an old restricted label when made public.
WeiboPost applyVerifiedVisibility(WeiboPost original, WeiboPost verified) =>
    postFromSnapshot({
      ...postToSnapshot(original),
      'visibilityType': verified.visibilityType,
      'visibilityLabel': verified.visibilityLabel,
      'visibilityObservedAt': verified.visibilityObservedAt,
      'canRepost': verified.canRepost,
    });
