import 'dart:io';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import 'chat_outbox_store.dart';

enum _Action { retry, copy, delete }

class ChatFailedBubble extends StatelessWidget {
  const ChatFailedBubble({
    super.key,
    required this.item,
    required this.strings,
    required this.onRetry,
    required this.onDelete,
  });

  final ChatFailedMessage item;
  final AppLocalizations strings;
  final Future<void> Function(String) onRetry;
  final Future<void> Function(String) onDelete;

  Future<void> _actions(BuildContext context) async {
    final action = await showAppActionSheet<_Action>(
      context,
      actions: [
        AppSheetAction(
          value: _Action.retry,
          label: strings.chatRetrySend,
          icon: Icons.refresh_rounded,
        ),
        if (item.text.isNotEmpty)
          AppSheetAction(
            value: _Action.copy,
            label: strings.chatCopy,
            icon: Icons.copy_outlined,
          ),
        AppSheetAction(
          value: _Action.delete,
          label: strings.chatDeleteFailedMessage,
          icon: Icons.delete_outline,
          destructive: true,
        ),
      ],
    );
    if (!context.mounted || item.retrying) return;
    switch (action) {
      case _Action.retry:
        await onRetry(item.localId);
      case _Action.copy:
        await Clipboard.setData(ClipboardData(text: item.text));
      case _Action.delete:
        await onDelete(item.localId);
      case null:
        return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final caption = theme.textTheme.bodySmall?.copyWith(color: colors.error);
    final open = item.retrying ? null : () => _actions(context);
    return GestureDetector(
      onLongPress: open,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (item.retrying)
              const Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              IconButton(
                key: ValueKey('chat-failed-retry-${item.localId}'),
                tooltip: strings.chatRetrySend,
                color: colors.error,
                icon: const Icon(Icons.error_outline),
                onPressed: open,
              ),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (item.photoPaths.isNotEmpty)
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final path in item.photoPaths)
                                  Image.file(
                                    File(path),
                                    width: 64,
                                    height: 64,
                                    cacheWidth: 192,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        const Icon(Icons.broken_image_outlined),
                                  ),
                              ],
                            ),
                          ),
                        if (item.fileName case final name?)
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.attach_file),
                            Flexible(child: SafeEmojiText(name)),
                          ]),
                        if (item.text.isNotEmpty)
                          SafeEmojiText(
                            item.text,
                            style: TextStyle(color: colors.onPrimaryContainer),
                          ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: open,
                    child: Text(
                      strings.chatSendFailedTapToRetry,
                      style: caption,
                    ),
                  ),
                  if (item.errorMessage case final error?)
                    UiText(error, style: caption),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
