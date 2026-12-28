import 'package:material_ui/material_ui.dart';
import '../l10n/app_localizations.dart';
import '../ui/app_ui.dart';

class WelcomeHeader extends StatelessWidget {
  const WelcomeHeader({super.key, required this.strings});

  final AppLocalizations strings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: 0.12),
            border: Border.fromBorderSide(appSurfaceBorder(colors)),
            borderRadius:
                const BorderRadius.all(Radius.circular(appCardRadius)),
          ),
          child: Icon(
            Icons.waving_hand_rounded,
            size: 32,
            color: colors.primary,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          strings.welcomeTitle,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          strings.welcomeSubtitle,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class WelcomeStepRow extends StatelessWidget {
  const WelcomeStepRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.done,
    required this.actionLabel,
    required this.onTap,
    this.loading = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool done;
  final String actionLabel;
  final VoidCallback? onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final doneColor = theme.brightness == Brightness.dark
        ? const Color(0xFF66BB6A)
        : const Color(0xFF2E7D32);

    return AppPressable(
      onPressed: loading ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color:
                    (done ? doneColor : colors.primary).withValues(alpha: 0.12),
                border: Border.fromBorderSide(appSurfaceBorder(colors)),
                borderRadius:
                    const BorderRadius.all(Radius.circular(appInnerRadius)),
              ),
              child: Icon(
                done ? Icons.check_circle_rounded : icon,
                size: 22,
                color: done ? doneColor : colors.primary,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (loading)
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.primary,
                ),
              )
            else
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    actionLabel,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: done ? doneColor : colors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (!done) ...[
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: colors.primary,
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}
