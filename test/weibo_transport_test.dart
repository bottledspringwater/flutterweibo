import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/search/hot_search_api.dart';
import 'package:flutterweibo/session/weibo_transport.dart';
import 'package:flutterweibo/session/weibo_site.dart';

void main() {
  test('official settings reads remain limited to desktop credentials', () {
    for (final path in [
      '/ajax/setting/getPrivacy',
      '/ajax/setting/getWatermark',
      '/ajax/setting/getFilteredWords',
      '/ajax/setting/getFilteredStatus',
      '/ajax/setting/getBasicInfo',
      '/ajax/setting/checkNickNameVaild',
    ]) {
      expect(
          isWeiboApiUri(Uri.https('weibo.com', path), site: WeiboSite.desktop),
          isTrue);
      expect(isWeiboApiUri(Uri.https('weibo.com', path)), isFalse);
      expect(
          isWeiboApiUri(Uri.https('m.weibo.cn', path), site: WeiboSite.desktop),
          isFalse);
    }
  });
  test('uncertain write responses tell user to verify before resending', () {
    for (final response in [(500, '{}'), (200, '<html>'), (200, '[]')]) {
      expect(
          () => decodeWeiboWriteJson(response.$1, response.$2),
          throwsA(isA<FeedException>()
              .having((e) => e.message, 'message', contains('避免重复发送'))));
    }
    expect(decodeWeiboWriteJson(200, '{"ok":0,"msg":"denied"}')['ok'], 0);
  });
  test('hot search boards are scoped to the desktop transport', () {
    for (final board in HotSearchBoard.values) {
      expect(
          isWeiboApiUri(Uri.https('weibo.com', board.path),
              site: WeiboSite.desktop),
          isTrue);
      expect(isWeiboApiUri(Uri.https('m.weibo.cn', board.path)), isFalse);
    }
  });

  test('desktop inbox paths cannot receive mobile cookies', () {
    for (final path in [
      '/ajax/statuses/config',
      '/ajax/message/cmt',
      '/ajax/message/attitudes',
      '/ajax/profile/info',
      '/ajax/statuses/searchProfile',
      '/ajax/statuses/mentions'
    ]) {
      final uri = Uri.https('weibo.com', path);
      expect(isWeiboApiUri(uri), false);
      expect(isWeiboApiUri(uri, site: WeiboSite.desktop), true);
      expect(isWeiboApiUri(Uri.https('m.weibo.cn', path)), false);
    }
    expect(
        isWeiboApiUri(Uri.https('weibo.com', '/ajax/comments/create'),
            site: WeiboSite.desktop),
        false);
  });
  test('allows mobile friends feed without widening credential destinations',
      () {
    expect(
        isWeiboApiUri(Uri.parse('https://m.weibo.cn/feed/friends?max_id=90')),
        isTrue);
    expect(isWeiboApiUri(Uri.parse('https://m.weibo.cn/api/config')), isTrue);
    for (final url in [
      'https://weibo.com/feed/friends',
      'http://m.weibo.cn/feed/friends',
      'https://m.weibo.cn/feed/other',
      'https://m.weibo.cn:8443/api/config',
      'https://user@m.weibo.cn/api/config'
    ]) {
      expect(isWeiboApiUri(Uri.parse(url)), isFalse, reason: url);
    }
  });
  test('redirects and non-JSON login pages require session recovery', () {
    expect(
        () => decodeWeiboJson(302, ''),
        throwsA(isA<FeedException>()
            .having((error) => error.needsSession, 'needsSession', true)));
    expect(
        () => decodeWeiboJson(200, '<html>login</html>'),
        throwsA(isA<FeedException>()
            .having((error) => error.needsSession, 'needsSession', true)));
    expect(() => decodeWeiboJson(403, '{}'), throwsA(isA<FeedException>()));
  });

  test('decodes objects but rejects unexpected JSON shapes', () {
    expect(decodeWeiboJson(200, '{"ok":1,"data":{"cards":[]}}')['ok'], 1);
    expect(() => decodeWeiboJson(200, '[]'), throwsA(isA<FeedException>()));
  });
  test('profile section endpoints retain desktop credential isolation', () {
    for (final path in [
      '/ajax/profile/getVideoTab',
      '/ajax/profile/getLikeList',
      '/ajax/profile/getCollectionList',
      '/ajax/profile/getImageWall',
      '/ajax/profile/getAlbumDetail',
      '/ajax/profile/featuredetail',
      '/ajax/profile/getAudioList',
      '/ajax/statuses/mymblog'
    ]) {
      expect(
          isWeiboApiUri(Uri.https('weibo.com', path), site: WeiboSite.desktop),
          isTrue);
      expect(isWeiboApiUri(Uri.https('weibo.com', path)), isFalse);
      expect(isWeiboApiUri(Uri.https('m.weibo.cn', path)), isFalse);
      expect(
          isWeiboApiUri(Uri.parse('https://weibo.com:8443$path'),
              site: WeiboSite.desktop),
          isFalse);
    }
  });
}
