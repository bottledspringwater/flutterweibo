import 'package:material_ui/material_ui.dart';

import '../emoji/emoji_text.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import 'reading_text_settings.dart';
import '../ui/app_ui.dart';

class ReadingMediaPage extends StatelessWidget {
  const ReadingMediaPage({super.key, required this.settings});
  final ReadingTextSettings settings;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppPageBar(title: const UiText(Copy.readingAndMedia)),
      body: ValueListenableBuilder(
        valueListenable: settings,
        builder: (context, size, _) => ListView(
          padding: appPagePadding(context),
          children: [
            AppSection(title: strings.readingTextPreview, children: [
              Padding(
                padding: const EdgeInsets.all(appCardInnerHorizontal),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: EmojiText(strings.readingTextSample,
                      style: const TextStyle(fontSize: 15)),
                ),
              ),
            ]),
            const SizedBox(height: 18),
            AppSection(children: [
              AppRow(
                title: strings.readingTextSize,
                value: size.label(strings),
                onTap: () async {
                  final selected = await showAppActionSheet<ReadingTextSize>(
                    context,
                    title: strings.readingTextSize,
                    selectionFeedback: true,
                    actions: [
                      for (final option in ReadingTextSize.values)
                        AppSheetAction(
                            value: option,
                            label: option.label(strings),
                            selected: option == size),
                    ],
                  );
                  if (!context.mounted ||
                      selected == null ||
                      settings.value == selected) return;
                  try {
                    await settings.select(selected);
                  } catch (_) {
                    if (context.mounted) {
                      showAppToast(context, strings.readingTextSaveFailed,
                          tone: AppToastTone.error);
                    }
                  }
                },
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
