import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/detail/composer/composer_state.dart';
import 'package:flutterweibo/detail/composer_entity_picker.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/detail/post_visibility.dart';
import 'package:flutterweibo/emoji/emoji_picker.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/emoji/safe_emoji_text.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/ui/app_theme_data.dart'
    show appCapsuleRadius, appInputRadius;
import 'package:flutterweibo/ui/app_ui.dart';

String formatComposerPhotoSize(int bytes) {
  const mib = 1024 * 1024;
  if (bytes >= mib) return '${(bytes / mib).toStringAsFixed(1)} MB';
  return '${(bytes / 1024).toStringAsFixed(2)} KB';
}

class ComposerPhotoStrip extends StatelessWidget {
  const ComposerPhotoStrip({
    super.key,
    required this.photos,
    required this.active,
    required this.onRemove,
  });

  final List<File> photos;
  final bool active;
  final ValueChanged<int> onRemove;

  static const _topGap = SizedBox(height: 12);
  static const _brokenImageIcon = Center(
    child: Icon(Icons.broken_image_outlined),
  );
  static const _removeIcon = Icon(Icons.close, size: 16);

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _topGap,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (index, photo) in photos.indexed)
              SizedBox.square(
                key: ValueKey(photo.path),
                dimension: 90,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(appMediaThumbRadius),
                      child: Image.file(
                        photo,
                        fit: BoxFit.cover,
                        cacheWidth: 240,
                        gaplessPlayback: true,
                        errorBuilder: (_, __, ___) => _brokenImageIcon,
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.topEnd,
                      child: IconButton.filledTonal(
                        tooltip: strings.composerRemovePhoto,
                        icon: _removeIcon,
                        onPressed: active ? () => onRemove(index) : null,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class ComposerQuoteCard extends StatelessWidget {
  const ComposerQuoteCard({super.key, required this.quote});

  final ComposerQuote quote;

  static const _padding = EdgeInsets.symmetric(vertical: 12);
  static const _gap = SizedBox(width: 12);
  static const _bodyGap = SizedBox(height: 4);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final image = quote.image ?? quote.avatar;
    final hasImage = quote.image != null;
    return Padding(
      key: const ValueKey('composer-quote'),
      padding: _padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            key: ValueKey(
                hasImage ? 'composer-quote-photo' : 'composer-quote-avatar'),
            borderRadius: BorderRadius.circular(
                hasImage ? appMediaThumbRadius : appCapsuleRadius),
            child: SizedBox.square(
              dimension: hasImage ? 52 : 42,
              child: image == null
                  ? Icon(Icons.person_outline, color: colors.onSurfaceVariant)
                  : CachedImage(
                      image,
                      fit: BoxFit.cover,
                      cacheWidth: 160,
                      errorBuilder: (_, __, ___) => Icon(
                        hasImage
                            ? Icons.broken_image_outlined
                            : Icons.person_outline,
                      ),
                    ),
            ),
          ),
          _gap,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SafeEmojiText(
                  quote.author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                _bodyGap,
                SafeEmojiText(
                  quote.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ComposerVisibilityButton extends StatelessWidget {
  const ComposerVisibilityButton({
    super.key,
    required this.strings,
    required this.visibility,
    required this.onPressed,
  });

  final AppLocalizations strings;
  final PostVisibility visibility;
  final VoidCallback? onPressed;

  static const _padding = EdgeInsets.symmetric(horizontal: 11);
  static const _expandIcon = Icon(Icons.expand_more, size: 16);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: strings.composerVisibility,
      child: TextButton(
        style: TextButton.styleFrom(
          backgroundColor: colors.surfaceContainerHigh,
          foregroundColor: colors.onSurface,
          padding: _padding,
          minimumSize: const Size(0, 36),
        ),
        onPressed: onPressed,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .32),
              child: Text(
                postVisibilityLabel(strings, visibility),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            _expandIcon,
          ],
        ),
      ),
    );
  }
}

class ComposerSendButton extends StatelessWidget {
  const ComposerSendButton({
    super.key,
    required this.textController,
    required this.isCanSend,
    required this.sending,
    required this.isOriginal,
    required this.submitLabel,
    required this.strings,
    required this.onSend,
  });

  final TextEditingController textController;
  final bool Function() isCanSend;
  final bool sending;
  final bool isOriginal;
  final Copy submitLabel;
  final AppLocalizations strings;
  final VoidCallback onSend;

  static const _buttonPadding = EdgeInsets.symmetric(horizontal: 11);
  static const _outerPadding = EdgeInsetsDirectional.only(start: 4, end: 8);

  @override
  Widget build(BuildContext context) => Padding(
        padding: _outerPadding,
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: textController,
          builder: (context, value, child) => FilledButton(
            key: const Key('composer-send'),
            style: FilledButton.styleFrom(
              padding: _buttonPadding,
              minimumSize: const Size(0, 36),
            ),
            onPressed: isCanSend() ? onSend : null,
            child: Text(
              sending
                  ? ui(context, Copy.sending)
                  : isOriginal && submitLabel == Copy.send
                      ? strings.composerPublish
                      : ui(context, submitLabel),
            ),
          ),
        ),
      );
}

class ComposerOriginalPhotoToggle extends StatelessWidget {
  const ComposerOriginalPhotoToggle({
    super.key,
    required this.active,
    required this.originalPhotos,
    required this.photosTotalBytes,
    required this.strings,
    required this.onToggle,
  });

  final bool active;
  final bool originalPhotos;
  final int? photosTotalBytes;
  final AppLocalizations strings;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Semantics(
          button: true,
          toggled: originalPhotos,
          child: InkWell(
            key: const ValueKey('composer-original-photo-toggle'),
            borderRadius: BorderRadius.circular(appCapsuleRadius),
            onTap: active
                ? () {
                    unawaited(AppHaptics.selection(context));
                    onToggle();
                  }
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    originalPhotos
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    size: 18,
                    color: originalPhotos
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    photosTotalBytes != null
                        ? strings.composerOriginalPhotoWithSize(
                            formatComposerPhotoSize(photosTotalBytes!))
                        : strings.composerOriginalPhoto,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: originalPhotos
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ComposerToolbar extends StatelessWidget {
  const ComposerToolbar({
    super.key,
    required this.active,
    required this.showEmoji,
    required this.emojiSearchFocused,
    required this.hasPhotos,
    required this.originalPhotos,
    required this.photosTotalBytes,
    required this.canShowPhotoButton,
    required this.canAddMorePhotos,
    required this.draftsBox,
    required this.showDraftsButton,
    required this.draftOwner,
    required this.allowInteractionDrafts,
    required this.textController,
    required this.strings,
    required this.onToggleOriginalPhotos,
    required this.onPickPhotos,
    required this.onPickDraft,
    required this.onPickEntity,
    required this.onToggleEmoji,
    required this.onEmojiSearchModeChanged,
    required this.onEmojiSearchFocusChanged,
    required this.onTextChanged,
  });

  final bool active;
  final bool showEmoji;
  final bool emojiSearchFocused;
  final bool hasPhotos;
  final bool originalPhotos;
  final int? photosTotalBytes;
  final bool canShowPhotoButton;
  final bool canAddMorePhotos;
  final DraftsBoxStore? draftsBox;
  final bool showDraftsButton;
  final String? draftOwner;
  final bool allowInteractionDrafts;
  final EmojiSafeTextEditingController textController;
  final AppLocalizations strings;
  final VoidCallback onToggleOriginalPhotos;
  final VoidCallback onPickPhotos;
  final ValueChanged<DraftsBoxStore> onPickDraft;
  final ValueChanged<ComposerEntity> onPickEntity;
  final VoidCallback onToggleEmoji;
  final ValueChanged<bool> onEmojiSearchModeChanged;
  final ValueChanged<bool> onEmojiSearchFocusChanged;
  final ValueChanged<String> onTextChanged;

  static const _divider = Divider(height: 1);
  static const _draftsIcon = Icon(Icons.drafts_outlined);
  static const _addPhotosIcon = Icon(Icons.add_photo_alternate_outlined);
  static const _mentionIcon = Icon(Icons.alternate_email);
  static const _topicIcon = Icon(Icons.tag);
  static const _keyboardIcon = Icon(Icons.keyboard_outlined);
  static const _emojiIcon = Icon(Icons.sentiment_satisfied_alt_outlined);
  static const _tabularFeatures = [FontFeature.tabularFigures()];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final emoji = EmojiScope.of(context);
    final insets = MediaQuery.viewInsetsOf(context);
    final height = MediaQuery.sizeOf(context).height;
    var panelHeight = (height * .32).clamp(96.0, 260.0);
    if (showEmoji && emojiSearchFocused && insets.bottom > 0) {
      panelHeight = math.min(
          panelHeight, math.max(120.0, height - insets.bottom - 140.0));
    }
    return Padding(
      key: const ValueKey('composer-toolbar'),
      padding: EdgeInsets.only(
          bottom: (showEmoji && !emojiSearchFocused) ? 0 : insets.bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _divider,
            if (hasPhotos) ...[
              ComposerOriginalPhotoToggle(
                active: active,
                originalPhotos: originalPhotos,
                photosTotalBytes: photosTotalBytes,
                strings: strings,
                onToggle: onToggleOriginalPhotos,
              ),
              _divider,
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                children: [
                  if (canShowPhotoButton)
                    IconButton(
                      tooltip: strings.composerAddPhotos,
                      icon: _addPhotosIcon,
                      onPressed:
                          active && canAddMorePhotos ? onPickPhotos : null,
                    ),
                  if (draftsBox case final box? when showDraftsButton)
                    ListenableBuilder(
                      listenable: box,
                      builder: (context, _) {
                        var count = 0;
                        for (final entry in box.cached(draftOwner)) {
                          if (allowInteractionDrafts ||
                              entry.kind == DraftKind.post) {
                            count++;
                          }
                        }
                        return IconButton(
                          tooltip: strings.drafts,
                          onPressed: active ? () => onPickDraft(box) : null,
                          icon: count == 0
                              ? _draftsIcon
                              : Badge.count(count: count, child: _draftsIcon),
                        );
                      },
                    ),
                  for (final entity in ComposerEntity.values)
                    IconButton(
                      tooltip: entity.actionLabel(strings),
                      icon: entity == ComposerEntity.mention
                          ? _mentionIcon
                          : _topicIcon,
                      onPressed: active ? () => onPickEntity(entity) : null,
                    ),
                  if (emoji != null)
                    IconButton(
                      tooltip: showEmoji
                          ? strings.composerShowKeyboard
                          : ui(context, Copy.weiboEmoji),
                      icon: showEmoji ? _keyboardIcon : _emojiIcon,
                      onPressed: active ? onToggleEmoji : null,
                    ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: textController,
                          builder: (context, value, child) {
                            final count = value.text.characters.length;
                            return Text(
                              '$count/${ComposerStateBase.maxLength}',
                              key: const ValueKey('composer-counter'),
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: count > ComposerStateBase.maxLength
                                    ? theme.colorScheme.error
                                    : theme.colorScheme.onSurfaceVariant,
                                fontFeatures: _tabularFeatures,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (emoji != null && showEmoji)
              IgnorePointer(
                ignoring: !active,
                child: SizedBox(
                  height: panelHeight,
                  child: EmojiPickerPanel(
                    store: emoji,
                    onSearchModeChanged: onEmojiSearchModeChanged,
                    onSearchFocusChanged: onEmojiSearchFocusChanged,
                    controller: textController,
                    onChanged: onTextChanged,
                    maxLength: ComposerStateBase.maxLength,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ComposerLivePhotoNotice extends StatelessWidget {
  const ComposerLivePhotoNotice({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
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
                child: Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
