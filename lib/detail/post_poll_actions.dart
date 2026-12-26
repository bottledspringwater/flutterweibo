import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../performance/fast_patterns.dart';
import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import 'post_actions.dart';
import 'post_detail_api.dart' show PostDetailCache;

class PollVoteStateCache extends ChangeNotifier {
  static final shared = PollVoteStateCache();
  static const maxEntries = 128;
  static const ttl = Duration(minutes: 10);
  final Map<(int?, int?, String), ({PostPoll poll, DateTime recordedAt})>
      _updates = {};

  static Set<String?> _selectedIds(PostPoll poll) =>
      {for (final o in poll.options) if (o.selected) o.id};

  static bool _sameSelectedIds(PostPoll a, PostPoll b) {
    final optionsA = a.options;
    final optionsB = b.options;
    if (optionsA.length == optionsB.length) {
      var sameOrder = true;
      var sameFlags = true;
      for (var i = 0; i < optionsA.length; i++) {
        if (optionsA[i].id != optionsB[i].id) {
          sameOrder = false;
          break;
        }
        if (optionsA[i].selected != optionsB[i].selected) {
          sameFlags = false;
        }
      }
      if (sameOrder && sameFlags) return true;
    }
    return setEquals(_selectedIds(a), _selectedIds(b));
  }

  static bool _sameOptionCounts(PostPoll a, PostPoll b) {
    if (a.participants != b.participants ||
        a.options.length != b.options.length) {
      return false;
    }
    for (var i = 0; i < a.options.length; i++) {
      if (a.options[i].id != b.options[i].id ||
          a.options[i].votes != b.options[i].votes ||
          a.options[i].fraction != b.options[i].fraction) {
        return false;
      }
    }
    return true;
  }

  PostPoll? lookup(String? pollId,
      {int? mobileGeneration, int? desktopGeneration}) {
    if (pollId == null) return null;
    final key = (mobileGeneration, desktopGeneration, pollId);
    final entry = _updates[key];
    if (entry == null) return null;
    if (clock.now().difference(entry.recordedAt) > ttl) {
      _updates.remove(key);
      return null;
    }
    return entry.poll;
  }

  /// Resolves [incoming] against cached local votes, letting fresher server
  /// state (ended poll or updated vote totals matching local selection) win.
  PostPoll resolve(PostPoll incoming,
      {int? mobileGeneration, int? desktopGeneration}) {
    final id = incoming.id;
    final cached = lookup(id,
        mobileGeneration: mobileGeneration,
        desktopGeneration: desktopGeneration);
    if (cached == null) return incoming;
    final serverEnded = incoming.ended == true && cached.ended != true;
    final serverCaughtUpWithNewCounts = !identical(incoming, cached) &&
        incoming.parted == cached.parted &&
        _sameSelectedIds(incoming, cached) &&
        !_sameOptionCounts(incoming, cached);
    if (serverEnded || serverCaughtUpWithNewCounts) {
      _updates.remove((mobileGeneration, desktopGeneration, id!));
      return incoming;
    }
    return cached;
  }

  void record(PostPoll poll, {int? mobileGeneration, int? desktopGeneration}) {
    final id = poll.id;
    if (id == null) return;
    final key = (mobileGeneration, desktopGeneration, id);
    _updates.remove(key);
    _updates[key] = (poll: poll, recordedAt: clock.now());
    while (_updates.length > maxEntries) {
      _updates.remove(_updates.keys.first);
    }
    notifyListeners();
  }

  @visibleForTesting
  void clear() {
    if (_updates.isEmpty) return;
    _updates.clear();
    notifyListeners();
  }
}

extension PostPollActions on PostActionsApi {
  bool get canVotePoll => desktopGetJson != null && desktopPostJson != null;

  Future<PostPoll> submitPollVote(PostPoll poll, List<String> optionIds,
      {String? postId, String? expectedUid}) async {
    final ids = optionIds.toSet();
    if (ids.isEmpty ||
        ids.length != optionIds.length ||
        ids.length < poll.minSelect ||
        ids.length > poll.maxSelect ||
        !ids.every((id) => poll.options.any((o) => o.id == id))) {
      throw const FeedException(Copy.actionFailedCheckTheResultBeforeTrying);
    }
    return _writePoll(poll, postId, expectedUid, items: ids.join(','));
  }

  Future<PostPoll> cancelPollVote(PostPoll poll,
          {String? postId, String? expectedUid}) =>
      _writePoll(poll, postId, expectedUid);

  Future<PostPoll> _writePoll(
      PostPoll poll, String? postId, String? expectedUid,
      {String? items}) async {
    if (!poll.canVoteNatively || poll.ended == true || !canVotePoll) {
      throw const FeedException(Copy.actionFailedCheckTheResultBeforeTrying);
    }
    final desktopBefore = desktopGeneration?.call();
    final mobileBefore = generation?.call();
    // The shared posting lock requires a pinned owner even for anonymous cards.
    if (expectedUid == null) {
      final config = await getJson(Uri.https('m.weibo.cn', '/api/config'));
      requireSuccess(config);
      final data = asMap(config['data']);
      expectedUid = '${data['uid'] ?? ''}';
      if (weiboFlag(data['login']) != true || expectedUid.isEmpty) {
        throw const FeedException(Copy.logInToContinue, needsSession: true);
      }
      if (mobileBefore != generation?.call()) {
        throw const FeedException(Copy.yourLoginHasChangedTryAgain);
      }
    }
    return withPostingSession((_, uid, ensureCurrent) async {
      final config = await desktopGetJson!(
          Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
      ensureCurrent();
      if (desktopBefore != desktopGeneration?.call() ||
          uid.isEmpty ||
          weiboFlag(config['ok']) != true ||
          '${config['data']}' != uid) {
        throw const FeedException(Copy.weiboBlockNeedsMatchingDesktopLogin,
            needsSession: true);
      }
      final res = await desktopPostJson!(
          Uri.https(
              'weibo.com',
              items == null
                  ? '/ajax/statuses/cancelVote'
                  : '/ajax/statuses/setVote'),
          {
            'id': poll.id!,
            if (items != null) 'vote_items': items,
            if (items != null) 'ext': '4',
          });
      ensureCurrent(submitted: true);
      if (desktopBefore != desktopGeneration?.call()) {
        throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck);
      }
      requireSuccess(res);
      final vote = asMap(res['vote_object']);
      final error = plainText('${vote['error_msg'] ?? ''}').trim();
      if (error.isNotEmpty) throw FeedException(error);
      final updated =
          PostPoll.fromVoteObject(vote, fallback: poll, postId: postId);
      if (vote.isEmpty || updated == null || updated.id != poll.id) {
        throw const FeedException(Copy.actionFailedCheckTheResultBeforeTrying);
      }
      PollVoteStateCache.shared.record(updated,
          mobileGeneration: mobileBefore, desktopGeneration: desktopBefore);
      if (postId != null && isPositiveNumericId(postId)) {
        PostDetailCache.shared.invalidatePost(postId);
      }
      return updated;
    }, expectedUid: expectedUid);
  }
}
