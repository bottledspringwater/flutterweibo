import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../emoji/emoji_text.dart';
import '../feed/feed_data.dart';
import '../feed/post_card.dart';
import '../feed/post_embed_cards.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../reading/cached_image.dart';
import '../reading/reading_history.dart';
import '../sharing/post_share_page.dart';
import '../sharing/post_share_poster.dart';
import '../sharing/share_menu.dart';
import '../ui/app_ui.dart';
import 'edit_history.dart';
import 'post_actions.dart';

String _versionLabel(AppLocalizations strings, int index, int total) {
  if (index == 0) return strings.editHistoryCurrent;
  if (index == total - 1) return strings.editHistoryOriginal;
  return strings.editHistoryVersion(total - 1 - index);
}

String _entryTimeLabel(BuildContext context, EditHistoryEntry entry) {
  if (entry.rawTime.isEmpty && entry.createdAt == null) return '';
  final exact =
      formatExactPosterTime(entry.rawTime, parsed: entry.createdAt);
  if (exact.isNotEmpty) return exact;
  if (entry.rawTime.isEmpty) return '';
  return ui(
    context,
    formatWeiboTime(entry.rawTime, parsed: entry.createdAt),
  );
}

class EditHistoryPage extends StatefulWidget {
  const EditHistoryPage({
    super.key,
    required this.post,
    required this.loadHistory,
    this.getJson,
  });

  final WeiboPost post;
  final Future<List<EditHistoryEntry>> Function() loadHistory;
  final Future<Map<String, dynamic>> Function(Uri)? getJson;

  @override
  State<EditHistoryPage> createState() => _EditHistoryPageState();
}

class _EditHistoryPageState extends State<EditHistoryPage> {
  bool _loading = true;
  List<EditHistoryEntry> _ephemeralEntries = const [];
  String? _sessionOwner;
  int? _sessionEpoch;

  bool get _canPersist =>
      widget.post.visibilityType == null || widget.post.visibilityType == 0;

