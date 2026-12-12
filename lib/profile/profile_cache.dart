import '../reading/reading_store.dart';
import '../feed/feed_data.dart';
import '../feed/post_snapshot.dart';
import 'profile_api.dart';
import '../identity/user_identity.dart';
import 'profile_sections.dart';

class ProfileCache {
  ProfileCache(this.store, this.owner, this.uid, {int? generation})
      : _generation = generation ?? store.generation;
  final ReadingStore store;
  final String owner, uid;
  final int _generation;
  bool get isCurrent => store.isCurrent(owner, _generation);
  String get _prefix => 'profile:$uid:';
  Map<String, dynamic> _section(ProfileSection s) => {
        'id': s.id,
        'label': s.label,
        'container': s.container,
        if (s.fallbackContainer != null)
          'fallbackContainer': s.fallbackContainer,
        'desktop': s.desktopName,
        'filters': s.filters.map(_section).toList()
      };
  ProfileSection _decodeSection(Map<String, dynamic> s) => ProfileSection(
      id: s['id'] as String,
      label: s['label'] as String,
      container: s['container'] as String?,
      fallbackContainer: s['fallbackContainer'] as String?,
      desktopName: s['desktop'] as String?,
      filters: (s['filters'] as List? ?? [])
          .map(asMap)
          .map(_decodeSection)
          .toList());
  Future<void> saveProfile(UserProfile p) => store.saveSharedSnapshot(
      owner,
      '${_prefix}info',
      {
        'uid': p.uid,
        'name': p.name,
        'description': p.description,
        'container': p.containerId,
        'avatar': p.avatar,
        'covers': p.covers,
        'followers': p.followers,
        'followersDisplay': p.followersDisplay,
        'following': p.following,
        'postsCount': p.postsCount,
        'verified': p.verifiedReason,
        'ipLocation': p.ipLocation,
        'identity': p.identity.toSnapshot(),
        'sections': p.sections.map(_section).toList(),
        'fetchedAt': DateTime.now().millisecondsSinceEpoch,
      },
      expectedGeneration: _generation);
  Future<UserProfile?> loadProfile() async {
    try {
      if (!isCurrent) return null;
      final p = await store.loadSharedSnapshot(owner, '${_prefix}info');
      if (!isCurrent || p['uid'] != uid) return null;
      return UserProfile(
          uid: uid,
          name: p['name'] as String,
          description: p['description'] as String,
          containerId: p['container'] as String?,
          avatar: p['avatar'] as String?,
          covers: List<String>.from(p['covers'] as List),
          followers: p['followers'] as int?,
          followersDisplay: p['followersDisplay'] as String?,
          following: p['following'] as int?,
          postsCount: p['postsCount'] as int?,
          verifiedReason: p['verified'] as String?,
          ipLocation: p['ipLocation'] as String? ?? '',
          identity: UserIdentity.fromSnapshot(p['identity']),
          sections:
              (p['sections'] as List).map(asMap).map(_decodeSection).toList());
    } catch (_) {
      return null;
    }
  }

  Future<void> saveFeed(String scope, FeedPage page) => saveSection(
      scope, ProfileSectionPage(posts: page.posts, next: page.next));
  Future<FeedPage?> loadFeed(String scope) async {
    final page = await loadSection(scope);
    return page == null ? null : FeedPage(posts: page.posts, next: page.next);
  }

  static Map<String, dynamic> encodePage(ProfileSectionPage page) => {
        'posts': page.posts.map(postToSnapshot).toList(),
        'next': page.next?.parameters,
        'images': [
          for (final i in page.images)
            {
              'thumbnail': i.thumbnailUrl,
              'mid': i.originPostId,
              'full': i.fullUrl,
              'viewer': i.viewerUrl,
              'live': i.liveVideoUrl,
              'type': i.mediaType,
              'width': i.width,
              'height': i.height,
              if (i.picId != null) 'picId': i.picId,
            }
        ],
        'links': [
          for (final l in page.links)
            {'title': l.title, 'url': l.url, 'image': l.image}
        ],
      };

  static ProfileSectionPage? decodePage(Map<String, dynamic> p) {
    if (!p.containsKey('posts')) return null;
    return ProfileSectionPage(
      posts: ReadingStore.decodePosts(p['posts']),
      next: p['next'] is Map
          ? FeedCursor(Map<String, String>.from(p['next'] as Map))
          : null,
      images: [
        for (final i in (p['images'] as List? ?? []).map(asMap))
          PostImage(
              thumbnailUrl: i['thumbnail'] as String,
              originPostId: i['mid'] as String?,
              fullUrl: i['full'] as String,
              viewerUrl: i['viewer'] as String?,
              liveVideoUrl: mediaUrl(i['live']),
              mediaType: normalizePostMediaType(i['type']),
              width: i['width'] as int?,
              height: i['height'] as int?,
              picId: i['picId'] as String?)
      ],
      links: [
        for (final l in (p['links'] as List? ?? []).map(asMap))
          ProfileSectionLink(
              title: l['title'] as String,
              url: l['url'] as String,
              image: l['image'] as String?)
      ],
    );
  }

  Future<void> saveSection(String scope, ProfileSectionPage page) =>
      store.saveSharedSnapshot(owner, '${_prefix}list:$scope', encodePage(page),
          expectedGeneration: _generation);

  Future<ProfileSectionPage?> loadSection(String scope) async {
    try {
      if (!isCurrent) return null;
      final saved =
          await store.loadSharedSnapshot(owner, '${_prefix}list:$scope');
      return isCurrent ? decodePage(saved) : null;
    } catch (_) {
      return null;
    }
  }
}
