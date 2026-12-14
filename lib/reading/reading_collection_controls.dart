import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../ui/app_ui.dart';

class ReadingCollectionFilters extends StatelessWidget {
  const ReadingCollectionFilters({
    super.key,
    required this.controller,
    this.searchHint,
    required this.mediaOnly,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String? searchHint;
  final bool mediaOnly;
  final void Function(String text, bool mediaOnly) onChanged;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              textAlignVertical: TextAlignVertical.center,
              decoration: InputDecoration(
                hintText: searchHint ?? s.readingLocalSearch,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: controller.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: s.clear,
                        style: IconButton.styleFrom(
                          minimumSize: const Size(36, 36),
                          maximumSize: const Size(36, 36),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          controller.clear();
                          onChanged('', mediaOnly);
                        },
                      ),
              ),
              onChanged: (text) => onChanged(text, mediaOnly),
            ),
          ),
          const SizedBox(width: 8),
          AppChoiceMenuButton<bool>(
            key: const ValueKey('reading-media-filter'),
            value: mediaOnly,
            highlighted: mediaOnly,
            compact: false,
            maxWidth: 140,
            options: [
              AppChoiceOption(value: false, label: s.readingFilterAll),
              AppChoiceOption(value: true, label: s.readingFilterMedia),
            ],
            onChanged: (value) => onChanged(controller.text, value),
          ),
        ],
      ),
    );
  }
}

class ReadingSelectionBar extends StatelessWidget {
  const ReadingSelectionBar({
    super.key,
    required this.count,
    required this.total,
    required this.onSelectAll,
    required this.onRemove,
  });

  final int count, total;
  final VoidCallback? onSelectAll, onRemove;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Wrap(
          spacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton(
              onPressed: onSelectAll,
              child: Text(count == total && total > 0
                  ? s.readingDeselectAll
                  : s.readingSelectAll),
            ),
            Text(s.readingSelectedCount(count),
                style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()])),
            TextButton(
              onPressed: count == 0 ? null : onRemove,
              style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error),
              child: Text(s.readingRemoveSelected),
            ),
          ],
        ),
      ),
    );
  }
}

class ReadingCollectionEmpty extends StatelessWidget {
  const ReadingCollectionEmpty({super.key, required this.label, this.onReset});
  final String label;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            if (onReset != null)
              TextButton(
                  onPressed: onReset,
                  child:
                      Text(AppLocalizations.of(context)!.readingResetSearch)),
          ],
        ),
      );
}
