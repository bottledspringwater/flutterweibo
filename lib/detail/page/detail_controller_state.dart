import 'package:flutterweibo/detail/detail_order_settings.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/diagnostics/diagnostic_log.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/media_saver.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/reading/reading_store.dart';

class DetailEntryState {
  final entries = <DetailEntry>[];
  bool loading = false, attempted = false, hasMore = true;
  bool retryRefresh = false;
  int page = 1;
  DetailOrder order = DetailOrderSettings.commentOrder.value;
  FeedCursor? cursor;
  int requestVersion = 0;
  double offset = 0;
  Object? error;
  String? diagnosticTag;
  bool desktopTried = false;
  String? lastDesktopMaxIdType;
  String? lastMobileMaxIdType;
  String? trendsText;
  int? totalNumber;
  bool foldedLoading = false;
  bool foldedChecked = false;
  int foldedAddedCount = 0;
  Object? foldedError;
  String? foldedDiagnosticTag;

  void resetFoldedState() {
    desktopTried = false;
    lastDesktopMaxIdType = null;
    lastMobileMaxIdType = null;
    trendsText = null;
    totalNumber = null;
    foldedLoading = false;
    foldedChecked = false;
    foldedAddedCount = 0;
    foldedError = null;
    foldedDiagnosticTag = null;
  }
}

typedef DetailInputs = ({
  WeiboPost initial,
  PostDetailApi api,
  DetailTab? notificationTab,
  String? focusParentCommentId,
  MediaSaver Function({bool Function()? isActive})? mediaSaverFactory,
});

WeiboPost resolveDetailPostWithOverlays(
  WeiboPost base,
  ReadingStore? localStore,
  bool? favoriteOverride,
) {
  final audience = localStore?.audiences.value[base.id];
  var value = audience != null &&
          audience.observedAt > (base.visibilityObservedAt ?? 0)
      ? applyPostAudience(base, audience)
      : base;
  final pin = localStore?.pins.value[value.id];
  if (pin != null && pin.observedAt > (value.pinnedObservedAt ?? 0)) {
    value = applyPostPin(value, pin);
  }
  final favorite = localStore?.favorites.value[value.id];
  if (favorite != null &&
      favorite.observedAt > (value.favoritedObservedAt ?? 0)) {
    value = applyPostFavorite(value, favorite);
  }
  if (favoriteOverride case final override? when value.favorited != override) {
    value = applyPostFavorite(
      value,
      (favorited: override, observedAt: value.favoritedObservedAt ?? 0),
    );
  }
  return value;
}

({Object displayMessage, String? diagnosticTag}) classifyDetailError(
  Object error,
  Copy fallbackMessage,
) {
  final classified = classifyUnexpectedError(
    error,
    fallbackMessage: fallbackMessage,
    diagnostics: DiagnosticLog.app,
  );
  return (
    displayMessage: classified.displayMessage,
    diagnosticTag: classified.diagnosticTag,
  );
}
