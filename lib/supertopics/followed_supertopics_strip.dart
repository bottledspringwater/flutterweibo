import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import '../l10n/app_localizations.dart';
import '../reading/cached_image.dart';
import '../ui/app_ui.dart';
import 'supertopic_api.dart';

class FollowedSuperTopicsStrip extends StatefulWidget {
  const FollowedSuperTopicsStrip({
    super.key,
    required this.load,
    required this.session,
    required this.refreshRevision,
    required this.onOpenSuperTopic,
    required this.onOpenAll,
    this.isCurrent,
  });

  final Future<SuperTopicListPage> Function() load;
  final (String, int, int) session;
  final int refreshRevision;
  final ValueChanged<String> onOpenSuperTopic;
  final VoidCallback onOpenAll;
  final bool Function()? isCurrent;

  @override
  State<FollowedSuperTopicsStrip> createState() =>
      _FollowedSuperTopicsStripState();
}

class _FollowedSuperTopicsStripState extends State<FollowedSuperTopicsStrip> {
  List<SuperTopicSummary> _topics = const [];
  int _request = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant FollowedSuperTopicsStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changedSession = oldWidget.session != widget.session;
    if (changedSession) _topics = const [];
    if (changedSession || oldWidget.refreshRevision != widget.refreshRevision) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final request = ++_request, session = widget.session;
    bool current() =>
        mounted &&
        _request == request &&
        widget.session == session &&
        widget.isCurrent?.call() != false;
    if (!current()) return;
    List<SuperTopicSummary> topics;
    try {
      topics = (await widget.load()).topics;
    } catch (_) {
      topics = const [];
    }
    if (current()) setState(() => _topics = topics);
  }

  @override
  Widget build(BuildContext context) {
    if (_topics.isEmpty || widget.isCurrent?.call() == false)
      return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = AppLocalizations.of(context)!;
    return SizedBox(
      height: 73 + MediaQuery.textScalerOf(context).scale(14),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        itemCount: _topics.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 7),
        itemBuilder: (context, index) {
          final topic = index == _topics.length ? null : _topics[index];
          final label = topic?.name ?? strings.followedTopicsAll;
          return Semantics(
            button: true,
            label: topic?.checkedIn == false
                ? strings.followedTopicNotCheckedIn(label)
                : label,
            child: AppPressable(
              borderRadius: BorderRadius.circular(appInnerRadius),
              onPressed: topic == null
                  ? widget.onOpenAll
                  : () => widget.onOpenSuperTopic(topic.id),
              child: SizedBox(
                width: 72,
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Stack(clipBehavior: Clip.none, children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(appCardRadius),
                          child: DecoratedBox(
                            position: DecorationPosition.foreground,
                            decoration: BoxDecoration(
                              borderRadius:
                                  BorderRadius.circular(appCardRadius),
                              border: Border.all(
                                  color: colors.outlineVariant,
                                  width: appDividerThickness),
                            ),
                            child: ColoredBox(
                              color: colors.surfaceContainerHigh,
                              child: SizedBox.square(
                                dimension: 44,
                                child: switch (topic?.avatar) {
                                  final avatar? => CachedImage(avatar,
                                      fit: BoxFit.cover,
                                      cacheWidth: 132,
                                      errorBuilder: (_, __, ___) => const Icon(
                                          Icons.forum_outlined,
                                          size: 21)),
                                  null => Icon(
                                      topic == null
                                          ? Icons.chevron_right
                                          : Icons.forum_outlined,
                                      size: 21),
                                },
                              ),
                            ),
                          ),
                        ),
                        if (topic?.checkedIn == false)
                          PositionedDirectional(
                            top: 0,
                            end: 0,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colors.onSurfaceVariant,
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: colors.surface, width: 1.5),
                              ),
                              child: const SizedBox.square(dimension: 9),
                            ),
                          ),
                      ]),
                      const SizedBox(height: 5),
                      ExcludeSemantics(
                          child: SafeEmojiText(label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall)),
                    ]),
              ),
            ),
          );
        },
      ),
    );
  }
}
