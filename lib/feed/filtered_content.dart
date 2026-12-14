import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import 'keyword_filters.dart';

/// Local reveal belongs to this row and this revision of the filter rules.
class FilteredContent extends StatefulWidget {
  const FilteredContent(
      {super.key,
      required this.identity,
      required this.match,
      required this.child});
  final String identity;
  final FilterMatch? Function(KeywordFilters) match;
  final Widget child;

  @override
  State<FilteredContent> createState() => _FilteredContentState();
}

class _FilteredContentState extends State<FilteredContent> {
  (String, int)? _revealed;

  @override
  Widget build(BuildContext context) {
    final filters = KeywordFilterScope.of(context);
    final match = filters == null ? null : widget.match(filters);
    if (filters == null ||
        match == null ||
        _revealed == (widget.identity, filters.revision)) return widget.child;
    if (!filters.showPlaceholder) return const SizedBox.shrink();
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final reason = switch (match.reason) {
      FilterReason.officialKeyword =>
        strings.filteredOfficialKeyword(match.value),
      FilterReason.officialPost => strings.filteredOfficialPost,
      FilterReason.keyword => strings.filteredKeyword(match.value),
      FilterReason.account => strings.filteredAccount(match.value),
      FilterReason.contentType => strings.filteredContentType(
          contentFilterLabel(
              strings, ContentFilterType.values.byName(match.value))),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(children: [
        Icon(Icons.visibility_off_outlined,
            size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(
            child: Text(reason, style: Theme.of(context).textTheme.bodySmall)),
        TextButton(
          onPressed: () =>
              setState(() => _revealed = (widget.identity, filters.revision)),
          child: Text(strings.filterViewOnce),
        ),
      ]),
    );
  }
}
