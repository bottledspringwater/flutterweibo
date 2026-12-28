import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';

import '../feed/feed_actions_settings.dart';
import '../feed/feed_data.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../ui/app_ui.dart';
import 'composer/composer_state.dart';
import 'composer/composer_widgets.dart';
import 'composer_preferences.dart';
import 'original_post_draft.dart';
import 'post_actions.dart';

export 'composer/composer_widgets.dart';
export 'original_post_draft.dart' show ComposerQuote, DraftKind, DraftTarget;

String repostChainPrefix(WeiboPost post) {
  if (post.retweet == null) return '';
  final author = post.author.trim();
  final body = post.text.trim();
  if (author.isEmpty) return body;
  return '//@$author:$body';
}

Future<bool?> openInteractionComposer(
  BuildContext context, {
  required PostActionsApi actions,
  required Object title,
  Future<void> Function(String, File?)? send,
  Future<void> Function(String text, File? photo, bool originalPhotos)?
      sendWithPhotoOptions,
  bool allowEmpty = false,
  ComposerQuote? quote,
  DraftTarget? target,
  DraftEntry? draftEntry,
  VoidCallback? onDraftCleanupFailure,
  bool quoteBelow = false,
  bool offerLongPressGuard = false,
  String initialText = '',
  bool cursorAtStart = false,
}) async {
  assert(send != null || sendWithPhotoOptions != null);
  final generation = actions.generation?.call();
  final scope = DraftsBoxScope.of(context);
  final uid = scope?.owner();
  bool current() =>
      generation == actions.generation?.call() && scope?.owner() == uid;
  void requireCurrentSession() {
    if (!current()) {
      throw const FeedException(Copy.yourLoginHasChangedReopenTheComposer);
    }
  }

  final guardEnabledOnOpen = FeedActionsSettings.longPressRepostComment.value;
  final openedAt = clock.now();
  final navigator = Navigator.of(context);
  var emptyExit = false;

  final sent = await navigator.push<bool>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => ActionComposer(
      title: title,
      interaction: true,
      quote: target?.quote ?? quote,
      quoteBelow: quoteBelow,
      draftsBox: target == null ? null : scope?.store,
      draftKind: quoteBelow ? DraftKind.repost : DraftKind.comment,
      draftTarget: target,
      draftEntry: draftEntry,
      onDraftCleanupFailure: onDraftCleanupFailure,
      draftOwner: uid,
      isCurrent: current,
      sessionChanges: scope?.sessionChanges,
      allowEmpty: allowEmpty,
      initialText: initialText,
      cursorAtStart: cursorAtStart,
      onEmptyExit: () => emptyExit = true,
      getEntitySuggestions: (uri) async {
        requireCurrentSession();
        final result = await actions.getJson(uri);
        requireCurrentSession();
        return result;
      },
      checkPhotoAccess: () async {
        requireCurrentSession();
        await actions.checkPhotoAccess(commentAttachment: !quoteBelow);
      },
      sendWithPhoto: send == null
          ? null
          : (text, photo) {
              requireCurrentSession();
              return send(text, photo);
            },
      sendWithPhotoOptions: sendWithPhotoOptions == null
          ? null
          : (text, photo, originalPhotos) {
              requireCurrentSession();
              return sendWithPhotoOptions(text, photo, originalPhotos);
            },
    ),
  ));

  final toastContext = context.mounted ? context : navigator.context;
  if (offerLongPressGuard &&
      sent != true &&
      emptyExit &&
      !guardEnabledOnOpen &&
      !FeedActionsSettings.longPressRepostComment.value &&
      !FeedActionsSettings.showedRepostCommentGuardHint &&
      clock.now().difference(openedAt) <= const Duration(seconds: 3) &&
      toastContext.mounted) {
    FeedActionsSettings.markRepostCommentGuardHintShown();
    final strings = AppLocalizations.of(toastContext) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(toastContext) ?? const Locale('zh'));
    showAppToast(
      toastContext,
      strings.repostCommentAccidentalTap,
      actionLabel: strings.composeGuardEnable,
      persist: false,
      onAction: () {
        unawaited(FeedActionsSettings.setLongPressRepostComment(true));
        if (toastContext.mounted) {
          showAppToast(
            toastContext,
            strings.settingsEnabled,
            tone: AppToastTone.success,
          );
        }
      },
    );
  }
  return sent;
}

