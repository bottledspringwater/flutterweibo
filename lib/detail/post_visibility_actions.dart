import 'dart:convert';
import 'dart:io';
import '../performance/fast_patterns.dart';
import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import '../session/app_mutation_bus.dart';
import 'original_post_draft.dart';
import 'post_actions.dart';
import 'post_visibility.dart';

class PostVisibilityState {
  PostVisibilityState._(this.api, this.id, this.owner, this.policy, this.post,
      this.signature, this.mobileGeneration, this.desktopGeneration);
  final PostActionsApi api;
  final String id, owner, signature;
  final PostVisibilityPolicy policy;
  final WeiboPost post;
  final int? mobileGeneration, desktopGeneration;
}

extension PostVisibilityActions on PostActionsApi {
  void _visibilityCurrent(int? mobile, int? desktop, {bool submitted = false}) {
    if (mobile != generation?.call() || desktop != desktopGeneration?.call()) {
      throw FeedException(submitted
          ? Copy.postVisibilityUnconfirmed
          : Copy.yourLoginHasChangedTryAgain);
    }
  }

  Future<void> _visibilityIdentity(String owner, void Function() check) async {
    if (desktopGetJson == null ||
        desktopPostForm == null ||
        guardedDesktopPost == null)
      throw const FeedException(Copy.postEditNeedsDesktopSession);
    final identity = await desktopGetJson!(
        Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
    check();
    requireSuccess(identity);
    if ('${identity['data']}' != owner)
      throw const FeedException(Copy.postEditNeedsDesktopSession,
          needsSession: true);
  }

  Future<PostVisibilityState> _visibilitySnapshot(String id, String owner,
      int? mobile, int? desktop, void Function() check) async {
    if (!isPositiveNumericId(id))
      throw const FeedException(Copy.invalidPostId);
    final original =
        await getJson(Uri.https('m.weibo.cn', '/statuses/show', {'id': id}));
    check();
    requireSuccess(original);
    final mobilePost = asMap(original['data']);
    void requireOwner(Map<String, dynamic> post) {
      final user = asMap(post['user']);
      if ('${post['idstr'] ?? post['id']}' != id ||
          '${user['idstr'] ?? user['id']}' != owner)
        throw const FeedException(Copy.ownPostOnly);
    }

    requireOwner(mobilePost);
    await _visibilityIdentity(owner, check);
    final raw = await desktopGetJson!(
        Uri.https('weibo.com', '/ajax/statuses/show', {'id': id}));
    check();
    if (raw.containsKey('ok') && weiboFlag(raw['ok']) != true)
      requireSuccess(raw);
    requireOwner(raw);
    final desktopScope = integer(asMap(raw['visible'])['type']);
    final mobileScope = integer(asMap(mobilePost['visible'])['type']);
    if (desktopScope == null)
      throw const FeedException(Copy.postVisibilityUnavailable);
    if (mobileScope != null && mobileScope != desktopScope)
      throw const FeedException(Copy.postVisibilityChanged);
    final combined = {
      ...mobilePost,
      ...raw,
      if (WeiboPost.fromJson(mobilePost).pinned == true) 'isTop': true
    };
    final policy = PostVisibilityPolicy.fromJson(combined);
    return PostVisibilityState._(
        this,
        id,
        owner,
        policy,
        WeiboPost.fromJson(combined),
        jsonEncode([
          policy.current?.code,
          policy.targets.map((v) => v.code).toList(),
          combined['edit_count']
        ]),
        mobile,
        desktop);
  }

  Future<PostVisibilityState> prepareVisibility(String id,
      {required String expectedUid}) {
    final mobile = generation?.call(), desktop = desktopGeneration?.call();
    return withPostingSession((_, owner, ensureMobile) async {
      void check() {
        ensureMobile();
        _visibilityCurrent(mobile, desktop);
      }

      final state =
          await _visibilitySnapshot(id, owner, mobile, desktop, check);
      if (state.policy.targets.isEmpty)
        throw const FeedException(Copy.postVisibilityUnavailable);
      return state;
    }, expectedUid: expectedUid);
  }

  Future<WeiboPost> changeVisibility(
      PostVisibilityState state, PostVisibility target) async {
    if (!identical(state.api, this))
      throw const FeedException(Copy.postVisibilityChanged);
    _visibilityCurrent(state.mobileGeneration, state.desktopGeneration);
    return withPostingSession((_, owner, ensureMobile) async {
      void check() {
        ensureMobile();
        _visibilityCurrent(state.mobileGeneration, state.desktopGeneration);
      }

      final latest = await _visibilitySnapshot(state.id, owner,
          state.mobileGeneration, state.desktopGeneration, check);
      if (latest.signature != state.signature)
        throw const FeedException(Copy.postVisibilityChanged);
      if (!latest.policy.targets.contains(target))
        throw const FeedException(Copy.postVisibilityUnavailable);
      check();
      final span = DiagnosticLog.app.begin(DiagnosticEvent.postVisibility,
          source: DiagnosticSource.desktop);
      try {
        Map<String, dynamic> response;
        // Errors raised before the request leaves are definite failures; only
        // a possibly-dispatched write is reported as unconfirmed.
        var dispatched = false;
        void beforeSend() {
          check();
          dispatched = true;
        }

        try {
          response = await guardedDesktopPost!(
              Uri.https('weibo.com', '/ajax/statuses/modifyVisible'),
              {'ids': state.id, 'visible': visibilityChangeCode(target)},
              beforeSend);
          ensureMobile(submitted: true);
          _visibilityCurrent(state.mobileGeneration, state.desktopGeneration,
              submitted: true);
        } catch (_) {
          if (!dispatched) rethrow;
          throw const FeedException(Copy.postVisibilityUnconfirmed);
        }
        if (_rejected(response)) requireSuccess(response);
        if (weiboFlag(response['ok']) != true ||
            response['error'] != null && response['error'] != false ||
            asMap(response['data'])['verify'] == true)
          throw const FeedException(Copy.postVisibilityUnconfirmed);
        try {
          final after = await _visibilitySnapshot(state.id, owner,
              state.mobileGeneration, state.desktopGeneration, check);
          if (after.policy.current != target)
            throw const FormatException('Unconfirmed audience');
          span.finish(DiagnosticOutcome.succeeded, count: 1);
          AppMutationBus.instance
              .markDirty(AppMutationDomain.myPosts, ownerUid: owner);
          return after.post;
        } catch (_) {
          throw const FeedException(Copy.postVisibilityUnconfirmed);
        }
      } catch (_) {
        span.finish(DiagnosticOutcome.failed);
        rethrow;
      }
    }, expectedUid: state.owner);
  }

  /// Followers is present in the official desktop publisher, not the H5 UI.
  Future<void> publishToFollowers(String text, List<File> photos,
      {String? expectedUid, bool originalPhotos = false}) async {
    final attachments = List<File>.of(photos);
    final mobile = generation?.call(), desktop = desktopGeneration?.call();
    var owner = expectedUid;
    if (owner == null) {
      final config = await getJson(Uri.https('m.weibo.cn', '/api/config'));
      requireSuccess(config);
      owner = '${asMap(config['data'])['uid'] ?? ''}';
    }
    if (!isPositiveNumericId(owner))
      throw const FeedException(Copy.logInToContinue, needsSession: true);
    late String verifiedOwner;
    await withPostingSession((token, uid, ensureMobile) async {
      verifiedOwner = uid;
      void check() {
        ensureMobile();
        _visibilityCurrent(mobile, desktop);
      }

      check();
      await _visibilityIdentity(uid, check);
      final ids = await uploadPhotosForSession(attachments, token, uid, (
          {bool submitted = false}) {
        ensureMobile(submitted: submitted);
        _visibilityCurrent(mobile, desktop, submitted: submitted);
      }, originalPhotos: originalPhotos);
      if (ids.isNotEmpty) await _visibilityIdentity(uid, check);
      check();
      Map<String, dynamic> response;
      var dispatched = false;
      void beforeSend() {
        check();
        dispatched = true;
      }

      try {
        response = await guardedDesktopPost!(
            Uri.https('weibo.com', '/ajax/statuses/update'),
            {
              'content': text,
              'visible': '10',
              'pic_id': ids.isEmpty
                  ? ''
                  : jsonEncode([
                      for (final id in ids) {'pid': id}
                    ]),
              'share_id': '',
              'media': '',
              'vote': '',
            },
            beforeSend);
        ensureMobile(submitted: true);
        _visibilityCurrent(mobile, desktop, submitted: true);
      } catch (_) {
        if (!dispatched) rethrow;
        throw const FeedException(Copy.postVisibilityUnconfirmed);
      }
      if (_rejected(response)) requireSuccess(response);
      final created = asMap(response['data']);
      final id = '${created['idstr'] ?? created['id'] ?? ''}';
      if (weiboFlag(response['ok']) != true ||
          response['error'] != null && response['error'] != false ||
          created['verify'] == true ||
          !isPositiveNumericId(id))
        throw const FeedException(Copy.postVisibilityUnconfirmed);
      try {
        final after =
            await _visibilitySnapshot(id, uid, mobile, desktop, check);
        if (after.policy.current != PostVisibility.followers)
          throw const FormatException('Unconfirmed followers audience');
      } catch (_) {
        throw const FeedException(Copy.postVisibilityUnconfirmed);
      }
    }, expectedUid: owner);
    AppMutationBus.instance
        .markDirty(AppMutationDomain.myPosts, ownerUid: verifiedOwner);
  }

  static bool _rejected(Map<String, dynamic> response) =>
      weiboFlag(response['ok']) == false ||
      (integer(response['ok']) ?? 0) < 0 ||
      response['url'] != null;
}
