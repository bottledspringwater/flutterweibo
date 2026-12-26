import '../../ui/app_ui.dart';
import '../../widgets/auto_pagination.dart';
import '../../l10n/ui_text.dart';
import 'package:material_ui/material_ui.dart';
import '../messages_controller.dart';

Widget messagesListFooter(
  MessagesController controller, {
  required bool allowRelogin,
  required VoidCallback onLogin,
}) {
  final needsLogin = allowRelogin && controller.needsSession;
  if (needsLogin && !controller.loading && controller.error != null) {
    return AppStateView(
      title: controller.error!,
      diagnosticTag: controller.errorDiagnosticTag,
      actions: [
        FilledButton(
          onPressed: onLogin,
          child: const UiText(Copy.logInToWeibo),
        ),
        TextButton(
          onPressed: controller.retry,
          child: const UiText(Copy.retry),
        ),
      ],
    );
  }
  return PaginationFooter(
    loading: controller.loading,
    hasMore: controller.hasMore,
    error: controller.error,
    diagnosticTag: controller.errorDiagnosticTag,
    onLoadMore: controller.more,
    onRetry: controller.retry,
    endLabel: controller.items.isEmpty
        ? Copy.noNotificationsYet
        : Copy.youReAllCaughtUp,
    actions: [
      if (needsLogin)
        FilledButton(
          onPressed: onLogin,
          child: const UiText(Copy.logInToWeibo),
        ),
    ],
  );
}
