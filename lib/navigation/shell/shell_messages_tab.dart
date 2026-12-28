import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../messages/messages_api.dart';
import '../../messages/messages_page.dart';
import '../../messages/notifications/notification_types.dart';
import '../../messages/notifications/weibo_notification_display.dart';
import '../../ui/app_ui.dart';
import '../tab_swipe_settings.dart';
import 'client_shell_controller.dart';
import 'shell_support_widgets.dart';

extension ShellMessagesTab on ClientShellController {
  MessageKind? get selectedMessageTab =>
      showChats && widget.chatsBuilder != null ? null : notificationKind;

  void ensureSelectedMessageTabVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final tab = selectedMessageTabKey.currentContext;
      if (tab == null) return;
      // The trailing filter can change the horizontal space for the tabs.
      unawaited(Scrollable.ensureVisible(
        tab,
        alignment: .5,
        duration: appReduceMotion(tab)
            ? Duration.zero
            : const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
      ));
    });
  }

  void _selectMessageTab(MessageKind? kind, {bool haptic = true}) {
    if (selectedMessageTab == kind) return;
    if (haptic) unawaited(AppHaptics.selection(context));
    FocusManager.instance.primaryFocus?.unfocus();
    cancelBottomTap();
    editedMessagesTab = true;
    setState(() {
      showChats = kind == null;
      if (kind != null) notificationKind = kind;
    });
    saveLastMessagesTab(kind);
    ensureSelectedMessageTabVisible();
  }

  Widget notificationBody() {
    if (!openedMessages) return const SizedBox.expand();
    return ValueListenableBuilder<bool>(
      valueListenable: TabSwipeSettings.enabled,
      builder: (context, enabled, _) => MessagesTabPages(
        selected: selectedMessageTab,
        hasChats: widget.chatsBuilder != null,
        swipeEnabled: enabled,
        pageProgress: messagePageProgress,
        onSelected: (kind) => _selectMessageTab(kind, haptic: false),
        pageBuilder: (context, kind) => AppRefreshSlot(
          controller: kind == null
              ? chatsRefreshController
              : notificationRefreshControllers[kind]!,
          child: Builder(
            builder: (context) =>
                (kind == null
                    ? widget.chatsBuilder?.call(context, chatsScroll, const [])
                    : widget.notificationFeedBuilder?.call(
                        context,
                        kind,
                        notificationScrolls[kind]!,
                        notificationCategories[kind] ?? 0,
                      )) ??
                const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }

  Widget? markAllReadAction(BuildContext context) {
    final markRead = widget.onMarkNotificationsRead;
    if (markRead == null || !widget.authenticated) return null;
    final strings = shellStrings(context);
    return IconButton(
      icon: const Icon(Icons.done_all_rounded),
      tooltip: strings.notificationsMarkAllRead,
      onPressed: markingNotificationsRead
          ? null
          : () async {
              if (markingNotificationsRead) return;
              setState(() => markingNotificationsRead = true);
              unawaited(AppHaptics.medium(context));
              bool? confirmed;
              try {
                confirmed = await markRead();
              } catch (_) {
                confirmed = false;
              } finally {
                if (mounted) setState(() => markingNotificationsRead = false);
              }
              if (!context.mounted || confirmed == null) return;
              showAppToast(
                context,
                confirmed
                    ? strings.notificationsMarkedRead
                    : strings.notificationsMarkReadFailed,
                tone: confirmed ? AppToastTone.success : AppToastTone.error,
              );
            },
    );
  }

  Widget notificationTopBar(BuildContext context) {
    final kind = notificationKind;
    return MessagesTopBar(
      selected: selectedMessageTab,
      selectedTabKey: selectedMessageTabKey,
      page: messagePageProgress,
      markAllReadAction: markAllReadAction(context),
      hasChats: widget.chatsBuilder != null,
      category: notificationCategories[kind] ?? 0,
      labelBuilder: (kind, label) =>
          kind == null ? _chatBadge(label) : _notificationBadge(kind, label),
      onCategoryChanged: (value) => setNotificationCategory(kind, value),
      onSelected: _selectMessageTab,
      onDoubleTapSelected: () => unawaited(handleTopTabDoubleTap()),
    );
  }

  Widget _notificationBadge(MessageKind kind, Widget label) =>
      WeiboNotificationBadge(
        preferences: widget.notificationPreferences,
        complete: kind != MessageKind.reposts || widget.unread.completeMentions,
        kind: switch (kind) {
          MessageKind.reposts => NotificationKind.mentions,
          MessageKind.comments => NotificationKind.comments,
          MessageKind.likes => NotificationKind.likes,
        },
        count: switch (kind) {
          MessageKind.reposts => widget.unread.mentions,
          MessageKind.comments => widget.unread.comments,
          MessageKind.likes => widget.unread.likes,
        },
        child: label,
      );

  Widget _chatBadge(Widget label) {
    final pending = [
      (NotificationKind.direct, widget.unread.direct),
      (NotificationKind.groups, widget.unread.groups),
    ].where((entry) => (entry.$2 ?? 0) > 0).toList();
    final numbers = [
      for (final entry in pending)
        widget.notificationPreferences?.badgeCount(entry.$1, entry.$2)
    ];
    final number = numbers.any((count) => count == null)
        ? null
        : numbers.fold<int>(0, (sum, count) => sum + count!);
    return AppUnreadBadge(
      isLabelVisible: pending.isNotEmpty,
      count: number,
      child: label,
    );
  }
}
