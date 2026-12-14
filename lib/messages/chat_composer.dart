import 'dart:io';

import 'package:material_ui/material_ui.dart';
import '../emoji/emoji_picker.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../ui/app_ui.dart';
import 'chat_voice_recorder.dart';

enum ChatAttachmentAction { photo, file }

/// Presentation only: ChatThread retains ownership of drafts and operations.
class ChatComposer extends StatefulWidget {
  const ChatComposer(
      {super.key,
      required this.controller,
      required this.enabled,
      required this.canSend,
      required this.onChanged,
      this.focusNode,
      this.sending = false,
      this.onPickPhoto,
      this.onPickFile,
      this.onRecordVoice,
      this.voiceOwner,
      this.onSend});
  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool enabled, canSend, sending;
  final ValueChanged<String> onChanged;
  final Future<void> Function()? onPickPhoto, onPickFile, onSend;
  final Future<void> Function(File)? onRecordVoice;
  final Object? voiceOwner;
  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  bool _focused = false;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    final available = widget.enabled && !widget.sending;
    const target = Size(44, 44);
    const emojiTarget = Size(42, 42);
    return Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (widget.onPickPhoto != null || widget.onPickFile != null) ...[
            IconButton(
                key: const Key('chat-attachment-menu'),
                tooltip: strings.chatAddAttachment,
                icon: const Icon(Icons.add_rounded, size: 22),
                style: IconButton.styleFrom(
                    minimumSize: target,
                    maximumSize: target,
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: colors.surfaceContainerLow,
                    foregroundColor: colors.onSurfaceVariant,
                    shape: const CircleBorder()),
                onPressed: available
                    ? () async {
                        final action = await showAppActionSheet(
                          context,
                          title: strings.chatAddAttachment,
                          actions: [
                            if (widget.onPickPhoto != null)
                              AppSheetAction(
                                  value: ChatAttachmentAction.photo,
                                  label: strings.chatAttachPhoto,
                                  icon: Icons.image_outlined),
                            if (widget.onPickFile != null)
                              AppSheetAction(
                                  value: ChatAttachmentAction.file,
                                  label: strings.chatAttachFile,
                                  icon: Icons.attach_file),
                          ],
                        );
                        if (!mounted || !widget.enabled || widget.sending) {
                          return;
                        }
                        await switch (action) {
                          ChatAttachmentAction.photo =>
                            widget.onPickPhoto?.call(),
                          ChatAttachmentAction.file =>
                            widget.onPickFile?.call(),
                          null => null,
                        };
                      }
                    : null),
            const SizedBox(width: 6),
          ],
          Expanded(
              child: Focus(
                  onFocusChange: (focused) {
                    if (mounted && focused != _focused)
                      setState(() => _focused = focused);
                  },
                  child: Container(
                      key: const Key('chat-input-shell'),
                      constraints: const BoxConstraints(minHeight: 44),
                      decoration: BoxDecoration(
                          color: colors.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                              color: _focused && available
                                  ? colors.primary.withValues(alpha: .45)
                                  : Colors.transparent)),
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(minHeight: 42),
                                child: Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  heightFactor: 1,
                                  child: TextField(
                                      controller: widget.controller,
                                      focusNode: widget.focusNode,
                                      enabled: available,
                                      minLines: 1,
                                      maxLines: 4,
                                      textAlignVertical:
                                          TextAlignVertical.center,
                                      textInputAction: TextInputAction.newline,
                                      style:
                                          Theme.of(context).textTheme.bodyLarge,
                                      decoration: InputDecoration(
                                          hintText: ui(context, Copy.message),
                                          isDense: true,
                                          filled: false,
                                          border: InputBorder.none,
                                          enabledBorder: InputBorder.none,
                                          focusedBorder: InputBorder.none,
                                          disabledBorder: InputBorder.none,
                                          contentPadding:
                                              const EdgeInsetsDirectional
                                                  .fromSTEB(14, 9, 4, 9)),
                                      onChanged: widget.onChanged),
                                ),
                              ),
                            ),
                            IconButtonTheme(
                                data: IconButtonThemeData(
                                    style: IconButton.styleFrom(
                                        minimumSize: emojiTarget,
                                        maximumSize: emojiTarget,
                                        padding: EdgeInsets.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                        foregroundColor:
                                            colors.onSurfaceVariant)),
                                child: EmojiPickerButton(
                                    controller: widget.controller,
                                    enabled: available,
                                    onChanged: widget.onChanged)),
                          ])))),
          if (widget.onRecordVoice != null)
            IconButton(
              tooltip: strings.chatRecordVoice,
              style: IconButton.styleFrom(
                minimumSize: target,
                maximumSize: target,
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: colors.onSurfaceVariant,
              ),
              onPressed: !available
                  ? null
                  : () async {
                      final owner = widget.voiceOwner;
                      FocusManager.instance.primaryFocus?.unfocus();
                      final file = await showChatVoiceRecorder(context);
                      if (file == null) return;
                      final send = mounted &&
                              widget.enabled &&
                              !widget.sending &&
                              owner == widget.voiceOwner
                          ? widget.onRecordVoice
                          : null;
                      if (send == null) {
                        await deleteChatRecording(file);
                      } else {
                        await send(file);
                      }
                    },
              icon: const Icon(Icons.mic_none_rounded),
            ),
          const SizedBox(width: 6),
          IconButton.filled(
              key: const Key('chat-send'),
              tooltip: ui(context, Copy.sendMessage),
              style: IconButton.styleFrom(
                  minimumSize: target,
                  maximumSize: target,
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: const CircleBorder()),
              onPressed: available && widget.canSend ? widget.onSend : null,
              icon: widget.sending
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.arrow_upward_rounded, size: 22)),
        ]));
  }
}
