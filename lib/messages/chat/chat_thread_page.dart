import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../profile/profile_navigation.dart';
import '../../reading/cached_image.dart';
import '../../ui/app_ui.dart';
import '../../widgets/auto_pagination.dart';
import '../chat_api.dart';
import '../chat_composer.dart';
import '../chat_draft_store.dart';
import '../chat_links.dart';
import '../chat_remote_api.dart';
import '../message_cache.dart';
import '../message_sync.dart';
import 'chat_failed_bubble.dart';
import 'chat_mention_picker.dart';
import 'chat_message_tile.dart';
import 'chat_shared_helpers.dart';
import 'chat_thread_actions.dart';
import 'chat_thread_controller.dart';
import 'chat_thread_media.dart';
import 'chat_thread_navigation.dart';
import 'chat_thread_sheets.dart';

class ChatThread extends StatefulWidget implements ChatThreadConfig {
  const ChatThread(
      {super.key,
      required this.api,
      required this.chat,
      this.cache,
      this.drafts,
      this.remote,
      this.onOpenSession,
      this.onRenewWebIm,
      this.onReverifyWebIm,
      this.picker});
  final ChatApi api;
  final ChatConversation chat;
  final MessageCache? cache;
  final ChatDraftStore? drafts;
  final ChatRemoteApi? remote;
  final Future<void> Function()? onOpenSession;
  final Future<bool> Function()? onRenewWebIm;
  final Future<void> Function()? onReverifyWebIm;
  final ImagePicker? picker;

  @override
  State<ChatThread> createState() => _ChatThreadState();
}

