import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/detail/edit_history.dart';
import 'package:flutterweibo/detail/history/edit_history_entry_card.dart';
import 'package:flutterweibo/detail/history/restored_post_version_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/ui/app_ui.dart';

export 'history/edit_text_diff.dart'
    show EditDiffOp, EditTextDiffSegment, computeEditTextDiff;

class EditHistoryPage extends StatefulWidget {
  const EditHistoryPage({
    super.key,
    required this.post,
    required this.loadHistory,
    this.getJson,
  });

  final WeiboPost post;
  final Future<List<EditHistoryEntry>> Function() loadHistory;
  final Future<Map<String, dynamic>> Function(Uri)? getJson;

  @override
  State<EditHistoryPage> createState() => _EditHistoryPageState();
}

class _EditHistoryPageState extends State<EditHistoryPage> {
  bool _loading = true;
  List<EditHistoryEntry> _ephemeralEntries = const [];
  String? _sessionOwner;
  int? _sessionEpoch;

  bool get _canPersist =>
      widget.post.visibilityType == null || widget.post.visibilityType == 0;

  @override
  void initState() {
    super.initState();
    EditHistoryStore.instance.addListener(_onStoreChanged);
    unawaited(_refresh());
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _refresh() async {
    final store = EditHistoryStore.instance;
    final initialOwner = store.currentOwner;
    final initialEpoch = store.ownerEpoch;
    await store.ensureLoaded();
    if (!mounted ||
        store.ownerEpoch != initialEpoch ||
        (initialOwner != null && store.currentOwner != initialOwner)) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final snapshotOwner = store.currentOwner;
    final snapshotEpoch = store.ownerEpoch;
    _sessionOwner = snapshotOwner;
    _sessionEpoch = snapshotEpoch;
    setState(() {});
    try {
      final remote = await widget.loadHistory();
      if (!mounted ||
          store.currentOwner != snapshotOwner ||
          store.ownerEpoch != snapshotEpoch) {
        return;
      }
      if (remote.isNotEmpty) {
        if (_canPersist) {
          store.recordSnapshots(
            widget.post.id,
            remote,
            editCount: widget.post.editCount > 0 ? widget.post.editCount : null,
            verified: widget.post.editCount > 0 || remote.length >= 2,
            owner: snapshotOwner,
          );
        } else {
          setState(() => _ephemeralEntries = List.unmodifiable(remote));
        }
      }
    } catch (_) {
      // Fall back silently to locally archived snapshots.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    EditHistoryStore.instance.removeListener(_onStoreChanged);
    super.dispose();
  }

  void _openRestoredVersion(List<EditHistoryEntry> entries, int index) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => RestoredPostVersionPage(
          basePost: widget.post,
          entries: entries,
          initialIndex: index,
          getJson: widget.getJson,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final store = EditHistoryStore.instance;
    final sessionValid = _sessionEpoch == null ||
        (store.ownerEpoch == _sessionEpoch &&
            store.currentOwner == _sessionOwner);
    final entries = !sessionValid
        ? const <EditHistoryEntry>[]
        : (_canPersist ? store.entriesFor(widget.post.id) : _ephemeralEntries);

    return Scaffold(
      appBar: AppBar(title: Text(strings.editHistoryTitle)),
      body: entries.isEmpty
          ? Center(
              child: _loading
                  ? const CircularProgressIndicator()
                  : Text(
                      strings.editHistoryEmpty,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
            )
          : ListView.separated(
              padding: appPagePadding(context, top: 12, bottom: 28),
              itemCount: entries.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final entry = entries[index];
                final previous =
                    index + 1 < entries.length ? entries[index + 1] : null;
                return EditHistoryEntryCard(
                  post: widget.post,
                  entry: entry,
                  previous: previous,
                  index: index,
                  total: entries.length,
                  strings: strings,
                  onTap: () => _openRestoredVersion(entries, index),
                );
              },
            ),
    );
  }
}
