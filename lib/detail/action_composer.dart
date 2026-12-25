import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../emoji/emoji_picker.dart';
import '../emoji/emoji_text.dart';
import '../emoji/safe_emoji_text.dart';
import '../feed/feed_actions_settings.dart';
import '../feed/feed_data.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../reading/cached_image.dart';
import '../ui/app_theme_data.dart' show appCapsuleRadius, appInputRadius;
import '../ui/app_ui.dart';
import 'composer_entity_picker.dart';
import 'drafts_box_page.dart';
import 'original_post_draft.dart';
import 'post_actions.dart';
import 'post_visibility.dart';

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
        lookupAppLocalizations(Localizations.localeOf(toastContext));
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

enum _DraftClose { save, discard, keepEditing }

extension on _DraftClose? {
  bool get isClosing => this == _DraftClose.save || this == _DraftClose.discard;
}

class _ActionComposerState extends State<ActionComposer> {
  static const _maxLength = 2000;
  late DraftEntry? _entry = widget.draftEntry;
  late OriginalPostDraft _persisted = _entry?.content ??
      widget.original ??
      OriginalPostDraft(text: widget.initialText);
  late final _text = EmojiSafeTextEditingController(text: _persisted.text);
  late var _photos = [..._persisted.photos];
  late bool _originalPhotos = _persisted.originalPhotos;
  int? _photosTotalBytes;
  int _photoBytesRevision = 0;
  late var _visibility = _persisted.visibility;
  final _picker = ImagePicker();
  final _textFocus = FocusNode();
  bool _picking = false;
  bool _showEmoji = false;
  bool _emojiSearchFocused = false;
  bool _emojiSearching = false;
  bool _sending = false;
  bool _closing = false;
  bool _saveFailed = false;
  Future<void>? _pendingSave;
  int _draftRevision = 0;
  bool _sessionEnded = false;
  bool get _current => !_sessionEnded && widget.isCurrent?.call() != false;

  void _sessionChanged() {
    if (_current || _sessionEnded) return;
    _textFocus.unfocus();
    setState(() => _sessionEnded = true);
  }

  Object? _error;
  Directory? _temporaryPhotos;

  int get _maxPhotos =>
      widget.original == null ? 1 : OriginalPostDraft.maxPhotos;

