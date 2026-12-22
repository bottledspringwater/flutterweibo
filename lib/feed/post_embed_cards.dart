import 'package:material_ui/material_ui.dart';

import '../detail/article_reader_page.dart';
import '../emoji/safe_emoji_text.dart';
import '../l10n/app_localizations.dart';
import '../reading/cached_image.dart';
import '../ui/app_theme_data.dart' show appDividerThickness, appInputRadius;
import '../ui/app_ui.dart';
import 'feed_data.dart';
import 'weibo_live_api.dart' show localizeWeiboMediaTitle;

class PostEmbedScope extends InheritedWidget {
  const PostEmbedScope({
    super.key,
    this.loadArticle,
    required this.onOpenWeb,
    this.onOpenArticleWeb,
    this.resolveShortLink,
    this.sessionGeneration,
    this.sessionChanges,
    required super.child,
  });

  final ArticleHtmlLoader? loadArticle;
  final void Function(BuildContext, Uri) onOpenWeb;
  final void Function(BuildContext, Uri)? onOpenArticleWeb;
  final Future<Uri?> Function(Uri)? resolveShortLink;
  final int Function()? sessionGeneration;
  final Listenable? sessionChanges;

  static PostEmbedScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PostEmbedScope>();

  @override
  bool updateShouldNotify(PostEmbedScope oldWidget) =>
      loadArticle != oldWidget.loadArticle ||
      onOpenWeb != oldWidget.onOpenWeb ||
      onOpenArticleWeb != oldWidget.onOpenArticleWeb ||
      resolveShortLink != oldWidget.resolveShortLink ||
      sessionGeneration != oldWidget.sessionGeneration ||
      sessionChanges != oldWidget.sessionChanges;
}

AppLocalizations _strings(BuildContext context) =>
    AppLocalizations.of(context) ?? lookupAppLocalizations(const Locale('zh'));

