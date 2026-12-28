import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../ui/app_ui.dart';
import 'messages_api.dart';

class NotificationCategorySelector extends StatelessWidget {
  const NotificationCategorySelector({
    super.key,
    required this.kind,
    required this.selected,
    required this.onChanged,
  });

  final MessageKind kind;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    if (kind == MessageKind.likes) return const SizedBox.shrink();
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final options = switch (kind) {
      MessageKind.reposts => [
          (MentionCategory.posts.label, strings.notificationFilterPosts),
          (
            MentionCategory.followingPosts.label,
            strings.notificationFilterFollowing
          ),
          (
            MentionCategory.originalPosts.label,
            strings.notificationFilterOriginal
          ),
          (MentionCategory.comments.label, strings.notificationFilterMentions),
          (
            MentionCategory.followingComments.label,
            strings.notificationFilterFollowingComments
          ),
        ],
      MessageKind.comments => [
          (CommentCategory.received.label, strings.notificationFilterReceived),
          (
            CommentCategory.following.label,
            strings.notificationFilterFollowing
          ),
          (CommentCategory.sent.label, strings.notificationFilterSent),
        ],
      MessageKind.likes => throw StateError('Likes have no filters'),
    };
    return Tooltip(
      message: ui(context, options[selected].$1),
      child: AppPillButton(
        compact: true,
        label: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(options[selected].$2, maxLines: 1),
            const Icon(Icons.arrow_drop_down_rounded, size: 18),
          ]),
        ),
        onPressed: () async {
          final value = await showAppActionSheet<int>(
            context,
            title: strings.notificationFilterTitle,
            selectionFeedback: true,
            actions: [
              for (final (index, option) in options.indexed)
                AppSheetAction(
                  value: index,
                  label: ui(context, option.$1),
                  selected: selected == index,
                ),
            ],
          );
          if (context.mounted && value != null && value != selected) {
            onChanged(value);
          }
        },
      ),
    );
  }
}
