import 'dart:async';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import '../../emoji/emoji_text.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../sharing/share_menu.dart';
import '../../ui/app_ui.dart';
import '../chat_api.dart';
import '../chat_group_page.dart';
import '../chat_links.dart';
import '../chat_recall_settings.dart';
import 'chat_shared_helpers.dart';
import 'chat_thread_controller.dart';
import 'chat_thread_media.dart';

enum _ChatMessageAction { copy, recall, reply, react, delete, forward }

Future<bool> confirmChatHistory(BuildContext context) {
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));
  return showAppConfirmDialog(
    context,
    title: strings.refreshMessages,
    message: strings.chatHistoryRefreshWarning,
    cancelLabel: strings.cancel,
    confirmLabel: strings.refresh,
  );
}

class ChatThreadSheets {
  ChatThreadSheets(this.context, this.controller, this.media, this.onReply);
  final BuildContext context;
  final ChatThreadController controller;
  final ChatThreadMedia media;
  final void Function(ChatMessage, List<ChatLink>, AppLocalizations) onReply;
  bool get mounted => controller.mounted;
  void _messageFeedback(Object message,
      {AppToastTone tone = AppToastTone.error}) {
    showAppToast(context, ui(context, message), tone: tone);
  }

  Future<void> openMessageMenu(ChatMessage message) async {
    if (!controller.current || controller.messageActions.contains(message.id))
      return;
    final thread = controller.threadIdentity;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final links = controller.effectiveLinks(message);
    final trimmed = message.text.trim();
    final copyable =
        trimmed.isNotEmpty && !strippedCardPlaceholders.contains(trimmed)
            ? trimmed
            : (links.firstOrNull?.url ?? '');
    var forwardable = copyable;
    if (links.isNotEmpty &&
        (trimmed.isEmpty || isRedundantCardText(trimmed, links))) {
      for (final link in links) {
        final target = unwrapWeiboRedirectUrl(link.url) ?? link.url;
        final postId = sharedWeiboPostId(target);
        if (postId != null) {
          final cached = media.resolvedPost(postId);
          forwardable = weiboNativeChatPostUrl(
                  postId: postId, authorUid: cached?.authorUid) ??
              target;
          break;
        }
      }
    }
    final forward = ShareScope.of(context)?.onSendToChat;
    final remote = controller.config.remote;
    final sentAt = message.sentAt;
    final canRecall = message.mine &&
        remote != null &&
        (sentAt == null ||
            DateTime.now().difference(sentAt) <= const Duration(minutes: 3));
    unawaited(AppHaptics.medium(context));
    final action = await showAppActionSheet<_ChatMessageAction>(
      context,
      actions: [
        if (copyable.isNotEmpty)
          AppSheetAction(
              value: _ChatMessageAction.copy,
              label: strings.chatCopy,
              icon: Icons.copy_outlined),
        if (canRecall)
          AppSheetAction(
              value: _ChatMessageAction.recall,
              destructive: true,
              label: strings.chatRecall,
              icon: Icons.undo_rounded),
        if (remote != null)
          AppSheetAction(
              value: _ChatMessageAction.reply,
              label: strings.reply,
              icon: Icons.reply_rounded),
        if (controller.config.chat.group && remote != null)
          AppSheetAction(
              value: _ChatMessageAction.react,
              label: strings.chatReact,
              icon: Icons.add_reaction_outlined),
        if (forward != null && forwardable.isNotEmpty)
          AppSheetAction(
              value: _ChatMessageAction.forward,
              label: strings.chatForward,
              icon: Icons.forward_outlined),
        if (remote != null)
          AppSheetAction(
              value: _ChatMessageAction.delete,
              label: strings.chatDeleteMessage,
              icon: Icons.delete_outline,
              destructive: true),
      ],
    );
    if (!context.mounted ||
        !mounted ||
        !controller.current ||
        controller.threadIdentity != thread ||
        !controller.hasActiveMessage(message.id)) return;
    try {
      switch (action) {
        case _ChatMessageAction.copy:
          await Clipboard.setData(ClipboardData(text: copyable));
          if (mounted &&
              controller.current &&
              controller.threadIdentity == thread) {
            _messageFeedback(strings.chatCopied, tone: AppToastTone.success);
          }
        case _ChatMessageAction.reply:
          onReply(message, links, strings);
        case _ChatMessageAction.react:
          final name = await _pickReaction(message, strings);
          if (name != null &&
              mounted &&
              controller.current &&
              controller.threadIdentity == thread) {
            await controller.toggleReaction(message, name);
          }
        case _ChatMessageAction.forward:
          await forward!(context, forwardable);
        case _ChatMessageAction.recall:
        case _ChatMessageAction.delete:
          final recall = action == _ChatMessageAction.recall;
          if (recall && !ChatRecallSettings.hasConfirmedOnce) {
            final confirmed = await showAppConfirmDialog(context,
                title: strings.chatRecallConfirmTitle,
                message: strings.chatRecallConfirmMessage,
                cancelLabel: strings.cancel,
                confirmLabel: strings.chatRecall,
                destructive: true);
            if (!confirmed ||
                !mounted ||
                !controller.current ||
                controller.threadIdentity != thread) return;
            unawaited(ChatRecallSettings.markConfirmed());
          } else if (recall) {
            unawaited(AppHaptics.medium(context));
          }
          if (!recall &&
              !await showAppConfirmDialog(
                context,
                title: strings.chatDeleteMessage,
                message: strings.chatDeleteMessageConfirm,
                cancelLabel: strings.cancel,
                confirmLabel: strings.chatDeleteMessage,
                destructive: true,
              )) return;
          if (!mounted ||
              !controller.current ||
              controller.threadIdentity != thread) return;
          await controller.removeMessage(message, recall: recall);
        case null:
          break;
      }
    } catch (error) {
      if (mounted &&
          controller.current &&
          controller.threadIdentity == thread) {
        _messageFeedback(messageActionError(error, Copy.chatActionFailed));
      }
    }
  }

