import 'package:material_ui/material_ui.dart';

import '../../detail/original_post_draft.dart';
import '../../feed/feed_data.dart';
import '../../l10n/ui_text.dart';
import '../supertopic_actions.dart';
import '../supertopic_api.dart';

typedef SuperTopicDraftStoreFactory = OriginalPostDraftStore Function(
    String containerId);

String cursorKey(FeedCursor cursor) {
  final keys = cursor.parameters.keys.toList()..sort();
  return Uri(queryParameters: {
    for (final key in keys) key: cursor.parameters[key]!,
  }).query;
}

Object actionMessage(Object error) {
  if (error is FeedException) return error.displayMessage;
  if (error is! SuperTopicActionException)
    return Copy.superTopicActionUnavailable;
  final serverMessage = plainText(error.serverMessage ?? '').trim();
  if (error.error == SuperTopicActionFailure.permissionDenied &&
      serverMessage.isNotEmpty) {
    return serverMessage;
  }
  if (error.submitted ||
      error.error == SuperTopicActionFailure.resultUnconfirmed ||
      error.error == SuperTopicActionFailure.previousAction) {
    return Copy.actionFailedCheckTheResultBeforeTrying;
  }
  if (error.error == SuperTopicActionFailure.sessionChanged) {
    return Copy.yourLoginHasChangedReopenTheComposer;
  }
  if (serverMessage.isNotEmpty) return serverMessage;
  return Copy.superTopicActionUnavailable;
}

class TopicListState {
  final topics = <String, SuperTopicSummary>{};
  final seenCursors = <String>{};
  FeedCursor? next;
  bool loading = false, attempted = false, offline = false;
  bool retryReset = true;
  int revision = 0;
  Object? error;
  String? errorDiagnosticTag;
}

class TopicFeedState {
  SuperTopicPage? page;
  final posts = <String, WeiboPost>{};
  final images = <String, PostImage>{};
  final seenCursors = <String>{};
  FeedCursor? next;
  bool loading = false, attempted = false, offline = false;
  bool retryReset = true;
  int revision = 0;
  Object? error;
  String? errorDiagnosticTag;
}

class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});
  @override
  Widget build(BuildContext context) => const Padding(
      padding: EdgeInsets.all(8), child: UiText(Copy.superTopicOffline));
}
