import '../ui/app_ui.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../widgets/auto_pagination.dart';
import 'favorite_tags_controller.dart';

class FavoriteTagPicker extends StatefulWidget {
  const FavoriteTagPicker(
      {super.key,
      required this.controller,
      required this.selected,
      required this.onLogin});
  final FavoriteTagsController controller;
  final String selected;
  final VoidCallback onLogin;
  @override
  State<FavoriteTagPicker> createState() => _FavoriteTagPickerState();
}

class _FavoriteTagPickerState extends State<FavoriteTagPicker> {
  @override
  void initState() {
    super.initState();
    if (!widget.controller.attempted) unawaited(widget.controller.refresh());
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final state = widget.controller;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .65,
      child: AnimatedBuilder(
          animation: state,
          builder: (context, _) {
            final rows = [
              (
                id: '0',
                name: strings.allFavorites,
                count: state.favoritesCount
              ),
              (
                id: '-1',
                name: strings.untaggedFavorites,
                count: state.untaggedCount
              ),
              for (final tag in state.tags)
                (id: tag.id, name: tag.name, count: tag.count),
            ];
            return Column(children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(
                      appPageGutter, 8, appPageGutter, 0),
                  child: Row(children: [
                    Expanded(
                        child: Text(strings.favoriteTags,
                            style: Theme.of(context).textTheme.titleMedium)),
                    IconButton(
                        tooltip: strings.refresh,
                        onPressed: state.loading ? null : state.refresh,
                        icon: const Icon(Icons.refresh)),
                  ])),
              Expanded(
                  child: AutoPagination(
                enabled: !state.loading && state.error == null && state.hasMore,
                progress: (
                  state.uid,
                  state.tags.length,
                  state.next?.parameters.toString()
                ),
                onLoadMore: state.loadMore,
                child: AppRefreshIndicator(
                    onRefresh: state.refresh,
                    child: ListView.builder(
                      key: const ValueKey('favorite-tag-list'),
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: rows.length + 1,
                      itemBuilder: (context, index) {
                        if (index == rows.length)
                          return PaginationFooter(
                              loading: state.loading,
                              hasMore: state.hasMore,
                              error: state.error?.displayMessage,
                              onLoadMore: state.loadMore,
                              onRetry: state.retry,
                              showEnd: false,
                              actions: [
                                if (state.error?.needsSession == true)
                                  TextButton(
                                      onPressed: () {
                                        Navigator.pop(context);
                                        widget.onLogin();
                                      },
                                      child: const UiText(Copy.logInToWeibo))
                              ]);
                        final row = rows[index];
                        final selected = row.id == widget.selected;
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(
                              appPageGutter, 0, appPageGutter, 4),
                          child: AppSection(children: [
                            Semantics(
                              selected: selected,
                              child: AppRow(
                                key: ValueKey('favorite-tag-${row.id}'),
                                title: row.name,
                                value: row.count?.toString(),
                                trailing: selected
                                    ? const Icon(Icons.check, size: 20)
                                    : null,
                                showChevron: false,
                                onTap: () => Navigator.pop(context, row.id),
                              ),
                            ),
                          ]),
                        );
                      },
                    )),
              )),
            ]);
          }),
    );
  }
}