  Future<String?> _pickReaction(ChatMessage message, AppLocalizations strings) {
    final selected = {
      for (final reaction in controller.effectiveReactions(message))
        if (reaction.selected) reaction.name,
    };
    return showAppBottomSheet<String>(
      context,
      title: strings.chatReact,
      builder: (context) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final name in reactionOptions)
              reactionPill(
                context,
                key: ValueKey('chat-react-option-$name'),
                name: name,
                selected: selected.contains(name),
                onTap: () => Navigator.of(context).pop(name),
              ),
          ],
        ),
      ),
    );
  }

  Widget webImSessionBanner(AppLocalizations strings) {
    final action =
        controller.config.onReverifyWebIm ?? controller.config.onOpenSession;
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: AppInlineBanner(
          key: const Key('chat-webim-session-banner'),
          message: strings.chatWebImSessionBanner,
          trailing: action == null
              ? null
              : TextButton(
                  key: const Key('chat-webim-reverify'),
                  style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact),
                  onPressed: controller.reverifyingWebIm
                      ? null
                      : controller.reverifyWebIm,
                  child: Text(strings.chatReverifySession),
                ),
          dismiss: IconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            key: const Key('chat-webim-banner-dismiss'),
            visualDensity: VisualDensity.compact,
            onPressed: controller.dismissWebImBanner,
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ));
  }

  Future<void> showGroupMenu(AppLocalizations strings) async {
    final remote = controller.config.remote;
    if (remote == null) return;
    final thread = controller.threadIdentity;
    final selected = await showAppActionSheet<bool>(
      context,
      actions: [
        AppSheetAction(
          value: true,
          label: strings.chatGroupInfo,
          icon: Icons.group_outlined,
        ),
      ],
    );
    if (selected != true ||
        !mounted ||
        controller.threadIdentity != thread ||
        controller.config.remote != remote) return;
    final left = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ChatGroupPage(api: remote, id: thread.$2),
      ),
    );
    if (left == true && mounted && controller.threadIdentity == thread) {
      Navigator.pop(context, true);
    }
  }
}

Widget reactionPill(
  BuildContext context, {
  required Key key,
  required String name,
  required bool selected,
  int? count,
  VoidCallback? onTap,
}) {
  final colors = Theme.of(context).colorScheme;
  const shape = StadiumBorder();
  return Semantics(
    selected: selected,
    button: onTap != null,
    child: Material(
      color: selected ? colors.primaryContainer : colors.surfaceContainerHigh,
      shape: shape,
      child: InkWell(
        key: key,
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: 8, vertical: count == null ? 10 : 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              EmojiText('[$name]', reading: false),
              if (count != null) Text(' $count'),
            ],
          ),
        ),
      ),
    ),
  );
}
