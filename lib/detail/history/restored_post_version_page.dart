import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/detail/edit_history.dart';
import 'package:flutterweibo/detail/history/edit_history_entry_card.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/sharing/post_share_page.dart';
import 'package:flutterweibo/sharing/share_menu.dart';
import 'package:flutterweibo/ui/app_theme_data.dart' show appCapsuleRadius;
import 'package:flutterweibo/ui/app_ui.dart';

class RestoredPostVersionPage extends StatefulWidget {
  const RestoredPostVersionPage({
    super.key,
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
  State<RestoredPostVersionPage> createState() =>
      _RestoredPostVersionPageState();
}

class _RestoredPostVersionPageState extends State<RestoredPostVersionPage> {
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
    final versionLabel =
        editHistoryVersionLabel(strings, _index, widget.entries.length);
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
          if (widget.entries.length > 1)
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
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < widget.entries.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      AppPressable(
                        borderRadius: BorderRadius.circular(appCapsuleRadius),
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
                                  : colors.outlineVariant.withValues(alpha: .4),
                              width: .8,
                            ),
                          ),
                          child: Text(
                            editHistoryVersionLabel(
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
