import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import 'app_pressable.dart';
import 'app_theme_data.dart';

class AppSection extends StatelessWidget {
  const AppSection({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 0, 14, 8),
            child: Semantics(
              header: true,
              child: SafeEmojiText(
                title!,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        Card(
          margin: EdgeInsets.zero,
          color: theme.colorScheme.surfaceContainerLow,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          shape: Theme.of(context).cardTheme.shape ??
              const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(appCardRadius)),
              ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var index = 0; index < children.length; index++) ...[
                if (index != 0)
                  const Divider(
                    height: appDividerThickness,
                    thickness: appDividerThickness,
                    indent: 14,
                    endIndent: 14,
                  ),
                children[index],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class AppRow extends StatelessWidget {
  const AppRow({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
    this.showChevron,
    this.destructive = false,
    this.haptic = true,
  });

  final IconData? icon;
  final Widget? leading;
  final String title;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool? showChevron;
  final bool destructive, haptic;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final chevron = showChevron ?? (onTap != null && trailing == null);
    final secondaryStyle = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36),
        child: Row(
          children: [
            if (leading != null) ...[
              leading!,
              const SizedBox(width: 12),
            ] else if (icon != null) ...[
              Icon(icon,
                  size: 22,
                  color: destructive ? colors.error : colors.onSurfaceVariant),
              const SizedBox(width: 12),
            ],
            Expanded(
              flex: 3,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SafeEmojiText(title,
                      style: theme.textTheme.bodyLarge
                          ?.copyWith(color: destructive ? colors.error : null)),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: SafeEmojiText(subtitle!, style: secondaryStyle),
                    ),
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: SafeEmojiText(
                  value!,
                  textAlign: TextAlign.end,
                  style: secondaryStyle,
                ),
              ),
            ],
            if (trailing != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 8),
                child: trailing,
              ),
            if (chevron)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 4),
                child: Icon(Icons.chevron_right,
                    size: 20, color: colors.onSurfaceVariant),
              ),
          ],
        ),
      ),
    );
    return onTap == null
        ? content
        : AppPressable(
            onPressed: onTap, haptic: haptic && !destructive, child: content);
  }
}

class AppSwitchRow extends StatelessWidget {
  const AppSwitchRow({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData? icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Semantics(
          toggled: value,
          enabled: onChanged != null,
          child: AppRow(
            icon: icon,
            title: title,
            subtitle: subtitle,
            onTap: onChanged == null ? null : () => onChanged!(!value),
            trailing: ExcludeFocus(
              child: ExcludeSemantics(
                child: IgnorePointer(
                  child: Switch(value: value, onChanged: onChanged),
                ),
              ),
            ),
          ),
        ),
      );
}

class AppCheckboxRow extends StatelessWidget {
  const AppCheckboxRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        title: SafeEmojiText(title),
        subtitle: subtitle == null ? null : SafeEmojiText(subtitle!),
        value: value,
        onChanged: onChanged == null
            ? null
            : (checked) => onChanged!(checked ?? false),
      );
}

class AppDisclosure extends StatefulWidget {
  const AppDisclosure({
    super.key,
    required this.title,
    required this.children,
    this.icon,
  });

  final String title;
  final List<Widget> children;
  final IconData? icon;

  @override
  State<AppDisclosure> createState() => _AppDisclosureState();
}

class _AppDisclosureState extends State<AppDisclosure> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) => AppSection(children: [
        Semantics(
          expanded: _expanded,
          button: true,
          child: AppRow(
            icon: widget.icon,
            title: widget.title,
            trailing: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
            onTap: () => setState(() => _expanded = !_expanded),
          ),
        ),
        if (_expanded) ...widget.children,
      ]);
}
