// Verified against work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js:
// Chaohua page/extend, pn() follow/unfollow, nn() checkin, banner dn() topic
// object binding, and publisher.toolbarPublish()/handlePic(). No mobile write
// route is inferred from a button label or a generic server-supplied scheme.
import 'dart:io';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../detail/post_actions.dart';
import '../detail/original_post_draft.dart';
import '../feed/feed_data.dart';
import '../performance/fast_patterns.dart';
import 'device_timezone.dart';

enum SuperTopicActionFailure {
  unavailable,
  invalidTarget,
  stateChanged,
  permissionDenied,
  resultUnconfirmed,
  invalidContent,
  previousAction,
  sessionChanged,
}

class SuperTopicActionException implements Exception {
  const SuperTopicActionException(this.error,
      {this.serverMessage, this.submitted = false});
  final SuperTopicActionFailure error;
  final String? serverMessage;
  final bool submitted;
}

class SuperTopicActionState {
  SuperTopicActionState._(
      {required this.ownerUid,
      required this.containerId,
      required this.name,
      required this.following,
      required this.checkedIn,
      required this.canFollow,
      required this.canCheckIn,
      required this.canPublish,
      required this.canSyncToProfile,
      required this.api,
      required String timezone,
      this.mobileGeneration,
      this.desktopGeneration})
      : _timezone = timezone;
  final String ownerUid, containerId, name;
  final bool? following, checkedIn;
  final bool canFollow, canCheckIn, canPublish, canSyncToProfile;
  final SuperTopicActionsApi api;
  final int? mobileGeneration, desktopGeneration;
  final String _timezone;
}

class SuperTopicActionResult {
  const SuperTopicActionResult(this.state, {this.postId});
  final SuperTopicActionState state;
  final String? postId;
}

class SuperTopicActions extends InheritedWidget {
  const SuperTopicActions({super.key, required this.api, required super.child});
  final SuperTopicActionsApi api;
  static SuperTopicActionsApi? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SuperTopicActions>()?.api;
  @override
  bool updateShouldNotify(SuperTopicActions oldWidget) => oldWidget.api != api;
}

class SuperTopicActionsApi {
  SuperTopicActionsApi(
      {required this.postActions,
      this.timezone = '',
      this.loadTimezone,
      required this.platform,
      required this.userAgent,
      this.language = 'zh-CN'});
  final PostActionsApi postActions;
  final String timezone, platform, userAgent, language;
  final Future<String> Function()? loadTimezone;

  static final _target = RegExp(r'^100808[0-9a-fA-F]{32}$');
  static final _oidPrefixPattern = RegExp(r'^1022:');

  Future<SuperTopicActionState> readState(String containerId,
      {required String expectedUid}) async {
    if (!_target.hasMatch(containerId)) {
      throw const SuperTopicActionException(
          SuperTopicActionFailure.invalidTarget);
    }
    return _session(expectedUid,
        (token, uid, ensureCurrent) => _read(containerId, uid, ensureCurrent));
  }

  Future<SuperTopicActionResult> setFollowing(
      SuperTopicActionState state, bool following) async {
    _checkSnapshot(state);
    return _session(state.ownerUid, (token, uid, ensureCurrent) async {
      final before = await _read(state.containerId, uid, ensureCurrent);
      if (before.following != state.following || following == state.following) {
        throw const SuperTopicActionException(
            SuperTopicActionFailure.stateChanged);
      }
      if (!before.canFollow) {
        throw const SuperTopicActionException(
            SuperTopicActionFailure.permissionDenied);
      }
      final response = await _write(
          '/ajax_proxy/chaohua/page/${following ? 'follow' : 'unfollow'}',
          {'page_id': state.containerId},
          ensureCurrent);
      final expectedCode = following ? '100000' : '10000';
      if ('${response['code']}' != expectedCode ||
          (following && response['follow_btn_text'] != '已关注')) {
        _resultFailure(response);
      }
      final after = await _readAfter(state.containerId, uid, ensureCurrent);
      if (after.following != following) _resultFailure(response);
      return SuperTopicActionResult(after);
    });
  }

  Future<SuperTopicActionResult> checkIn(SuperTopicActionState state) async {
    _checkSnapshot(state);
    return _session(state.ownerUid, (token, uid, ensureCurrent) async {
      final before = await _read(state.containerId, uid, ensureCurrent);
      if (before.checkedIn != state.checkedIn ||
          before.following != state.following) {
        throw const SuperTopicActionException(
            SuperTopicActionFailure.stateChanged);
      }
      final timezone = before._timezone;
      if (!before.canCheckIn ||
          [timezone, language, platform, userAgent]
              .any((value) => value.trim().isEmpty)) {
        throw const SuperTopicActionException(
            SuperTopicActionFailure.permissionDenied);
      }
      final response = await _write(
          '/ajax_proxy/chaohua/page/checkin',
          {
            'page_id': state.containerId,
            'scene_id': 'pc_checkin',
            'timezone': timezone,
            'lang': language,
            'plat': platform,
            'ua': userAgent,
          },
          ensureCurrent);
      if ('${response['code']}' != '100000') _resultFailure(response);
      final after = await _readAfter(state.containerId, uid, ensureCurrent);
      if (after.checkedIn != true) _resultFailure(response);
      return SuperTopicActionResult(after);
    });
  }

