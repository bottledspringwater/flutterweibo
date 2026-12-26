import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/detail/page/numeric_id.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/ui/app_ui.dart';

Future<void> loadDetailOwnerUid(
  PostActionsApi actions, {
  required bool Function() isMounted,
  required void Function(String uid) onResolved,
}) async {
  final generation = actions.generation?.call();
  try {
    final json = await actions.getJson(Uri.https('m.weibo.cn', '/api/config'));
    final data = asMap(json['data']);
    final uid = '${data['uid'] ?? ''}';
    if (isMounted() &&
        generation == actions.generation?.call() &&
        weiboFlag(data['login']) == true &&
        isPositiveDecimalId(uid)) {
      onResolved(uid);
    }
  } catch (_) {
    // Read-only and unknown-identity views never offer ownership actions.
  }
}

void syncFetchedDetailPostToStore({
  required ReadingStore? store,
  required PostDetail detail,
  required WeiboPost initialPost,
  required bool favoriteVersionMatches,
  required int fetchStartedAt,
  required bool historyRecorded,
  required VoidCallback markHistoryRecorded,
}) {
  if (store?.owner.value case final uid?) {
    if (!identical(detail.post, initialPost) &&
        detail.favorited != null &&
        favoriteVersionMatches) {
      store!.recordFavorite(
        uid,
        detail.post.id,
        detail.favorited!,
        observedAt: fetchStartedAt,
      );
    }
    if (!historyRecorded && detail.post.authorUid?.trim() != uid) {
      markHistoryRecorded();
      unawaited(store!.record(uid, detail.post));
    } else {
      markHistoryRecorded();
      unawaited(store!.updatePost(uid, detail.post).catchError((Object _) {}));
    }
  }
}

Future<void> jumpToDetailNotificationKey({
  required GlobalKey notificationKey,
  required bool Function() isMounted,
  required void Function(VoidCallback) update,
  required VoidCallback clearDeferredTarget,
  required ValueChanged<bool> setHighlight,
  required ValueChanged<bool> setRevealing,
  required Timer? Function() getHighlightTimer,
  required ValueChanged<Timer?> setHighlightTimer,
}) async {
  final targetContext = notificationKey.currentContext;
  if (!isMounted() || targetContext == null) return;
  update(() {
    clearDeferredTarget();
    setHighlight(true);
  });
  setRevealing(true);
  try {
    await Scrollable.ensureVisible(
      targetContext,
      alignment: .12,
      duration: appReduceMotion(targetContext)
          ? Duration.zero
          : const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  } finally {
    setRevealing(false);
  }
  if (!isMounted()) return;
  getHighlightTimer()?.cancel();
  setHighlightTimer(Timer(const Duration(seconds: 2), () {
    if (isMounted()) update(() => setHighlight(false));
  }));
}

Future<void> revealDetailNotification({
  required DetailTab targetTab,
  required Future<void> post,
  required Future<void> entries,
  required ValueNotifier<int> userScrolls,
  required DetailTab Function() getSelected,
  required GlobalKey notificationKey,
  required bool Function() isMounted,
  required void Function(VoidCallback) update,
  required void Function(DetailTab tab, VoidCallback jump) deferTarget,
  required VoidCallback onJump,
}) async {
  final initialScrolls = userScrolls.value;
  await Future.wait([post, entries]);
  if (!isMounted() || getSelected() != targetTab) return;
  if (userScrolls.value != initialScrolls) {
    update(() => deferTarget(targetTab, onJump));
    return;
  }
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!isMounted() ||
        notificationKey.currentContext == null ||
        getSelected() != targetTab) {
      return;
    }
    if (userScrolls.value != initialScrolls) {
      update(() => deferTarget(targetTab, onJump));
      return;
    }
    onJump();
  });
  WidgetsBinding.instance.ensureVisualUpdate();
}
