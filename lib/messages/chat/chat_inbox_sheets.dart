import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import '../chat_api.dart';
import '../chat_group_composer.dart';
import '../chat_remote_api.dart';
import 'chat_conversation_prefs.dart';
import 'chat_shared_helpers.dart';

enum _ConversationAction { pin, read, mute, delete }

Future<void> showChatInboxConversationMenu(
  BuildContext context, {
  required ChatConversation chat,
  required ChatConversationPrefs prefs,
  required ChatRemoteApi? remote,
  required VoidCallback onMarkedRead,
  required VoidCallback onMuteChanged,
  required VoidCallback onDeleted,
}) async {
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));
  final muted = prefs.isMuted(chat);
  final action = await showAppActionSheet<_ConversationAction>(
    context,
    title: localizeChatFallback(context, chat.title),
    actions: [
      AppSheetAction(
        value: _ConversationAction.pin,
        label: prefs.isPinned(chat)
            ? strings.chatUnpinConversation
            : strings.chatPinConversation,
        icon: Icons.push_pin_outlined,
      ),
      if (chat.unread > 0 && remote != null)
        AppSheetAction(
          value: _ConversationAction.read,
          label: strings.chatMarkConversationRead,
          icon: Icons.mark_chat_read_outlined,
        ),
      AppSheetAction(
        value: _ConversationAction.mute,
        label: muted
            ? strings.chatUnmuteConversation
            : strings.chatMuteConversation,
        icon: muted
            ? Icons.notifications_active_outlined
            : Icons.notifications_off_outlined,
      ),
      if (chat.group || remote != null)
        AppSheetAction(
          value: _ConversationAction.delete,
          label: strings.chatDeleteConversation,
          icon: Icons.delete_outline,
          destructive: true,
        ),
    ],
  );
  if (!context.mounted || action == null || remote?.isCurrent?.call() == false)
    return;
  try {
    switch (action) {
      case _ConversationAction.pin:
        AppHaptics.selection(context);
        await prefs.togglePin(chat);
      case _ConversationAction.read:
        if (remote == null) return;
        if (chat.group) {
          await remote.clearGroupUnread(chat.id);
        } else if (chat.request) {
          await remote.clearUnfollowUnread(chat.id);
        } else {
          await remote.clearDirectUnread(chat.id);
        }
        if (context.mounted) onMarkedRead();
      case _ConversationAction.mute:
        await prefs.toggleMute(chat);
        if (context.mounted) onMuteChanged();
      case _ConversationAction.delete:
        final accepted = await showAppConfirmDialog(
          context,
          title: strings.chatDeleteConversation,
          message: chat.group
              ? strings.chatRemoveFromListConfirm
              : strings.chatDeleteConversationConfirm,
          cancelLabel: strings.cancel,
          confirmLabel: strings.chatDeleteConversation,
          destructive: true,
        );
        if (!context.mounted || !accepted || remote?.isCurrent?.call() == false)
          return;
        if (chat.group) {
          await prefs.hideConversation(chat);
        } else {
          if (remote == null) return;
          await remote.deleteDirectConversation(chat.id, request: chat.request);
        }
        if (context.mounted) onDeleted();
    }
  } catch (error) {
    if (!context.mounted) return;
    final message = error is ChatRemoteException
        ? error.messageKey
        : Copy.unableToLoadPleaseTryAgainLater;
    showAppToast(context, ui(context, message), tone: AppToastTone.error);
  }
}

Future<void> startNewChatFromInbox(
  BuildContext context, {
  required ChatRemoteApi remote,
  required Future<void> Function(ChatConversation) openConversation,
}) async {
  final result = await ChatGroupComposer.openComposer(context, remote);
  if (!context.mounted || result == null || remote.isCurrent?.call() == false)
    return;
  final member = result.directMember;
  final group = result.group;
  if (member == null && group == null) return;
  await openConversation((
    id: member?.id ?? group!.id,
    group: member == null,
    request: false,
    title: member?.name ?? group!.name,
    preview: '',
    unread: 0,
    avatar: member?.avatar ?? group?.avatar,
    ext: null,
  ));
}
