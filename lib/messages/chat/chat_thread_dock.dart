import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import '../chat_api.dart';
import '../chat_composer.dart';
import 'chat_thread_controller.dart';

class ChatThreadDock extends StatelessWidget {
  const ChatThreadDock(
      {super.key,
      required this.controller,
      required this.api,
      required this.strings,
      required this.onChanged,
      this.replyPreview});
  final ChatThreadController controller;
  final ChatApi api;
  final AppLocalizations strings;
  final ValueChanged<String> onChanged;
  final Widget? replyPreview;

  @override
  Widget build(BuildContext context) => AppGlassBottomBar(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (controller.pickedFile case final file?)
          AppRow(
            key: const Key('chat-file-preview'),
            showChevron: false,
            icon: Icons.attach_file,
            titleWidget: SafeEmojiText(
              file.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              tooltip: strings.chatRemoveFile,
              onPressed: controller.sending || controller.picking
                  ? null
                  : controller.removeFile,
              icon: const Icon(Icons.close),
            ),
          ),
        if (controller.photos.isNotEmpty)
          SizedBox(
              key: const Key('chat-photo-preview'),
              height: 96,
              child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsetsDirectional.only(start: 12, top: 8),
                  children: [
                    for (final (i, photo) in controller.photos.indexed)
                      Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: SizedBox.square(
                              dimension: 88,
                              child: Stack(children: [
                                Positioned.fill(
                                    child: ClipRRect(
                                        borderRadius: BorderRadius.circular(
                                            appMediaThumbRadius),
                                        child: Image.file(photo,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) =>
                                                const Icon(
                                                    Icons.image_outlined)))),
                                Positioned(
                                    top: 0,
                                    right: 0,
                                    child: IconButton.filledTonal(
                                        tooltip: strings.composerRemovePhoto,
                                        onPressed: controller.sending ||
                                                controller.picking
                                            ? null
                                            : () => controller.removePhotoAt(i),
                                        icon:
                                            const Icon(Icons.close, size: 18))),
                              ]))),
                  ])),
        if (replyPreview != null) replyPreview!,
        if (controller.sendError case final message?
            when message != controller.readError || controller.awayFromLatest)
          Padding(padding: const EdgeInsets.all(8), child: UiText(message)),
        ChatComposer(
          controller: controller.input,
          focusNode: controller.inputFocus,
          enabled: !controller.sending && !controller.picking,
          sending: controller.sending,
          canSend: controller.draftReady &&
              !controller.loading &&
              (controller.input.text.trim().isNotEmpty ||
                  controller.photos.isNotEmpty ||
                  controller.pickedFile != null),
          onTakePhoto: api.sendPhoto == null ? null : controller.takePhoto,
          onPickPhoto: api.sendPhoto == null ? null : controller.pickPhoto,
          onPickFile: api.sendFile == null ? null : controller.pickFile,
          onRecordVoice: controller.canRecord ? controller.sendVoice : null,
          voiceOwner: controller.threadIdentity,
          onChanged: onChanged,
          onSend: controller.send,
        ),
      ]));
}
