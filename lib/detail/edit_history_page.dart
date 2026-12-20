import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../emoji/emoji_text.dart';
import '../emoji/safe_emoji_text.dart';
import '../feed/feed_data.dart';
import '../feed/post_card.dart';
import '../feed/post_embed_cards.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../reading/cached_image.dart';
import '../reading/reading_history.dart';
import '../reading/reading_text_settings.dart';
import '../sharing/post_share_page.dart';
import '../sharing/post_share_poster.dart';
import '../sharing/share_menu.dart';
import '../ui/app_theme_data.dart' show appCapsuleRadius, appCardRadius;
import '../ui/app_ui.dart';
import 'edit_history.dart';
import 'post_actions.dart';

@visibleForTesting
enum EditDiffOp { equal, insert, delete }

@visibleForTesting
class EditTextDiffSegment {
  const EditTextDiffSegment(this.op, this.text);
  final EditDiffOp op;
  final String text;
}

final _diffToken = RegExp(r'https?://\S+|\[[^\][\s]{1,16}\]|[A-Za-z0-9_]+');

List<String> _tokenizeForDiff(String text) {
  // Walk whole graphemes even at regex boundaries (e.g. a digit with a keycap).
  final tokens = <String>[];
  final matches = _diffToken.allMatches(text).iterator;
  var hasMatch = matches.moveNext();
  var start = 0;
  var end = 0;
  var tokenEnd = 0;
  for (final cluster in text.characters) {
    end += cluster.length;
    while (hasMatch && matches.current.start < end) {
      tokenEnd = matches.current.end;
      hasMatch = matches.moveNext();
    }
    if (end >= tokenEnd) {
      tokens.add(text.substring(start, end));
      start = end;
    }
  }
  return tokens;
}

@visibleForTesting
List<EditTextDiffSegment> computeEditTextDiff(String previous, String current) {
  if (previous == current) {
    return [
      if (current.isNotEmpty) EditTextDiffSegment(EditDiffOp.equal, current)
    ];
  }
  final a = _tokenizeForDiff(previous);
  final b = _tokenizeForDiff(current);
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    start++;
  }
  var endA = a.length, endB = b.length;
  while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
    endA--;
    endB--;
  }

  final result = <EditTextDiffSegment>[];
  final buffer = StringBuffer();
  var op = EditDiffOp.equal;
  void flush() {
    if (buffer.isEmpty) return;
    result.add(EditTextDiffSegment(op, buffer.toString()));
    buffer.clear();
  }

  void append(EditDiffOp next, String value) {
    if (op != next) flush();
    op = next;
    buffer.write(value);
  }

  append(EditDiffOp.equal, a.take(start).join());
  final m = endA - start, n = endB - start;
  if (m == 0 || n == 0 || m * n > 400000) {
    append(EditDiffOp.delete, a.getRange(start, endA).join());
    append(EditDiffOp.insert, b.getRange(start, endB).join());
  } else {
    // Suffix LCS lengths. A flat table bounds allocations for very skewed inputs.
    final stride = n + 1;
    final lengths = Uint32List((m + 1) * stride);
    for (var i = m - 1; i >= 0; i--) {
      for (var j = n - 1; j >= 0; j--) {
        final k = i * stride + j;
        final down = lengths[k + stride], right = lengths[k + 1];
        lengths[k] = a[start + i] == b[start + j]
            ? 1 + lengths[k + stride + 1]
            : (down >= right ? down : right);
      }
    }
    var i = 0, j = 0;
    while (i < m || j < n) {
      final k = i * stride + j;
      if (i < m && j < n && a[start + i] == b[start + j]) {
        append(EditDiffOp.equal, a[start + i++]);
        j++;
      } else if (j == n || (i < m && lengths[k + stride] >= lengths[k + 1])) {
        append(EditDiffOp.delete, a[start + i++]);
      } else {
        append(EditDiffOp.insert, b[start + j++]);
      }
    }
  }
  append(EditDiffOp.equal, a.skip(endA).join());
  flush();
  return result;
}

