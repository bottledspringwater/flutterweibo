import 'package:material_ui/material_ui.dart';

import '../ui/app_ui.dart';

class MessageListRow extends StatelessWidget {
  const MessageListRow({
    super.key,
    required this.avatar,
    required this.title,
    required this.body,
    this.trailing,
    this.headerTrailing,
    this.footer,
    this.onTap,
    this.onLongPress,
    this.badges = const [],
  });

  final Widget avatar;
  final Widget title;
  final Widget body;
  final Widget? trailing;
  final Widget? headerTrailing;
  final Widget? footer;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final List<Widget> badges;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleRow = DefaultTextStyle(
      style: theme.textTheme.bodyLarge!,
      child: badges.isEmpty
          ? title
          : Row(
              spacing: 4,
              children: [Flexible(child: title), ...badges]),
    );
    final bodySection = DefaultTextStyle(
      style: theme.textTheme.bodyMedium!.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
      child: body,
    );
    final row = AppPressable(
      onPressed: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          spacing: 12,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            avatar,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  if (headerTrailing == null) ...[
                    titleRow,
                    bodySection,
                  ] else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 2,
                            children: [titleRow, bodySection],
                          ),
                        ),
                        headerTrailing!,
                      ],
                    ),
                  if (footer != null) footer!,
                ],
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
    return Column(children: [
      if (onLongPress == null)
        row
      else
        AppLongPressDetector(onLongPress: onLongPress, child: row),
      Divider(
          height: appCardDividerThickness,
          thickness: appCardDividerThickness,
          color: appCardDividerColor(Theme.of(context)),
          indent: 16,
          endIndent: 16),
    ]);
  }
}
