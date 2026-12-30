import '../performance/fast_patterns.dart';
import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import '../feed/post_snapshot.dart';
import '../l10n/copy.dart';
import '../session/app_mutation_bus.dart';
import 'post_actions.dart';

class PostPinResult {
  const PostPinResult(
      {required this.post,
      required this.pins,
      required this.observedAt,
      this.mobileGeneration,
      this.desktopGeneration});
  final WeiboPost post;
  final Map<String, bool> pins;
  final int observedAt;
  final int? mobileGeneration, desktopGeneration;
}

class _PinSnapshot {
  const _PinSnapshot(this.post, this.pins);
  final WeiboPost post;
  final Set<String> pins;
}

extension PostPinActions on PostActionsApi {
  /// Only the unfiltered first profile page is a complete pin-set observation.
  /// Feed/detail flags can describe placement rather than profile pin state.
  Future<Set<String>> readProfilePins(String owner,
      {Future<Map<String, dynamic>> Function(Uri)? readProfile}) async {
    if (!isPositiveNumericId(owner))
      throw const FeedException(Copy.invalidUserId);
    final read = readProfile ?? desktopGetJson;
    if (read == null) throw const FeedException(Copy.postPinNeedsDesktop);
    final mobile = generation?.call(), desktop = desktopGeneration?.call();
    final profile = await read(Uri.https('weibo.com', '/ajax/statuses/mymblog',
        {'uid': owner, 'page': '1', 'feature': '0'}));
    if (mobile != generation?.call() || desktop != desktopGeneration?.call())
      throw const FeedException(Copy.yourLoginHasChangedTryAgain);
    requireSuccess(profile);
    final rows = asMap(profile['data'])['list'];
    if (rows is! List || rows.isEmpty || rows.length > 100)
      throw const FeedException(Copy.postPinUnavailable);
    final pins = <String>{};
    for (final row in rows) {
      final raw = asMap(row), user = asMap(asMap(row)['user']);
      final id = '${raw['idstr'] ?? raw['id'] ?? ''}';
      if ('${user['idstr'] ?? user['id']}' != owner) {
        if (plainText('${asMap(raw['title'])['text'] ?? ''}').contains('赞过'))
          continue;
        throw const FeedException(Copy.postPinUnavailable);
      }
      if (!isPositiveNumericId(id))
        throw const FeedException(Copy.postPinUnavailable);
      for (final key in ['isTop', 'is_top']) {
        if (raw.containsKey(key) && weiboFlag(raw[key]) == null)
          throw const FeedException(Copy.postPinUnavailable);
      }
      final a = weiboFlag(raw['isTop']), b = weiboFlag(raw['is_top']);
      if (a != null && b != null && a != b)
        throw const FeedException(Copy.postPinUnavailable);
      if (WeiboPost.fromJson(raw).pinned == true) pins.add(id);
    }
    return Set.unmodifiable(pins);
  }

