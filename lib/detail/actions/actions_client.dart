import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../performance/fast_patterns.dart';
import '../../session/app_mutation_bus.dart';
import '../api/detail_cache.dart';
import '../original_post_draft.dart';
import '../post_visibility_actions.dart';
import 'action_session.dart';
import 'action_transport.dart';
import 'edit_actions.dart';
import 'photo_actions.dart';
import 'profile_actions.dart';

final _lineBreak = RegExp(r'[\r\n]');

class PostActions extends InheritedWidget {
  const PostActions({super.key, required this.api, required super.child});
  final PostActionsApi api;
  static PostActionsApi? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PostActions>()?.api;
  @override
  bool updateShouldNotify(PostActions oldWidget) => oldWidget.api != api;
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

class PostActionsApi extends ActionTransport {
  PostActionsApi(
      {required super.getJson,
      required super.postForm,
      super.generation,
      super.desktopGetJson,
      super.desktopPostForm,
      super.desktopPostJson,
      super.guardedDesktopPost,
      super.desktopGeneration,
      super.uploadPostPhoto,
      super.uploadPreparedPostPhoto,
      super.uploadDesktopPhoto,
      super.uploadChatPhoto});

  late final _session = ActionSession(this);

  Future<UserFollowState> readFollowState(String target,
          {Future<Map<String, dynamic>> Function(Uri)? readProfile}) =>
      _session.readFollowState(target, readProfile: readProfile);

  Future<UserFollowState> setFollowing(String target, bool following,
          {required String expectedUid, required bool expectedFollowing}) =>
      _session.setFollowing(target, following,
          expectedUid: expectedUid, expectedFollowing: expectedFollowing);

  Future<ProfileBlockState> readBlockState(String uid,
          {Future<Map<String, dynamic>> Function(Uri)? readProfile}) =>
      _session.readBlockState(uid, readProfile: readProfile);

  Future<({String owner, List<BlockedUser> users, bool more})> blockedUsers(
          int page,
          {String? expectedOwner}) =>
      _session.blockedUsers(page, expectedOwner: expectedOwner);

  Future<void> blockUser(String uid, {String? expectedOwner}) =>
      _session.blockUser(uid, expectedOwner: expectedOwner);

  Future<void> unblockUser(
          {String? uid, String? screenName, required String expectedOwner}) =>
      _session.unblockUser(
          uid: uid, screenName: screenName, expectedOwner: expectedOwner);

  Future<void> deletePost(String id, {required String expectedUid}) =>
      _session.deletePost(id, expectedUid: expectedUid);

  Future<PostEditDraft> prepareEdit(String id, {required String expectedUid}) =>
      _session.prepareEdit(id, expectedUid: expectedUid);

  Future<void> editPost(PostEditDraft draft, String text) =>
      _session.editPost(draft, text);

  Future<void> checkPhotoAccess(
          {String? expectedUid, bool commentAttachment = false}) =>
      _session.checkPhotoAccess(
          expectedUid: expectedUid, commentAttachment: commentAttachment);

  Future<List<String>> uploadPhotosForSession(List<File> photos, String token,
          String uid, void Function({bool submitted}) ensureCurrent,
          {bool originalPhotos = false, bool commentAttachment = false}) =>
      _session.uploadPhotosForSession(photos, token, uid, ensureCurrent,
          originalPhotos: originalPhotos, commentAttachment: commentAttachment);

  /// Submits Weibo's official "not interested" feedback for a feed post whose
  /// server payload supplied [WeiboPost.negativeFeedback].
  Future<void> submitNotInterested(WeiboPost post) async {
    final feedback = post.negativeFeedback;
    final writeJson = desktopPostJson;
    if (feedback == null ||
        writeJson == null ||
        !isPositiveNumericId(post.id)) {
      throw const FeedException(Copy.actionFailedCheckTheResultBeforeTrying);
    }
    if (_session.sending) {
      throw const FeedException(Copy.pleaseWaitForThePreviousActionTo);
    }
    _session.sending = true;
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
            if (res.containsKey('ok') &&
                res['ok'] != 1 &&
                res['ok'] != '1' &&
                res['ok'] != true) {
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
      _session.sending = false;
    }
  }

