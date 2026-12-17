import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../ui/app_theme_data.dart' show appCapsuleRadius;
import '../ui/app_ui.dart';
import 'original_post_draft.dart';

class DraftsBoxPage extends StatefulWidget {
  const DraftsBoxPage({
    super.key,
    required this.store,
    required this.owner,
    this.onResume,
    this.onWrite,
    this.isCurrent,
    this.sessionChanges,
    this.onlyOriginal = false,
    this.protectedDraftId,
  });

  final DraftsBoxStore store;
  final String? owner;
  final ValueChanged<DraftEntry>? onResume;
  final VoidCallback? onWrite;
  final bool Function()? isCurrent;
  final Listenable? sessionChanges;
  final bool onlyOriginal;
  final String? protectedDraftId;

  bool get picking => onResume == null;

  @override
  State<DraftsBoxPage> createState() => _DraftsBoxPageState();
}

class _DraftsBoxPageState extends State<DraftsBoxPage> {
  late final _changes = Listenable.merge([widget.store, widget.sessionChanges]);
  bool _busy = false;
  bool _loading = true;
  bool _loadFailed = false;
  bool get _current => widget.isCurrent?.call() != false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await widget.store.load(widget.owner);
      if (mounted) setState(() => _loadFailed = false);
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _delete(AppLocalizations strings, [DraftEntry? entry]) async {
    if (_busy || !_current) return;
    setState(() => _busy = true);
    try {
      final confirmed = await showAppConfirmDialog(
        context,
        title: entry == null ? strings.draftClearTitle : strings.draftDelete,
        message: entry == null
            ? strings.draftClearMessage
            : strings.draftDeleteMessage,
        cancelLabel: strings.cancel,
        confirmLabel: entry == null ? strings.draftClear : strings.draftDelete,
        destructive: true,
      );
      if (!confirmed || !mounted || !_current) return;
      if (entry == null) {
        await widget.store.clear(widget.owner);
      } else {
        await widget.store.delete(widget.owner, entry.id);
      }
      if (mounted && _current) {
        showAppToast(context,
            entry == null ? strings.draftsCleared : strings.draftDeleted,
            tone: AppToastTone.success);
      }
    } catch (_) {
      if (mounted && _current) {
        showAppToast(context, strings.draftDeleteFailed,
            tone: AppToastTone.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _relative(AppLocalizations strings, DateTime time) {
    final age = DateTime.now().difference(time);
    if (age.inDays > 0) return strings.draftUpdatedDays(age.inDays);
    if (age.inHours > 0) return strings.draftUpdatedHours(age.inHours);
    if (age.inMinutes > 0) return strings.draftUpdatedMinutes(age.inMinutes);
    return strings.draftUpdatedNow;
  }

  Widget _card(AppLocalizations strings, DraftEntry entry) {
    final colors = Theme.of(context).colorScheme;
    final typography = Theme.of(context).textTheme;
    final kind = switch (entry.kind) {
      DraftKind.post => strings.draftKindPost,
      DraftKind.comment => strings.comment,
      DraftKind.repost => strings.repost,
    };
    Widget badge(String label) => DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(appCapsuleRadius),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(label, style: typography.labelMedium),
          ),
        );

    return AppSection(key: ValueKey(entry.id), children: [
      Row(children: [
        Expanded(
          child: AppPressable(
            onPressed: _busy
                ? null
                : () {
                    unawaited(AppHaptics.selection(context));
                    if (widget.picking) {
                      Navigator.of(context).pop(entry);
                    } else {
                      widget.onResume!(entry);
                    }
                  },
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 8, 12),
              child: Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          badge(kind),
                          if (entry.content.photos.isNotEmpty)
                            badge(strings
                                .draftPhotoCount(entry.content.photos.length)),
                          Text(_relative(strings, entry.updatedAt),
                              style: typography.bodySmall
                                  ?.copyWith(color: colors.onSurfaceVariant)),
                        ],
                      ),
                      if (entry.content.text.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: SafeEmojiText(entry.content.text.trim(),
                              maxLines: 2, overflow: TextOverflow.ellipsis),
                        ),
                      if (entry.target?.quote case final quote?)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: SafeEmojiText(
                              [quote.author, quote.text]
                                  .where((part) => part.isNotEmpty)
                                  .join(' · '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: typography.bodySmall
                                  ?.copyWith(color: colors.onSurfaceVariant)),
                        ),
                    ],
                  ),
                ),
                if (entry.content.photos.firstOrNull case final photo?) ...[
                  const SizedBox(width: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(appMediaThumbRadius),
                    child: Image.file(
                      photo,
                      width: 46,
                      height: 46,
                      cacheWidth: 128,
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                      errorBuilder: (_, __, ___) => SizedBox.square(
                        dimension: 46,
                        child: ColoredBox(
                          color: colors.surfaceContainerHigh,
                          child: Icon(Icons.broken_image_outlined,
                              color: colors.onSurfaceVariant, size: 18),
                        ),
                      ),
                    ),
                  ),
                ],
              ]),
            ),
          ),
        ),
        if (!widget.picking && entry.id != widget.protectedDraftId)
          IconButton(
            tooltip: strings.draftDelete,
            color: colors.onSurfaceVariant,
            onPressed: _busy ? null : () => _delete(strings, entry),
            icon: const Icon(Icons.delete_outline),
          ),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _changes,
        builder: (context, _) {
          final strings = AppLocalizations.of(context) ??
              lookupAppLocalizations(Localizations.localeOf(context));
          final entries = _current
              ? widget.store
                  .cached(widget.owner)
                  .where((entry) =>
                      !widget.onlyOriginal || entry.kind == DraftKind.post)
                  .toList()
              : const <DraftEntry>[];
          return Scaffold(
            appBar: AppBar(
              title: Text(strings.drafts),
              actions: [
                if (!widget.picking &&
                    !widget.onlyOriginal &&
                    widget.protectedDraftId == null &&
                    entries.isNotEmpty)
                  TextButton(
                    onPressed: _busy ? null : () => _delete(strings),
                    child: Text(strings.draftClear),
                  ),
              ],
            ),
            body: SafeArea(
              child: switch ((
                _current,
                _loading,
                _loadFailed,
                entries.isEmpty
              )) {
                (false, _, _, _) => const Center(
                    child: UiText(Copy.yourLoginHasChangedReopenTheComposer)),
                (_, true, _, _) =>
                  const Center(child: CircularProgressIndicator()),
                (_, _, true, _) =>
                  _empty(strings.unableToOpenDraftsTryAgainLater, strings.retry,
                      () {
                    setState(() => _loading = true);
                    unawaited(_load());
                  }),
                (_, _, _, true) => _empty(
                    strings.noDraftsYet, strings.writeWeibo, widget.onWrite),
                _ => ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: entries.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, index) => _card(strings, entries[index]),
                  ),
              },
            ),
          );
        },
      );

  Widget _empty(String message, String action, VoidCallback? onAction) =>
      Center(
        child: SingleChildScrollView(
          child: AppStateView(
              icon: Icons.edit_note_outlined,
              title: message,
              actions: [
                if (onAction != null)
                  FilledButton(onPressed: onAction, child: Text(action))
              ]),
        ),
      );
}
