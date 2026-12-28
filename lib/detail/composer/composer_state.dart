import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../feed/feed_data.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import '../action_composer.dart' show ActionComposer;
import '../composer_entity_picker.dart';
import '../composer_preferences.dart';
import '../drafts_box_page.dart';
import '../original_post_draft.dart';
import '../post_visibility.dart';

final _whitespace = RegExp(r'\s');

enum _DraftClose { save, discard, keepEditing }

extension on _DraftClose? {
  bool get isClosing => this == _DraftClose.save || this == _DraftClose.discard;
}

abstract class ComposerStateBase extends State<ActionComposer> {
  static const maxLength = 2000;
  late DraftEntry? _entry = widget.draftEntry;
  late OriginalPostDraft persisted = _entry?.content ??
      widget.original ??
      OriginalPostDraft(text: widget.initialText);
  late final textController = EmojiSafeTextEditingController(text: persisted.text);
  late var photos = [...persisted.photos];
  late bool originalPhotos = persisted.photos.isNotEmpty
      ? persisted.originalPhotos
      : ComposerPreferences.originalPhotos.value;
  int? photosTotalBytes;
  int _photoBytesRevision = 0;
  late var postVisibility = persisted.visibility;
  final _picker = ImagePicker();
  final textFocus = FocusNode();
  bool picking = false;
  bool showEmoji = false;
  bool emojiSearchFocused = false;
  bool emojiSearching = false;
  bool sending = false;
  bool closingComposer = false;
  bool _saveFailed = false;
  Future<void>? _pendingSave;
  // A completed write can change canPop without another text edit.
  final savingDraft = ValueNotifier(false);
  late final popChanges = Listenable.merge([textController, savingDraft]);
  int _draftRevision = 0;
  bool _sessionEnded = false;
  bool get sessionCurrent => !_sessionEnded && widget.isCurrent?.call() != false;

  void _sessionChanged() {
    if (sessionCurrent || _sessionEnded) return;
    textFocus.unfocus();
    setState(() => _sessionEnded = true);
  }

  Object? composerError;
  Directory? _temporaryPhotos;

  int get maxPhotos =>
      widget.original == null ? 1 : OriginalPostDraft.maxPhotos;

