import 'package:material_ui/material_ui.dart';

/// Shared progress indicator with consistent stroke weight and sizing.
class AppLoadingIndicator extends StatelessWidget {
  const AppLoadingIndicator({
    super.key,
    this.size = 24,
    this.strokeWidth = 2.2,
    this.centered = false,
    this.semanticsLabel,
  });

  const AppLoadingIndicator.centered({
    super.key,
    this.size = 24,
    this.strokeWidth = 2.2,
    this.semanticsLabel,
  }) : centered = true;

  const AppLoadingIndicator.inline({
    super.key,
    this.size = 16,
    this.strokeWidth = 2.0,
    this.semanticsLabel,
  }) : centered = false;

  final double size;
  final double strokeWidth;
  final bool centered;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final spinner = SizedBox.square(
      dimension: size,
      child: CircularProgressIndicator(
        strokeWidth: strokeWidth,
        semanticsLabel: semanticsLabel,
      ),
    );
    return centered ? Center(child: spinner) : spinner;
  }
}
