import 'dart:async';

import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../feed/feed_data.dart';
import '../feed/keyword_filters.dart';
import '../l10n/ui_text.dart';
import '../l10n/app_localizations.dart';
import '../emoji/emoji_text.dart';
import '../identity/user_name.dart';
import '../reading/cached_image.dart';
import 'comment_images.dart';
import 'entry_meta_line.dart';
import 'text_translation.dart';
import 'post_actions.dart';
import 'post_detail_api.dart';
import '../ui/app_ui.dart';
import 'post_action_button.dart' show animatedLikeIcon, formatInteractionCount;
import 'page/numeric_id.dart';

enum _CommentChoice {
  reply,
  like,
  viewChain,
  copyFullText,
  translate,
  viewProfile,
  viewImages,
  delete,
  block,
}

/// Each menu targets its own comment, including replies.

class CommentLikeMenu extends StatefulWidget {
  const CommentLikeMenu({
    super.key,
    required this.entry,
    this.enabled = true,
    this.compact = false,
    this.onReply,
    this.onOpenAuthor,
    this.onViewChain,
    this.showMenuButton = true,
    this.likedOverride,
    this.onLikeChanged,
    this.canDelete = false,
    this.onDelete,
  });
  final DetailEntry entry;
  final bool enabled;
  final bool compact, showMenuButton, canDelete;
  final bool? likedOverride;
  final ValueChanged<bool>? onLikeChanged;
  final Future<bool> Function()? onDelete;
  final VoidCallback? onReply;
  final VoidCallback? onOpenAuthor;
  final VoidCallback? onViewChain;
  @override
  State<CommentLikeMenu> createState() => CommentLikeMenuState();
}

class CommentLikeMenuState extends State<CommentLikeMenu> {
  bool _busy = false;
  bool _menuOpen = false;
  bool? _liked;
  int? _generation;
  bool get _value =>
      _liked ?? widget.likedOverride ?? widget.entry.liked ?? false;
  int get _likeCount {
    final base = widget.entry.likeCount ?? 0;
    final initial = widget.entry.liked ?? false;
    final current = _value;
    if (current == initial) return base;
    return (base + (current ? 1 : -1)).clamp(0, 1 << 30);
  }

  @override
  void didUpdateWidget(CommentLikeMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.entry, widget.entry) ||
        oldWidget.likedOverride != widget.likedOverride) {
      _liked = null;
    }
  }

  bool get _canMuteAuthor {
    final uid = widget.entry.uid;
    return uid != null &&
        isPositiveDecimalId(uid) &&
        widget.entry.author.trim().isNotEmpty;
  }

  Future<void> _setLike(PostActionsApi actions, bool value) async {
    if (_busy) return;
    final id = widget.entry.id;
    final generation = actions.generation?.call();
    final previous = _liked;
    setState(() {
      _busy = true;
      _liked = value;
    });
    try {
      await actions.setCommentLiked(id, value);
      if (mounted &&
          widget.entry.id == id &&
          actions.generation?.call() == generation) {
        setState(() => _liked = value);
        widget.onLikeChanged?.call(value);
      }
    } catch (error) {
      if (mounted) {
        if (widget.entry.id == id && actions.generation?.call() == generation) {
          setState(() => _liked = previous);
        }
        showAppToast(
            context,
            ui(
                context,
                error is FeedException
                    ? error.displayMessage
                    : Copy.actionFailedCheckTheResultBeforeTrying),
            tone: AppToastTone.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> openMenu() async {
    if (_menuOpen || _busy) return;
    final id = widget.entry.id;
    _menuOpen = true;
    try {
      await showCommentActionMenu(
        context,
        entry: widget.entry,
        enabled: widget.enabled,
        isEnabled: () => mounted && widget.enabled,
        setLike: (actions, value) async {
          if (!mounted || widget.entry.id != id) return;
          await _setLike(actions, value);
        },
        likedOverride: _value,
        onLikeChanged: (value) {
          if (!mounted || widget.entry.id != id) return;
          setState(() => _liked = value);
          widget.onLikeChanged?.call(value);
        },
        onReply: widget.onReply,
        onOpenAuthor: widget.onOpenAuthor,
        onViewChain: widget.onViewChain,
        canDelete: widget.canDelete,
        onDelete: widget.onDelete,
      );
    } finally {
      _menuOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final actions = PostActions.maybeOf(context);
    final filters = KeywordFilterScope.of(context);
    final hasText = widget.entry.text.trim().isNotEmpty;
    final canBlock = filters != null && (_canMuteAuthor || hasText);
    if (actions == null &&
        widget.onReply == null &&
        widget.onViewChain == null &&
        widget.entry.images.isEmpty &&
        !widget.canDelete &&
        !hasText &&
        widget.onOpenAuthor == null &&
        !canBlock) {
      return const SizedBox.shrink();
    }
    if (_generation != actions?.generation?.call()) {
      _generation = actions?.generation?.call();
      _liked = null;
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final liked = _value;
    final count = _likeCount;
    final likeColor = liked ? appLikedColor(colors) : colors.onSurfaceVariant;
    final canOpen = widget.enabled ||
        widget.onViewChain != null ||
        widget.entry.images.isNotEmpty ||
        hasText ||
        widget.onOpenAuthor != null ||
        canBlock;
    final menuButton = IconButton(
      key: ValueKey('comment-menu-${widget.entry.id}'),
      tooltip: ui(context, Copy.commentOptions),
      icon: const Icon(Icons.more_horiz),
      iconSize: widget.compact ? 20 : 24,
      padding: widget.compact ? EdgeInsets.zero : const EdgeInsets.all(8),
      constraints: widget.compact
          ? const BoxConstraints(minWidth: 44, minHeight: 42)
          : null,
      style: widget.compact
          ? const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap)
          : null,
      onPressed: canOpen && !_busy ? openMenu : null,
    );
    if (actions == null)
      return widget.showMenuButton ? menuButton : const SizedBox.shrink();
    final likeLabel = ui(context, liked ? Copy.unlike : Copy.like);
    final compactCount =
        count > 0 ? formatInteractionCount(context, count) : '';
    final likeButton = Semantics(
      button: true,
      selected: liked,
      label: count > 0 ? '$likeLabel $compactCount' : likeLabel,
      child: Tooltip(
        message: likeLabel,
        child: AppPressable(
          enableFeedback: false,
          key: ValueKey('comment-like-${widget.entry.id}'),
          borderRadius: BorderRadius.circular(appCapsuleRadius),
          onPressed: widget.enabled && !_busy
              ? () {
                  unawaited(AppHaptics.light(context));
                  unawaited(_setLike(actions, !liked));
                }
              : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 42),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    animatedLikeIcon(
                        context,
                        Icon(
                          liked
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: widget.compact ? 17 : 19,
                          color: likeColor,
                          key: ValueKey(liked),
                        )),
                    if (count > 0) ...[
                      const SizedBox(width: 3),
                      Text(
                        compactCount,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: likeColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ]),
            ),
          ),
        ),
      ),
    );
    if (!widget.showMenuButton) return likeButton;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      likeButton,
      menuButton,
    ]);
  }
}

