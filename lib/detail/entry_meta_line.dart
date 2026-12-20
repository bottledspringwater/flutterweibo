import 'package:material_ui/material_ui.dart';

import '../feed/feed_data.dart';
import '../feed/ip_location_settings.dart';
import '../l10n/ui_text.dart';
import 'post_detail_api.dart';

/// Resolved `时间 · IP属地` text for a comment / repost / like row.
///
/// [formatWeiboTime] returns a localisable [CopyMessage], so it must be
/// resolved with [ui] before being joined into a string.
String entryMetaText(BuildContext context, DetailEntry entry,
    {required bool showRegion}) {
  return [
    if (entry.time.isNotEmpty) ui(context, formatWeiboTime(entry.time)),
    if (showRegion && entry.region.isNotEmpty) entry.region,
  ].join(' · ');
}

/// Compact muted second line under the user name: `时间 · IP属地`.
class EntryMetaLine extends StatelessWidget {
  const EntryMetaLine(
      {super.key,
      required this.entry,
      this.style,
      this.padding = const EdgeInsets.only(top: 2)});

  final DetailEntry entry;
  final TextStyle? style;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    if (entry.time.isEmpty && entry.region.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final muted = style ??
        theme.textTheme.bodySmall
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return ValueListenableBuilder<bool>(
      valueListenable: IpLocationSettings.enabled,
      builder: (context, showRegion, _) {
        final text = entryMetaText(context, entry, showRegion: showRegion);
        if (text.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: padding,
          child: Text(text, style: muted),
        );
      },
    );
  }
}
