// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/detail/edit_history.dart';
import 'package:flutterweibo/detail/history/edit_text_diff.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/emoji/safe_emoji_text.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/reading/reading_text_settings.dart';
import 'package:flutterweibo/sharing/post_share_poster.dart';
import 'package:flutterweibo/ui/app_theme_data.dart' show appCardRadius;
import 'package:flutterweibo/ui/app_ui.dart';

final _imageExtension =
    RegExp(r'\.(jpg|jpeg|png|webp|gif)$', caseSensitive: false);

String editHistoryVersionLabel(
  AppLocalizations strings,
  int index,
  int total,
) {
  if (index == 0) return strings.editHistoryCurrent;
  if (index == total - 1) return strings.editHistoryOriginal;
  return strings.editHistoryVersion(total - 1 - index);
}

String _imageKey(PostImage image) {
  final id = image.picId;
  if (id != null && id.isNotEmpty) return id;
  final url = image.fullUrl.isEmpty ? image.thumbnailUrl : image.fullUrl;
  try {
    final name = Uri.tryParse(url)?.pathSegments.lastOrNull;
    if (name != null && name.isNotEmpty) {
      return name.replaceFirst(_imageExtension, '');
    }
  } on FormatException {
    // An invalid percent-encoded filename can still be compared as a raw URL.
  }
  return url;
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

Widget _diffText(
  BuildContext context,
  int index,
  EditHistoryEntry previous,
  EditHistoryEntry entry,
  Map<String, String> emojis,
  List<EditTextDiffSegment> segments,
) {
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
      final matches = weiboInlineTokenPattern.allMatches(sub).toList();
      if (matches.isEmpty) {
        spans.addAll(buildEmojiSafeInlineSpans(context, sub, style: style));
        return;
      }
      final boundaries = <int>{0};
      var clusterOffset = 0;
      for (final cluster in sub.characters) {
        clusterOffset += cluster.length;
        boundaries.add(clusterOffset);
      }
      var cursor = start;
      for (final match in matches) {
        if (!boundaries.contains(match.start) ||
            !boundaries.contains(match.end)) {
          continue;
        }
        if (start + match.start > cursor) {
          spans.addAll(buildEmojiSafeInlineSpans(
            context,
            text.substring(cursor, start + match.start),
            style: style,
          ));
        }
        inline(match[0]!, start + match.start);
        cursor = start + match.end;
      }
      if (end > cursor) {
        spans.addAll(buildEmojiSafeInlineSpans(
          context,
          text.substring(cursor, end),
          style: style,
        ));
      }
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
          url: link.value,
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

List<Widget> _historyImages(
  BuildContext context,
  AppLocalizations strings,
  int index,
  EditHistoryEntry entry,
  EditHistoryEntry? previous,
) {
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
          ),
        ),
        if (changed) ...[
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: color, width: 1.5),
            ),
          ),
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
            ),
          ),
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
            : EditDiffOp.equal,
      ),
    if (images.length < 9)
      for (final (i, image) in oldImages
          .where((img) => !keys.contains(_imageKey(img)))
          .take(9 - images.length)
          .indexed)
        thumb(image, i, EditDiffOp.delete),
  ];
}

class EditHistoryEntryCard extends StatelessWidget {
  const EditHistoryEntryCard({
    super.key,
    required this.post,
    required this.entry,
    required this.previous,
    required this.index,
    required this.total,
    required this.strings,
    required this.onTap,
  });

  final WeiboPost post;
  final EditHistoryEntry entry;
  final EditHistoryEntry? previous;
  final int index;
  final int total;
  final AppLocalizations strings;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final segments = previous == null
        ? const <EditTextDiffSegment>[]
        : computeEditTextDiff(previous!.text, entry.text);
    final images = _historyImages(context, strings, index, entry, previous);
    final timeLabel = _entryTimeLabel(context, entry);
    final mergedEmojis = post.emojiImages.isEmpty &&
            (previous?.emojiImages.isEmpty ?? true) &&
            entry.emojiImages.isEmpty
        ? const <String, String>{}
        : <String, String>{
            ...post.emojiImages,
            ...?previous?.emojiImages,
            ...entry.emojiImages,
          };
    return AppPressable(
      borderRadius: BorderRadius.circular(appCardRadius),
      haptic: true,
      onPressed: onTap,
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
                    label: editHistoryVersionLabel(strings, index, total),
                    pill: true,
                    backgroundColor: index == 0
                        ? colors.primary.withValues(alpha: .14)
                        : colors.onSurface.withValues(alpha: .08),
                    foregroundColor:
                        index == 0 ? colors.primary : colors.onSurfaceVariant,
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
                    color: colors.onSurfaceVariant.withValues(alpha: .65),
                  ),
                ],
              ),
              if (segments.isNotEmpty && previous != null) ...[
                const SizedBox(height: 10),
                _diffText(
                    context, index, previous!, entry, mergedEmojis, segments),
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
                        : (uri) => scope.onOpenWeb(linkContext, uri),
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
                  );
                }),
              ],
              if (images.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: images),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