Widget _diffText(
    BuildContext context,
    int index,
    EditHistoryEntry previous,
    EditHistoryEntry entry,
    Map<String, String> emojis,
    List<EditTextDiffSegment> segments) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final dark = theme.brightness == Brightness.dark;
  final base =
      (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(height: 1.55);
  final inserted = base.copyWith(
    backgroundColor: (dark ? const Color(0xFF34D399) : const Color(0xFF15803D))
        .withValues(alpha: dark ? 0.22 : 0.14),
    color: dark ? const Color(0xFF6EE7B7) : const Color(0xFF14532D),
    fontWeight: FontWeight.w600,
  );
  final deleted = base.copyWith(
    backgroundColor: colors.error.withValues(alpha: dark ? 0.22 : 0.12),
    color: colors.error,
    decoration: TextDecoration.lineThrough,
    decorationColor: colors.error.withValues(alpha: 0.8),
  );
  final scope = PostEmbedScope.of(context);
  final spans = <InlineSpan>[];
  // Link offsets are UTF-16 indices in the corresponding snapshot.
  var oldOffset = 0, newOffset = 0;
  for (final segment in segments) {
    final style = switch (segment.op) {
      EditDiffOp.equal => base,
      EditDiffOp.insert => inserted,
      EditDiffOp.delete => deleted,
    };
    final removed = segment.op == EditDiffOp.delete;
    final source = removed ? previous : entry;
    final offset = removed ? oldOffset : newOffset;
    final text = segment.text;
    if (segment.op != EditDiffOp.insert) oldOffset += text.length;
    if (!removed) newOffset += text.length;

    void inline(String label, int start, {String? url}) {
      final child = EmojiText(
        label,
        style: style,
        observed: emojis,
        mentions: source.mentionLinks,
        mentionOffset: -offset - start,
        superTopicLinks: source.superTopicLinks,
        webLinks: url == null ? const {} : {'0:${label.length}': url},
        onOpenWeb:
            scope == null ? null : (uri) => scope.onOpenWeb(context, uri),
      );
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: style.backgroundColor == null
            ? child
            : ColoredBox(color: style.backgroundColor!, child: child),
      ));
    }

    void plain(int start, int end) {
      if (start == end) return;
      final sub = text.substring(start, end);
      final boundaries = <int>{0};
      var clusterOffset = 0;
      for (final cluster in sub.characters) {
        clusterOffset += cluster.length;
        boundaries.add(clusterOffset);
      }
      var cursor = start;
      for (final match in weiboInlineTokenPattern.allMatches(sub)) {
        if (!boundaries.contains(match.start) ||
            !boundaries.contains(match.end)) {
          continue;
        }
        spans.addAll(buildEmojiSafeInlineSpans(
            context, text.substring(cursor, start + match.start),
            style: style));
        inline(match[0]!, start + match.start);
        cursor = start + match.end;
      }
      spans.addAll(buildEmojiSafeInlineSpans(
          context, text.substring(cursor, end),
          style: style));
    }

    final links = <({int start, int end, String url})>[];
    if (scope != null) {
      for (final link in source.shortLinks.entries) {
        final bounds = link.key.split(':');
        if (bounds.length != 2) continue;
        final start = int.tryParse(bounds.first),
            end = int.tryParse(bounds.last);
        if (start == null ||
            end == null ||
            start < 0 ||
            end > source.text.length ||
            end <= start ||
            end <= offset ||
            start >= offset + text.length) continue;
        links.add((
          start: (start - offset).clamp(0, text.length),
          end: (end - offset).clamp(0, text.length),
          url: link.value
        ));
      }
      links.sort((a, b) => a.start.compareTo(b.start));
    }
    var cursor = 0;
    for (final link in links) {
      if (link.start < cursor) continue;
      plain(cursor, link.start);
      inline(text.substring(link.start, link.end), link.start, url: link.url);
      cursor = link.end;
    }
    plain(cursor, text.length);
  }
  return Text.rich(
    TextSpan(children: spans),
    key: ValueKey('edit-history-diff-text-$index'),
    style: base,
    textScaler: ReadingTextScope.of(context)?.value.scaler,
  );
}

String _imageKey(PostImage image) {
  final id = image.picId;
  if (id != null && id.isNotEmpty) return id;
  final url = image.fullUrl.isEmpty ? image.thumbnailUrl : image.fullUrl;
  try {
    final name = Uri.tryParse(url)?.pathSegments.lastOrNull;
    if (name != null && name.isNotEmpty) {
      return name.replaceFirst(
          RegExp(r'\.(jpg|jpeg|png|webp|gif)$', caseSensitive: false), '');
    }
  } on FormatException {
    // An invalid percent-encoded filename can still be compared as a raw URL.
  }
  return url;
}