  Future<void> sendChat(String id, String text,
      {required bool group, File? photo, String? expectedUid}) async {
    if (!isPositiveNumericId(id)) throw const FeedException(Copy.invalidPostId);
    if (photo == null) {
      return _send(group ? '/api/groupchat/send' : '/api/chat/send', id,
          {group ? 'gid' : 'uid': id, 'content': _session.checkedText(text)},
          expectedUid: expectedUid);
    }
    if (uploadChatPhoto == null)
      throw const FeedException(Copy.composerPhotoUploadFailed);
    await _session.runPostingSession((token, uid, ensureCurrent) async {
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
            fid.contains(_lineBreak)) {
          throw const FeedException(Copy.composerPhotoUploadFailed);
        }
        return fid;
      });
      await _chatPhotoOperation(
          DiagnosticEvent.chatPhotoSend,
          () => _session.submit(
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
    final content = photos.isNotEmpty && text.trim().isEmpty
        ? '分享图片'
        : _session.checkedText(text);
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
    if (!isPositiveNumericId(commentId)) {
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
      photo != null && text.trim().isEmpty
          ? '图片评论'
          : _session.checkedText(text);

  Future<void> repost(String id, String text,
          {File? photo, String? expectedUid, bool originalPhotos = false}) =>
      _send('/api/statuses/repost', id,
          {'mid': id, 'content': text.trim().isEmpty ? '转发微博' : text.trim()},
          mutation: AppMutationDomain.myPosts,
          photos: [if (photo != null) photo],
          originalPhotos: originalPhotos,
          expectedUid: expectedUid);

  Future<void> setCommentLiked(String id, bool liked) async {
    if (!isPositiveNumericId(id)) {
      throw const FeedException(Copy.invalidCommentId);
    }
    await _send(liked ? '/api/likes/update' : '/api/likes/destroy', id,
        {'id': id, 'type': 'comment'});
  }

  Future<void> deleteComment(String commentId,
      {required String expectedUid}) async {
    if (!isPositiveNumericId(commentId)) {
      throw const FeedException(Copy.invalidCommentId);
    }
    final desktopBefore = desktopGeneration?.call();
    late String owner;
    await _session.runPostingSession((token, uid, ensureCurrent) async {
      owner = uid;
      try {
        await _session.submit(
            '/comments/destroy', {'cid': commentId}, token, ensureCurrent);
      } on ServerRejectedWrite catch (rejected) {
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
          throw _session.writeFailure(res);
        }
      }
    }, expectedUid: expectedUid);
    AppMutationBus.instance
        .markDirty(AppMutationDomain.myComments, ownerUid: owner);
  }

  Future<void> setFavorited(String id, bool favorited,
      {String? expectedUid}) async {
    if (!isPositiveNumericId(id)) {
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
      if (_session.sending) {
        throw const FeedException(Copy.pleaseWaitForThePreviousActionTo);
      }
      void checkCurrent() {
        if (generation?.call() != mobileBefore ||
            desktopGeneration?.call() != desktopBefore) {
          throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck2);
        }
      }

      _session.sending = true;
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
              !isPositiveNumericId(owner)) {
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
        _session.sending = false;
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

  Future<void> _send(
    String path,
    String? id,
    Map<String, String> fields, {
    AppMutationDomain? mutation,
    List<File> photos = const [],
    String? expectedUid,
    bool originalPhotos = false,
  }) async {
    if (id != null && !isPositiveNumericId(id))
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
    await _session.runPostingSession((token, uid, ensureCurrent) async {
      final ids = await uploadPhotosForSession(
          photos, token, uid, ensureCurrent,
          commentAttachment:
              path == '/api/comments/create' || path == '/api/comments/reply',
          originalPhotos: originalPhotos);
      await _session.submit(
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
    await _session.runPostingSession((token, uid, ensureCurrent) async {
      result = await action(token, uid, ensureCurrent);
    }, expectedUid: expectedUid);
    return result;
  }
}
