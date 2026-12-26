import '../l10n/copy.dart';
import 'post_detail_api.dart' show PostDetailCache;
import '../diagnostics/diagnostic_log.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'original_post_draft.dart';
import 'photo_upload_processor.dart';
import 'post_visibility_actions.dart';
export 'post_visibility_actions.dart';
export 'post_pin_actions.dart';
export 'post_poll_actions.dart';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import '../feed/feed_data.dart';
import '../profile/profile_api.dart';
import '../session/app_mutation_bus.dart';
import '../settings/photo_exif_settings.dart';
import '../identity/user_identity.dart';

class PostActions extends InheritedWidget {
  const PostActions({super.key, required this.api, required super.child});
  final PostActionsApi api;
  static PostActionsApi? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PostActions>()?.api;
  @override
  bool updateShouldNotify(PostActions oldWidget) => oldWidget.api != api;
}

/// A checked server snapshot. It cannot be constructed by callers or reused
/// after an account change. Media and visibility are carried through unchanged.
class PostEditDraft {
  PostEditDraft._(this.id, this.owner, this.text, this.fields, this.signature,
      this.mobileGeneration, this.desktopGeneration, this.hasLivePhoto);
  final String id, owner, text, signature;
  final Map<String, String> fields;
  final int? mobileGeneration, desktopGeneration;
  final bool hasLivePhoto;
}

class UserFollowState {
  const UserFollowState(this.owner, this.profile);
  final String owner;
  final UserProfile profile;
}

typedef BlockedUser = ({
  String name,
  String? avatar,
  String description,
  UserIdentity identity,
});

class ProfileBlockState {
  const ProfileBlockState(
      {required this.owner,
      required this.blocked,
      required this.blockedBy,
      this.message});
  final String owner;
  final bool? blocked, blockedBy;
  final String? message;
}

bool? inferredFavoriteStateFromError(Object error) {
  if (error is! FeedException || error.displayMessage is! String) return null;
  final message = error.displayMessage as String;
  if (const ['未收藏', '没有收藏', '尚未收藏'].any(message.contains)) {
    return false;
  }
  if (const ['已收藏', '已经收藏', '重复收藏'].any(message.contains)) {
    return true;
  }
  return null;
}

class _ServerRejectedWrite implements Exception {
  const _ServerRejectedWrite(this.error);
  final FeedException error;
}

class PostActionsApi {
  PostActionsApi(
      {required this.getJson,
      required this.postForm,
      this.generation,
      this.desktopGetJson,
      this.desktopPostForm,
      this.desktopPostJson,
      this.guardedDesktopPost,
      this.desktopGeneration,
      this.uploadPostPhoto,
      this.uploadPreparedPostPhoto,
      this.uploadDesktopPhoto,
      this.uploadChatPhoto});
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final Future<Map<String, dynamic>> Function(Uri, Map<String, String>)
      postForm;
  final int Function()? generation;
  final Future<Map<String, dynamic>> Function(File, String)? uploadPostPhoto;
  final Future<Map<String, dynamic>> Function(File, String,
      {Uint8List? preparedBytes,
      String? preparedFormat})? uploadPreparedPostPhoto;
  final Future<Map<String, dynamic>> Function(File,
      {required String uid,
      bool original,
      Uint8List? preparedBytes,
      String? preparedFormat,
      int maxBytes})? uploadDesktopPhoto;
  final Future<Map<String, dynamic>> Function(Uri)? desktopGetJson;
  final Future<Map<String, dynamic>> Function(Uri, Map<String, String>)?
      desktopPostForm;
  final Future<Map<String, dynamic>> Function(Uri, Map<String, dynamic>)?
      desktopPostJson;
  final Future<Map<String, dynamic>> Function(
      Uri, Map<String, String>, void Function())? guardedDesktopPost;
  final int Function()? desktopGeneration;
  final Future<Map<String, dynamic>> Function(File, String, String,
      {required bool group})? uploadChatPhoto;
  bool get canBlock => desktopGetJson != null && desktopPostForm != null;
  bool get canSubmitNegativeFeedback => desktopPostJson != null;

  /// Submits Weibo's official "not interested" feedback for a feed post whose
  /// server payload supplied [WeiboPost.negativeFeedback].
  Future<void> submitNotInterested(WeiboPost post) async {
    final feedback = post.negativeFeedback;
    final writeJson = desktopPostJson;
    if (feedback == null ||
        writeJson == null ||
        !RegExp(r'^[1-9]\d*$').hasMatch(post.id)) {
      throw const FeedException(Copy.actionFailedCheckTheResultBeforeTrying);
    }
    if (_sending) {
      throw const FeedException(Copy.pleaseWaitForThePreviousActionTo);
    }
    _sending = true;
    final startDesktopGen = desktopGeneration?.call();
    final startMobileGen = generation?.call();
    void checkCurrent() {
      if (desktopGeneration?.call() != startDesktopGen ||
          generation?.call() != startMobileGen) {
        throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck2);
      }
    }