  Future<SuperTopicActionResult> publish(
      SuperTopicActionState state, String text,
      {List<File> photos = const [],
      bool syncToProfile = true,
      bool originalPhotos = false}) async {
    _checkSnapshot(state);
    if ((text.trim().isEmpty && photos.isEmpty) ||
        photos.length > OriginalPostDraft.maxPhotos ||
        text.runes.length > 4700) {
      throw const SuperTopicActionException(
          SuperTopicActionFailure.invalidContent);
    }
    // Capture attachments at invocation, including across asynchronous preflight.
    final attachments = List<File>.of(photos);
    return _session(state.ownerUid, (token, uid, ensureCurrent) async {
      var before = await _read(state.containerId, uid, ensureCurrent);
      void requirePermission() {
        if (!before.canPublish || (syncToProfile && !before.canSyncToProfile)) {
          throw const SuperTopicActionException(
              SuperTopicActionFailure.permissionDenied);
        }
      }

      requirePermission();
      final ids = await postActions.uploadPhotosForSession(
          attachments, token, uid, ensureCurrent,
          originalPhotos: originalPhotos);
      ensureCurrent();
      if (ids.isNotEmpty) {
        // Uploading can take time: don't rely on a capability checked before it.
        before = await _read(state.containerId, uid, ensureCurrent);
        requirePermission();
      }
      final response = await _write(
          '/ajax/statuses/update',
          {
            'content': text.trim().isEmpty ? '分享图片' : text.trim(),
            // The banner's native composer uses this object ID, not a hashtag.
            'topic_id': '1022:${state.containerId}',
            'sync_mblog': syncToProfile ? '1' : '0',
            'visible': '0',
            'pic_id': ids.isEmpty
                ? ''
                : jsonEncode(ids.map((id) => {'pid': id}).toList()),
            'share_id': '', 'media': '', 'vote': '',
          },
          ensureCurrent);
      if (weiboFlag(response['ok']) != true || response['error'] != null) {
        _resultFailure(response);
      }
      final post = asMap(response['data']);
      final postId = '${post['idstr'] ?? post['id'] ?? ''}';
      final author = asMap(post['user']);
      final authorId = '${author['idstr'] ?? author['id'] ?? ''}';
      if (!isPositiveNumericId(postId) ||
          (authorId.isNotEmpty && authorId != uid)) {
        _resultFailure(response);
      }
      return SuperTopicActionResult(before, postId: postId);
    });
  }

  void _checkSnapshot(SuperTopicActionState state) {
    if (!identical(state.api, this) ||
        state.mobileGeneration != postActions.generation?.call() ||
        state.desktopGeneration != postActions.desktopGeneration?.call()) {
      throw const SuperTopicActionException(
          SuperTopicActionFailure.sessionChanged);
    }
  }

