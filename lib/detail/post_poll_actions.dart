import 'package:flutter/foundation.dart';

import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import 'post_actions.dart';
import 'post_detail_api.dart' show PostDetailCache;

class PollVoteStateCache extends ChangeNotifier {
  static final shared = PollVoteStateCache();
  final Map<(int?, int?, String), PostPoll> _updates = {};

  PostPoll? lookup(String? pollId,
          {int? mobileGeneration, int? desktopGeneration}) =>
      pollId == null
          ? null
          : _updates[(mobileGeneration, desktopGeneration, pollId)];

  void record(PostPoll poll, {int? mobileGeneration, int? desktopGeneration}) {
    final id = poll.id;
    if (id == null) return;
    _updates[(mobileGeneration, desktopGeneration, id)] = poll;
    notifyListeners();
  }

  @visibleForTesting
  void clear() {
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
        !poll.options.map((o) => o.id).toSet().containsAll(ids)) {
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
            if (items != null) ...{'vote_items': items, 'ext': '4'}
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
      if (postId != null && RegExp(r'^[1-9]\d*$').hasMatch(postId)) {
        PostDetailCache.shared.invalidatePost(postId);
      }
      return updated;
    }, expectedUid: expectedUid);
  }
}