  AppLocalizations get _strings =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));

  @override
  void initState() {
    super.initState();
    unawaited(_refreshPhotoBytes());
    if (widget.cursorAtStart &&
        widget.draftEntry == null &&
        _text.text.isNotEmpty) {
      _text.selection = const TextSelection.collapsed(offset: 0);
    }
    _textFocus.addListener(_keyboardFocusChanged);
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

  void _hideEmoji() {
    _showEmoji = false;
    _emojiSearchFocused = false;
    _emojiSearching = false;
  }

  void _keyboardFocusChanged() {
    if (_textFocus.hasFocus && _showEmoji) {
      setState(_hideEmoji);
    }
  }

  void _toggleEmoji() {
    if (_showEmoji) {
      setState(_hideEmoji);
      _textFocus.requestFocus();
    } else {
      _textFocus.unfocus();
      setState(() => _showEmoji = true);
    }
  }

  void _showStaticPhotoToast() =>
      showAppToast(context, _strings.composerMotionPhotoAddedAsStill);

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
    _text.dispose();
    _textFocus.removeListener(_keyboardFocusChanged);
    _textFocus.dispose();
    final temporaryPhotos = _temporaryPhotos;
    if (temporaryPhotos != null && !_sending) {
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

  Future<void> _refreshPhotoBytes() async {
    final revision = ++_photoBytesRevision;
    _photosTotalBytes = null;
    if (_photos.isEmpty) return;
    final sizes = await Future.wait(_photos.map((photo) async {
      try {
        return await photo.length();
      } on FileSystemException {
        return null;
      }
    }));
    if (!mounted || revision != _photoBytesRevision) return;
    final available = sizes.whereType<int>();
    if (available.isNotEmpty) {
      setState(() => _photosTotalBytes = available.reduce((a, b) => a + b));
    }
  }

  String _formatPhotoSize(int bytes) {
    const mib = 1024 * 1024;
    if (bytes >= mib) return '${(bytes / mib).toStringAsFixed(1)} MB';
    return '${(bytes / 1024).toStringAsFixed(2)} KB';
  }

  bool get _canSend =>
      _current &&
      !_sending &&
      !_picking &&
      !_closing &&
      (widget.allowEmpty || _text.text.trim().isNotEmpty || _photos.isNotEmpty);

  OriginalPostDraft get _draft => OriginalPostDraft(
      text: _text.text,
      visibility: _visibility,
      photos: List.unmodifiable(_photos),
      originalPhotos: _originalPhotos);

  bool get _hasUnsavedInput =>
      _saveFailed ||
      _text.text != _persisted.text ||
      _visibility != _persisted.visibility ||
      !listEquals(_photos, _persisted.photos) ||
      (_photos.isNotEmpty && _originalPhotos != _persisted.originalPhotos) ||
      widget.hasUnsavedOptions;

  void _draftChanged() {
    final save = widget.onDraftChanged;
    if (save == null || !_current || _sending || _closing) return;
    final draft = _draft, revision = ++_draftRevision;
    final before = _pendingSave ?? Future<void>.value();
    final write = before.then((_) async {
      if (!_current || revision != _draftRevision) return false;
      await save(draft);
      return true;
    }).then((saved) => saved, onError: (Object _, StackTrace __) => false);
    late final Future<void> pending;
    pending = write.then((saved) {
      if (!mounted || !identical(_pendingSave, pending)) return;
      setState(() {
        if (saved) _persisted = draft;
        _saveFailed = !saved;
        _pendingSave = null;
      });
    });
    _pendingSave = pending;
  }

  Future<bool> _saveOrDiscard() async {
    _textFocus.unfocus();
    final box = widget.draftsBox!;
    final strings = _strings;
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
    if (!mounted || !_current || !choice.isClosing) return false;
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
      if (mounted && _current) {
        setState(() {
          _entry = saved;
          _persisted = saved.content;
          _photos = [..._persisted.photos];
        });
        unawaited(_refreshPhotoBytes());
        unawaited(AppHaptics.medium(context));
      }
      return true;
    } catch (_) {
      if (mounted && _current) {
        showAppToast(context, strings.couldNotSaveDraft,
            tone: AppToastTone.error);
      }
      return false;
    }
  }

  Future<void> _pickDraft(DraftsBoxStore box) async {
    if (!_toolbarActive) return;
    setState(() {
      _closing = true;
      _hideEmoji();
    });
    try {
      _textFocus.unfocus();
      await _pendingSave;
      if (!mounted || !_current || ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      final selected = await Navigator.of(context).push<DraftEntry>(
        MaterialPageRoute(
          builder: (draftsContext) => DraftsBoxPage(
            store: box,
            owner: widget.draftOwner,
            onlyOriginal: widget.onPickInteractionDraft == null,
            isCurrent: () => _current,
            sessionChanges: widget.sessionChanges,
            onResume: (entry) => Navigator.of(draftsContext).pop(entry),
            protectedDraftId: _entry?.id,
          ),
        ),
      );
      if (!mounted || !_current) return;
      if (selected == null || selected.id == _entry?.id) return;
      if (_hasUnsavedInput && !await _saveOrDiscard()) return;
      if (!mounted || !_current) return;
      if (selected.kind != DraftKind.post) {
        widget.onPickInteractionDraft?.call(selected);
        return;
      }
      setState(() {
        _entry = selected;
        _persisted = selected.content;
        _text.text = _persisted.text;
        _text.selection = TextSelection.collapsed(offset: _text.text.length);
        _visibility = _persisted.visibility;
        _photos = [..._persisted.photos];
        _originalPhotos = _persisted.originalPhotos;
        _error = null;
      });
      unawaited(_refreshPhotoBytes());
    } finally {
      if (mounted) setState(() => _closing = false);
    }
  }

  Future<void> _close() async {
    if (_sending || _picking || _closing) return;
    if (!_current) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _closing = true);
    try {
      await _pendingSave;
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      if (_current && _hasUnsavedInput && widget.draftsBox != null) {
        if (!await _saveOrDiscard()) return;
      } else if (_current && _hasUnsavedInput) {
        _textFocus.unfocus();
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
        if (_current) {
          try {
            await widget.onDiscardDraft?.call();
          } catch (_) {
            if (mounted && _current) {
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
      if (mounted) setState(() => _closing = false);
    }
  }

  Future<void> _pickPhotos() async {
    final store = widget.store;
    final remaining = _maxPhotos - _photos.length;
    if (_sending || _picking || remaining <= 0) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    var pickerPrepared = false;
    var strippedMotion = false;
    void markStripped() => strippedMotion = true;
    try {
      await widget.checkPhotoAccess?.call();
      if (!mounted || !_current) return;
      if (store != null) {
        await store.preparePicker();
        pickerPrepared = true;
      }
      if (!mounted || !_current) return;
      final picked = await _picker.pickMultiImage(
        limit: remaining,
        requestFullMetadata: false,
      );
      if (!mounted || !_current) return;
      // An in-flight draft save may still prune the photo directory, so let it
      // settle before staging new files, then publish every photo at once.
      await _pendingSave;
      if (!mounted || !_current) return;
      final staged = <File>[];
      for (final candidate in picked.take(remaining)) {
        try {
          final photo = await (store == null || widget.draftsBox != null
              ? _stagePhoto(candidate, markStripped)
              : store.savePhoto(candidate,
                  maxBytes: OriginalPostDraft.maxOriginalPhotoBytes,
                  onMotionPhotoStripped: markStripped));
          if (!mounted || !_current) return;
          staged.add(photo);
        } on FeedException catch (error) {
          if (mounted) setState(() => _error = error.displayMessage);
        }
      }
      if (staged.isNotEmpty) {
        setState(
            () => _photos.addAll(staged.take(_maxPhotos - _photos.length)));
        unawaited(_refreshPhotoBytes());
        _draftChanged();
      }
    } on FeedException catch (error) {
      if (mounted) setState(() => _error = error.displayMessage);
    } catch (_) {
      if (mounted) setState(() => _error = Copy.composerPhotoPickFailed);
    } finally {
      try {
        if (pickerPrepared) await store?.finishPicker();
      } catch (_) {
        // Preserve the already selected images if picker cleanup fails.
      }
      if (mounted) {
        setState(() => _picking = false);
        if (strippedMotion) _showStaticPhotoToast();
      }
    }
  }

  Future<void> _pickEntity(ComposerEntity entity) async {
    final editing = _text.value;
    _textFocus.unfocus();
    final token = await showAppBottomSheet<String>(
      context,
      builder: (_) => ComposerEntityPicker(
        entity: entity,
        getJson: widget.getEntitySuggestions,
      ),
    );
    if (!mounted || !_current || token == null || _sending) return;

    final selection = editing.selection;
    final valid = selection.isValid && selection.end <= editing.text.length;
    final start = valid ? selection.start : editing.text.length;
    final end = valid ? selection.end : start;
    final suffix = entity == ComposerEntity.mention &&
            (end == editing.text.length ||
                !RegExp(r'\s').hasMatch(editing.text[end]))
        ? ' '
        : '';
    final insertion = '$token$suffix';
    final next = editing.text.replaceRange(start, end, insertion);
    if (next.characters.length > _maxLength) {
      showAppToast(context, ui(context, Copy.upTo0Characters, [_maxLength]),
          tone: AppToastTone.neutral);
      return;
    }
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + insertion.length),
    );
    _textChanged(next);
    _textFocus.requestFocus();
  }

  Widget _attachments(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    final active = !_picking && !_sending && !_closing;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (index, photo) in _photos.indexed)
          SizedBox.square(
            key: ValueKey(photo.path),
            dimension: 90,
            child: Stack(fit: StackFit.expand, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(appMediaThumbRadius),
                child: Image.file(photo,
                    fit: BoxFit.cover,
                    cacheWidth: 240,
                    gaplessPlayback: true,
                    errorBuilder: (_, __, ___) =>
                        const Center(child: Icon(Icons.broken_image_outlined))),
              ),
              Align(
                alignment: AlignmentDirectional.topEnd,
                child: IconButton.filledTonal(
                  tooltip: strings.composerRemovePhoto,
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: !active
                      ? null
                      : () {
                          setState(() {
                            _photos.removeAt(index);
                            if (_photos.isEmpty) {
                              _originalPhotos = _persisted.originalPhotos;
                            }
                          });
                          unawaited(_refreshPhotoBytes());
                          _draftChanged();
                        },
                ),
              ),
            ]),
          ),
      ]),
    ]);
  }

  Future<void> _pickVisibility(AppLocalizations strings) async {
    _textFocus.unfocus();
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
            selected: value == _visibility,
          ),
      ],
    );
    if (!mounted ||
        !_current ||
        option == null ||
        option == _visibility ||
        _sending) return;
    if (option == PostVisibility.everyone) {
      final confirmed = await showAppConfirmDialog(
        context,
        title: strings.postVisibilityConfirm(strings.composerVisibilityPublic),
        message: strings.composerPublicWarning,
        cancelLabel: strings.cancel,
        confirmLabel: strings.postVisibilityApply,
      );
      if (!mounted || !_current || !confirmed) return;
    }
    setState(() => _visibility = option);
    _draftChanged();
  }

  void _textChanged(String text) {
    if (!_current || _sending || _closing) return;
    widget.onTextChanged?.call(text);
    _draftChanged();
    setState(() {});
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (!_canSend) return;
    if (_text.text.characters.length > _maxLength) {
      unawaited(AppHaptics.heavy(context));
      showAppToast(context, ui(context, Copy.upTo0Characters, [_maxLength]),
          tone: AppToastTone.error);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final draft = _draft;
    try {
      await _pendingSave;
      if (!mounted || !_current) return;
      if (widget.sendOriginal case final send?) {
        await send(draft);
      } else if (widget.sendWithPhotoOptions case final send?) {
        await send(text, _photos.firstOrNull, _originalPhotos);
      } else if (widget.sendWithPhoto case final send?) {
        await send(text, _photos.firstOrNull);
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
      if (mounted && _current && ModalRoute.isCurrentOf(context) == true) {
        unawaited(AppHaptics.medium(context));
        if (cleanupFailed) {
          widget.onDraftCleanupFailure?.call();
          showAppToast(
              context,
              widget.draftKind == DraftKind.post
                  ? _strings.postPublishedButTheDraftCouldNot
                  : _strings.draftSentCleanupFailed,
              tone: AppToastTone.error);
        }
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted && _current) {
        setState(() => _error = error is FeedException
            ? error.displayMessage
            : Copy.sendingFailedCheckTheResultBeforeTrying);
      }
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      } else if (_temporaryPhotos case final directory?) {
        await _deletePhotos(directory);
      }
    }
  }

  Widget _quote(BuildContext context) {
    final quote = widget.quote!;
    final colors = Theme.of(context).colorScheme;
    final image = quote.image ?? quote.avatar;
    return Padding(
      key: const ValueKey('composer-quote'),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ClipRRect(
          key: ValueKey(quote.image != null
              ? 'composer-quote-photo'
              : 'composer-quote-avatar'),
          borderRadius: BorderRadius.circular(
              quote.image != null ? appMediaThumbRadius : appCapsuleRadius),
          child: SizedBox.square(
              dimension: quote.image != null ? 52 : 42,
              child: image == null
                  ? Icon(Icons.person_outline, color: colors.onSurfaceVariant)
                  : CachedImage(image,
                      fit: BoxFit.cover,
                      cacheWidth: 160,
                      errorBuilder: (_, __, ___) => Icon(quote.image != null
                          ? Icons.broken_image_outlined
                          : Icons.person_outline))),
        ),
        const SizedBox(width: 12),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SafeEmojiText(quote.author,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          SafeEmojiText(quote.text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: colors.onSurfaceVariant)),
        ])),
      ]),
    );
  }

  bool get _toolbarActive => _current && !_picking && !_sending && !_closing;

  List<Widget> _appBarActions(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const padding = EdgeInsets.symmetric(horizontal: 11);
    return [
      if (widget.original != null && widget.showVisibility)
        Tooltip(
          message: _strings.composerVisibility,
          child: TextButton(
            style: TextButton.styleFrom(
              backgroundColor: colors.surfaceContainerHigh,
              foregroundColor: colors.onSurface,
              padding: padding,
              minimumSize: const Size(0, 36),
            ),
            onPressed: _toolbarActive ? () => _pickVisibility(_strings) : null,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * .32),
                child: Text(postVisibilityLabel(_strings, _visibility),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              const Icon(Icons.expand_more, size: 16),
            ]),
          ),
        ),
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 4, end: 8),
        child: FilledButton(
          key: const Key('composer-send'),
          style: FilledButton.styleFrom(
            padding: padding,
            minimumSize: const Size(0, 36),
          ),
          onPressed: _canSend ? _send : null,
          child: Text(_sending
              ? ui(context, Copy.sending)
              : widget.original != null && widget.submitLabel == Copy.send
                  ? _strings.composerPublish
                  : ui(context, widget.submitLabel)),
        ),
      ),
    ];
  }

  Widget _toolbar(BuildContext context) {
    final active = _toolbarActive;
    final count = _text.text.characters.length;
    final theme = Theme.of(context);
    final emoji = EmojiScope.of(context);
    final insets = MediaQuery.viewInsetsOf(context);
    final height = MediaQuery.sizeOf(context).height;
    var panelHeight = (height * .32).clamp(96.0, 260.0);
    if (_showEmoji && _emojiSearchFocused && insets.bottom > 0) {
      panelHeight = math.min(
          panelHeight, math.max(120.0, height - insets.bottom - 140.0));
    }
    return Padding(
      key: const ValueKey('composer-toolbar'),
      padding: EdgeInsets.only(
          bottom: (_showEmoji && !_emojiSearchFocused) ? 0 : insets.bottom),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Divider(height: 1),
          if (_photos.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Semantics(
                  button: true,
                  toggled: _originalPhotos,
                  child: InkWell(
                    key: const ValueKey('composer-original-photo-toggle'),
                    borderRadius: BorderRadius.circular(appCapsuleRadius),
                    onTap: active
                        ? () {
                            unawaited(AppHaptics.selection(context));
                            setState(() => _originalPhotos = !_originalPhotos);
                            _draftChanged();
                          }
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(
                          _originalPhotos
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          size: 18,
                          color: _originalPhotos
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _photosTotalBytes != null
                              ? _strings.composerOriginalPhotoWithSize(
                                  _formatPhotoSize(_photosTotalBytes!))
                              : _strings.composerOriginalPhoto,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: _originalPhotos
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(children: [
              if (widget.original != null ||
                  widget.sendWithPhoto != null ||
                  widget.sendWithPhotoOptions != null)
                IconButton(
                  tooltip: _strings.composerAddPhotos,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  onPressed: active && _photos.length < _maxPhotos
                      ? _pickPhotos
                      : null,
                ),
              if (widget.draftsBox case final box? when widget.original != null)
                ListenableBuilder(
                  listenable: box,
                  builder: (context, _) {
                    final count = box
                        .cached(widget.draftOwner)
                        .where((entry) =>
                            widget.onPickInteractionDraft != null ||
                            entry.kind == DraftKind.post)
                        .length;
                    const icon = Icon(Icons.drafts_outlined);
                    return IconButton(
                      tooltip: _strings.drafts,
                      onPressed: active ? () => _pickDraft(box) : null,
                      icon: count == 0
                          ? icon
                          : Badge.count(count: count, child: icon),
                    );
                  },
                ),
              for (final entity in ComposerEntity.values)
                IconButton(
                  tooltip: entity.actionLabel(_strings),
                  icon: Icon(entity == ComposerEntity.mention
                      ? Icons.alternate_email
                      : Icons.tag),
                  onPressed: active ? () => _pickEntity(entity) : null,
                ),
              if (emoji != null)
                IconButton(
                  tooltip: _showEmoji
                      ? _strings.composerShowKeyboard
                      : ui(context, Copy.weiboEmoji),
                  icon: Icon(_showEmoji
                      ? Icons.keyboard_outlined
                      : Icons.sentiment_satisfied_alt_outlined),
                  onPressed: active ? _toggleEmoji : null,
                ),
              const SizedBox(width: 4),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('$count/$_maxLength',
                        key: const ValueKey('composer-counter'),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: count > _maxLength
                              ? theme.colorScheme.error
                              : theme.colorScheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        )),
                  ),
                ),
              ),
            ]),
          ),
          if (emoji != null && _showEmoji)
            IgnorePointer(
              ignoring: !active,
              child: SizedBox(
                height: panelHeight,
                child: EmojiPickerPanel(
                  store: emoji,
                  onSearchModeChanged: (active) => _emojiSearching = active,
                  onSearchFocusChanged: (focused) {
                    if (mounted && _emojiSearchFocused != focused) {
                      setState(() => _emojiSearchFocused = focused);
                    }
                  },
                  controller: _text,
                  onChanged: _textChanged,
                  maxLength: _maxLength,
                ),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _livePhotoEditNotice(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(appInputRadius),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(Icons.info_outline,
                  size: 16, color: colors.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(_strings.composerLivePhotoEditWarning,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    )),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_showEmoji &&
            !_sending &&
            !_picking &&
            !_closing &&
            _pendingSave == null &&
            !_hasUnsavedInput,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) {
            if (result != true &&
                _current &&
                !_sending &&
                !_picking &&
                !_hasUnsavedInput &&
                _text.text.isEmpty &&
                _photos.isEmpty) {
              widget.onEmptyExit?.call();
            }
            return;
          }
          // The picker handles this back action even after the keyboard closes.
          if (_showEmoji && _emojiSearching) return;
          if (_showEmoji && _toolbarActive) {
            setState(_hideEmoji);
          } else {
            unawaited(_close());
          }
        },
        child: Scaffold(
          appBar: AppBar(
            title: UiText(widget.title,
                maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: _appBarActions(context),
            leading: IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                icon: const Icon(Icons.close),
                onPressed: _sending || _picking || _closing ? null : _close),
          ),
          bottomNavigationBar: _current ? _toolbar(context) : null,
          body: !_current
              ? const Center(
                  child: UiText(Copy.yourLoginHasChangedReopenTheComposer))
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
                          _livePhotoEditNotice(context),
                        if (widget.quote != null && !widget.quoteBelow) ...[
                          _quote(context),
                          const Divider(height: 1),
                          const SizedBox(height: 12)
                        ],
                        TextField(
                            controller: _text,
                            focusNode: _textFocus,
                            autofocus: true,
                            enabled: !_sending && !_closing,
                            minLines: 5,
                            maxLines: 10,
                            onChanged: _textChanged,
                            decoration: InputDecoration(
                                hintText: ui(
                                    context,
                                    widget.allowEmpty
                                        ? Copy.addACommentOptional
                                        : Copy.writeSomething),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                filled: false,
                                contentPadding: EdgeInsets.zero)),
                        if (_photos.isNotEmpty) _attachments(context),
                        if (!pinQuoteBelow &&
                            widget.quote != null &&
                            widget.quoteBelow) ...[
                          const Divider(height: 1),
                          _quote(context)
                        ],
                        if (widget.extraOptions case final options?) options,
                        if (_error != null)
                          UiText(_error!,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error)),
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
                          child: _quote(context),
                        ),
                      ],
                    );
                  })),
        ),
      );
}
