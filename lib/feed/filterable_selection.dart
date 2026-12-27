import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../detail/text_translation.dart';
import '../l10n/app_localizations.dart';
import '../ui/app_ui.dart';
import '../ui/smooth_text_selection.dart';
import 'keyword_filters.dart' show KeywordFilterScope, KeywordFilters;

class FilterableSelection extends StatefulWidget {
  const FilterableSelection(
      {super.key,
      required this.child,
      this.enableTranslation = false,
      this.onTap});
  final Widget child;
  final VoidCallback? onTap;
  final bool enableTranslation;

  @override
  State<FilterableSelection> createState() => _FilterableSelectionState();
}

class _FilterableSelectionState extends State<FilterableSelection>
    implements SmoothSelectionOwner {
  final _selectionAreaKey = GlobalKey<SelectionAreaState>();
  late final _delegate = SmoothSelectionContainerDelegate(
    context: context,
    onLongPressDragStateChanged: (dragging) {
      _dragging = dragging;
      _track();
    },
  )..addListener(_readSelection);
  String _selected = '';
  bool _hasSelection = false;
  bool _dragging = false;

  void _track() =>
      ActiveTextSelectionTracker.update(this, _hasSelection || _dragging);

  void _readSelection() =>
      _update(_delegate.getSelectedContent()?.plainText ?? '');

  void _update(String text) {
    _selected = text;
    if (_hasSelection == text.isNotEmpty) return;
    _hasSelection = text.isNotEmpty;
    _track();
    if (widget.onTap == null) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  void clearSelection() {
    _delegate.endDrag();
    _selectionAreaKey.currentState?.selectableRegion
      ?..hideToolbar()
      ..clearSelection();
    _update('');
  }

  @override
  void dispose() {
    _delegate
      ..removeListener(_readSelection)
      ..dispose();
    ActiveTextSelectionTracker.update(this, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filters = KeywordFilterScope.of(context);
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    return TapRegion(
        groupId: SelectableRegion,
        onTapOutside: (_) {
          if (_hasSelection || _dragging) clearSelection();
        },
        child: SelectionArea(
          key: _selectionAreaKey,
          onSelectionChanged: (selection) =>
              _update(selection?.plainText ?? ''),
          contextMenuBuilder: (context, selection) {
            final selected =
                _delegate.getSelectedContent()?.plainText ?? _selected;
            final filterText = KeywordFilters.clean(selected);
            return AdaptiveTextSelectionToolbar.buttonItems(
              anchors: selection.contextMenuAnchors,
              buttonItems: [
                ...selection.contextMenuButtonItems,
                if (widget.enableTranslation && selected.trim().isNotEmpty)
                  ContextMenuButtonItem(
                    label: strings.translateText,
                    onPressed: () {
                      selection.hideToolbar();
                      unawaited(showTextTranslation(this.context, selected));
                    },
                  ),
                if (filters != null && filterText.isNotEmpty)
                  ContextMenuButtonItem(
                    label: strings.filterSelectedText,
                    onPressed: () async {
                      selection.hideToolbar();
                      try {
                        await filters.add(filterText);
                        if (mounted) {
                          showAppToast(this.context, strings.keywordFilterAdded,
                              tone: AppToastTone.success);
                        }
                      } catch (_) {
                        if (mounted) {
                          showAppToast(
                              this.context, strings.keywordFilterFailed,
                              tone: AppToastTone.error);
                        }
                      }
                    },
                  ),
              ],
            );
          },
          child: SmoothSelectionScope(
              delegate: _delegate,
              owner: this,
              child: widget.onTap == null
                  ? widget.child
                  : GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: _hasSelection ? null : widget.onTap,
                      child: widget.child)),
        ));
  }
}