  Future<_PinSnapshot> _pinSnapshot(
      String id, String owner, void Function() check) async {
    final read = desktopGetJson;
    if (read == null || guardedDesktopPost == null) {
      throw const FeedException(Copy.postPinNeedsDesktop, needsSession: true);
    }
    final identity = await read(
        Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
    check();
    requireSuccess(identity);
    if ('${identity['data']}' != owner) {
      throw const FeedException(Copy.postPinNeedsDesktop, needsSession: true);
    }
    final mobile =
        await getJson(Uri.https('m.weibo.cn', '/statuses/show', {'id': id}));
    check();
    requireSuccess(mobile);
    final original = asMap(mobile['data']);
    final desktop =
        await read(Uri.https('weibo.com', '/ajax/statuses/show', {'id': id}));
    check();
    if (desktop.containsKey('ok')) requireSuccess(desktop);
    final current = desktop['data'] is Map &&
            !desktop.containsKey('id') &&
            !desktop.containsKey('idstr')
        ? asMap(desktop['data'])
        : desktop;
    void own(Map<String, dynamic> raw, String expected) {
      final user = asMap(raw['user']);
      if ('${raw['idstr'] ?? raw['id']}' != expected ||
          '${user['idstr'] ?? user['id']}' != owner)
        throw const FeedException(Copy.ownPostOnly);
    }

    own(original, id);
    own(current, id);
    final mobileScope = integer(asMap(original['visible'])['type']);
    final desktopScope = integer(asMap(current['visible'])['type']);
    if (mobileScope != null &&
        desktopScope != null &&
        mobileScope != desktopScope) {
      throw const FeedException(Copy.postPinUnavailable);
    }
    final pins = await readProfilePins(owner);
    check();
    final post = WeiboPost.fromJson({
      ...original,
      ...current,
      if (desktopScope == null && mobileScope != null)
        'visible': original['visible']
    });
    return _PinSnapshot(post, Set.unmodifiable(pins));
  }

  Future<PostPinResult> setPinned(String id, bool pinned,
      {required String expectedUid}) async {
    if (!isPositiveNumericId(id)) throw const FeedException(Copy.invalidPostId);
    final mobile = generation?.call(), desktop = desktopGeneration?.call();
    final span = DiagnosticLog.app.begin(DiagnosticEvent.postPin,
        source: DiagnosticSource.desktop,
        target: pinned ? DiagnosticTarget.pinPost : DiagnosticTarget.unpinPost);
    try {
      return await withPostingSession((_, owner, ensureMobile) async {
        void check({bool submitted = false}) {
          ensureMobile(submitted: submitted);
          if (mobile != generation?.call() ||
              desktop != desktopGeneration?.call()) {
            throw FeedException(submitted
                ? Copy.postPinUnconfirmed
                : Copy.yourLoginHasChangedTryAgain);
          }
        }

        final before = await _pinSnapshot(id, owner, check);
        final wasPinned = before.pins.contains(id);
        if (pinned && !wasPinned && before.post.visibilityType != 0) {
          throw const FeedException(Copy.postPinPublicOnly);
        }
        var after = before;
        if (wasPinned != pinned) {
          var dispatched = false;
          Map<String, dynamic> response;
          try {
            response = await guardedDesktopPost!(
                Uri.https(
                    'weibo.com',
                    pinned
                        ? '/ajax/statuses/setTopStatus'
                        : '/ajax/statuses/cancelTopStatus'),
                {'mid': id}, () {
              check();
              dispatched = true;
            });
            check(submitted: true);
          } catch (_) {
            if (!dispatched) rethrow;
            throw const FeedException(Copy.postPinUnconfirmed);
          }
          if (weiboFlag(response['ok']) == false ||
              (integer(response['ok']) ?? 0) < 0) {
            if (response['ok'] == -100 || response['url'] != null) {
              throw const FeedException(
                  Copy.pleaseLogInAgainOrCompleteVerification,
                  needsSession: true);
            }
            final message =
                plainText('${response['msg'] ?? response['message'] ?? ''}')
                    .trim();
            throw FeedException(message.isEmpty || message.length > 180
                ? Copy.postPinUnavailable
                : message);
          }
          if (weiboFlag(response['ok']) != true ||
              weiboFlag(response['result']) != true ||
              response['error'] != null && response['error'] != false ||
              asMap(response['data'])['verify'] == true) {
            throw const FeedException(Copy.postPinUnconfirmed);
          }
          try {
            after = await _pinSnapshot(id, owner, () {
              check(submitted: true);
            });
            if (after.pins.contains(id) != pinned)
              throw const FormatException('Pin readback mismatch');
          } catch (_) {
            throw const FeedException(Copy.postPinUnconfirmed);
          }
        }
        check(submitted: wasPinned != pinned);
        final observedAt = DateTime.now().microsecondsSinceEpoch;
        final result = PostPinResult(
            post: applyPostPin(
                after.post, (pinned: pinned, observedAt: observedAt)),
            pins: Map.unmodifiable({
              id: pinned,
              for (final key in after.pins) key: true,
              for (final key in before.pins.difference(after.pins)) key: false
            }),
            observedAt: observedAt,
            mobileGeneration: mobile,
            desktopGeneration: desktop);
        span.finish(DiagnosticOutcome.succeeded,
            count: wasPinned == pinned ? 0 : 1);
        if (wasPinned != pinned) {
          AppMutationBus.instance
              .markDirty(AppMutationDomain.myPosts, ownerUid: owner);
        }
        return result;
      }, expectedUid: expectedUid);
    } catch (error) {
      span.finish(error is FeedException && error.needsSession
          ? DiagnosticOutcome.needsSession
          : DiagnosticOutcome.failed);
      rethrow;
    }
  }
}