  Future<T> _session<T>(
      String expectedUid,
      Future<T> Function(String, String, void Function({bool submitted}))
          action) {
    final read = postActions.desktopGetJson;
    if (read == null ||
        postActions.desktopPostForm == null ||
        !isPositiveNumericId(expectedUid)) {
      throw const SuperTopicActionException(
          SuperTopicActionFailure.unavailable);
    }
    final mobile = postActions.generation?.call();
    final desktop = postActions.desktopGeneration?.call();
    return postActions.withPostingSession((token, uid, ensureMobile) async {
      void ensureCurrent({bool submitted = false}) {
        if (mobile != postActions.generation?.call() ||
            desktop != postActions.desktopGeneration?.call()) {
          throw SuperTopicActionException(
              SuperTopicActionFailure.sessionChanged,
              submitted: submitted);
        }
        ensureMobile(submitted: submitted);
      }

      ensureCurrent();
      final identity = await read(
          Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
      ensureCurrent();
      if (weiboFlag(identity['ok']) != true || '${identity['data']}' != uid) {
        throw const SuperTopicActionException(
            SuperTopicActionFailure.sessionChanged);
      }
      return action(token, uid, ensureCurrent);
    }, expectedUid: expectedUid);
  }

  Future<SuperTopicActionState> _read(String containerId, String ownerUid,
      void Function({bool submitted}) ensureCurrent) async {
    final read = postActions.desktopGetJson!;
    final page = await read(Uri.https('weibo.com', '/ajax_proxy/chaohua/page',
        {'flowId': containerId, 'lcardid': ''}));
    ensureCurrent();
    final header = asMap(page['header']);
    final data = asMap(header['data']);
    final oid = '${data['oid'] ?? ''}'.replaceFirst(_oidPrefixPattern, '');
    final name = data['nick'];
    final items = page['items'];
    if (header['type'] == 'sgPageUnavailable' ||
        oid != containerId ||
        name is! String ||
        name.trim().isEmpty ||
        items is! List) {
      throw const SuperTopicActionException(
          SuperTopicActionFailure.unavailable);
    }
    final extend = await read(Uri.https(
        'weibo.com',
        '/ajax_proxy/chaohua/page/extend',
        {'page_id': containerId, 'show_recommend': '1'}));
    ensureCurrent();
    final following = weiboFlag(extend['is_followed']);
    final checkedIn = weiboFlag(extend['is_checked']);
    // ChaoHua.un() retains information groups only when there are no feeds.
    // Ordinary feeds may be wrapped in arbitrarily nested group.items.
    bool hasFeed(List rows) => rows.any((raw) {
          final row = asMap(raw);
          return row['category'] == 'feed' ||
              (row['category'] == 'group' &&
                  row['items'] is List &&
                  hasFeed(row['items'] as List));
        });
    final grouped = items.any((item) => asMap(item)['category'] == 'group') &&
        !hasFeed(items);
    final noSign = items.any((item) =>
        asMap(item)['category'] == 'card' &&
        '${asMap(asMap(item)['data'])['card_type']}' == '41');
    final actions = !grouped;
    final checkInEligible =
        actions && !noSign && following == true && checkedIn == false;
    final loader = loadTimezone;
    var timezone = this.timezone;
    if (checkInEligible && loader != null) {
      timezone = await loader();
      ensureCurrent();
    }
    final followLabel = extend['follow_btn_text'];
    return SuperTopicActionState._(
      ownerUid: ownerUid,
      containerId: containerId,
      name: name.trim(),
      following: following,
      checkedIn: checkedIn,
      canFollow: actions &&
          following != null &&
          followLabel is String &&
          followLabel.trim().isNotEmpty &&
          followLabel != '申请中',
      canCheckIn: checkInEligible && isValidDeviceTimezone(timezone),
      timezone: timezone,
      canPublish: actions && following == true,
      canSyncToProfile: actions && following == true,
      api: this,
      mobileGeneration: postActions.generation?.call(),
      desktopGeneration: postActions.desktopGeneration?.call(),
    );
  }

  Future<SuperTopicActionState> _readAfter(String containerId, String uid,
      void Function({bool submitted}) ensureCurrent) async {
    try {
      return await _read(containerId, uid,
          ({bool submitted = false}) => ensureCurrent(submitted: true));
    } on SuperTopicActionException catch (error) {
      if (error.error == SuperTopicActionFailure.sessionChanged) rethrow;
      throw const SuperTopicActionException(
          SuperTopicActionFailure.resultUnconfirmed,
          submitted: true);
    } catch (_) {
      throw const SuperTopicActionException(
          SuperTopicActionFailure.resultUnconfirmed,
          submitted: true);
    }
  }

  Future<Map<String, dynamic>> _write(String path, Map<String, String> fields,
      void Function({bool submitted}) ensureCurrent) async {
    ensureCurrent();
    late Map<String, dynamic> result;
    try {
      // Exactly one attempt. A lost response may still have changed server state.
      result = await postActions.desktopPostForm!(
          Uri.https('weibo.com', path), fields);
    } catch (_) {
      ensureCurrent(submitted: true);
      throw const SuperTopicActionException(
          SuperTopicActionFailure.resultUnconfirmed,
          submitted: true);
    }
    ensureCurrent(submitted: true);
    if ('${result['scheme'] ?? ''}'.isNotEmpty) _resultFailure(result);
    return result;
  }

  Never _resultFailure(Map<String, dynamic> response) {
    final message =
        plainText('${response['msg'] ?? response['message'] ?? ''}');
    final code = '${response['code'] ?? ''}';
    final rejected = (code.isNotEmpty && code != '100000' && code != '10000') ||
        weiboFlag(response['ok']) == false ||
        (response['error'] != null && '${response['error']}'.isNotEmpty);
    throw SuperTopicActionException(
        rejected
            ? SuperTopicActionFailure.permissionDenied
            : SuperTopicActionFailure.resultUnconfirmed,
        serverMessage: message.isEmpty ? null : message,
        submitted: true);
  }
}