    try {
      checkCurrent();
      switch (feedback.kind) {
        case PostNegativeFeedbackKind.throwBatch:
          if (feedback.actionlog != null) {
            final res = await writeJson(
              Uri.https('weibo.com', '/ajax/feed/throwbatch'),
              {'actionlog': feedback.actionlog},
            );
            checkCurrent();
            if (res.containsKey('ok') && res['ok'] == 0) {
              requireSuccess(res);
            }
          }
        case PostNegativeFeedbackKind.menuBack:
          if (feedback.actionlog != null) {
            await writeJson(
              Uri.https('weibo.com', '/ajax/feed/throwbatch'),
              {'actionlog': feedback.actionlog},
            );
            checkCurrent();
          }
          final res = await writeJson(
            Uri.https('weibo.com', '/ajax/feed/menuback'),
            {
              'menu_key': feedback.menuKey ?? '1',
              'mid': post.id,
            },
          );
          checkCurrent();
          requireSuccess(res);
        case PostNegativeFeedbackKind.negativesUpdate:
          final res = await writeJson(
            Uri.https('weibo.com', '/ajax/statuses/negativesUpdate'),
            {'actionlog': feedback.actionlog},
          );
          checkCurrent();
          requireSuccess(res);
      }
    } finally {
      _sending = false;
    }
  }

  Future<UserFollowState> readFollowState(String target,
      {Future<Map<String, dynamic>> Function(Uri)? readProfile}) async {
    late UserFollowState state;
    await _withPostingSession((_, owner, ensureCurrent) async {
      final profile =
          await ProfileApi(getJson: readProfile ?? getJson).fetch(target);
      ensureCurrent();
      if (!RegExp(r'^[1-9]\d*$').hasMatch(owner)) {
        throw const FeedException(Copy.logInToContinue, needsSession: true);
      }
      state = UserFollowState(owner, profile);
    });
    return state;
  }

  Future<UserFollowState> setFollowing(String target, bool following,
      {required String expectedUid, required bool expectedFollowing}) async {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(target)) {
      throw const FeedException(Copy.invalidUserId);
    }
    late UserFollowState state;
    await _withPostingSession((token, owner, ensureCurrent) async {
      if (owner == target) {
        throw const FeedException(Copy.cannotFollowYourself);
      }
      final profiles = ProfileApi(getJson: getJson);
      final before = await profiles.fetch(target);
      ensureCurrent();
      if (before.isFollowing == null) {
        throw const FeedException(Copy.followStateUnavailable);
      }
      if (before.isFollowing != expectedFollowing ||
          following == expectedFollowing) {
        throw const FeedException(Copy.followStateChanged);
      }
      // Official mobile Follow button sends its CURRENT sub_type to both
      // create and destory (the latter spelling is the website endpoint).
      await _submit(
          following ? '/api/friendships/create' : '/api/friendships/destory',
          {'uid': target, 'sub_type': expectedFollowing ? '1' : '0'},
          token,
          ensureCurrent);
      final after = await profiles.fetch(target);
      ensureCurrent(submitted: true);
      if (after.isFollowing != following) {
        throw const FeedException(Copy.followResultUnconfirmed);
      }
      state = UserFollowState(owner, after);
    }, expectedUid: expectedUid);
    AppMutationBus.instance
        .markDirty(AppMutationDomain.followGroups, ownerUid: state.owner);
    if (!following) {
      AppMutationBus.instance
          .markDirty(AppMutationDomain.subscriptions, ownerUid: state.owner);
    }
    return state;
  }

  Future<({String owner, void Function() check})> _blockSession(
      {String? expectedOwner}) async {
    final readDesktop = desktopGetJson;
    if (readDesktop == null)
      throw const FeedException(Copy.weiboBlockUnavailable);
    final mobileBefore = generation?.call();
    final desktopBefore = desktopGeneration?.call();
    void check() {
      if (mobileBefore != generation?.call() ||
          desktopBefore != desktopGeneration?.call()) {
        throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck);
      }
    }

    final mobile = await getJson(Uri.https('m.weibo.cn', '/api/config'));
    requireSuccess(mobile);
    check();
    final account = asMap(mobile['data']);
    final owner = '${account['uid'] ?? ''}';
    if (weiboFlag(account['login']) != true ||
        !RegExp(r'^[1-9]\d*$').hasMatch(owner)) {
      throw const FeedException(Copy.logInToContinue, needsSession: true);
    }
    if (expectedOwner != null && owner != expectedOwner) {
      throw const FeedException(Copy.yourLoginHasChangedTryAgain);
    }
    final desktop = await readDesktop(
        Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
    check();
    if (weiboFlag(desktop['ok']) != true || '${desktop['data']}' != owner) {
      throw const FeedException(Copy.weiboBlockNeedsMatchingDesktopLogin,
          needsSession: true);
    }
    return (owner: owner, check: check);
  }

  Future<ProfileBlockState> readBlockState(String uid,
      {Future<Map<String, dynamic>> Function(Uri)? readProfile}) async {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(uid))
      throw const FeedException(Copy.invalidUserId);
    final session = await _blockSession();
    session.check();
    final json = await (readProfile ?? desktopGetJson!)(
        Uri.https('weibo.com', '/ajax/profile/info', {'uid': uid}));
    session.check();
    requireSuccess(json);
    final data = asMap(json['data']);
    final user = asMap(data['user']);
    if ('${user['idstr'] ?? user['id'] ?? ''}' != uid) {
      throw const FeedException(Copy.theReturnedProfileDoesNotMatchThis);
    }
    final message = data['blockText'];
    return ProfileBlockState(
        owner: session.owner,
        blocked: weiboFlag(data['block']),
        blockedBy: weiboFlag(data['block_me']),
        message: message is String && message.trim().isNotEmpty
            ? plainText(message)
            : null);
  }

  Future<({String owner, List<BlockedUser> users, bool more})> blockedUsers(
      int page,
      {String? expectedOwner}) async {
    if (page < 1) throw const FeedException(Copy.unableToLoadUsers);
    final session = await _blockSession(expectedOwner: expectedOwner);
    session.check();
    final json = await desktopGetJson!(Uri.https(
        'weibo.com', '/ajax/setting/getFilteredUsers', {'page': '$page'}));
    session.check();
    requireSuccess(json);
    final rows = json['card_group'];
    if (rows is! List) throw const FeedException(Copy.unableToLoadUsers);
    final users = <String, BlockedUser>{};
    for (final raw in rows) {
      final row = asMap(raw);
      final name = row['title_sub'];
      if (name is! String || plainText(name).trim().isEmpty) {
        throw const FeedException(Copy.unableToLoadUsers);
      }
      final cleanName = plainText(name).trim();
      final embedded = asMap(row['user']);
      users[cleanName] = (
        name: cleanName,
        avatar: imageUrl(row['pic']),
        description: plainText('${row['desc1'] ?? ''}'),
        identity: UserIdentity.fromJson(embedded.isEmpty ? row : embedded),
      );
    }
    final next = json['next_cursor'];
    if (next != null && next is! String && next is! int) {
      throw const FeedException(Copy.unableToLoadUsers);
    }
    return (
      owner: session.owner,
      users: users.values.toList(),
      more: rows.isNotEmpty &&
          next != null &&
          '$next'.isNotEmpty &&
          '$next' != '0'
    );
  }

  Future<void> blockUser(String uid, {String? expectedOwner}) =>
      _changeBlock(uid: uid, block: true, expectedOwner: expectedOwner);

  Future<void> unblockUser(
          {String? uid, String? screenName, required String expectedOwner}) =>
      _changeBlock(
          uid: uid,
          screenName: screenName,
          block: false,
          expectedOwner: expectedOwner);

  Future<void> _changeBlock(
      {String? uid,
      String? screenName,
      required bool block,
      String? expectedOwner}) async {
    final writeDesktop = desktopPostForm;
    if (!canBlock ||
        writeDesktop == null ||
        (uid != null
            ? !RegExp(r'^[1-9]\d*$').hasMatch(uid)
            : screenName == null || screenName.trim().isEmpty)) {
      throw const FeedException(Copy.weiboBlockUnavailable);
    }
    if (_sending)
      throw const FeedException(Copy.pleaseWaitForThePreviousActionTo);
    _sending = true;
    try {
      final session = await _blockSession(expectedOwner: expectedOwner);
      if (session.owner == uid)
        throw const FeedException(Copy.cannotBlockYourOwnAccount);
      final path = block
          ? '/ajax/statuses/filterUser'
          : uid != null
              ? '/ajax/statuses/deleteFilters'
              : '/ajax/setting/deleteFilteredUser';
      final fields = <String, String>{
        if (uid != null) 'uid': uid else 'screen_name': screenName!,
        if (block) ...{'status': '1', 'interact': '1', 'follow': '1'},
      };
      session.check();
      final result = await writeDesktop(Uri.https('weibo.com', path), fields);
      session.check();
      requireSuccess(result);
    } finally {
      _sending = false;
    }
  }

  bool _sending = false;

  Future<void> sendChat(String id, String text,
      {required bool group, File? photo, String? expectedUid}) async {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(id))
      throw const FeedException(Copy.invalidPostId);
    if (photo == null) {
      return _send(group ? '/api/groupchat/send' : '/api/chat/send', id,
          {group ? 'gid' : 'uid': id, 'content': _text(text)},
          expectedUid: expectedUid);
    }
    if (uploadChatPhoto == null)
      throw const FeedException(Copy.composerPhotoUploadFailed);
    await _withPostingSession((token, uid, ensureCurrent) async {
      final size = await photo.length();
      final extension = photo.path.split('.').last.toLowerCase();
      if (size <= 0 || size >= 5 * 1024 * 1024)
        throw const FeedException(Copy.chatPhotoTooLarge);
      if (!const {'jpg', 'jpeg', 'png', 'gif'}.contains(extension))
        throw const FeedException(Copy.chatPhotoUnsupported);
      ensureCurrent();
      final fid =
          await _chatPhotoOperation(DiagnosticEvent.chatPhotoUpload, () async {
        final uploaded = await uploadChatPhoto!(photo, token, id, group: group);
        ensureCurrent();
        requireSuccess(uploaded);
        final value = asMap(uploaded['data'])['fids'];
        final fid = value is int && value > 0 ? '$value' : value;
        if (fid is! String ||
            fid.trim().isEmpty ||
            fid.length > 512 ||
            fid.contains(RegExp(r'[\r\n]'))) {
          throw const FeedException(Copy.composerPhotoUploadFailed);
        }
        return fid;
      });
      await _chatPhotoOperation(
          DiagnosticEvent.chatPhotoSend,
          () => _submit(
              group ? '/api/groupchat/send' : '/api/chat/send',
              {
                group ? 'gid' : 'uid': id,
                'media_type': '1',
                'fids': fid,
                if (text.trim().isNotEmpty) 'content': text.trim(),
              },
              token,
              ensureCurrent));
    }, expectedUid: expectedUid);
  }

  Future<T> _chatPhotoOperation<T>(
      DiagnosticEvent event, Future<T> Function() operation) async {
    final span =
        DiagnosticLog.app.begin(event, source: DiagnosticSource.mobile);
    try {
      final result = await operation();
      span.finish(DiagnosticOutcome.succeeded, count: 1);
      return result;
    } on FeedException catch (error) {
      span.finish(error.needsSession
          ? DiagnosticOutcome.needsSession
          : DiagnosticOutcome.failed);
      rethrow;
    } catch (_) {
      span.finish(DiagnosticOutcome.failed);
      rethrow;
    }
  }

  Future<void> publish(
    String text, {
    List<File> photos = const [],
    PostVisibility visibility = PostVisibility.everyone,
    String? expectedUid,
    bool originalPhotos = false,
  }) async {
    if (photos.length > OriginalPostDraft.maxPhotos) {
      throw const FeedException(Copy.composerPhotoUploadFailed);
    }
    final content =
        photos.isNotEmpty && text.trim().isEmpty ? '分享图片' : _text(text);
    if (visibility == PostVisibility.followers) {
      return publishToFollowers(content, photos,
          expectedUid: expectedUid, originalPhotos: originalPhotos);
    }
    await _send(
      '/api/statuses/update',
      null,
      {
        'content': content,
        if (visibility != PostVisibility.everyone)
          'visible': '${visibility.code}',
      },
      mutation: AppMutationDomain.myPosts,
      photos: photos,
      originalPhotos: originalPhotos,
      expectedUid: expectedUid,
    );
  }

  Future<void> comment(String id, String text,
          {File? photo, String? expectedUid, bool originalPhotos = false}) =>
      _send('/api/comments/create', id,
          {'mid': id, 'content': _commentText(text, photo)},
          mutation: AppMutationDomain.myComments,
          photos: [if (photo != null) photo],
          originalPhotos: originalPhotos,
          expectedUid: expectedUid);

  Future<void> reply(String id, String commentId, String text,
      {File? photo, String? expectedUid, bool originalPhotos = false}) {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(commentId)) {
      throw const FeedException(Copy.invalidCommentId);
    }
    return _send('/api/comments/reply', id,
        {'mid': id, 'cid': commentId, 'content': _commentText(text, photo)},
        mutation: AppMutationDomain.myComments,
        photos: [if (photo != null) photo],
        originalPhotos: originalPhotos,
        expectedUid: expectedUid);
  }

  String _commentText(String text, File? photo) =>
      photo != null && text.trim().isEmpty ? '图片评论' : _text(text);

  Future<void> repost(String id, String text,
          {File? photo, String? expectedUid, bool originalPhotos = false}) =>
      _send('/api/statuses/repost', id,
          {'mid': id, 'content': text.trim().isEmpty ? '转发微博' : text.trim()},
          mutation: AppMutationDomain.myPosts,
          photos: [if (photo != null) photo],
          originalPhotos: originalPhotos,
          expectedUid: expectedUid);

  Future<void> setCommentLiked(String id, bool liked) async {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(id)) {
      throw const FeedException(Copy.invalidCommentId);
    }
    await _send(liked ? '/api/likes/update' : '/api/likes/destroy', id,
        {'id': id, 'type': 'comment'});
  }

  Future<Map<String, dynamic>> _requireOwner(String id, String uid) async {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(id)) {
      throw const FeedException(Copy.invalidPostId);
    }
    final json =
        await getJson(Uri.https('m.weibo.cn', '/statuses/show', {'id': id}));
    requireSuccess(json);
    final post = asMap(json['data']);
    final user = asMap(post['user']);
    if ('${post['idstr'] ?? post['id']}' != id ||
        '${user['idstr'] ?? user['id']}' != uid) {
      throw const FeedException(Copy.ownPostOnly);
    }
    return post;
  }

  FeedException _writeFailure(Map<String, dynamic> result) {
    final message = plainText('${result['msg'] ?? result['message'] ?? ''}');
    return FeedException(
        message.isEmpty ? Copy.actionFailedCheckYourLoginOrComplete : message,
        needsSession: result['ok'] == -100);
  }

  Future<void> deleteComment(String commentId,
      {required String expectedUid}) async {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(commentId)) {
      throw const FeedException(Copy.invalidCommentId);
    }
    final desktopBefore = desktopGeneration?.call();
    late String owner;
    await _withPostingSession((token, uid, ensureCurrent) async {
      owner = uid;
      try {
        await _submit(
            '/comments/destroy', {'cid': commentId}, token, ensureCurrent);
      } on _ServerRejectedWrite catch (rejected) {
        throw rejected.error;
      } catch (error) {
        if (desktopPostJson == null ||
            (error is FeedException &&
                (error.needsSession ||
                    error.rateLimited ||
                    error.displayMessage ==
                        Copy.unableToConfirmTheResultRefreshBefore))) {
          rethrow;
        }
        ensureCurrent(submitted: true);
        if (desktopGeneration?.call() != desktopBefore) {
          throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck);
        }
        if (desktopGetJson case final readDesktop?) {
          final desktopConfig = await readDesktop(
              Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
          ensureCurrent(submitted: true);
          if (desktopGeneration?.call() != desktopBefore) {
            throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck);
          }
          if (weiboFlag(desktopConfig['ok']) != true ||
              '${desktopConfig['data']}' != uid) {
            throw const FeedException(Copy.weiboBlockNeedsMatchingDesktopLogin,
                needsSession: true);
          }
        }
        final res = await desktopPostJson!(
            Uri.https('weibo.com', '/ajax/comments/destroy'),
            {'cid': commentId});
        ensureCurrent(submitted: true);
        if (desktopGeneration?.call() != desktopBefore) {
          throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck);
        }
        if (res['ok'] != 1 && res['ok'] != true) {
          throw _writeFailure(res);
        }
      }
    }, expectedUid: expectedUid);
    AppMutationBus.instance
        .markDirty(AppMutationDomain.myComments, ownerUid: owner);
  }

  Future<void> deletePost(String id, {required String expectedUid}) async {
    PostDetailCache.shared.invalidatePost(id);
    try {
      await _withPostingSession((token, uid, ensureCurrent) async {
        await _requireOwner(id, uid);
        ensureCurrent();
        await _submit('/profile/delMyblog', {'mid': id}, token, ensureCurrent);
        AppMutationBus.instance
            .markDirty(AppMutationDomain.myPosts, ownerUid: uid);
      }, expectedUid: expectedUid);
    } finally {
      PostDetailCache.shared.invalidatePost(id);
    }
  }

  Future<PostEditDraft> _readEdit(String id, String uid,
      Map<String, dynamic> original, void Function() ensureCurrent) async {
    ensureCurrent();
    final read = desktopGetJson;
    if (read == null || desktopPostForm == null) {
      throw const FeedException(Copy.postEditNeedsDesktopSession);
    }
    final identity = await read(
        Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
    ensureCurrent();
    requireSuccess(identity);
    if ('${identity['data']}' != uid) {
      throw const FeedException(Copy.postEditNeedsDesktopSession,
          needsSession: true);
    }
    final json = await read(
        Uri.https('weibo.com', '/ajax/statuses/checkCanEdit', {'mid': id}));
    ensureCurrent();
    requireSuccess(json);
    final tip = plainText('${json['tip_message'] ?? ''}');
    if (tip.isNotEmpty) throw FeedException(tip);
    final checked = asMap(json['status']);
    if (checked.isEmpty ||
        (checked['idstr'] != null && '${checked['idstr']}' != id) ||
        (checked['id'] != null && '${checked['id']}' != id)) {
      throw const FeedException(Copy.postEditUnavailable);
    }
    final status = {...original, ...checked};
    final visible = integer(asMap(status['visible'])['type']);
    Object? pics = status['pic_ids'];
    if (pics == null && status['url_struct'] is List) {
      for (final raw in status['url_struct'] as List) {
        final item = asMap(raw);
        if (item['pic_ids'] != null) {
          if (pics != null) throw const FeedException(Copy.postEditUnavailable);
          pics = item['pic_ids'];
        }
      }
    }
    if (pics == null &&
        (asMap(status['pic_infos']).isNotEmpty ||
            (status['pics'] is List && (status['pics'] as List).isNotEmpty) ||
            (integer(status['pic_num']) ?? 0) > 0)) {
      throw const FeedException(Copy.postEditUnavailable);
    }
    final raw = checked['text_raw'] ??
        asMap(checked['longText'])['longTextContent'] ??
        checked['text'];
    // Unknown attachments cannot safely be reconstructed by a text editor.
    final page = asMap(status['page_info']);
    if ('${status['idstr'] ?? status['id']}' != id ||
        raw is! String ||
        visible == null ||
        (pics != null && pics is! List) ||
        [status['mix_media_info'], status['blog_audio']].any((v) => switch (v) {
              null => false,
              Map() => v.isNotEmpty,
              List() => v.isNotEmpty,
              String() => v.trim().isNotEmpty,
              _ => true,
            }) ||
        ['video', 'audio', 'hudongvote', 'article']
            .contains(page['object_type']) ||
        weiboFlag(status['is_paid']) == true ||
        weiboFlag(status['isMarkdown'] ?? status['is_markdown']) == true) {
      throw const FeedException(Copy.postEditUnavailable);
    }
    final rawIds = pics as List? ?? const [];
    final pidPattern = RegExp(r'^[A-Za-z0-9_-]+$');
    if (rawIds.any((value) =>
        (value is! String && value is! int) ||
        !pidPattern.hasMatch('$value'))) {
      throw const FeedException(Copy.postEditUnavailable);
    }
    final ids = rawIds.map((value) => '$value').toList();
    // Either response may omit metadata. The desktop type can still be
    // explicit even when the edit response contains no playable image URL.
    final hasLivePhoto = [original, checked, status].any((source) {
      final infos = asMap(source['pic_infos']);
      return infos.values.any((info) =>
              '${asMap(info)['type']}'.toLowerCase() == 'livephoto') ||
          parsePostImages({...source, 'pic_ids': ids})
              .any((image) => image.isLivePhoto);
    });
    final originalIds = original['pic_ids'];
    if (hasLivePhoto &&
        (ids.isEmpty ||
            originalIds is List &&
                originalIds.isNotEmpty &&
                !listEquals(
                    ids, originalIds.map((value) => '$value').toList()))) {
      throw const FeedException(Copy.postEditUnavailable);
    }
    // checkCanEdit returns the editor's escaped source, not rendered post HTML.
    // Follow the website's unescapeHTML without stripping literal <...> text.
    final text = checked['text_raw'] != null
        ? raw
        : raw
            .replaceAll('&lt;', '<')
            .replaceAll('&gt;', '>')
            .replaceAll('&amp;', '&')
            .replaceAll('&quot;', '"')
            .replaceAll('&apos;', "'")
            .replaceAll('&#39;', "'")
            .replaceAll('<br />', '\n');
    final fields = Map<String, String>.unmodifiable({
      'mid': id,
      'pic_id': ids.isEmpty
          ? ''
          : jsonEncode([
              for (final id in ids) {'pid': id}
            ]),
      'visible': '$visible',
      'share_id': '${status['share_id'] ?? ''}',
      'media': '',
      'vote': '',
      if (status['pic_focus_point'] != null)
        'pic_focus_point': jsonEncode(status['pic_focus_point']),
    });
    return PostEditDraft._(
        id,
        uid,
        text,
        fields,
        jsonEncode([text, fields, status['edit_count'], hasLivePhoto]),
        generation?.call(),
        desktopGeneration?.call(),
        hasLivePhoto);
  }

  Future<PostEditDraft> prepareEdit(String id,
      {required String expectedUid}) async {
    late PostEditDraft draft;
    final desktopBefore = desktopGeneration?.call();
    await _withPostingSession((_, uid, ensureCurrent) async {
      void check() {
        ensureCurrent();
        if (desktopBefore != desktopGeneration?.call()) {
          throw const FeedException(Copy.yourLoginHasChangedTryAgain);
        }
      }

      check();
      final original = await _requireOwner(id, uid);
      draft = await _readEdit(id, uid, original, check);
    }, expectedUid: expectedUid);
    return draft;
  }

  Future<void> editPost(PostEditDraft draft, String text) async {
    final content = _text(text);
    void current() {
      if (draft.mobileGeneration != generation?.call() ||
          draft.desktopGeneration != desktopGeneration?.call()) {
        throw const FeedException(Copy.yourLoginHasChangedReopenTheComposer);
      }
    }

    current();
    late String owner;
    PostDetailCache.shared.invalidatePost(draft.id);
    try {
      await _withPostingSession((_, uid, ensureCurrent) async {
        owner = uid;
        void check() {
          current();
          ensureCurrent();
        }

        check();
        final original = await _requireOwner(draft.id, uid);
        final latest = await _readEdit(draft.id, uid, original, check);
        check();
        if (latest.signature != draft.signature) {
          throw const FeedException(Copy.postChangedReopenEditor);
        }
        final uri = Uri.https('weibo.com', '/ajax/statuses/modify');
        final fields = {...draft.fields, 'content': content};
        final guarded = guardedDesktopPost;
        final result = await (guarded != null
            ? guarded(uri, fields, check)
            : desktopPostForm!(uri, fields));
        ensureCurrent(submitted: true);
        current();
        requireSuccess(result);
        if (result['error'] != null && result['error'] != false ||
            asMap(result['data'])['verify'] == true) {
          throw FeedException(plainText('${result['msg'] ?? ''}').isNotEmpty
              ? plainText('${result['msg']}')
              : Copy.actionFailedCheckTheResultBeforeTrying);
        }
      }, expectedUid: draft.owner);
    } finally {
      PostDetailCache.shared.invalidatePost(draft.id);
    }
    AppMutationBus.instance
        .markDirty(AppMutationDomain.myPosts, ownerUid: owner);
  }

  Future<void> checkPhotoAccess(
      {String? expectedUid, bool commentAttachment = false}) {
    final desktopBefore = desktopGeneration?.call();
    return _withPostingSession((_, uid, ensureCurrent) async {
      if (!commentAttachment) {
        if (uploadDesktopPhoto == null &&
            uploadPreparedPostPhoto == null &&
            uploadPostPhoto == null) {
          throw const FeedException(Copy.composerPhotoAccessUnknown);
        }
        return;
      }
      final failure = await _checkMobilePhotoMembership(uid);
      ensureCurrent();
      if (failure == null) return;

      final readDesktop = desktopGetJson;
      if (uploadDesktopPhoto != null &&
          readDesktop != null &&
          RegExp(r'^[1-9]\d*$').hasMatch(uid)) {
        final Map<String, dynamic> config;
        try {
          config = await readDesktop(
              Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
        } on FeedException {
          ensureCurrent();
          throw failure;
        }
        ensureCurrent();
        if (desktopGeneration?.call() != desktopBefore) {
          throw const FeedException(Copy.yourLoginHasChangedTryAgain);
        }
        if ('${config['data']}' == uid) return;
      }
      throw failure;
    }, expectedUid: expectedUid);
  }

  Future<FeedException?> _checkMobilePhotoMembership(String uid) async {
    const unknown = FeedException(Copy.composerPhotoAccessUnknown);
    if ((uploadPostPhoto == null && uploadPreparedPostPhoto == null) ||
        !RegExp(r'^[1-9]\d*$').hasMatch(uid)) {
      return unknown;
    }
    final Map<String, dynamic> response;
    try {
      response = await getJson(Uri.https('m.weibo.cn', '/api/users/show'));
      requireSuccess(response);
    } on FeedException catch (error) {
      if (uploadDesktopPhoto == null) rethrow;
      return error;
    }
    final profile = asMap(response['data']);
    final rank = int.tryParse('${profile['mbrank']}');
    final type = int.tryParse('${profile['mbtype']}');
    if ('${profile['idstr'] ?? profile['id']}' != uid) return unknown;
    if (rank == 0 || type == 0) {
      return const FeedException(Copy.composerPhotoMembersOnly);
    }
    if (rank == null || type == null || rank < 0 || type < 0) return unknown;
    return null;
  }

  static String _uploadedPhotoId(Map<String, dynamic> response) {
    if (response['ok'] == -100 || response['ok'] == '-100') {
      throw const FeedException(Copy.logInToContinue, needsSession: true);
    }
    final id = response['pic_id'] ?? response['pid'];
    if ((response['ok'] == 0 ||
            response['ok'] == '0' ||
            response['ok'] == false) ||
        id is! String ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
      final message =
          plainText('${response['msg'] ?? response['message'] ?? ''}');
      throw FeedException(
          message.isEmpty ? Copy.composerPhotoUploadFailed : message);
    }
    return id;
  }

  Future<String> _uploadPhoto(
    File photo,
    String token,
    String uid, {
    required bool originalPhotos,
    bool commentAttachment = false,
    required void Function({bool submitted}) ensureCurrent,
    required Future<bool> Function() checkDesktopOwnership,
    required Future<FeedException?> Function() checkMobileMembership,
  }) async {
    final uploadMobile = uploadPostPhoto;
    final uploadPrepared = uploadPreparedPostPhoto;
    final uploadDesktop = uploadDesktopPhoto;
    Future<void> checkMobileAccess() async {
      final failure = await checkMobileMembership();
      ensureCurrent();
      if (failure != null) throw failure;
    }

    try {
      if (uploadPrepared == null && uploadDesktop == null) {
        if (uploadMobile == null)
          throw const FeedException(Copy.composerPhotoAccessUnknown);
        if (commentAttachment) await checkMobileAccess();
        ensureCurrent();
        return _uploadedPhotoId(await uploadMobile(photo, token));
      }
      final stripExif = PhotoExifSettings.enabled.value;
      final prepared = await PhotoUploadProcessor.prepareForUpload(photo,
          original: originalPhotos, stripExif: stripExif);
      ensureCurrent();
      FeedException? desktopError;
      if (uploadDesktop != null && await checkDesktopOwnership()) {
        ensureCurrent();
        try {
          return _uploadedPhotoId(await uploadDesktop(photo,
              uid: uid,
              original: originalPhotos,
              preparedBytes: prepared.bytes,
              preparedFormat: prepared.format,
              maxBytes: OriginalPostDraft.maxOriginalPhotoBytes));
        } on FeedException catch (error) {
          ensureCurrent();
          if (error.rateLimited ||
              (uploadPrepared == null && uploadMobile == null) ||
              (originalPhotos && prepared.requiresDesktopChannel)) {
            rethrow;
          }
          desktopError = error;
        }
      } else {
        ensureCurrent();
        if (uploadPrepared == null && uploadMobile == null) {
          throw const FeedException(Copy.composerPhotoAccessUnknown);
        }
      }

      if (commentAttachment) await checkMobileAccess();
      ensureCurrent();
      var mobilePrepared = prepared;
      if (prepared.requiresDesktopChannel) {
        final compressed = originalPhotos
            ? null
            : await PhotoUploadProcessor.compressForMobileFallback(
                photo, prepared,
                stripExif: stripExif);
        ensureCurrent();
        if (compressed == null ||
            compressed.size >= PhotoUploadProcessor.defaultMobileLimitBytes) {
          throw desktopError ?? const FeedException(Copy.composerPhotoTooLarge);
        }
        mobilePrepared = compressed;
      }
      return _uploadedPhotoId(await (uploadPrepared != null
          ? uploadPrepared(photo, token,
              preparedBytes: mobilePrepared.bytes,
              preparedFormat: mobilePrepared.format)
          : uploadMobile!(photo, token)));
    } on FeedException {
      rethrow;
    } catch (_) {
      throw const FeedException(Copy.composerPhotoUploadFailed);
    }
  }

  Future<void> setFavorited(String id, bool favorited,
      {String? expectedUid}) async {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(id)) {
      throw const FeedException(Copy.invalidPostId);
    }
    final mobileBefore = generation?.call();
    final desktopBefore = desktopGeneration?.call();
    try {
      await _send(
        favorited ? '/api/statuses/createfav' : '/api/statuses/destroyfav',
        id,
        {'id': id},
        mutation: AppMutationDomain.myFavorites,
        expectedUid: expectedUid,
      );
      return;
    } on FeedException catch (mobileError) {
      final writeJson = desktopPostJson;
      final readDesktop = desktopGetJson;
      if (writeJson == null ||
          readDesktop == null ||
          mobileError.needsSession ||
          mobileError.rateLimited ||
          mobileError.displayMessage ==
              Copy.unableToConfirmTheResultRefreshBefore ||
          const {
            Copy.invalidPostId,
            Copy.pleaseWaitForThePreviousActionTo,
            Copy.yourLoginHasChangedTryAgain,
            Copy.yourLoginHasChangedRefreshToCheck,
            Copy.yourLoginHasChangedTryAgain2,
            Copy.yourLoginHasChangedRefreshToCheck2,
          }.contains(mobileError.displayMessage) ||
          inferredFavoriteStateFromError(mobileError) != null) {
        rethrow;
      }
      if (_sending) {
        throw const FeedException(Copy.pleaseWaitForThePreviousActionTo);
      }
      void checkCurrent() {
        if (generation?.call() != mobileBefore ||
            desktopGeneration?.call() != desktopBefore) {
          throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck2);
        }
      }

      _sending = true;
      try {
        checkCurrent();
        // The desktop write must run as the same account as the mobile session.
        var owner = expectedUid;
        if (owner == null) {
          final mobile = await getJson(Uri.https('m.weibo.cn', '/api/config'));
          checkCurrent();
          requireSuccess(mobile);
          final account = asMap(mobile['data']);
          owner = '${account['uid'] ?? ''}';
          if (weiboFlag(account['login']) != true ||
              !RegExp(r'^[1-9]\d*$').hasMatch(owner)) {
            throw const FeedException(Copy.logInToContinue, needsSession: true);
          }
        }
        final desktopConfig = await readDesktop(
            Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
        checkCurrent();
        if (weiboFlag(desktopConfig['ok']) != true ||
            '${desktopConfig['data']}' != owner) {
          throw const FeedException(Copy.weiboBlockNeedsMatchingDesktopLogin,
              needsSession: true);
        }
        final uri = Uri.https(
            'weibo.com',
            favorited
                ? '/ajax/statuses/createFavorites'
                : '/ajax/statuses/destoryFavorites');
        final result = await writeJson(uri, {'id': id});
        checkCurrent();
        final ok = result['ok'];
        if (ok != 1 && ok != true) {
          final message =
              plainText('${result['msg'] ?? result['message'] ?? ''}');
          throw FeedException(
            message.isEmpty ? Copy.unableToUpdateBookmarkTryAgain : message,
            needsSession: ok == -100 ||
                ok == '-100' ||
                result['url'] != null ||
                message.contains('登录'),
          );
        }
      } on FeedException catch (desktopError) {
        checkCurrent();
        if (desktopError.needsSession &&
            mobileError.message.trim().isNotEmpty) {
          throw mobileError;
        }
        if (desktopError.message.trim().isEmpty) {
          throw FeedException(Copy.unableToUpdateBookmarkTryAgain,
              needsSession: desktopError.needsSession);
        }
        rethrow;
      } finally {
        _sending = false;
      }
      AppMutationBus.instance
          .markDirty(AppMutationDomain.myFavorites, ownerUid: expectedUid);
    }
  }

  Future<void> setLiked(String id, bool liked) => _send(
        liked ? '/api/attitudes/create' : '/api/attitudes/destroy',
        id,
        {'id': id, 'attitude': 'heart'},
        mutation: AppMutationDomain.myLikes,
      );

  String _text(String value) {
    if (value.trim().isEmpty)
      throw const FeedException(Copy.writeACommentFirst);
    return value.trim();
  }

  Future<void> _send(
    String path,
    String? id,
    Map<String, String> fields, {
    AppMutationDomain? mutation,
    List<File> photos = const [],
    String? expectedUid,
    bool originalPhotos = false,
  }) async {
    if (id != null && !RegExp(r'^[1-9]\d*$').hasMatch(id))
      throw const FeedException(Copy.invalidPostId);
    if (id != null) PostDetailCache.shared.invalidatePost(id);
    try {
      await _sendInSession(
          path, fields, mutation, photos, expectedUid, originalPhotos);
    } finally {
      if (id != null) PostDetailCache.shared.invalidatePost(id);
    }
  }

  Future<void> _sendInSession(
    String path,
    Map<String, String> fields,
    AppMutationDomain? mutation,
    List<File> photos,
    String? expectedUid,
    bool originalPhotos,
  ) async {
    await _withPostingSession((token, uid, ensureCurrent) async {
      final ids = await uploadPhotosForSession(
          photos, token, uid, ensureCurrent,
          commentAttachment:
              path == '/api/comments/create' || path == '/api/comments/reply',
          originalPhotos: originalPhotos);
      await _submit(
          path,
          {
            ...fields,
            if (ids.isNotEmpty) 'picId': ids.join(','),
          },
          token,
          ensureCurrent);
      if (mutation != null) {
        AppMutationBus.instance.markDirty(mutation, ownerUid: uid);
      }
    }, expectedUid: expectedUid);
  }

  /// Shares the account guard and single-write lock with all other composers.
  Future<T> withPostingSession<T>(
      Future<T> Function(String token, String uid,
              void Function({bool submitted}) ensureCurrent)
          action,
      {required String expectedUid}) async {
    late T result;
    await _withPostingSession((token, uid, ensureCurrent) async {
      result = await action(token, uid, ensureCurrent);
    }, expectedUid: expectedUid);
    return result;
  }

  Future<List<String>> uploadPhotosForSession(List<File> photos, String token,
      String uid, void Function({bool submitted}) ensureCurrent,
      {bool originalPhotos = false, bool commentAttachment = false}) async {
    if (photos.length > OriginalPostDraft.maxPhotos) {
      throw const FeedException(Copy.composerPhotoUploadFailed);
    }
    if (photos.isEmpty) return const [];
    final attachments = List<File>.of(photos);
    final desktopBefore = desktopGeneration?.call();
    void check({bool submitted = false}) {
      ensureCurrent(submitted: submitted);
      if (uploadDesktopPhoto != null &&
          desktopGeneration?.call() != desktopBefore) {
        throw const FeedException(Copy.yourLoginHasChangedTryAgain);
      }
    }

    Future<bool>? desktopOwnership;
    Future<bool> checkDesktopOwnership() {
      if (desktopGetJson == null) return Future<bool>.value(true);
      return desktopOwnership ??= () async {
        try {
          final desktopConfig = await desktopGetJson!(
              Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
          check();
          return weiboFlag(desktopConfig['ok']) == true &&
              '${desktopConfig['data']}' == uid;
        } on FeedException catch (error) {
          check();
          if (error.rateLimited) rethrow;
          return false;
        } catch (_) {
          check();
          return false;
        }
      }();
    }

    Future<FeedException?>? membership;
    Future<FeedException?> checkMobileMembership() =>
        membership ??= _checkMobilePhotoMembership(uid);

    check();
    final ids = <String>[];
    for (final photo in attachments) {
      ids.add(await _uploadPhoto(photo, token, uid,
          originalPhotos: originalPhotos,
          commentAttachment: commentAttachment,
          ensureCurrent: check,
          checkDesktopOwnership: checkDesktopOwnership,
          checkMobileMembership: checkMobileMembership));
      check();
    }
    return ids;
  }

  Future<void> _withPostingSession(
    Future<void> Function(String, String, void Function({bool submitted}))
        action, {
    String? expectedUid,
  }) async {
    if (_sending)
      throw const FeedException(Copy.pleaseWaitForThePreviousActionTo);
    _sending = true;
    final before = generation?.call();
    void ensureCurrent({bool submitted = false}) {
      if (before != generation?.call()) {
        throw FeedException(submitted
            ? Copy.yourLoginHasChangedRefreshToCheck
            : Copy.yourLoginHasChangedTryAgain);
      }
    }

    try {
      final config = await getJson(Uri.https('m.weibo.cn', '/api/config'));
      requireSuccess(config);
      final data = asMap(config['data']);
      final token = data['st'];
      if (weiboFlag(data['login']) != true ||
          token is! String ||
          token.isEmpty) {
        throw const FeedException(Copy.logInToContinue, needsSession: true);
      }
      final uid = '${data['uid'] ?? ''}';
      if (expectedUid != null && uid != expectedUid) {
        throw const FeedException(Copy.yourLoginHasChangedReopenTheComposer);
      }
      ensureCurrent();
      await action(token, uid, ensureCurrent);
    } finally {
      _sending = false;
    }
  }

  Future<void> _submit(String path, Map<String, String> fields, String token,
      void Function({bool submitted}) ensureCurrent) async {
    ensureCurrent();
    final result =
        await postForm(Uri.https('m.weibo.cn', path), {...fields, 'st': token});
    ensureCurrent(submitted: true);
    if (const {'/api/chat/send', '/api/groupchat/send'}.contains(path) &&
        !const {1, 0, true, false, -100, '-100'}.contains(result['ok'])) {
      throw const FeedException(Copy.deliveryCouldNotBeConfirmedRefreshThe);
    }
    if (result['ok'] != 1 && result['ok'] != true) {
      final failure = _writeFailure(result);
      if (path == '/comments/destroy' && !failure.needsSession) {
        throw _ServerRejectedWrite(failure);
      }
      throw failure;
    }
  }
}
