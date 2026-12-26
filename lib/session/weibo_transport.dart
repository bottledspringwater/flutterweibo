/// Public facade of the Weibo web transport.
///
/// The request machinery lives in single-responsibility libraries under
/// `transport/`; this library keeps the public `WeiboTransport` API and the
/// endpoint allowlists (read by `tool/interface_inventory.py`) in one place.
library;

import 'dart:io';
import 'dart:typed_data' show Uint8List;

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import '../performance/fast_patterns.dart';
import 'transport/article_reader.dart';
import 'transport/desktop_photo_uploader.dart';
import 'transport/json_reader.dart';
import 'transport/search_html_reader.dart';
import 'transport/transport_connection.dart';
import 'transport/write_submitter.dart';
import 'web_session.dart';
import 'weibo_site.dart';

export 'transport/photo_upload_support.dart' show parseDesktopPicUploadPid;
export 'transport/weibo_json_codec.dart'
    show decodeWeiboJson, decodeWeiboWriteJson;

final _lineBreak = RegExp(r'[\r\n]');

const _favoriteTagFormPaths = {
  '/ajax/favorites/tags/update',
  '/ajax/favorites/tags/update_batch',
  '/ajax/favorites/tags/destroy_batch',
};

bool isWeiboApiUri(Uri uri, {WeiboSite site = WeiboSite.mobile}) =>
    uri.scheme == 'https' &&
    uri.host == site.host &&
    uri.port == 443 &&
    uri.userInfo.isEmpty &&
    (site == WeiboSite.mobile
        ? (uri.path.startsWith('/api/') ||
            const {
              '/feed/friends',
              '/feed/group',
              '/feed/circle',
              '/feed/private',
              '/statuses/show',
              '/comments/hotflow',
              '/comments/hotFlowChild',
              '/statuses/extend',
              '/message/cmt',
              '/message/msglist',
              '/message/notelist',
              '/message/myCmt',
              '/message/attitude',
              '/message/mentionsAt',
              '/message/mentionsCmt',
            }.contains(uri.path))
        : const {
            '/ajax/feed/friendstimeline',
            '/ajax/feed/groupstimeline',
            '/ajax/feed/allGroups',
            '/ajax/feed/unreadfriendstimeline',
            '/ajax/statuses/config',
            '/ajax/statuses/search',
            '/ajax/profile/searchblog',
            '/ajax/statuses/searchProfile',
            '/ajax/side/hotSearch',
            '/ajax/side/search',
            '/ajax/statuses/entertainment',
            '/ajax/statuses/social',
            '/ajax/statuses/technology',
            '/ajax/statuses/life',
            '/ajax/statuses/sport',
            '/ajax/statuses/acg',
            '/ajax/statuses/checkCanEdit',
            '/ajax/statuses/editHistory',
            '/ajax/statuses/show',
            '/ajax/favorites/all_fav',
            '/ajax/favorites/tags',
            '/ajax/statuses/likelist',
            '/ajax/message/cmt',
            '/ajax/message/myCmt',
            '/ajax/message/attitudes',
            '/ajax/profile/info',
            '/ajax/profile/detail',
            '/ajax/profile/getGroupMembers',
            '/ajax/profile/getGroupList',
            '/ajax/profile/getGroups',
            '/ajax/setting/getFilteredUsers',
            '/ajax/setting/getFilteredWords',
            '/ajax/setting/getFilteredStatus',
            '/ajax/setting/getFilteredAssistant',
            '/ajax/setting/getSettings',
            '/ajax/setting/getPrivacy',
            '/ajax/setting/getWatermark',
            '/ajax/setting/getBasicInfo',
            '/ajax/setting/checkNickNameVaild',
            '/ajax/profile/topicContent',
            '/ajax/profile/featuredetail',
            '/ajax/profile/myhot',
            '/ajax/profile/getAudioList',
            '/ajax/profile/getImageWall',
            '/ajax/profile/getAlbumDetail',
            '/ajax/profile/getSuperTopicInfo',
            '/ajax/profile/getWaterFallContent',
            '/ajax/profile/getVideoTab',
            '/ajax/profile/getLikeList',
            '/ajax/profile/getCollectionList',
            '/ajax/profile/getprofilevideolist',
            '/ajax/profile/gettinyvideo',
            '/ajax/statuses/mymblog',
            '/ajax/profile/followContent',
            '/ajax/friendships/friends',
            '/ajax/statuses/buildComments',
            '/ajax/statuses/mentions',
            '/ajax/comments/mentions',
            '/ajax/stopic/cates',
            '/ajax/stopic/list',
            '/ajax_proxy/chaohua/page',
            '/ajax_proxy/chaohua/page/extend',
            '/ajax_proxy/chaohua/pcmain/objs',
            '/ajax/config/get_config',
            '/l/!/2/wblive/room/show_pc_live.json',
            '/l/pc/anchor/live',
          }.contains(uri.path));

