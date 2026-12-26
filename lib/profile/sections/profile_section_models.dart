import '../../feed/feed_data.dart';

/// A destination discovered from the current user's server response.
class ProfileSection {
  const ProfileSection({
    required this.id,
    required this.label,
    this.container,
    this.fallbackContainer,
    this.desktopName,
    this.filters = const [],
  });

  final String id, label;
  final String? container, fallbackContainer, desktopName;
  final List<ProfileSection> filters;

  bool get isPosts => desktopName == 'feed' || id == 'weibo' || id == 'feed';
  bool get isSupported =>
      (container?.isNotEmpty ?? false) ||
      (fallbackContainer?.isNotEmpty ?? false) ||
      const {
        'feed',
        'home',
        'select',
        'album',
        'article',
        'audio',
        'superTopic',
        'video',
        'miniVideo',
        'newVideo',
        'videoLikes',
        'videoCollection',
        'albumDetail'
      }.contains(desktopName ?? id);
}

/// Synthetic native sub-sections are not top-level website tab names.
Uri profileSectionWebUri(String uid, ProfileSection section) {
  final parent = switch (section.desktopName) {
    'videoLikes' || 'videoCollection' => 'newVideo',
    'albumDetail' => 'album',
    final String name => name,
    null => 'feed',
  };
  return Uri.https('weibo.com', '/u/$uid', {'tabtype': parent});
}

class ProfileSectionLink {
  const ProfileSectionLink(
      {required this.title, required this.url, this.image});
  final String title, url;
  final String? image;
}

class ProfileSectionPage {
  const ProfileSectionPage({
    this.posts = const [],
    this.images = const [],
    this.links = const [],
    this.next,
  });
  final List<WeiboPost> posts;
  final List<PostImage> images;
  final List<ProfileSectionLink> links;
  final FeedCursor? next;
}
