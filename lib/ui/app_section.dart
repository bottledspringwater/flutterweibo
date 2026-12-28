import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import 'app_haptics.dart';
import 'app_pressable.dart';
import 'app_theme_data.dart';

class AppCardSurface extends StatelessWidget {
  const AppCardSurface({
    super.key,
    required this.child,
    this.color,
    this.radius = appCardRadius,
    this.padding,
    this.margin,
    this.border,
    this.clipBehavior = Clip.antiAlias,
  });

  final Widget child;
  final Color? color;
  final double radius;
  final EdgeInsetsGeometry? padding, margin;
  final BorderSide? border;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? colors.surfaceContainerLow,
        borderRadius: BorderRadius.all(Radius.circular(radius)),
        border: Border.fromBorderSide(border ?? appSurfaceBorder(colors)),
      ),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
    final clipped = clipBehavior == Clip.none
        ? box
        : ClipRRect(
            borderRadius: BorderRadius.all(Radius.circular(radius)),
            clipBehavior: clipBehavior,
            child: box,
          );
    return margin == null ? clipped : Padding(padding: margin!, child: clipped);
  }
}

class AppSectionFootnote extends StatelessWidget {
  const AppSectionFootnote(this.text, {super.key, this.padding});

  final String text;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: padding ?? const EdgeInsetsDirectional.fromSTEB(14, 8, 14, 4),
      child: SafeEmojiText(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class AppSection extends StatelessWidget {
  const AppSection({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final card = Card(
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
                indent: appCardInnerHorizontal,
                endIndent: appCardInnerHorizontal,
              ),
            children[index],
          ],
        ],
      ),
    );
    // A disclosure can contain Flexible content bounded by its parent.
    if (title == null) return SizedBox(width: double.infinity, child: card);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
        card,
      ],
    );
  }
}

class AppRow extends StatelessWidget {
  const AppRow({
    super.key,
    this.icon,
    this.leading,
    this.title,
    this.titleWidget,
    this.subtitleWidget,
    this.crossAxisAlignment = CrossAxisAlignment.center,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
    this.showChevron,
    this.destructive = false,
    this.haptic = true,
    this.padding,
  }) : assert(title != null || titleWidget != null);

  final EdgeInsetsGeometry? padding;
  final IconData? icon;
  final Widget? leading;
  final String? title;
  final Widget? titleWidget, subtitleWidget;
  final CrossAxisAlignment crossAxisAlignment;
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
      padding: padding ??
          const EdgeInsets.symmetric(
              horizontal: appCardInnerHorizontal, vertical: 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36),
        child: Row(
          crossAxisAlignment: crossAxisAlignment,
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
                  if (title != null)
                    SafeEmojiText(title!,
                        style: theme.textTheme.bodyLarge?.copyWith(
                            color: destructive ? colors.error : null))
                  else
                    DefaultTextStyle.merge(
                        style: theme.textTheme.bodyLarge, child: titleWidget!),
                  if (subtitle != null || subtitleWidget != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: subtitleWidget == null
                          ? SafeEmojiText(subtitle!, style: secondaryStyle)
                          : DefaultTextStyle.merge(
                              style: secondaryStyle, child: subtitleWidget!),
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
    this.padding,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final EdgeInsetsGeometry? padding;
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
            padding: padding,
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
  final EdgeInsetsGeometry? contentPadding;
  final Widget? secondary;
  final ListTileControlAffinity controlAffinity;

  const AppCheckboxRow({
    this.contentPadding,
    this.secondary,
    this.controlAffinity = ListTileControlAffinity.platform,
    super.key,
    this.title,
    this.titleWidget,
    this.subtitle,
    required this.value,
    required this.onChanged,
  }) : assert(title != null || titleWidget != null);

  final String? title;
  final Widget? titleWidget;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  bool _leadingBox(TargetPlatform platform) => switch (controlAffinity) {
        ListTileControlAffinity.leading => true,
        ListTileControlAffinity.trailing => false,
        ListTileControlAffinity.platform => switch (platform) {
            TargetPlatform.iOS || TargetPlatform.macOS => true,
            _ => false,
          },
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final leadingBox = _leadingBox(theme.platform);
    final box = ExcludeFocus(
      child: ExcludeSemantics(
        child: IgnorePointer(
          child: SizedBox(
            width: 24,
            height: 24,
            child: Checkbox(
              value: value,
              onChanged: onChanged == null ? null : (_) {},
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ),
      ),
    );
    return MergeSemantics(
      child: Semantics(
        checked: value,
        enabled: onChanged != null,
        child: AppRow(
          padding: contentPadding,
          leading: leadingBox ? box : secondary,
          title: title,
          titleWidget: titleWidget,
          subtitle: subtitle,
          trailing: leadingBox ? secondary : box,
          showChevron: false,
          haptic: false,
          onTap: onChanged == null
              ? null
              : () {
                  unawaited(AppHaptics.selection(context));
                  onChanged!(!value);
                },
        ),
      ),
    );
  }
}

class AppDisclosure extends StatefulWidget {
  const AppDisclosure({
    super.key,
    required this.title,
    required this.children,
    this.icon,
    this.expanded,
    this.onExpandedChanged,
  });

  final bool? expanded;
  final ValueChanged<bool>? onExpandedChanged;
  final String title;
  final List<Widget> children;
  final IconData? icon;

  @override
  State<AppDisclosure> createState() => _AppDisclosureState();
}

class _AppDisclosureState extends State<AppDisclosure> {
  bool _localExpanded = false;
  bool get _expanded => widget.expanded ?? _localExpanded;

  void _toggle() {
    final next = !_expanded;
    if (widget.expanded == null) setState(() => _localExpanded = next);
    widget.onExpandedChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) => AppSection(children: [
        Semantics(
          expanded: _expanded,
          button: true,
          child: AppRow(
            icon: widget.icon,
            title: widget.title,
            trailing: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
            onTap: _toggle,
          ),
        ),
        if (_expanded) ...widget.children,
      ]);
}