class WeiboTransport {
  WeiboTransport(WebSession session, {DiagnosticLog? diagnostics})
      : _connection = TransportConnection(session, diagnostics: diagnostics);

  final TransportConnection _connection;

  DiagnosticLog? get diagnostics => _connection.diagnostics;
  WebSession get session => _connection.session;
  int? get lastStatusCode => _connection.lastStatusCode;
  set lastStatusCode(int? value) => _connection.lastStatusCode = value;
  void invalidateDirectory() => _connection.invalidateDirectory();
  bool get isRateLimited => _connection.isRateLimited;

  @visibleForTesting
  static Duration photoUploadTimeout(int bytes,
          {Duration minimum = transportRequestTimeout}) =>
      transportPhotoUploadTimeout(bytes, minimum: minimum);

  /// The page a browser would be on when it issues this XHR.
  @visibleForTesting
  static Uri defaultRefererFor(Uri uri, WeiboSite site) =>
      transportDefaultReferer(uri, site);

  Future<Map<String, dynamic>> getJson(
    Uri uri, {
    bool restoreSession = true,
    bool backgroundDecode = false,
    bool bypassCache = false,
    bool background = false,
  }) async {
    if (!isWeiboApiUri(uri, site: session.site)) {
      throw const FeedException(Copy.thisAddressIsOutsideTheCurrentWeibo);
    }
    return _connection.fetchJson(
      uri,
      restoreSession: restoreSession,
      backgroundDecode: backgroundDecode,
      bypassCache: bypassCache,
      background: background,
    );
  }

  Future<String> getSearchHtml(Uri uri) async {
    if (session.site != WeiboSite.desktop ||
        uri.scheme != 'https' ||
        uri.host != 's.weibo.com' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        !const {'/weibo', '/realtime', '/video', '/pic', '/topic'}
            .contains(uri.path)) {
      throw const FeedException(Copy.thisAddressIsOutsideTheCurrentWeibo);
    }
    return _connection.fetchSearchHtml(uri);
  }

  /// Loads an official article as HTML or raw detail JSON. Only the desktop
  /// origin receives session cookies, and responses never update the session.
  Future<String?> getArticleHtml(Uri uri) => _connection.fetchArticleHtml(uri);

  Future<Map<String, dynamic>> uploadPostPhoto(
    File photo,
    String token, {
    Uint8List? preparedBytes,
    String? preparedFormat,
  }) {
    if (token.isEmpty || token.contains(_lineBreak)) {
      throw const FeedException(Copy.logInToContinue, needsSession: true);
    }
    return _post(
      Uri.https('m.weibo.cn', '/api/statuses/uploadPic'),
      {'st': token},
      photo: photo,
      preparedBytes: preparedBytes,
      preparedFormat: preparedFormat,
    );
  }

  Future<Map<String, dynamic>> uploadDesktopPostPhoto(
    File photo, {
    required String uid,
    bool original = true,
    Uint8List? preparedBytes,
    String? preparedFormat,
    int maxBytes = 25 * 1024 * 1024,
  }) =>
      _connection.uploadDesktopPhoto(
        photo,
        uid: uid,
        original: original,
        preparedBytes: preparedBytes,
        preparedFormat: preparedFormat,
        maxBytes: maxBytes,
      );

  Future<Map<String, dynamic>> uploadChatPhoto(
    File photo,
    String token,
    String target, {
    required bool group,
  }) {
    if (token.isEmpty ||
        token.contains(_lineBreak) ||
        !isPositiveNumericId(target)) {
      throw const FeedException(Copy.logInToContinue, needsSession: true);
    }
    return _post(
        Uri.https('m.weibo.cn', '/api/chat/upload'),
        {
          group ? 'tochatid' : 'tuid': target,
          'st': token,
        },
        photo: photo);
  }

  Future<Map<String, dynamic>> postForm(
    Uri uri,
    Map<String, String> fields, {
    void Function()? beforeSend,
  }) =>
      _post(uri, fields, beforeSend: beforeSend);

  Future<Map<String, dynamic>> postJson(
    Uri uri,
    Map<String, dynamic> fields, {
    void Function()? beforeSend,
  }) {
    if (session.site != WeiboSite.desktop ||
        !const {
          '/ajax/message/remind',
          '/ajax/setting/updateBlockWords',
          '/ajax/setting/updateProfileBasic',
          '/ajax/setting/updateProfileExtend',
          '/ajax/setting/updateNickNameVaild',
          '/ajax/feed/throwbatch',
          '/ajax/feed/menuback',
          '/ajax/statuses/negativesUpdate',
          '/ajax/statuses/createFavorites',
          '/ajax/statuses/destoryFavorites',
          '/ajax/statuses/setVote',
          '/ajax/statuses/cancelVote',
          '/ajax/comments/destroy',
          '/ajax/profile/createGroup',
          '/ajax/profile/updateGroup',
          '/ajax/profile/destroyGroup',
          '/ajax/profile/updateGroupOrder',
          '/ajax/profile/setGroup',
        }.contains(uri.path)) {
      throw const FeedException(Copy.thisAddressIsOutsideTheCurrentWeibo);
    }
    return _post(uri, const {}, jsonFields: fields, beforeSend: beforeSend);
  }

