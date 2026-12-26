import 'package:material_ui/material_ui.dart';

import '../detail/post_actions.dart';
import '../emoji/safe_emoji_text.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../ui/app_ui.dart';
import 'feed_data.dart';
import 'post_embed_cards.dart'
    show PostEmbedScope, PostEmbedSurface, PostPollDetailScope;

AppLocalizations _strings(BuildContext context) =>
    AppLocalizations.of(context) ?? lookupAppLocalizations(const Locale('zh'));

class PostPollCard extends StatelessWidget {
  const PostPollCard({
    super.key,
    required this.poll,
    this.compact,
    this.postId,
  });

  final PostPoll poll;
  final bool? compact;
  final String? postId;

  @override
  Widget build(BuildContext context) {
    final api = PostActions.maybeOf(context);
    return ListenableBuilder(
        listenable: PollVoteStateCache.shared,
        builder: (context, _) {
          final mobile = api?.generation?.call();
          final desktop = api?.desktopGeneration?.call();
          final effective = PollVoteStateCache.shared.lookup(poll.id,
                  mobileGeneration: mobile, desktopGeneration: desktop) ??
              poll;
          return _PollBody(
              key: ValueKey((poll.id ?? poll.title, mobile, desktop)),
              poll: effective,
              api: api,
              postId: postId,
              compact: compact ?? !PostPollDetailScope.isDetail(context));
        });
  }
}

class _PollBody extends StatefulWidget {
  const _PollBody(
      {super.key,
      required this.poll,
      required this.api,
      required this.postId,
      required this.compact});
  final PostPoll poll;
  final PostActionsApi? api;
  final String? postId;
  final bool compact;
  @override
  State<_PollBody> createState() => _PollBodyState();
}

class _PollBodyState extends State<_PollBody> {
  bool _expanded = false;
  bool _submitting = false;
  final _selectedIds = <String>{};

  @override
  void didUpdateWidget(_PollBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    final poll = widget.poll;
    if (poll.parted || poll.maxSelect != oldWidget.poll.maxSelect) {
      _selectedIds.clear();
    } else if (poll != oldWidget.poll) {
      _selectedIds.retainAll(poll.options.map((o) => o.id));
    }
  }

