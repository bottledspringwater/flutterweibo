
import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../l10n/ui_text.dart';
import '../../reading/cached_image.dart';
import '../../ui/app_ui.dart';
import '../supertopic_actions.dart';
import '../supertopic_api.dart';


/// Pushes a simple full-screen reader for a topic notice or rules text.
void showSuperTopicText(BuildContext context, Object title, String body) {
  Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
            appBar: AppPageBar(
              allowGlass: false,
              showBottomDivider: false,
              title: UiText(title),
            ),
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: SafeEmojiSelectableText(body),
            ),
          )));
}

class SuperTopicHeader extends StatelessWidget {
  const SuperTopicHeader({
    super.key,
    required this.page,
    required this.topic,
    required this.action,
    required this.canAct,
    required this.onToggleFollow,
    required this.onCheckIn,
  });

  final SuperTopicPage? page;
  final SuperTopicSummary topic;
  final SuperTopicActionState? action;
  final bool canAct;
  final VoidCallback onToggleFollow;
  final VoidCallback onCheckIn;

  @override
  Widget build(BuildContext context) {
    final summary = [topic.description, ...topic.stats]
        .where((s) => s.isNotEmpty)
        .join(' · ');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppRow(
          padding:
              const EdgeInsets.fromLTRB(appPageGutter, 10, appPageGutter, 8),
          leading: CachedAvatar(
            url: topic.avatar,
            child: const Icon(Icons.tag),
          ),
          titleWidget: SafeEmojiText(topic.name),
          subtitleWidget: summary.isEmpty
              ? null
              : SafeEmojiText(
                  summary,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
          showChevron: false,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            AppPillButton(
              onPressed:
                  !canAct || action?.canFollow != true ? null : onToggleFollow,
              haptic: false,
              label: UiText(action?.following == true
                  ? Copy.followingUser
                  : Copy.followUser),
            ),
            AppPillButton(
              onPressed: !canAct ||
                      action?.canCheckIn != true ||
                      action?.checkedIn == true
                  ? null
                  : onCheckIn,
              label: UiText(action?.checkedIn == true
                  ? Copy.superTopicCheckedIn
                  : Copy.superTopicCheckIn),
            ),
            if (page?.notice case final notice? when notice.isNotEmpty)
              AppPillButton(
                onPressed: () => showSuperTopicText(context, Copy.superTopicNotice, notice),
                label: const UiText(Copy.superTopicNotice),
              ),
            if (page?.rules case final rules? when rules.isNotEmpty)
              AppPillButton(
                onPressed: () => showSuperTopicText(context, Copy.superTopicRules, rules),
                label: const UiText(Copy.superTopicRules),
              ),
          ]),
        ),
      ],
    );
  }
}