/// Collapses [CommentLikeMenu]'s 42dp touch-target height to a 20dp layout
/// slot so compact footer rows keep balanced vertical margins.
class CompactCommentLikeSlot extends StatelessWidget {
  const CompactCommentLikeSlot({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 20,
        child: OverflowBox(
          fit: OverflowBoxFit.deferToChild,
          minHeight: 0,
          maxHeight: 42,
          child: child,
        ),
      );
}

Future<void> showCommentActionMenu(
  BuildContext context, {
  required DetailEntry entry,
  required bool enabled,
  bool Function()? isEnabled,
  Future<void> Function(PostActionsApi actions, bool value)? setLike,
  bool? likedOverride,
  ValueChanged<bool>? onLikeChanged,
  VoidCallback? onReply,
  VoidCallback? onOpenAuthor,
  VoidCallback? onViewChain,
  bool canDelete = false,
  Future<bool> Function()? onDelete,
}) async {
  final actions = PostActions.maybeOf(context);
  final filters = KeywordFilterScope.of(context);
  final generation = actions?.generation?.call();
  final liked = likedOverride ?? entry.liked ?? false;
  final hasText = entry.text.trim().isNotEmpty;
  final canMuteAuthor =
      isPositiveDecimalId(entry.uid ?? '') && entry.author.trim().isNotEmpty;
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));
  final items = <AppSheetAction<_CommentChoice>>[
    if (onReply != null)
      AppSheetAction(
          value: _CommentChoice.reply,
          enabled: enabled,
          icon: Icons.reply_rounded,
          label: ui(context, Copy.reply)),
    if (actions != null)
      AppSheetAction(
          value: _CommentChoice.like,
          enabled: enabled,
          hapticOnSelect: false,
          icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          label: ui(context, liked ? Copy.unlike : Copy.like)),
    if (onViewChain != null)
      AppSheetAction(
          value: _CommentChoice.viewChain,
          icon: Icons.forum_outlined,
          label: strings.viewReplyChain),
    if (entry.images.isNotEmpty)
      AppSheetAction(
          value: _CommentChoice.viewImages,
          icon: Icons.photo_library_outlined,
          label: entry.images.length == 1
              ? strings.viewCommentImages
              : strings.viewCommentImagesCount(entry.images.length)),
    if (hasText) ...[
      AppSheetAction(
          value: _CommentChoice.copyFullText,
          icon: Icons.content_copy_outlined,
          label: strings.copyFullText),
      AppSheetAction(
          value: _CommentChoice.translate,
          icon: Icons.translate,
          label: strings.translateText),
    ],
    if (onOpenAuthor != null)
      AppSheetAction(
          value: _CommentChoice.viewProfile,
          icon: Icons.person_outline_rounded,
          label: strings.viewAuthorProfile),
    if (canDelete && onDelete != null)
      AppSheetAction(
          value: _CommentChoice.delete,
          enabled: enabled,
          destructive: true,
          icon: Icons.delete_outline,
          label: strings.deleteComment),
  ];
  final block = filters != null && (canMuteAuthor || hasText)
      ? AppSheetAction(
          value: _CommentChoice.block,
          icon: Icons.block_outlined,
          label: strings.feedBlock)
      : null;
  if (items.isEmpty && block == null) return;
  var imageIndex = 0;
  final choice = await showAppActionSheet<_CommentChoice>(
    context,
    header: Builder(
        builder: (sheetContext) => _CommentQuote(
              entry: entry,
              strings: strings,
              onImage: (index) {
                imageIndex = index;
                Navigator.of(sheetContext).pop(_CommentChoice.viewImages);
              },
            )),
    actions: items.isEmpty ? [block!] : items,
    footerAction: items.isEmpty ? null : block,
  );
  if (!context.mounted ||
      choice == null ||
      actions?.generation?.call() != generation) return;
  // The row can be disabled (or replaced) while the sheet is open.
  bool live() => isEnabled?.call() ?? enabled;
  try {
    switch (choice) {
      case _CommentChoice.reply:
        if (!live()) return;
        onReply?.call();
      case _CommentChoice.like:
        if (actions == null || !live()) return;
        unawaited(AppHaptics.light(context));
        if (setLike != null) {
          // The owning row holds its busy flag and applies the result itself.
          await setLike(actions, !liked);
          return;
        }
        await actions.setCommentLiked(entry.id, !liked);
        if (context.mounted && actions.generation?.call() == generation) {
          onLikeChanged?.call(!liked);
        }
      case _CommentChoice.viewChain:
        onViewChain?.call();
      case _CommentChoice.copyFullText:
        await Clipboard.setData(ClipboardData(text: entry.text));
        if (context.mounted) {
          showAppToast(context, strings.shareCopied,
              tone: AppToastTone.success);
        }
      case _CommentChoice.translate:
        await showTextTranslation(context, entry.text);
      case _CommentChoice.viewImages:
        await openCommentImages(context, entry.images,
            initialIndex: imageIndex);
      case _CommentChoice.viewProfile:
        onOpenAuthor?.call();
      case _CommentChoice.delete:
        if (onDelete == null || !canDelete || !live()) return;
        final confirmed = await showAppConfirmDialog(context,
            title: strings.deleteCommentQuestion,
            message: strings.deleteCommentWarning,
            cancelLabel: ui(context, Copy.cancel),
            confirmLabel: strings.deleteComment,
            destructive: true);
        if (confirmed &&
            context.mounted &&
            live() &&
            actions?.generation?.call() == generation) {
          await onDelete();
        }
      case _CommentChoice.block:
        if (filters != null) {
          await showEntryBlockMenu(context, filters,
              uid: entry.uid, author: entry.author);
        }
    }
  } catch (error) {
    if (context.mounted) {
      showAppToast(
          context,
          ui(
              context,
              error is FeedException
                  ? error.displayMessage
                  : Copy.actionFailedCheckTheResultBeforeTrying),
          tone: AppToastTone.error);
    }
  }
}