  @override
  void initState() {
    super.initState();
    EditHistoryStore.instance.addListener(_onStoreChanged);
    unawaited(_refresh());
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _refresh() async {
    final store = EditHistoryStore.instance;
    final initialOwner = store.currentOwner;
    final initialEpoch = store.ownerEpoch;
    await store.ensureLoaded();
    if (!mounted ||
        store.ownerEpoch != initialEpoch ||
        (initialOwner != null && store.currentOwner != initialOwner)) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final snapshotOwner = store.currentOwner;
    final snapshotEpoch = store.ownerEpoch;
    _sessionOwner = snapshotOwner;
    _sessionEpoch = snapshotEpoch;
    setState(() {});
    try {
      final remote = await widget.loadHistory();
      if (!mounted ||
          store.currentOwner != snapshotOwner ||
          store.ownerEpoch != snapshotEpoch) {
        return;
      }
      if (remote.isNotEmpty) {
        if (_canPersist) {
          store.recordSnapshots(
            widget.post.id,
            remote,
            editCount: widget.post.editCount > 0 ? widget.post.editCount : null,
            verified: widget.post.editCount > 0 || remote.length >= 2,
            owner: snapshotOwner,
          );
        } else {
          setState(() => _ephemeralEntries = List.unmodifiable(remote));
        }
      }
    } catch (_) {
      // Fall back silently to locally archived snapshots.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    EditHistoryStore.instance.removeListener(_onStoreChanged);
    super.dispose();
  }

  void _openRestoredVersion(List<EditHistoryEntry> entries, int index) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _RestoredPostVersionPage(
          basePost: widget.post,
          entries: entries,
          initialIndex: index,
          getJson: widget.getJson,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final store = EditHistoryStore.instance;
    final sessionValid = _sessionEpoch == null ||
        (store.ownerEpoch == _sessionEpoch &&
            store.currentOwner == _sessionOwner);
    final entries = !sessionValid
        ? const <EditHistoryEntry>[]
        : (_canPersist
            ? store.entriesFor(widget.post.id)
            : _ephemeralEntries);

    return Scaffold(
      appBar: AppBar(title: Text(strings.editHistoryTitle)),
      body: entries.isEmpty
          ? Center(
              child: _loading
                  ? const CircularProgressIndicator.adaptive()
                  : Text(
                      strings.editHistoryEmpty,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              itemCount: entries.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final entry = entries[index];
                final timeLabel = _entryTimeLabel(context, entry);
                final mergedEmojis = <String, String>{
                  ...widget.post.emojiImages,
                  ...entry.emojiImages,
                };
                return AppPressable(
                  borderRadius: BorderRadius.circular(14),
                  haptic: true,
                  onPressed: () => _openRestoredVersion(entries, index),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: colors.outlineVariant.withValues(alpha: .45),
                        width: .5,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: index == 0
                                      ? colors.primary.withValues(alpha: .14)
                                      : colors.onSurface.withValues(alpha: .08),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  _versionLabel(strings, index, entries.length),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: index == 0
                                        ? colors.primary
                                        : colors.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (timeLabel.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    timeLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ] else
                                const Spacer(),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: colors.onSurfaceVariant
                                    .withValues(alpha: .65),
                              ),
                            ],
                          ),
                          if (entry.text.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Builder(builder: (linkContext) {
                              final scope = entry.shortLinks.isEmpty
                                  ? null
                                  : PostEmbedScope.of(linkContext);
                              return EmojiText(
                                entry.text,
                                observed: mergedEmojis,
                                webLinks: entry.shortLinks,
                                superTopicLinks: entry.superTopicLinks,
                                onOpenWeb: scope == null
                                    ? null
                                    : (uri) =>
                                        scope.onOpenWeb(linkContext, uri),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  height: 1.5,
                                ),
                              );
                            }),
                          ],
                          if (entry.imageUrls.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final url in entry.imageUrls.take(9))
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: SizedBox(
                                      width: 72,
                                      height: 72,
                                      child: CachedImage(
                                        url,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Icon(
                                Icons.history_rounded,
                                size: 14,
                                color: colors.primary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                strings.editHistoryTapToRestore,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.primary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class _RestoredPostVersionPage extends StatefulWidget {
  const _RestoredPostVersionPage({
    required this.basePost,
    required this.entries,
    required this.initialIndex,
    this.getJson,
  });

  final WeiboPost basePost;
  final List<EditHistoryEntry> entries;
  final int initialIndex;
  final Future<Map<String, dynamic>> Function(Uri)? getJson;

  @override
  State<_RestoredPostVersionPage> createState() =>
      _RestoredPostVersionPageState();
}

class _RestoredPostVersionPageState extends State<_RestoredPostVersionPage> {
  late int _index =
      widget.initialIndex.clamp(0, widget.entries.length - 1);

  void _sharePoster(WeiboPost restored) {
    final session = PosterSession(
      ReadingScope.of(context),
      PostActions.maybeOf(context)?.generation,
    );
    final systemShare = ShareScope.of(context)?.systemShare;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PostSharePage(
          initial: restored,
          session: session,
          systemShare: systemShare,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final entry = widget.entries[_index];
    final versionLabel = _versionLabel(strings, _index, widget.entries.length);
    final timeLabel = _entryTimeLabel(context, entry);
    final restoredPost = entry.toPost(widget.basePost);

    return Scaffold(
      appBar: AppBar(
        title: Text(versionLabel),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 10),
            child: Center(
              child: GlassCircleButton(
                tooltip: strings.shareLongImage,
                icon: const Icon(Icons.ios_share_outlined, size: 20),
                onPressed: () => _sharePoster(restoredPost),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              border: Border(
                bottom: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: .45),
                  width: .5,
                ),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.history_rounded,
                      size: 16,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        strings.editHistoryRestoredBanner(versionLabel),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (timeLabel.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        timeLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
                if (widget.entries.length > 1) ...[
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < widget.entries.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          AppPressable(
                            borderRadius: BorderRadius.circular(999),
                            haptic: true,
                            onPressed: i == _index
                                ? null
                                : () => setState(() => _index = i),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: i == _index
                                    ? colors.primary.withValues(alpha: .16)
                                    : colors.surfaceContainerHighest
                                        .withValues(alpha: .55),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: i == _index
                                      ? colors.primary.withValues(alpha: .55)
                                      : colors.outlineVariant
                                          .withValues(alpha: .4),
                                  width: .8,
                                ),
                              ),
                              child: Text(
                                _versionLabel(
                                    strings, i, widget.entries.length),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: i == _index
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                  fontWeight: i == _index
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 32),
              child: PostCard(
                key: ValueKey('restored_${widget.basePost.id}_$_index'),
                post: restoredPost,
                detailLayout: true,
                showMetrics: false,
                showEditBadge: false,
                getJson: widget.getJson,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