  AppLocalizations get composerStrings =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));

  @override
  void initState() {
    super.initState();
    unawaited(refreshPhotoBytes());
    if (widget.cursorAtStart &&
        widget.draftEntry == null &&
        textController.text.isNotEmpty) {
      textController.selection = const TextSelection.collapsed(offset: 0);
    }
    textFocus.addListener(_keyboardFocusChanged);
    widget.sessionChanges?.addListener(_sessionChanged);
    if (widget.draftsBox case final box?) {
      unawaited(box
          .load(widget.draftOwner)
          .then<void>((_) {}, onError: (Object _) {}));
    }
    if (widget.recoveredMotionPhoto) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.isCurrentOf(context) == true) {
          _showStaticPhotoToast();
        }
      });
    }
  }

  void hideEmoji() {
    showEmoji = false;
    emojiSearchFocused = false;
    emojiSearching = false;
  }

  void _keyboardFocusChanged() {
    if (textFocus.hasFocus && showEmoji) {
      setState(hideEmoji);
    }
  }

  void toggleEmoji() {
    if (showEmoji) {
      setState(hideEmoji);
      textFocus.requestFocus();
    } else {
      textFocus.unfocus();
      setState(() => showEmoji = true);
    }
  }

  void _showStaticPhotoToast() =>
      showAppToast(context, composerStrings.composerMotionPhotoAddedAsStill);

  @override
  void didUpdateWidget(covariant ActionComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionChanges != widget.sessionChanges) {
      oldWidget.sessionChanges?.removeListener(_sessionChanged);
      widget.sessionChanges?.addListener(_sessionChanged);
    }
  }

  @override
  void dispose() {
    widget.sessionChanges?.removeListener(_sessionChanged);
    savingDraft.dispose();
    textController.dispose();
    textFocus.removeListener(_keyboardFocusChanged);
    textFocus.dispose();
    final temporaryPhotos = _temporaryPhotos;
    if (temporaryPhotos != null && !sending) {
      unawaited(_deletePhotos(temporaryPhotos));
    }
    super.dispose();
  }

  Future<void> _deletePhotos(Directory directory) async {
    try {
      await directory.delete(recursive: true);
    } on FileSystemException {
      // The OS can also evict these temporary files.
    }
  }

  Future<File> _stagePhoto(
      XFile picked, void Function() onMotionPhotoStripped) async {
    final directory = _temporaryPhotos ??=
        await Directory.systemTemp.createTemp('weibo-interaction-photo-');
    if (!mounted) {
      await _deletePhotos(directory);
      throw const FileSystemException('Composer closed');
    }
    return OriginalPostDraftStore.stagePhoto(picked, directory,
        maxBytes: OriginalPostDraft.maxOriginalPhotoBytes,
        onMotionPhotoStripped: onMotionPhotoStripped);
  }

  Future<void> refreshPhotoBytes() async {
    final revision = ++_photoBytesRevision;
    photosTotalBytes = null;
    if (photos.isEmpty) return;
    final sizes = await Future.wait(photos.map((photo) async {
      try {
        return await photo.length();
      } on FileSystemException {
        return null;
      }
    }));
    if (!mounted || revision != _photoBytesRevision) return;
    final available = sizes.whereType<int>();
    if (available.isNotEmpty) {
      setState(() => photosTotalBytes = available.reduce((a, b) => a + b));
    }
  }

  bool get toolbarActive =>
      sessionCurrent && !picking && !sending && !closingComposer;

  bool get canSend =>
      sessionCurrent &&
      !sending &&
      !picking &&
      !closingComposer &&
      (widget.allowEmpty ||
          textController.text.trim().isNotEmpty ||
          photos.isNotEmpty);

  OriginalPostDraft get _draft => OriginalPostDraft(
      text: textController.text,
      visibility: postVisibility,
      photos: List.unmodifiable(photos),
      originalPhotos: originalPhotos);

  bool get hasUnsavedInput =>
      _saveFailed ||
      textController.text != persisted.text ||
      postVisibility != persisted.visibility ||
      !listEquals(photos, persisted.photos) ||
      (photos.isNotEmpty && originalPhotos != persisted.originalPhotos) ||
      widget.hasUnsavedOptions;

  void draftChanged() {
    final save = widget.onDraftChanged;
    if (save == null || !sessionCurrent || sending || closingComposer) return;
    final draft = _draft, revision = ++_draftRevision;
    final before = _pendingSave ?? Future<void>.value();
    final write = before.then((_) async {
      if (!sessionCurrent || revision != _draftRevision) return false;
      await save(draft);
      return true;
    }).then((saved) => saved, onError: (Object _, StackTrace __) => false);
    late final Future<void> pending;
    pending = write.then((saved) {
      if (!mounted || !identical(_pendingSave, pending)) return;
      if (saved) persisted = draft;
      _saveFailed = !saved;
      _pendingSave = null;
      savingDraft.value = false;
    });
    _pendingSave = pending;
    savingDraft.value = true;
  }

  Future<bool> _saveOrDiscard() async {
    textFocus.unfocus();
    final box = widget.draftsBox!;
    final strings = composerStrings;
    final content = _draft;
    final choice = await showAppActionSheet<_DraftClose>(
      context,
      title: strings.closeComposerDraft,
      actions: [
        AppSheetAction(
          value: _DraftClose.save,
          label: strings.saveDraft,
          icon: Icons.drafts_outlined,
          enabled: content.hasContent,
        ),
        AppSheetAction(
          value: _DraftClose.discard,
          label: strings.closeComposerDiscard,
          destructive: true,
          icon: Icons.delete_outline,
          hapticOnSelect: false,
        ),
        AppSheetAction(
          value: _DraftClose.keepEditing,
          label: strings.composerKeepEditing,
          icon: Icons.edit_outlined,
        ),
      ],
    );
    if (!mounted || !sessionCurrent || !choice.isClosing) return false;
    if (choice == _DraftClose.discard) {
      unawaited(AppHaptics.heavy(context));
      return true;
    }
    try {
      final saved = await box.save(widget.draftOwner,
          id: _entry?.id,
          kind: widget.draftKind,
          content: content,
          target: widget.draftTarget);
      if (mounted && sessionCurrent) {
        setState(() {
          _entry = saved;
          persisted = saved.content;
          photos = [...persisted.photos];
        });
        unawaited(refreshPhotoBytes());
        unawaited(AppHaptics.medium(context));
      }
      return true;
    } catch (_) {
      if (mounted && sessionCurrent) {
        showAppToast(context, strings.couldNotSaveDraft,
            tone: AppToastTone.error);
      }
      return false;
    }
  }

  Future<void> pickDraft(DraftsBoxStore box) async {
    if (!toolbarActive) return;
    setState(() {
      closingComposer = true;
      hideEmoji();
    });
    try {
      textFocus.unfocus();
      await _pendingSave;
      if (!mounted || !sessionCurrent || ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      final selected = await Navigator.of(context).push<DraftEntry>(
        MaterialPageRoute(
          builder: (draftsContext) => DraftsBoxPage(
            store: box,
            owner: widget.draftOwner,
            onlyOriginal: widget.onPickInteractionDraft == null,
            isCurrent: () => sessionCurrent,
            sessionChanges: widget.sessionChanges,
            onResume: (entry) => Navigator.of(draftsContext).pop(entry),
            protectedDraftId: _entry?.id,
          ),
        ),
      );
      if (!mounted || !sessionCurrent) return;
      if (selected == null || selected.id == _entry?.id) return;
      if (hasUnsavedInput && !await _saveOrDiscard()) return;
      if (!mounted || !sessionCurrent) return;
      if (selected.kind != DraftKind.post) {
        widget.onPickInteractionDraft?.call(selected);
        return;
      }
      setState(() {
        _entry = selected;
        persisted = selected.content;
        textController.text = persisted.text;
        textController.selection = TextSelection.collapsed(offset: textController.text.length);
        postVisibility = persisted.visibility;
        photos = [...persisted.photos];
        originalPhotos = persisted.originalPhotos;
        composerError = null;
      });
      unawaited(refreshPhotoBytes());
    } finally {
      if (mounted) setState(() => closingComposer = false);
    }
  }

  Future<void> close() async {
    if (sending || picking || closingComposer) return;
    if (!sessionCurrent) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => closingComposer = true);
    try {
      await _pendingSave;
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      if (sessionCurrent && hasUnsavedInput && widget.draftsBox != null) {
        if (!await _saveOrDiscard()) return;
      } else if (sessionCurrent && hasUnsavedInput) {
        textFocus.unfocus();
        final strings = AppLocalizations.of(context) ??
            lookupAppLocalizations(Localizations.localeOf(context));
        final discard = await showAppConfirmDialog(
          context,
          title: strings.composerDiscardTitle,
          cancelLabel: strings.composerKeepEditing,
          confirmLabel: strings.composerDiscard,
          destructive: true,
        );
        if (!discard || !mounted || ModalRoute.isCurrentOf(context) != true) {
          return;
        }
        if (sessionCurrent) {
          try {
            await widget.onDiscardDraft?.call();
          } catch (_) {
            if (mounted && sessionCurrent) {
              showAppToast(context, ui(context, Copy.couldNotSaveDraft),
                  tone: AppToastTone.error);
            }
            return;
          }
        }
      }
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => closingComposer = false);
    }
  }

  Future<void> pickPhotos() async {
    final store = widget.store;
    final remaining = maxPhotos - photos.length;
    if (sending || picking || remaining <= 0) return;
    setState(() {
      picking = true;
      composerError = null;
    });
    var pickerPrepared = false;
    var strippedMotion = false;
    void markStripped() => strippedMotion = true;
    try {
      await widget.checkPhotoAccess?.call();
      if (!mounted || !sessionCurrent) return;
      if (store != null) {
        await store.preparePicker();
        pickerPrepared = true;
      }
      if (!mounted || !sessionCurrent) return;
      final picked = await _picker.pickMultiImage(
        limit: remaining,
        requestFullMetadata: false,
      );
      if (!mounted || !sessionCurrent) return;
      // An in-flight draft save may still prune the photo directory, so let it
      // settle before staging new files, then publish every photo at once.
      await _pendingSave;
      if (!mounted || !sessionCurrent) return;
      final staged = <File>[];
      for (final candidate in picked.take(remaining)) {
        try {
          final photo = await (store == null || widget.draftsBox != null
              ? _stagePhoto(candidate, markStripped)
              : store.savePhoto(candidate,
                  maxBytes: OriginalPostDraft.maxOriginalPhotoBytes,
                  onMotionPhotoStripped: markStripped));
          if (!mounted || !sessionCurrent) return;
          staged.add(photo);
        } on FeedException catch (error) {
          if (mounted) setState(() => composerError = error.displayMessage);
        }
      }
      if (staged.isNotEmpty) {
        setState(
            () => photos.addAll(staged.take(maxPhotos - photos.length)));
        unawaited(refreshPhotoBytes());
        draftChanged();
      }
    } on FeedException catch (error) {
      if (mounted) setState(() => composerError = error.displayMessage);
    } catch (_) {
      if (mounted) setState(() => composerError = Copy.composerPhotoPickFailed);
    } finally {
      try {
        if (pickerPrepared) await store?.finishPicker();
      } catch (_) {
        // Preserve the already selected images if picker cleanup fails.
      }
      if (mounted) {
        setState(() => picking = false);
        if (strippedMotion) _showStaticPhotoToast();
      }
    }
  }

  Future<void> pickEntity(ComposerEntity entity) async {
    final editing = textController.value;
    textFocus.unfocus();
    final token = await entity.pick(context, widget.getEntitySuggestions);
    if (!mounted || !sessionCurrent || token == null || sending) return;

    final selection = editing.selection;
    final valid = selection.isValid && selection.end <= editing.text.length;
    final start = valid ? selection.start : editing.text.length;
    final end = valid ? selection.end : start;
    final suffix = entity == ComposerEntity.mention &&
            (end == editing.text.length ||
                !_whitespace.hasMatch(editing.text[end]))
        ? ' '
        : '';
    final insertion = '$token$suffix';
    final next = editing.text.replaceRange(start, end, insertion);
    if (next.characters.length > maxLength) {
      showAppToast(context, ui(context, Copy.upTo0Characters, [maxLength]),
          tone: AppToastTone.neutral);
      return;
    }
    textController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + insertion.length),
    );
    textChanged(next);
    textFocus.requestFocus();
  }

  Future<void> pickVisibility(AppLocalizations strings) async {
    textFocus.unfocus();
    final option = await showAppActionSheet<PostVisibility>(
      context,
      title: strings.composerVisibility,
      selectionFeedback: true,
      actions: [
        for (final value in PostVisibility.values)
          AppSheetAction(
            value: value,
            label: postVisibilityLabel(strings, value),
            icon: switch (value) {
              PostVisibility.everyone => Icons.public,
              PostVisibility.followers => Icons.people_outline,
              PostVisibility.friends => Icons.group_outlined,
              PostVisibility.onlyMe => Icons.lock_outline,
            },
            selected: value == postVisibility,
          ),
      ],
    );
    if (!mounted ||
        !sessionCurrent ||
        option == null ||
        option == postVisibility ||
        sending) return;
    if (option == PostVisibility.everyone) {
      final confirmed = await showAppConfirmDialog(
        context,
        title: strings.postVisibilityConfirm(strings.composerVisibilityPublic),
        message: strings.composerPublicWarning,
        cancelLabel: strings.cancel,
        confirmLabel: strings.postVisibilityApply,
      );
      if (!mounted || !sessionCurrent || !confirmed) return;
    }
    setState(() => postVisibility = option);
    draftChanged();
  }

  void textChanged(String text) {
    if (!sessionCurrent || sending || closingComposer) return;
    widget.onTextChanged?.call(text);
    draftChanged();
  }

  Future<void> sendContent() async {
    final text = textController.text.trim();
    if (!canSend) return;
    if (textController.text.characters.length > maxLength) {
      unawaited(AppHaptics.heavy(context));
      showAppToast(context, ui(context, Copy.upTo0Characters, [maxLength]),
          tone: AppToastTone.error);
      return;
    }
    setState(() {
      sending = true;
      composerError = null;
    });
    final draft = _draft;
    try {
      await _pendingSave;
      if (!mounted || !sessionCurrent) return;
      if (widget.sendOriginal case final send?) {
        await send(draft);
      } else if (widget.sendWithPhotoOptions case final send?) {
        await send(text, photos.firstOrNull, originalPhotos);
      } else if (widget.sendWithPhoto case final send?) {
        await send(text, photos.firstOrNull);
      } else {
        await widget.send!(text);
      }
      var cleanupFailed = false;
      if (_entry case final entry?) {
        try {
          await widget.draftsBox?.delete(widget.draftOwner, entry.id);
        } catch (_) {
          cleanupFailed = true;
        }
      }
      if (mounted && sessionCurrent && ModalRoute.isCurrentOf(context) == true) {
        unawaited(AppHaptics.medium(context));
        if (cleanupFailed) {
          widget.onDraftCleanupFailure?.call();
          showAppToast(
              context,
              widget.draftKind == DraftKind.post
                  ? composerStrings.postPublishedButTheDraftCouldNot
                  : composerStrings.draftSentCleanupFailed,
              tone: AppToastTone.error);
        }
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted && sessionCurrent) {
        setState(() => composerError = error is FeedException
            ? error.displayMessage
            : Copy.sendingFailedCheckTheResultBeforeTrying);
      }
    } finally {
      if (mounted) {
        setState(() => sending = false);
      } else if (_temporaryPhotos case final directory?) {
        await _deletePhotos(directory);
      }
    }
  }

}