List<Widget> _historyImages(BuildContext context, AppLocalizations strings,
    int index, EditHistoryEntry entry, EditHistoryEntry? previous) {
  final images = entry.images;
  final oldImages = previous?.images ?? const <PostImage>[];
  final oldKeys = oldImages.map(_imageKey).toSet();
  final keys = images.map(_imageKey).toSet();
  final colors = Theme.of(context).colorScheme;
  Widget thumb(PostImage image, int position, EditDiffOp op) {
    final removed = op == EditDiffOp.delete;
    final changed = op != EditDiffOp.equal;
    final color = removed ? colors.error : const Color(0xFF15803D);
    final radius = BorderRadius.circular(appMediaThumbRadius);
    final tile = SizedBox.square(
      dimension: 72,
      child: Stack(fit: StackFit.expand, children: [
        ClipRRect(
            borderRadius: radius,
            child: CachedImage(
              image.thumbnailUrl.isEmpty ? image.fullUrl : image.thumbnailUrl,
              fit: BoxFit.cover,
            )),
        if (changed) ...[
          DecoratedBox(
              decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: color, width: 1.5),
          )),
          PositionedDirectional(
              top: 3,
              end: 3,
              child: AppBadge(
                key: ValueKey(
                    'edit-history-img-${removed ? 'removed' : 'added'}-$index-$position'),
                label: removed
                    ? strings.editHistoryRemovedMedia
                    : strings.editHistoryAddedMedia,
                pill: true,
                backgroundColor: color,
                foregroundColor: removed ? colors.onError : Colors.white,
              )),
        ],
      ]),
    );
    return removed ? Opacity(opacity: 0.55, child: tile) : tile;
  }

  return [
    for (final (i, image) in images.take(9).indexed)
      thumb(
          image,
          i,
          previous != null && !oldKeys.contains(_imageKey(image))
              ? EditDiffOp.insert
              : EditDiffOp.equal),
    if (images.length < 9)
      for (final (i, image) in oldImages
          .where((img) => !keys.contains(_imageKey(img)))
          .take(9 - images.length)
          .indexed)
        thumb(image, i, EditDiffOp.delete),
  ];
}

String _versionLabel(AppLocalizations strings, int index, int total) {
  if (index == 0) return strings.editHistoryCurrent;
  if (index == total - 1) return strings.editHistoryOriginal;
  return strings.editHistoryVersion(total - 1 - index);
}

String _entryTimeLabel(BuildContext context, EditHistoryEntry entry) {
  if (entry.rawTime.isEmpty && entry.createdAt == null) return '';
  final exact = formatExactPosterTime(entry.rawTime, parsed: entry.createdAt);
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
        : (_canPersist ? store.entriesFor(widget.post.id) : _ephemeralEntries);

    return Scaffold(
      appBar: AppBar(title: Text(strings.editHistoryTitle)),
      body: entries.isEmpty
          ? Center(
              child: _loading
                  ? const CircularProgressIndicator()
                  : Text(
                      strings.editHistoryEmpty,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
            )
          : ListView.separated(
              padding: appPagePadding(context, top: 12, bottom: 28),
              itemCount: entries.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final entry = entries[index];
                final previous =
                    index + 1 < entries.length ? entries[index + 1] : null;
                final segments = previous == null
                    ? const <EditTextDiffSegment>[]
                    : computeEditTextDiff(previous.text, entry.text);
                final images =
                    _historyImages(context, strings, index, entry, previous);
                final timeLabel = _entryTimeLabel(context, entry);
                final mergedEmojis = <String, String>{
                  ...widget.post.emojiImages,
                  ...?previous?.emojiImages,
                  ...entry.emojiImages,
                };
                return AppPressable(
                  borderRadius: BorderRadius.circular(appCardRadius),
                  haptic: true,
                  onPressed: () => _openRestoredVersion(entries, index),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(appCardRadius),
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
                              AppBadge(
                                  label: _versionLabel(
                                      strings, index, entries.length),
                                  pill: true,
                                  backgroundColor: index == 0
                                      ? colors.primary.withValues(alpha: .14)
                                      : colors.onSurface.withValues(alpha: .08),
                                  foregroundColor: index == 0
                                      ? colors.primary
                                      : colors.onSurfaceVariant),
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
                          if (segments.isNotEmpty && previous != null) ...[
                            const SizedBox(height: 10),
                            _diffText(context, index, previous, entry,
                                mergedEmojis, segments),
                          ] else if (entry.text.isNotEmpty) ...[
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
                          if (images.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Wrap(spacing: 6, runSpacing: 6, children: images),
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
  late int _index = widget.initialIndex.clamp(0, widget.entries.length - 1);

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
                            borderRadius:
                                BorderRadius.circular(appCapsuleRadius),
                            haptic: false,
                            enableFeedback: false,
                            onPressed: i == _index
                                ? null
                                : () {
                                    unawaited(AppHaptics.selection(context));
                                    setState(() => _index = i);
                                  },
                            child: AnimatedContainer(
                              duration: appReduceMotion(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: i == _index
                                    ? colors.primary.withValues(alpha: .16)
                                    : colors.surfaceContainerHighest
                                        .withValues(alpha: .55),
                                borderRadius:
                                    BorderRadius.circular(appCapsuleRadius),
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
              padding: EdgeInsets.only(
                  bottom: 32 + MediaQuery.paddingOf(context).bottom),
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