class PostArticleCard extends StatelessWidget {
  const PostArticleCard({super.key, required this.article});
  final PostArticle article;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scope = PostEmbedScope.of(context);
    return _EmbedSurface(
      onPressed: () {
        final generation = scope?.sessionGeneration?.call();
        Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (readerContext) => ArticleReaderPage(
            article: article,
            loadArticle: scope?.loadArticle,
            sessionGeneration: scope?.sessionGeneration,
            openedGeneration: generation,
            sessionChanges: scope?.sessionChanges,
            onOpenWeb: scope == null
                ? null
                : (uri) => (scope.onOpenArticleWeb ?? scope.onOpenWeb)(
                    readerContext, uri),
          ),
        ));
      },
      child: Row(
        children: [
          if (article.coverUrl case final cover?) ...[
            ClipRRect(
              borderRadius:
                  const BorderRadius.all(Radius.circular(appMediaThumbRadius)),
              child: CachedImage(cover,
                  width: 70,
                  height: 70,
                  fit: BoxFit.cover,
                  cacheWidth: 240,
                  errorBuilder: (_, __, ___) => SizedBox.square(
                        dimension: 70,
                        child: Icon(Icons.article_outlined,
                            color: theme.colorScheme.onSurfaceVariant),
                      )),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_strings(context).articleCardLabel,
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                const SizedBox(height: 3),
                SafeEmojiText(article.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
                if (article.summary case final summary?)
                  SafeEmojiText(summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right_rounded,
              color: theme.colorScheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

class PostLiveCard extends StatelessWidget {
  const PostLiveCard({super.key, required this.live});

  final PostLive live;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = _strings(context);
    final scope = PostEmbedScope.of(context);
    final url = webUrl(live.pageUrl) ??
        'https://weibo.com/l/wblive/p/show/${live.liveId}';
    final uri = Uri.tryParse(url);
    final isLive = live.isLive == true || live.status == 1;
    final isReplay = live.status == 3;
    final statusLabel = isLive
        ? strings.liveStatusLive
        : isReplay
            ? strings.liveStatusReplay
            : strings.liveCardLabel;
    final displayTitle = localizeWeiboMediaTitle(
      live.title,
      strings,
      author: live.author,
    );
    return _EmbedSurface(
      onPressed: scope != null && uri != null
          ? () => scope.onOpenWeb(context, uri)
          : null,
      child: Row(
        children: [
          if (live.coverUrl case final cover?) ...[
            ClipRRect(
              borderRadius:
                  const BorderRadius.all(Radius.circular(appMediaThumbRadius)),
              child: CachedImage(
                cover,
                width: 70,
                height: 70,
                fit: BoxFit.cover,
                cacheWidth: 240,
                errorBuilder: (_, __, ___) => SizedBox.square(
                  dimension: 70,
                  child: Icon(Icons.live_tv_rounded,
                      color: colors.onSurfaceVariant),
                ),
              ),
            ),
            const SizedBox(width: 12),
          ] else ...[
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surfaceContainerHigh,
                borderRadius: const BorderRadius.all(
                    Radius.circular(appMediaThumbRadius)),
              ),
              child: SizedBox.square(
                dimension: 52,
                child: Icon(Icons.live_tv_rounded,
                    color: isLive ? colors.error : colors.primary),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppBadge(
                    label: statusLabel,
                    pill: true,
                    backgroundColor: isLive ? colors.errorContainer : null,
                    foregroundColor: isLive ? colors.onErrorContainer : null),
                const SizedBox(height: 5),
                SafeEmojiText(
                  displayTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (live.author case final author?
                    when author.isNotEmpty && !displayTitle.contains(author))
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: SafeEmojiText(
                      author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.play_circle_outline_rounded, color: colors.primary),
        ],
      ),
    );
  }
}

class PostPollDetailScope extends InheritedWidget {
  const PostPollDetailScope({
    super.key,
    this.detail = true,
    required super.child,
  });

  final bool detail;

  static bool isDetail(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<PostPollDetailScope>()
          ?.detail ??
      false;

  @override
  bool updateShouldNotify(PostPollDetailScope oldWidget) =>
      detail != oldWidget.detail;
}

class PostPollCard extends StatelessWidget {
  const PostPollCard({
    super.key,
    required this.poll,
    this.compact,
  });

  final PostPoll poll;
  final bool? compact;

  @override
  Widget build(BuildContext context) {
    final effectiveCompact = compact ?? !PostPollDetailScope.isDetail(context);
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
    final isUnvoted = poll.options.every(
      (option) => (option.votes ?? 0) == 0 && (option.fraction ?? 0) == 0,
    );
    final isTruncated =
        effectiveCompact && isUnvoted && poll.options.length > 4;
    final visibleOptions = isTruncated ? poll.options.take(3) : poll.options;
    return _EmbedSurface(
      onPressed: canOpen ? () => scope.onOpenWeb(context, uri) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(strings.pollCardLabel, style: statusStyle),
          const SizedBox(height: 3),
          SafeEmojiText(poll.title,
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700)),
          for (final option in visibleOptions)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _PollOptionRow(
                option: option,
                fraction: option.fraction ??
                    (voteTotal > 0 ? option.votes! / voteTotal : null),
              ),
            ),
          if (isTruncated)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                strings.pollMoreOptionsCount(poll.options.length),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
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
              ),
            ),
        ],
      ),
    );
  }
}

class _PollOptionRow extends StatelessWidget {
  const _PollOptionRow({required this.option, required this.fraction});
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
                  child:
                      ColoredBox(color: colors.primary.withValues(alpha: .12)),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                      child: SafeEmojiText(option.text,
                          style: theme.textTheme.bodyMedium)),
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

class _EmbedSurface extends StatelessWidget {
  const _EmbedSurface({required this.child, this.onPressed});
  final Widget child;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const radius = BorderRadius.all(Radius.circular(appInputRadius));
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: AppPressable(
        borderRadius: radius,
        onPressed: onPressed,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: radius,
            border: Border.all(
                color: colors.outlineVariant, width: appDividerThickness),
          ),
          child: child,
        ),
      ),
    );
  }
}