  Future<Map<String, dynamic>> _post(
    Uri uri,
    Map<String, String> fields, {
    File? photo,
    Uint8List? preparedBytes,
    String? preparedFormat,
    Map<String, dynamic>? jsonFields,
    void Function()? beforeSend,
  }) async {
    final desktop = session.site == WeiboSite.desktop;
    final allowed = photo != null
        ? !desktop &&
            isWeiboApiUri(uri) &&
            const {
              '/api/statuses/uploadPic',
              '/api/chat/upload',
            }.contains(uri.path)
        : desktop
            ? uri.scheme == 'https' &&
                uri.host == session.site.host &&
                uri.port == 443 &&
                uri.userInfo.isEmpty &&
                !uri.hasQuery &&
                !uri.hasFragment &&
                const {
                  ..._favoriteTagFormPaths,
                  '/ajax/message/remind',
                  '/ajax/statuses/filterUser',
                  '/ajax/statuses/deleteFilters',
                  '/ajax/setting/deleteFilteredUser',
                  '/ajax/setting/deleteFilteredWords',
                  '/ajax/setting/deleteFilteredStatus',
                  '/ajax/setting/updateBlockWords',
                  '/ajax/statuses/filterWeibo',
                  '/ajax/feed/throwbatch',
                  '/ajax/feed/menuback',
                  '/ajax/statuses/negativesUpdate',
                  '/ajax/statuses/createFavorites',
                  '/ajax/statuses/destoryFavorites',
                  '/ajax/statuses/setVote',
                  '/ajax/statuses/cancelVote',
                  '/ajax/comments/destroy',
                  '/ajax/setting/updateProfileBasic',
                  '/ajax/setting/updateProfileExtend',
                  '/ajax/setting/updateNickNameVaild',
                  '/ajax/statuses/modify',
                  '/ajax/statuses/modifyVisible',
                  '/ajax/statuses/setTopStatus',
                  '/ajax/statuses/cancelTopStatus',
                  '/ajax/statuses/update',
                  '/ajax_proxy/chaohua/page/follow',
                  '/ajax_proxy/chaohua/page/unfollow',
                  '/ajax_proxy/chaohua/page/checkin',
                  '/ajax/friendships/specialAdd',
                  '/ajax/friendships/specialDestory',
                  '/ajax/profile/createGroup',
                  '/ajax/profile/updateGroup',
                  '/ajax/profile/destroyGroup',
                  '/ajax/profile/updateGroupOrder',
                  '/ajax/profile/setGroup',
                }.contains(uri.path)
            : (isWeiboApiUri(uri) ||
                    (uri.scheme == 'https' &&
                        uri.host == 'm.weibo.cn' &&
                        uri.port == 443 &&
                        uri.userInfo.isEmpty &&
                        !uri.hasQuery &&
                        !uri.hasFragment &&
                        const {'/profile/delMyblog', '/comments/destroy'}
                            .contains(uri.path))) &&
                const {
                  '/profile/delMyblog',
                  '/comments/destroy',
                  '/api/likes/update',
                  '/api/likes/destroy',
                  '/api/friendships/create',
                  '/api/friendships/destory',
                  '/api/comments/create',
                  '/api/comments/reply',
                  '/api/statuses/repost',
                  '/api/statuses/update',
                  '/api/chat/send',
                  '/api/groupchat/send',
                  '/api/statuses/createfav',
                  '/api/statuses/destroyfav',
                  '/api/attitudes/create',
                  '/api/attitudes/destroy',
                }.contains(uri.path);
    if (!allowed) {
      throw const FeedException(Copy.actionsCannotBeSubmittedToThisAddress);
    }
    final formEncoded = !desktop ||
        _favoriteTagFormPaths.contains(uri.path) ||
        uri.path.startsWith('/ajax_proxy/chaohua/page/') ||
        const {
          '/ajax/message/remind',
          '/ajax/statuses/modify',
          '/ajax/statuses/update',
          '/ajax/statuses/modifyVisible',
        }.contains(uri.path);
    return _connection.submitWrite(
      uri,
      fields,
      formEncoded: formEncoded,
      photo: photo,
      preparedBytes: preparedBytes,
      preparedFormat: preparedFormat,
      jsonFields: jsonFields,
      beforeSend: beforeSend,
    );
  }

  void close() => _connection.close();
}
