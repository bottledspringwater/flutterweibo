import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../feed/feed_data.dart';
import '../l10n/ui_text.dart';
import '../l10n/app_localizations.dart';
import 'text_translation.dart';
import 'post_actions.dart';
import 'post_detail_api.dart';
import '../ui/app_ui.dart';

enum _CommentChoice { like, translate }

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
  @override
  void didUpdateWidget(CommentLikeMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.entry, widget.entry)) _liked = null;
  }

  Future<void> _setLike(PostActionsApi actions, bool value) async {
    if (_busy) return;
    final id = widget.entry.id;
    final generation = actions.generation?.call();
    setState(() => _busy = true);
    try {
      await actions.setCommentLiked(id, value);
      if (mounted &&
          widget.entry.id == id &&
          actions.generation?.call() == generation) {
        setState(() => _liked = value);
      }
    } catch (error) {
      if (mounted)
        showAppToast(
            context,
            ui(
                context,
                error is FeedException
                    ? error.displayMessage
                    : Copy.actionFailedCheckTheResultBeforeTrying),
            tone: AppToastTone.error);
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
        if (widget.entry.text.trim().isNotEmpty)
          AppSheetAction(
            value: _CommentChoice.translate,
            icon: Icons.translate,
            label: strings.translateText,
          ),
      ],
    );
    if (!mounted ||
        widget.entry.id != id ||
        actions?.generation?.call() != generation) return;
    if (value == _CommentChoice.translate) {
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
    return IconButton(
      key: ValueKey('comment-menu-${widget.entry.id}'),
      tooltip: ui(context, Copy.commentOptions),
      icon: const Icon(Icons.more_horiz),
      iconSize: widget.compact ? 20 : 24,
      padding: widget.compact ? EdgeInsets.zero : const EdgeInsets.all(8),
      constraints: widget.compact
          ? const BoxConstraints.tightFor(width: 44, height: 32)
          : null,
      style: widget.compact
          ? const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap)
          : null,
      onPressed: (widget.enabled || hasText) && !_busy
          ? () => _openMenu(actions)
          : null,
    );
  }
}
