import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_haptics.dart';
import 'app_pressable.dart';
import 'app_theme_data.dart';

class AppSheetAction<T> {
  const AppSheetAction({
    required this.value,
    required this.label,
    this.icon,
    this.selected = false,
    this.enabled = true,
    this.highlighted = false,
    this.destructive = false,
    this.hapticOnSelect = true,
  });

  final T value;
  final String label;
  final IconData? icon;
  final bool selected;
  final bool enabled;
  final bool highlighted;
  final bool destructive, hapticOnSelect;
}

/// Presents a sheet whose body can shrink or scroll within the available height.
Future<T?> showAppBottomSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  String? title,
  String? subtitle,
  Widget? header,
}) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: colors.surfaceContainerLow,
    shape: theme.bottomSheetTheme.shape ?? appSheetShape,
    clipBehavior: Clip.antiAlias,
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context) ||
            MediaQuery.accessibleNavigationOf(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final viewInsets = MediaQuery.viewInsetsOf(sheetContext);
      return Padding(
        padding: EdgeInsets.only(bottom: viewInsets.bottom),
        child: MediaQuery.removeViewInsets(
          context: sheetContext,
          removeBottom: true,
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 12),
            child: LayoutBuilder(
              builder: (context, constraints) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (title != null || subtitle != null)
                    ConstrainedBox(
                      constraints:
                          BoxConstraints(maxHeight: constraints.maxHeight / 2),
                      child: SingleChildScrollView(
                        primary: false,
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (title != null)
                              Text(title, style: theme.textTheme.titleLarge),
                            if (subtitle != null)
                              Padding(
                                padding:
                                    EdgeInsets.only(top: title == null ? 0 : 4),
                                child: Text(
                                  subtitle,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  if (header != null)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.42),
                      child: SingleChildScrollView(
                        primary: false,
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: header,
                      ),
                    ),
                  Flexible(child: Builder(builder: builder)),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

Future<T?> showAppActionSheet<T>(
  BuildContext context, {
  required List<AppSheetAction<T>> actions,
  AppSheetAction<T>? footerAction,
  bool selectionFeedback = true,
  String? title,
  String? subtitle,
  Widget? header,
}) {
  final hasIcons = footerAction?.icon != null ||
      actions.any((action) => action.icon != null);
  return showAppBottomSheet<T>(
    context,
    title: title,
    subtitle: subtitle,
    header: header,
    builder: (sheetContext) {
      Widget actionRow(AppSheetAction<T> action, {bool selection = false}) {
        final theme = Theme.of(sheetContext);
        final colors = theme.colorScheme;
        final emphasized = action.selected || action.highlighted;
        final color = switch (action) {
          AppSheetAction(enabled: false, selected: false) =>
            colors.onSurface.withValues(alpha: .38),
          AppSheetAction(destructive: true) => colors.error,
          _ when emphasized => colors.primary,
          _ => colors.onSurface,
        };
        const radius = BorderRadius.all(Radius.circular(appInputRadius));
        return Semantics(
          button: true,
          selected: action.selected,
          enabled: action.enabled,
          child: AppPressable(
            borderRadius: radius,
            haptic: action.hapticOnSelect && !selection,
            enableFeedback: false,
            onPressed: action.enabled
                ? () {
                    if (selection && action.hapticOnSelect) {
                      unawaited(AppHaptics.selection(sheetContext));
                    }
                    Navigator.of(sheetContext).pop(action.value);
                  }
                : null,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: radius,
                color: emphasized ? colors.surfaceContainer : null,
              ),
              child: Row(
                children: [
                  if (hasIcons) ...[
                    SizedBox(
                      width: 22,
                      child: action.icon == null
                          ? null
                          : Icon(action.icon, size: 22, color: color),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Text(
                      action.label,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: color,
                        fontWeight: emphasized ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
                  if (action.selected)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 10),
                      child: Icon(Icons.check, size: 20, color: color),
                    ),
                ],
              ),
            ),
          ),
        );
      }

      final list = ListView.builder(
        primary: false,
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        itemCount: actions.length,
        itemBuilder: (_, index) =>
            actionRow(actions[index], selection: selectionFeedback),
      );
      if (footerAction == null) return list;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(child: list),
          const Divider(
            height: 9,
            thickness: appDividerThickness,
            indent: 20,
            endIndent: 20,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: actionRow(footerAction, selection: selectionFeedback),
          ),
        ],
      );
    },
  );
}
