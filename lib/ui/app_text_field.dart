import 'package:material_ui/material_ui.dart';

import 'app_theme_data.dart';

class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    required this.controller,
    required this.label,
    this.enabled = true,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final bool enabled;
  final ValueChanged<String>? onChanged, onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        enabled: enabled,
        onChanged: onChanged,
        textInputAction: TextInputAction.done,
        onSubmitted: onSubmitted ?? (_) => FocusScope.of(context).unfocus(),
        decoration: InputDecoration(labelText: label),
      );
}

class AppSearchField extends StatelessWidget {
  const AppSearchField(
      {super.key,
      required this.controller,
      required this.hintText,
      this.autofocus = false,
      this.enabled = true,
      this.focusNode,
      this.capsule = false,
      this.fillColor,
      this.prefixIcon,
      this.trailing,
      this.clearTooltip,
      this.clearIcon = Icons.close_rounded,
      this.showClear = false,
      this.onChanged,
      this.onSubmitted,
      this.onClear,
      this.contentPadding,
      this.borderless = false});
  final TextEditingController controller;
  final String hintText;
  final bool autofocus, enabled, capsule, borderless, showClear;
  final FocusNode? focusNode;
  final Color? fillColor;
  final Widget? prefixIcon, trailing;
  final String? clearTooltip;
  final IconData clearIcon;
  final ValueChanged<String>? onChanged, onSubmitted;

  /// Overrides the default empty-query notification after clearing the controller.
  final VoidCallback? onClear;
  final EdgeInsetsGeometry? contentPadding;

  void _clear() {
    controller.clear();
    if (onClear != null) {
      onClear!();
    } else {
      onChanged?.call('');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final border = OutlineInputBorder(
        borderRadius:
            BorderRadius.circular(capsule ? appCapsuleRadius : appInputRadius),
        borderSide: borderless ? BorderSide.none : appSurfaceBorder(colors));
    return ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) {
          final clear = showClear || value.text.isNotEmpty;
          return TextField(
              controller: controller,
              focusNode: focusNode,
              autofocus: autofocus,
              enabled: enabled,
              textAlignVertical: TextAlignVertical.center,
              textInputAction: TextInputAction.search,
              onChanged: onChanged,
              onSubmitted:
                  onSubmitted ?? (_) => FocusScope.of(context).unfocus(),
              decoration: InputDecoration(
                  hintText: hintText,
                  filled: true,
                  fillColor: fillColor ??
                      (appIsAmoled(colors)
                          ? colors.surfaceContainerLow
                          : colors.surfaceContainerHigh),
                  border: border,
                  enabledBorder: border,
                  focusedBorder: border,
                  disabledBorder: border,
                  isDense: true,
                  contentPadding: contentPadding ??
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  prefixIconConstraints:
                      const BoxConstraints(minWidth: 44, minHeight: 44),
                  prefixIcon: prefixIcon ?? const Icon(Icons.search_rounded),
                  suffixIconConstraints: const BoxConstraints(minHeight: 44),
                  suffixIcon: !clear && trailing == null
                      ? null
                      : Row(mainAxisSize: MainAxisSize.min, children: [
                          if (clear)
                            IconButton(
                                tooltip: clearTooltip ??
                                    MaterialLocalizations.of(context)
                                        .deleteButtonTooltip,
                                style: IconButton.styleFrom(
                                    fixedSize: const Size.square(44),
                                    minimumSize: const Size.square(40),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap),
                                icon: Icon(clearIcon, size: 20),
                                onPressed: enabled ? _clear : null),
                          if (trailing != null) trailing!,
                        ])));
        });
  }
}
