import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../feed/feed_data.dart';
import '../l10n/ui_text.dart';
import '../l10n/app_localizations.dart';
import 'text_translation.dart';
import 'post_actions.dart';
import 'post_detail_api.dart';
import '../ui/app_ui.dart';

enum _CommentChoice { like, copyFullText, translate }

/// Each menu targets its own comment, including replies.

class CommentLikeMenu extends StatefulWidget {
  const CommentLikeMenu(
      {super.key,
      required this.entry,
      this.enabled = true,
      this.compact = false});
  final DetailEntry entry;
  final bool enabled;
  final bool compact;
  @override
  State<CommentLikeMenu> createState() => _CommentLikeMenuState();
}

class _CommentLikeMenuState extends State<CommentLikeMenu> {
  bool _busy = false;
  bool? _liked;
  int? _generation;
  bool get _value => _liked ?? widget.entry.liked ?? false;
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
    if (!identical(oldWidget.entry, widget.entry)) _liked = null;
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
      }
    } catch (error) {
      if (mounted) {
        if (widget.entry.id == id &&
            actions.generation?.call() == generation) {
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

  Future<void> _openMenu(PostActionsApi? actions) async {
    final id = widget.entry.id;
    final generation = actions?.generation?.call();
    final liked = _value;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final value = await showAppActionSheet<_CommentChoice>(
      context,
      title: strings.commentOptions,
      actions: [
        if (actions != null)
          AppSheetAction(
            value: _CommentChoice.like,
            enabled: widget.enabled,
            hapticOnSelect: false,
            icon:
                liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            label: ui(context, liked ? Copy.unlike : Copy.like),
          ),
        if (widget.entry.text.trim().isNotEmpty) ...[
          AppSheetAction(
            value: _CommentChoice.copyFullText,
            icon: Icons.content_copy_outlined,
            label: strings.copyFullText,
          ),
          AppSheetAction(
            value: _CommentChoice.translate,
            icon: Icons.translate,
            label: strings.translateText,
          ),
        ],
      ],
    );
    if (!mounted ||
        widget.entry.id != id ||
        actions?.generation?.call() != generation) return;
    if (value == _CommentChoice.copyFullText) {
      try {
        await Clipboard.setData(ClipboardData(text: widget.entry.text));
        if (mounted &&
            widget.entry.id == id &&
            actions?.generation?.call() == generation) {
          showAppToast(context, strings.shareCopied, tone: AppToastTone.success);
        }
      } catch (_) {
        if (mounted) {
          showAppToast(
            context,
            ui(context, Copy.actionFailedCheckTheResultBeforeTrying),
            tone: AppToastTone.error,
          );
        }
      }
    } else if (value == _CommentChoice.translate) {
      await showTextTranslation(context, widget.entry.text);
    } else if (value == _CommentChoice.like &&
        widget.enabled &&
        actions != null) {
      unawaited(AppHaptics.light(context));
      await _setLike(actions, !liked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final actions = PostActions.maybeOf(context);
    final hasText = widget.entry.text.trim().isNotEmpty;
    if (actions == null && !hasText) return const SizedBox.shrink();
    if (_generation != actions?.generation?.call()) {
      _generation = actions?.generation?.call();
      _liked = null;
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final liked = _value;
    final count = _likeCount;
    final likeColor = liked ? colors.error : colors.onSurfaceVariant;
    final menuButton = IconButton(
      key: ValueKey('comment-menu-${widget.entry.id}'),
      tooltip: ui(context, Copy.commentOptions),
      icon: const Icon(Icons.more_horiz),
      iconSize: widget.compact ? 20 : 24,
      padding: widget.compact ? EdgeInsets.zero : const EdgeInsets.all(8),
      constraints: widget.compact
          ? const BoxConstraints.tightFor(width: 36, height: 32)
          : null,
      style: widget.compact
          ? const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap)
          : null,
      onPressed: (widget.enabled || hasText) && !_busy
          ? () => _openMenu(actions)
          : null,
    );
    if (actions == null) return menuButton;
    final likeLabel = ui(context, liked ? Copy.unlike : Copy.like);
    final likeButton = Semantics(
      button: true,
      selected: liked,
      label: count > 0 ? '$likeLabel ${uiCount(context, count)}' : likeLabel,
      child: Tooltip(
        message: likeLabel,
        child: AppPressable(
          key: ValueKey('comment-like-${widget.entry.id}'),
          borderRadius: BorderRadius.circular(16),
          onPressed: widget.enabled && !_busy
              ? () {
                  unawaited(AppHaptics.light(context));
                  unawaited(_setLike(actions, !liked));
                }
              : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 34, minHeight: 32),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(
                  liked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  size: widget.compact ? 17 : 19,
                  color: likeColor,
                ),
                if (count > 0) ...[
                  const SizedBox(width: 3),
                  Text(
                    uiCount(context, count),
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
    return Row(mainAxisSize: MainAxisSize.min, children: [
      likeButton,
      menuButton,
    ]);
  }
}
