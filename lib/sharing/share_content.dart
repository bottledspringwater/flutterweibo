import 'package:flutter/widgets.dart';
import '../feed/feed_data.dart';
import '../messages/chat_links.dart' show weiboNativeChatPostUrl;

class ShareContent {
  const ShareContent._(this.author, this.excerpt, this.link,
      {this.post, this.chatLink});
  final String author, excerpt, link;
  final WeiboPost? post;
  final String? chatLink;

  String get chatText {
    final direct = chatLink?.trim();
    if (direct != null && direct.isNotEmpty) return direct;
    final fallback = link.trim();
    return fallback.isNotEmpty ? fallback : text;
  }

  String get text => [
        if (author.isNotEmpty) '@$author',
        if (excerpt.isNotEmpty) excerpt,
        link
      ].join('\n\n');
  static bool validId(String id) => RegExp(r'^[1-9]\d{0,24}$').hasMatch(id);
  static String _clean(String text) =>
      text.replaceAll(RegExp(r'\s+'), ' ').trim();
  static String _author(String value) =>
      _clean(value).replaceFirst(RegExp(r'^@+'), '');
  factory ShareContent.post(WeiboPost post) {
    if (!validId(post.id)) throw const FormatException('Invalid post ID');
    final body = _clean(post.text), chars = body.characters;
    final excerpt = chars.length > 100 ? '${chars.take(100)}…' : body;
    final link = 'https://m.weibo.cn/detail/${post.id}';
    return ShareContent._(_author(post.author), excerpt, link,
        post: post,
        chatLink: weiboNativeChatPostUrl(
                postId: post.id, authorUid: post.authorUid) ??
            link);
  }
  factory ShareContent.profile(String uid, String name) {
    if (!validId(uid)) throw const FormatException('Invalid user ID');
    return ShareContent._(_author(name), '', 'https://m.weibo.cn/u/$uid');
  }
}
