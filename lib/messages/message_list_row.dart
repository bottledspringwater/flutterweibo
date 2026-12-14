import '../ui/app_theme_data.dart'
    show appCardDividerColor, appCardDividerThickness;
import 'package:material_ui/material_ui.dart';

import '../ui/app_ui.dart';

class MessageListRow extends StatelessWidget {
  const MessageListRow({
    super.key,
    required this.avatar,
    required this.title,
    required this.body,
    this.trailing,
    this.onTap,
  });

  final Widget avatar;
  final Widget title;
  final Widget body;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(children: [
      AppPressable(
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
                    DefaultTextStyle(
                      style: theme.textTheme.bodyLarge!,
                      child: title,
                    ),
                    DefaultTextStyle(
                      style: theme.textTheme.bodyMedium!.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      child: body,
                    ),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      ),
      Divider(
          height: appCardDividerThickness,
          thickness: appCardDividerThickness,
          color: appCardDividerColor(Theme.of(context)),
          indent: 16,
          endIndent: 16),
    ]);
  }
}