class ActionComposer extends StatefulWidget {
  const ActionComposer(
      {super.key,
      required this.title,
      this.submitLabel = Copy.send,
      this.interaction = false,
      this.editingLivePhoto = false,
      this.recoveredMotionPhoto = false,
      this.quote,
      this.quoteBelow = false,
      this.send,
      this.sendWithPhoto,
      this.sendWithPhotoOptions,
      this.checkPhotoAccess,
      this.getEntitySuggestions,
      this.original,
      this.store,
      this.sendOriginal,
      this.draftsBox,
      this.draftKind = DraftKind.post,
      this.draftTarget,
      this.draftEntry,
      this.draftOwner,
      this.onPickInteractionDraft,
      this.onDraftCleanupFailure,
      this.onDraftChanged,
      this.onDiscardDraft,
      this.isCurrent,
      this.sessionChanges,
      this.showVisibility = true,
      this.extraOptions,
      this.hasUnsavedOptions = false,
      this.allowEmpty = false,
      this.initialText = '',
      this.cursorAtStart = false,
      this.onEmptyExit,
      this.onTextChanged})
      : assert(send != null ||
            sendWithPhoto != null ||
            sendWithPhotoOptions != null ||
            (original != null && sendOriginal != null));

  final bool interaction, quoteBelow, cursorAtStart;
  final bool editingLivePhoto, recoveredMotionPhoto;
  final ComposerQuote? quote;
  final Copy submitLabel;
  final String initialText;
  final ValueChanged<String>? onTextChanged;

  /// Called when the route closes without sending or retaining draft content.
  final VoidCallback? onEmptyExit;
  final bool allowEmpty;
  final Object title;
  final Future<void> Function(String)? send;
  final Future<void> Function(String, File?)? sendWithPhoto;
  final Future<void> Function(String text, File? photo, bool originalPhotos)?
      sendWithPhotoOptions;
  final Future<void> Function()? checkPhotoAccess;
  final Future<Map<String, dynamic>> Function(Uri)? getEntitySuggestions;
  final OriginalPostDraft? original;
  final OriginalPostDraftStore? store;
  final Future<void> Function(OriginalPostDraft)? sendOriginal;
  final DraftsBoxStore? draftsBox;
  final DraftKind draftKind;
  final DraftTarget? draftTarget;
  final DraftEntry? draftEntry;
  final String? draftOwner;
  final ValueChanged<DraftEntry>? onPickInteractionDraft;
  final VoidCallback? onDraftCleanupFailure;
  final FutureOr<void> Function(OriginalPostDraft)? onDraftChanged;
  final Future<void> Function()? onDiscardDraft;
  final bool Function()? isCurrent;
  final Listenable? sessionChanges;
  final bool showVisibility;
  final Widget? extraOptions;
  final bool hasUnsavedOptions;

  @override
  State<ActionComposer> createState() => _ActionComposerState();
}

class _ActionComposerState extends ComposerStateBase {
  void _removePhotoAt(int index) {
    setState(() {
      photos.removeAt(index);
      if (photos.isEmpty) {
        originalPhotos = persisted.photos.isNotEmpty
            ? persisted.originalPhotos
            : ComposerPreferences.originalPhotos.value;
      }
    });
    unawaited(refreshPhotoBytes());
    draftChanged();
  }

  void _toggleOriginalPhotos() {
    setState(() => originalPhotos = !originalPhotos);
    unawaited(
        ComposerPreferences.setOriginalPhotos(originalPhotos).catchError((Object _) {}));
    draftChanged();
  }

