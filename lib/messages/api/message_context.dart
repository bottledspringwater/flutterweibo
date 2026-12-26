import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import 'message_models.dart';

/// Shared transport callbacks and per-instance state for one [MessagesApi].
class MessagesApiContext {
  MessagesApiContext({
    required this.getJson,
    required this.getDesktopJson,
    this.expectedUid,
    this.sessionGeneration,
    this.diagnostics,
    this.commentSourceTimeout = const Duration(seconds: 15),
  });

  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final Future<Map<String, dynamic>> Function(Uri) getDesktopJson;
  final String? Function()? expectedUid;
  final Object? Function()? sessionGeneration;
  final DiagnosticLog? diagnostics;
  final Duration commentSourceTimeout;

  /// Last working site per (kind, category); neither site has fixed priority.
  final workingSources = <(MessageKind, Enum), bool>{};

  (String?, Object?) get identity =>
      (expectedUid?.call(), sessionGeneration?.call());

  void ensureCurrent((String?, Object?) expected) {
    if (identity != expected) {
      throw const FeedException(Copy.yourAccountHasChangedRefreshNotifications,
          needsSession: true, kind: FeedErrorKind.accountChanged);
    }
  }
}
