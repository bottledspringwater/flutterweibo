import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_spans.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';

AppLocalizations shellStrings(BuildContext context) =>
    AppLocalizations.of(context) ??
    lookupAppLocalizations(
        Localizations.maybeLocaleOf(context) ?? const Locale('zh'));

class PlannedPage extends StatelessWidget {
  const PlannedPage(
      {super.key,
      required this.title,
      required this.description,
      required this.icon});
  final Object title, description;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppPageBar(title: UiText(title)),
      body: SafeArea(
          child: Center(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.all(32),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(icon,
                        size: 48, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(height: 20),
                    UiText(Copy.notAvailableYet,
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    UiText(description,
                        textAlign: TextAlign.center,
                        style: const TextStyle(height: 1.6)),
                    const SizedBox(height: 24),
                    AppPillButton(
                        onPressed: () => Navigator.of(context).pop(),
                        label: const UiText(Copy.back)),
                  ])))));
}

class TextControllerOwner extends StatefulWidget {
  const TextControllerOwner({required this.builder});

  final Widget Function(BuildContext context, TextEditingController controller)
      builder;

  @override
  State<TextControllerOwner> createState() => _TextControllerOwnerState();
}

class _TextControllerOwnerState extends State<TextControllerOwner> {
  final controller = EmojiSafeTextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, controller);
}