class _CommentQuote extends StatelessWidget {
  const _CommentQuote(
      {required this.entry, required this.strings, required this.onImage});
  final DetailEntry entry;
  final AppLocalizations strings;
  final ValueChanged<int> onImage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted =
        theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(appInputRadius)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CachedAvatar(url: entry.avatar, radius: 12),
          const SizedBox(width: 8),
          Expanded(
              child: UserName(
                  name: entry.author,
                  identity: entry.identity,
                  style: theme.textTheme.labelLarge)),
          if (entry.time.isNotEmpty || entry.region.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 8),
                child: EntryMetaLine(
                    entry: entry, padding: EdgeInsets.zero, style: muted),
              ),
            ),
        ]),
        if (entry.text.trim().isNotEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 6),
              child: EmojiText(entry.text,
                  mentions: entry.mentionLinks,
                  observed: entry.emojiImages,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium))
        else if (entry.images.isNotEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(strings.imageCommentPlaceholder, style: muted)),
        if (entry.images.isNotEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(spacing: 4, runSpacing: 4, children: [
                for (final (i, img) in entry.images.take(4).indexed)
                  Semantics(
                      button: true,
                      label: '${strings.viewCommentImages} ${i + 1}',
                      child: InkWell(
                          onTap: () => onImage(i),
                          child: ClipRRect(
                              borderRadius:
                                  BorderRadius.circular(appMediaThumbRadius),
                              child: SizedBox.square(
                                  dimension: 44,
                                  child: Stack(fit: StackFit.expand, children: [
                                    CachedImage(
                                        img.thumbnailUrl.isEmpty
                                            ? img.viewerUrl
                                            : img.thumbnailUrl,
                                        thumbnail: true,
                                        fit: BoxFit.cover),
                                    if (i == 3 && entry.images.length > 4)
                                      ColoredBox(
                                          color: Colors.black54,
                                          child: Center(
                                              child: Text(
                                                  '+${entry.images.length - 4}',
                                                  style: const TextStyle(
                                                      color: Colors.white)))),
                                  ]))))),
              ])),
      ]),
    );
  }
}
