import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';

void main() {
  test('mobile pic info supplies the explicit media type alongside its video',
      () {
    final post = WeiboPost.fromJson({
      'idstr': '1',
      'pics': [
        {'pid': 'a', 'url': 'https://img.test/a.jpg'}
      ],
      'pic_infos': {
        'a': {'type': 'livephoto', 'video': 'https://img.test/a.mp4'}
      }
    });
    expect(post.images.single.isLivePhoto, true);
    final cached = postFromSnapshot(postToSnapshot(post));
    expect(cached.images.single.isLivePhoto, true);
  });
  test('video-backed gifs and unclassified old snapshots are not Live Photos',
      () {
    for (final type in ['gif', 'gifvideos', 'dynamic', null]) {
      final post = WeiboPost.fromJson({
        'idstr': '1',
        'pics': [
          {
            'type': type,
            'url': 'https://img.test/a.jpg',
            'videoSrc': 'https://img.test/a.mp4'
          }
        ]
      });
      expect(post.images.single.isLivePhoto, false, reason: '$type');
    }
    final post = const WeiboPost(id: '1', author: 'a', text: '', images: [
      PostImage(
          thumbnailUrl: 'https://img.test/a.jpg',
          fullUrl: 'https://img.test/a.jpg',
          liveVideoUrl: 'https://img.test/a.mp4',
          mediaType: 'livephoto')
    ]);
    final snapshot = postToSnapshot(post);
    ((snapshot['images'] as List).single as Map).remove('mediaType');
    expect(postFromSnapshot(snapshot).images.single.isLivePhoto, false);
  });
  test('GIF image URLs cannot be promoted to a paired live photo', () {
    const image = PostImage(
        thumbnailUrl: 'https://img.test/a.gif',
        fullUrl: 'https://img.test/a.gif',
        liveVideoUrl: 'https://img.test/a.mp4',
        mediaType: 'livephoto');
    expect(image.isLivePhoto, false);
  });
}