  void _onEmojiSearchFocusChanged(bool focused) {
    if (mounted && emojiSearchFocused != focused) {
      setState(() => emojiSearchFocused = focused);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = composerStrings;
    return ListenableBuilder(
      listenable: popChanges,
      builder: (context, child) => PopScope(
        canPop: !showEmoji &&
            !sending &&
            !picking &&
            !closingComposer &&
            !savingDraft.value &&
            !hasUnsavedInput,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) {
            if (result != true &&
                sessionCurrent &&
                !sending &&
                !picking &&
                !hasUnsavedInput &&
                textController.text.isEmpty &&
                photos.isEmpty) {
              widget.onEmptyExit?.call();
            }
            return;
          }
          // The picker handles this back action even after the keyboard closes.
          if (showEmoji && emojiSearching) return;
          if (showEmoji && toolbarActive) {
            setState(hideEmoji);
          } else {
            unawaited(close());
          }
        },
        child: child!,
      ),
      child: Scaffold(
        appBar: AppPageBar(
          title:
              UiText(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            if (widget.original != null && widget.showVisibility)
              ComposerVisibilityButton(
                strings: strings,
                visibility: postVisibility,
                onPressed: toolbarActive ? () => pickVisibility(strings) : null,
              ),
            ComposerSendButton(
              textController: textController,
              isCanSend: () => canSend,
              sending: sending,
              isOriginal: widget.original != null,
              submitLabel: widget.submitLabel,
              strings: strings,
              onSend: () => unawaited(sendContent()),
            ),
          ],
          leading: IconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            icon: const Icon(Icons.close),
            onPressed: sending || picking || closingComposer ? null : close,
          ),
        ),
        bottomNavigationBar: sessionCurrent
            ? ComposerToolbar(
                active: toolbarActive,
                showEmoji: showEmoji,
                emojiSearchFocused: emojiSearchFocused,
                hasPhotos: photos.isNotEmpty,
                originalPhotos: originalPhotos,
                photosTotalBytes: photosTotalBytes,
                canShowPhotoButton: widget.original != null ||
                    widget.sendWithPhoto != null ||
                    widget.sendWithPhotoOptions != null,
                canAddMorePhotos: photos.length < maxPhotos,
                draftsBox: widget.draftsBox,
                showDraftsButton: widget.original != null,
                draftOwner: widget.draftOwner,
                allowInteractionDrafts: widget.onPickInteractionDraft != null,
                textController: textController,
                strings: strings,
                onToggleOriginalPhotos: _toggleOriginalPhotos,
                onPickPhotos: () => unawaited(pickPhotos()),
                onPickDraft: (box) => unawaited(pickDraft(box)),
                onPickEntity: (entity) => unawaited(pickEntity(entity)),
                onToggleEmoji: toggleEmoji,
                onEmojiSearchModeChanged: (active) => emojiSearching = active,
                onEmojiSearchFocusChanged: _onEmojiSearchFocusChanged,
                onTextChanged: textChanged,
              )
            : null,
        body: !sessionCurrent
            ? const Center(
                child: UiText(Copy.yourLoginHasChangedReopenTheComposer),
              )
            : SafeArea(
                bottom: false,
                child: LayoutBuilder(builder: (context, constraints) {
                  final pinQuoteBelow = widget.quote != null &&
                      widget.quoteBelow &&
                      constraints.maxHeight >= 180;
                  final list = ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (widget.editingLivePhoto)
                        ComposerLivePhotoNotice(
                          message: strings.composerLivePhotoEditWarning,
                        ),
                      if (widget.quote != null && !widget.quoteBelow) ...[
                        ComposerQuoteCard(quote: widget.quote!),
                        const Divider(height: 1),
                        const SizedBox(height: 12),
                      ],
                      TextField(
                        controller: textController,
                        focusNode: textFocus,
                        autofocus: true,
                        enabled: !sending && !closingComposer,
                        minLines: 5,
                        maxLines: 10,
                        onChanged: textChanged,
                        decoration: InputDecoration(
                          hintText: ui(
                            context,
                            widget.allowEmpty
                                ? Copy.addACommentOptional
                                : Copy.writeSomething,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      if (photos.isNotEmpty)
                        ComposerPhotoStrip(
                          photos: photos,
                          active: !picking && !sending && !closingComposer,
                          onRemove: _removePhotoAt,
                        ),
                      if (!pinQuoteBelow &&
                          widget.quote != null &&
                          widget.quoteBelow) ...[
                        const Divider(height: 1),
                        ComposerQuoteCard(quote: widget.quote!),
                      ],
                      if (widget.extraOptions case final options?) options,
                      if (composerError != null)
                        UiText(
                          composerError!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                    ],
                  );
                  if (!pinQuoteBelow) return list;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: list),
                      const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: ComposerQuoteCard(quote: widget.quote!),
                      ),
                    ],
                  );
                }),
              ),
      ),
    );
  }
}