  void _select(String id) {
    if (_submitting) return;
    final max = widget.poll.maxSelect;
    if (max > 1 && !_selectedIds.contains(id) && _selectedIds.length >= max) {
      showAppToast(context, _strings(context).pollSelectAtMost(max));
      return;
    }
    AppHaptics.selection(context);
    setState(() {
      if (max == 1) _selectedIds.clear();
      if (!_selectedIds.add(id)) _selectedIds.remove(id);
    });
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final poll = widget.poll;
    final api = widget.api!;
    final strings = _strings(context);
    if (!poll.parted && _selectedIds.length < poll.minSelect) {
      showAppToast(context, strings.pollSelectAtLeast(poll.minSelect));
      return;
    }
    setState(() => _submitting = true);
    try {
      if (poll.parted) {
        final before = (api.generation?.call(), api.desktopGeneration?.call());
        final confirmed = await showAppConfirmDialog(context,
            title: strings.pollVoteCancelConfirm,
            cancelLabel: strings.cancel,
            confirmLabel: strings.pollVoteCancel);
        if (!mounted || !confirmed || !widget.poll.parted || api != widget.api)
          return;
        if (before != (api.generation?.call(), api.desktopGeneration?.call())) {
          throw const FeedException(Copy.yourLoginHasChangedTryAgain);
        }
        await api.cancelPollVote(poll, postId: widget.postId);
      } else {
        await api.submitPollVote(poll, _selectedIds.toList(),
            postId: widget.postId);
      }
      if (!mounted) return;
      _selectedIds.clear();
      AppHaptics.medium(context);
      showAppToast(context,
          poll.parted ? strings.pollVoteCancelled : strings.pollVoteSubmitted,
          tone: AppToastTone.success);
    } catch (error) {
      if (mounted)
        showAppToast(
            context,
            resolveCopy(
                error is FeedException
                    ? error.displayMessage
                    : Copy.actionFailedCheckTheResultBeforeTrying,
                strings),
            tone: AppToastTone.error);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final poll = widget.poll;
    final effectiveCompact = widget.compact;
    final scope = PostEmbedScope.of(context);
    final url = webUrl(poll.url);
    final uri = url == null ? null : Uri.parse(url);
    final canOpen = scope != null && uri != null;
    final strings = _strings(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final statusStyle = theme.textTheme.labelSmall?.copyWith(
      color: colors.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final left = poll.expiresAt?.difference(DateTime.now());
    final ended = poll.ended == true || (left != null && left <= Duration.zero);
    final enabled =
        !ended && poll.canVoteNatively && widget.api?.canVotePoll == true;
    final canInteract = enabled && !poll.parted;
    final canCancel = enabled && poll.parted;
    final remaining = poll.remaining ??
        (left == null || ended
            ? null
            : left.inDays >= 1
                ? strings.pollDaysLeft(left.inDays)
                : left.inHours >= 1
                    ? strings.pollHoursLeft(left.inHours)
                    : strings.pollMinutesLeft(left.inMinutes.clamp(1, 59)));
    final metadata = [
      if (poll.participants case final count?) strings.pollParticipants(count),
      if (poll.multiple case final multiple?)
        multiple ? strings.pollMultiple : strings.pollSingle,
      if (!ended && remaining != null) remaining,
    ];
    final allVotesKnown = poll.options.every((option) => option.votes != null);
    final voteTotal = allVotesKnown
        ? poll.options.fold(0, (sum, option) => sum + option.votes!)
        : 0;
    final isUnvoted = !poll.parted &&
        poll.options.every(
          (option) => (option.votes ?? 0) == 0 && (option.fraction ?? 0) == 0,
        );
    final isTruncated =
        effectiveCompact && !_expanded && isUnvoted && poll.options.length > 4;
    final visibleOptions = isTruncated ? poll.options.take(3) : poll.options;
    return PostEmbedSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(strings.pollCardLabel, style: statusStyle),
          const SizedBox(height: 3),
          SafeEmojiText(poll.title,
              style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()])),
          for (final option in visibleOptions)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: AppPressable(
                  onPressed: canInteract && !_submitting
                      ? () => _select(option.id!)
                      : null,
                  child: _PollOptionRow(
                    selectable: canInteract,
                    multiple: poll.maxSelect > 1,
                    checked: _selectedIds.contains(option.id),
                    voted: poll.parted && option.selected,
                    option: option,
                    fraction: option.fraction ??
                        (voteTotal > 0 ? option.votes! / voteTotal : null),
                  )),
            ),
          if (isTruncated)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: AppPressable(
                  onPressed: () => setState(() => _expanded = true),
                  child: Text(
                    strings.pollMoreOptionsCount(poll.options.length),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  )),
            ),
          if (canCancel || (canInteract && _selectedIds.isNotEmpty))
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: AppPillButton(
                        key: canCancel
                            ? const ValueKey('poll-cancel-vote')
                            : const ValueKey('poll-submit-vote'),
                        prominent: !canCancel,
                        compact: canCancel,
                        label: Text(canCancel
                            ? strings.pollVoteCancel
                            : strings.pollVoteAction),
                        onPressed: _submitting ? null : _submit))),
          if (metadata.isNotEmpty ||
              ended ||
              poll.ended == false ||
              remaining != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 8, runSpacing: 3, children: [
                if (ended || poll.ended == false || remaining != null)
                  AppBadge(
                      label: ended ? strings.pollEnded : strings.pollOngoing,
                      pill: true,
                      backgroundColor: colors.surfaceContainerHighest,
                      foregroundColor: colors.onSurfaceVariant),
                for (final label in metadata) Text(label, style: statusStyle),
              ]),
            ),
          if (canOpen)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: AppPressable(
                  onPressed: () => scope.onOpenWeb(context, uri),
                  child: Row(
                    children: [
                      Flexible(
                          child: Text(strings.pollOpenWeb,
                              style: theme.textTheme.labelMedium
                                  ?.copyWith(color: colors.primary))),
                      const SizedBox(width: 4),
                      Icon(Icons.open_in_new_rounded,
                          size: 14, color: colors.primary),
                    ],
                  )),
            ),
        ],
      ),
    );
  }
}

class _PollOptionRow extends StatelessWidget {
  const _PollOptionRow(
      {required this.option,
      required this.fraction,
      required this.selectable,
      required this.multiple,
      required this.checked,
      required this.voted});
  final bool selectable, multiple, checked, voted;
  final PostPollOption option;
  final double? fraction;

  @override
  Widget build(BuildContext context) {
    final strings = _strings(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final metrics = [
      if (option.votes case final votes?) strings.pollVotes(votes),
      if (option.fraction case final ratio?)
        strings.pollPercent((ratio * 100).toStringAsFixed(
            ratio == 0 || ratio >= .1 || ratio * 100 == (ratio * 100).round()
                ? 0
                : 1)),
    ];
    return ClipRRect(
      borderRadius:
          const BorderRadius.all(Radius.circular(appMediaThumbRadius)),
      child: ColoredBox(
        color: colors.surfaceContainerHigh,
        child: Stack(
          children: [
            if (fraction case final value? when value.isFinite && value > 0)
              Positioned.fill(
                child: FractionallySizedBox(
                  widthFactor: value.clamp(0, 1),
                  alignment: AlignmentDirectional.centerStart,
                  child: ColoredBox(
                      color:
                          colors.primary.withValues(alpha: voted ? .22 : .12)),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  if (selectable || voted) ...[
                    Icon(
                        voted
                            ? Icons.check_circle_rounded
                            : multiple
                                ? (checked
                                    ? Icons.check_box
                                    : Icons.check_box_outline_blank)
                                : (checked
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_unchecked),
                        color: checked || voted
                            ? colors.primary
                            : colors.onSurfaceVariant,
                        size: 19),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        SafeEmojiText(option.text,
                            style: theme.textTheme.bodyMedium?.copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ])),
                        if (voted)
                          Text(strings.pollVotedSelectionBadge,
                              style: theme.textTheme.labelSmall
                                  ?.copyWith(color: colors.primary)),
                      ])),
                  if (metrics.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Flexible(
                        child: Text(metrics.join(' · '),
                            textAlign: TextAlign.end,
                            style: theme.textTheme.labelMedium?.copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ]))),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