class _ChatThreadState extends State<ChatThread>
    with MessageSync<ChatThread>
    implements ChatThreadEffects {
  late final ChatThreadController controller;
  late final ChatThreadMedia _media;
  late final ChatThreadNavigation _navigation;
  late final ChatThreadSheets _sheets;
  AppLocalizations get _strings =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));
  @override
  void initState() {
    super.initState();
    controller = ChatThreadController(widget, this);
    _navigation = ChatThreadNavigation(context, controller, _rebuild);
    _media = ChatThreadMedia(context, controller);
    _sheets = ChatThreadSheets(context, controller, _media, _replyToMessage);
    controller.initialize();
    controller.addListener(_rebuild);
  }

  void _rebuild() => setState(() {});
  @override
  void didUpdateWidget(covariant ChatThread oldWidget) {
    super.didUpdateWidget(oldWidget);
    controller.updateConfig(widget);
  }

  @override
  void dispose() {
    _media.dispose();
    _navigation.reset();
    controller.dispose();
    super.dispose();
  }

  @override
  Future<bool> confirmHistory() => confirmChatHistory(context);
  @override
  void onThreadChanged() {
    _media.reset();
    _navigation.reset();
  }

  @override
  void clearPreviews() => _media.clearPreviews();
  @override
  void forgetLink(ChatLink link) => _media.forgetLink(link);
  @override
  void onSent() => unawaited(AppHaptics.medium(context));
  @override
  void onReacted() => unawaited(AppHaptics.light(context));
  @override
  void onRecalled() =>
      _messageFeedback(_strings.chatRecalled, tone: AppToastTone.success);
  @override
  void onReplyUnavailable() =>
      _messageFeedback(_strings.chatReplyRequiresWebSession);
  @override
  void onAttachmentSentWithReply() =>
      showAppToast(context, _strings.chatAttachmentClearsReply);
  @override
  void onActionError(Object error) => _messageFeedback(error);

  Widget _messageRow(ChatMessage message, AppLocalizations strings) =>
      ChatMessageTile(
          message: message,
          strings: strings,
          controller: controller,
          media: _media,
          linkCards: _media.linkCards(message),
          sheets: _sheets,
          highlightedMessageId: _navigation.highlightedMessageId,
          onScrollToMessage: _navigation.scrollToMessage);
  bool _searching = false;
  String _query = '';
  void _messageFeedback(Object message,
      {AppToastTone tone = AppToastTone.error}) {
    showAppToast(context, ui(context, message), tone: tone);
  }

  void _replyToMessage(
      ChatMessage message, List<ChatLink> links, AppLocalizations strings) {
    if (controller.sending) return;
    controller.replyTo((
      id: message.id,
      sender: message.sender,
      text: messageSnippet(context, message, links, strings)
    ));
    if (_searching) _closeSearch();
    controller.inputFocus.requestFocus();
  }

  Widget _replyPreview(ChatReplyRef target, AppLocalizations strings) {
    final theme = Theme.of(context);
    return Material(
      key: const Key('chat-reply-preview'),
      color: theme.colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          const Icon(Icons.reply_rounded, size: 16),
          const SizedBox(width: 8),
          Expanded(
              child: SafeEmojiText(
                  target.sender.isEmpty
                      ? target.text
                      : '${strings.chatReplyingTo(target.sender)}: ${target.text}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall)),
          IconButton(
              key: const Key('chat-reply-cancel'),
              tooltip: strings.chatCancelReply,
              onPressed: controller.sending ? null : controller.cancelReply,
              icon: const Icon(Icons.close_rounded, size: 18)),
        ]),
      ),
    );
  }

  void _closeSearch() {
    setState(() {
      _searching = false;
      _query = '';
    });
  }

  Widget _searchResults(BuildContext context, AppLocalizations strings) {
    final matches = _query.isEmpty
        ? const <ChatMessage>[]
        : controller.messages.reversed
            .where((message) =>
                !message.deleted &&
                (message.text.toLowerCase().contains(_query) ||
                    controller.effectiveLinks(message).any((link) =>
                        link.title.toLowerCase().contains(_query) ||
                        link.url.toLowerCase().contains(_query))))
            .toList(growable: false);
    return AutoPagination(
        key: const ValueKey('chat-search-pagination'),
        enabled: !controller.explicitHistory &&
            controller.ready &&
            !controller.loading &&
            controller.readError == null &&
            controller.older &&
            _query.isNotEmpty,
        progress: (
          _query,
          matches.length,
          controller.messages.firstOrNull?.id,
          controller.messages.length,
        ),
        onLoadMore: () => controller.load(older: true),
        child: ListView(
          key: const PageStorageKey('chat-thread-search'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            for (final message in matches)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: message.mine
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _messageRow(message, strings),
                    Padding(
                      padding: EdgeInsetsDirectional.only(
                        top: 2,
                        start: message.mine
                            ? 0
                            : (message.showMemberAvatar ? 40 : 4),
                        end: message.mine ? 4 : 0,
                      ),
                      child: AppPillButton(
                        key: ValueKey('chat-search-locate-${message.id}'),
                        compact: true,
                        showBorder: false,
                        icon: Icons.my_location_rounded,
                        label: Text(strings.chatLocateInContext),
                        onPressed: () {
                          _closeSearch();
                          unawaited(_navigation.locateAfterSearch(message.id));
                        },
                      ),
                    ),
                  ],
                ),
              ),
            if (!controller.loading && _query.isNotEmpty && matches.isEmpty)
              AppStateView(
                  title:
                      controller.explicitHistory && controller.messages.isEmpty
                          ? strings.chatNoCachedHistory
                          : controller.older
                              ? strings.chatThreadSearchNoLoadedMatches
                              : strings.chatThreadSearchNoMatches),
            if (_query.isNotEmpty)
              PaginationFooter(
                loading: controller.loading,
                hasMore: controller.older &&
                    (!controller.explicitHistory ||
                        controller.messages.isNotEmpty),
                error: controller.readError,
                onLoadMore: () => controller.explicitHistory
                    ? controller.requestHistory(older: true)
                    : controller.load(older: true),
                onRetry: () => controller.explicitHistory
                    ? controller.requestHistory(older: controller.retryOlder)
                    : controller.load(older: controller.retryOlder),
                showEnd: !controller.explicitHistory ||
                    controller.messages.isNotEmpty,
              ),
          ],
        ));
  }

  String _lastInputValue = '';
  Future<void> _inputChanged(String value) async {
    final previous = _lastInputValue;
    setState(() => _lastInputValue = value);
    final selection = controller.input.selection;
    final offset = selection.baseOffset;
    if (!widget.chat.group ||
        widget.remote == null ||
        value.length != previous.length + 1 ||
        !selection.isValid ||
        !selection.isCollapsed ||
        offset <= 0 ||
        offset > value.length ||
        value[offset - 1] != '@' ||
        value.replaceRange(offset - 1, offset, '') != previous) return;
    final thread = controller.threadIdentity;
    final choice = await showChatMentionPickerSheet(context,
        loadGroup: controller.loadGroupMembersForMention, strings: _strings);
    if (!mounted ||
        !controller.current ||
        controller.threadIdentity != thread ||
        controller.sending ||
        controller.input.text != value) return;
    if (choice != null) {
      controller.input.selection =
          TextSelection(baseOffset: offset - 1, extentOffset: offset);
      controller.insertMention(choice.name);
      if (choice.atAll) controller.markAtAll(choice.name);
    }
    controller.inputFocus.requestFocus();
  }

  Widget _threadTitle() {
    final chat = widget.chat;
    final title = SafeEmojiText(localizeChatFallback(context, chat.title),
        maxLines: 1, overflow: TextOverflow.ellipsis);
    if (chat.group) return title;
    return InkWell(
        key: const Key('chat-appbar-profile-tap'),
        onTap: profileTap(context,
            uid: chat.id,
            name: chat.title,
            avatar: chat.avatar,
            getJson: widget.api.getJson),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          CachedAvatar(
              url: chat.avatar,
              radius: 14,
              child: const Icon(Icons.person_outline, size: 16)),
          const SizedBox(width: 8),
          Flexible(child: title),
        ]));
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    _lastInputValue = controller.input.text;
    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searching) _closeSearch();
      },
      child: Scaffold(
        appBar: AppPageBar(
          title: _searching
              ? TextField(
                  autofocus: true,
                  style: Theme.of(context).textTheme.bodyLarge,
                  textAlignVertical: TextAlignVertical.center,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: strings.chatThreadSearch,
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                  onSubmitted: (_) => FocusScope.of(context).unfocus(),
                )
              : _threadTitle(),
          actions: [
            if (_searching)
              IconButton(
                tooltip: strings.closeSearch,
                onPressed: _closeSearch,
                icon: const Icon(Icons.close),
              )
            else ...[
              if (widget.chat.group && widget.remote != null)
                IconButton(
                  tooltip: strings.moreOptions,
                  icon: const Icon(Icons.more_horiz),
                  onPressed: () => _sheets.showGroupMenu(strings),
                ),
              IconButton(
                tooltip: strings.chatThreadSearch,
                onPressed: controller.sending
                    ? null
                    : () => setState(() => _searching = true),
                icon: const Icon(Icons.search),
              ),
              IconButton(
                tooltip: ui(context, Copy.refreshMessages),
                onPressed: controller.loading || controller.sending
                    ? null
                    : () => controller.requestHistory(),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ],
        ),
        body: SafeArea(
          child: _searching
              ? _searchResults(context, strings)
              : Column(children: [
                  if (controller.webImNeedsSession &&
                      !controller.webImBannerDismissed)
                    _sheets.webImSessionBanner(strings),
                  Expanded(
                    child: Stack(
                      children: [
                        AutoPagination(
                            key: const ValueKey('chat-history-pagination'),
                            enabled: !controller.explicitHistory &&
                                controller.ready &&
                                !controller.loading &&
                                controller.readError == null &&
                                controller.older &&
                                controller.messages.isNotEmpty,
                            progress: controller.messages.length,
                            onLoadMore: () => controller.load(older: true),
                            child: ListView(
                              controller: controller.scroll,
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              key: const PageStorageKey('chat-thread-messages'),
                              physics: const AlwaysScrollableScrollPhysics(),
                              reverse: true,
                              padding: const EdgeInsets.all(12),
                              children: [
                                for (final failed
                                    in controller.failedOutbox.reversed)
                                  ChatFailedBubble(
                                    key: ValueKey(failed.localId),
                                    item: failed,
                                    strings: strings,
                                    onRetry: controller.retryFailedMessage,
                                    onDelete: controller.deleteFailedMessage,
                                  ),
                                for (final message
                                    in controller.messages.reversed)
                                  KeyedSubtree(
                                      key: _navigation.rowKeyFor(message.id),
                                      child: _messageRow(message, strings)),
                                if (controller.explicitHistory &&
                                    controller.messages.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 12),
                                    child: Text(strings.chatCachedHistory,
                                        textAlign: TextAlign.center,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall),
                                  ),
                                PaginationFooter(
                                  loading: controller.loading,
                                  hasMore: controller.older &&
                                      controller.messages.isNotEmpty,
                                  error: controller.readError,
                                  onLoadMore: () => controller.explicitHistory
                                      ? controller.requestHistory(older: true)
                                      : controller.load(older: true),
                                  onRetry: () => controller.explicitHistory
                                      ? controller.requestHistory(
                                          older: controller.retryOlder)
                                      : controller.load(
                                          older: controller.retryOlder),
                                  endLabel: controller.messages.isEmpty
                                      ? (controller.explicitHistory
                                          ? strings.chatNoCachedHistory
                                          : Copy.noMessagesYet)
                                      : Copy.youReAllCaughtUp,
                                ),
                              ],
                            )),
                        if (controller.awayFromLatest)
                          PositionedDirectional(
                            end: 12,
                            bottom: 12,
                            child: AppPillButton(
                              key: const ValueKey('chat-jump-to-latest'),
                              compact: true,
                              showBorder: false,
                              selected:
                                  controller.unreadWhileAway > 0 ? true : null,
                              icon: Icons.arrow_downward_rounded,
                              label: Text(
                                controller.unreadWhileAway > 0
                                    ? strings.chatNewMessagesCount(
                                        controller.unreadWhileAway)
                                    : strings.chatJumpToLatest,
                              ),
                              onPressed: () => controller.jumpToLatest(context),
                            ),
                          ),
                      ],
                    ),
                  ),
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
                            padding: const EdgeInsetsDirectional.only(
                                start: 12, top: 8),
                            children: [
                              for (final (i, photo)
                                  in controller.photos.indexed)
                                Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                        end: 8),
                                    child: SizedBox.square(
                                        dimension: 88,
                                        child: Stack(children: [
                                          Positioned.fill(
                                              child: ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          appMediaThumbRadius),
                                                  child: Image.file(photo,
                                                      fit: BoxFit.cover,
                                                      errorBuilder: (_, __,
                                                              ___) =>
                                                          const Icon(Icons
                                                              .image_outlined)))),
                                          Positioned(
                                              top: 0,
                                              right: 0,
                                              child: IconButton.filledTonal(
                                                  tooltip: strings
                                                      .composerRemovePhoto,
                                                  onPressed:
                                                      controller.sending ||
                                                              controller.picking
                                                          ? null
                                                          : () => controller
                                                              .removePhotoAt(i),
                                                  icon: const Icon(Icons.close,
                                                      size: 18))),
                                        ]))),
                            ])),
                  if (controller.replyTarget case final target?)
                    _replyPreview(target, strings),
                  if (controller.sendError case final message?
                      when message != controller.readError ||
                          controller.awayFromLatest)
                    Padding(
                        padding: const EdgeInsets.all(8),
                        child: UiText(message)),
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
                    onTakePhoto: widget.api.sendPhoto == null
                        ? null
                        : controller.takePhoto,
                    onPickPhoto: widget.api.sendPhoto == null
                        ? null
                        : controller.pickPhoto,
                    onPickFile: widget.api.sendFile == null
                        ? null
                        : controller.pickFile,
                    onRecordVoice:
                        controller.canRecord ? controller.sendVoice : null,
                    voiceOwner: controller.threadIdentity,
                    onChanged: _inputChanged,
                    onSend: controller.send,
                  ),
                ]),
        ),
      ),
    );
  }
}
