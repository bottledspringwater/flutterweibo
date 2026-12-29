import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_spans.dart';
import '../performance/fast_patterns.dart';
import '../ui/app_ui.dart';

import '../l10n/app_localizations.dart';
import '../widgets/auto_pagination.dart';
import 'official_blocking.dart';

class OfficialBlockingPage extends StatefulWidget {
  const OfficialBlockingPage(
      {super.key, required this.settings, required this.kind});
  final OfficialBlockingSettings settings;
  final OfficialBlockingKind kind;

  @override
  State<OfficialBlockingPage> createState() => _OfficialBlockingPageState();
}

class _OfficialBlockingPageState extends State<OfficialBlockingPage> {
  bool get _words => widget.kind == OfficialBlockingKind.keywords;
  AppLocalizations get _strings =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(
          Localizations.maybeLocaleOf(context) ?? const Locale('zh'));

  @override
  void initState() {
    super.initState();
    widget.settings.load(widget.kind, refresh: true);
  }

  @override
  void didUpdateWidget(OfficialBlockingPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings != widget.settings ||
        oldWidget.kind != widget.kind) {
      widget.settings.load(widget.kind, refresh: true);
    }
  }

  Future<void> _remove(OfficialBlockingEntry entry) async {
    final settings = widget.settings;
    final kind = widget.kind;
    final strings = _strings;
    final actionLabel = _words
        ? strings.officialBlockingRemoveKeywordAction
        : strings.unblockUser;
    final confirmed = await showAppConfirmDialog(
      context,
      title: actionLabel,
      cancelLabel: strings.cancel,
      confirmLabel: actionLabel,
      message: _words
          ? strings.officialBlockingRemoveKeywordQuestion(entry.title)
          : strings.officialBlockingRemovePostQuestion,
    );
    if (!mounted || !confirmed) return;
    try {
      await settings.remove(kind, entry);
    } catch (_) {
      if (mounted) {
        showAppToast(context, strings.officialBlockingResultUnconfirmed,
            tone: AppToastTone.error);
      }
    }
  }

  Future<void> _add() async {
    final settings = widget.settings;
    final owner = settings.owner();
    if (owner == null) return;
    final words = _words;
    await showAppDialog<void>(context,
        barrierDismissible: false,
        builder: (_) => _AddBlockDialog(
            words: words,
            submit: (result) => words
                ? settings.addKeyword(result.$1,
                    statuses: result.$2,
                    interactions: result.$3,
                    expectedOwner: owner)
                : settings.blockPost(result.$1, expectedOwner: owner)));
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.settings,
        builder: (context, _) {
          final strings = _strings;
          final settings = widget.settings;
          final state = settings.state(widget.kind);
          final busy = state.loading || settings.removing != null;
          final removeActionLabel = _words
              ? strings.officialBlockingRemoveKeywordAction
              : strings.unblockUser;
          return Scaffold(
            appBar: AppPageBar(
                title: Text(_words
                    ? strings.officialBlockingKeywordsTitle
                    : strings.officialBlockingPostsTitle)),
            body: AppRefreshIndicator(
              onRefresh: () => settings.load(widget.kind, refresh: true),
              child: AutoPagination(
                enabled: !busy && state.hasMore && state.error == null,
                progress: (
                  settings.owner(),
                  widget.kind,
                  state.page,
                  state.revision
                ),
                onLoadMore: () => settings.load(widget.kind),
                child: ListView(
                  padding: appPagePadding(context),
                  key: PageStorageKey(widget.kind),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    AppSection(children: [
                      AppRow(
                          title: _words
                              ? strings.officialBlockingKeywordsNote
                              : strings.officialBlockingPostsNote),
                      if (_words ? settings.canAddKeyword : settings.canRemove)
                        AppRow(
                            leading: const Icon(Icons.add),
                            title: _words
                                ? strings.officialBlockingAddKeyword
                                : strings.officialBlockingAddPost,
                            showChevron: false,
                            onTap: busy ? null : _add),
                      if (state.stale)
                        AppRow(title: strings.officialBlockingShowingCached),
                      for (final entry in state.entries)
                        AppRow(
                          title: entry.title.isNotEmpty
                              ? entry.title
                              : strings.officialBlockingPostTitle(entry.id),
                          subtitle: entry.description.isNotEmpty
                              ? entry.description
                              : _words
                                  ? strings.officialBlockingScopeUnknown
                                  : strings.officialBlockingPostUnavailable,
                          trailing: settings.canRemove
                              ? TextButton(
                                  onPressed: busy ? null : () => _remove(entry),
                                  child: Text(settings.removing == entry.id
                                      ? strings.filterSaving
                                      : removeActionLabel))
                              : null,
                        ),
                    ]),
                    PaginationFooter(
                      loading: state.loading,
                      hasMore: state.hasMore,
                      error: state.error == null
                          ? null
                          : strings.unableToLoadTryAgain,
                      onLoadMore: () => settings.load(widget.kind),
                      onRetry: () => settings.retry(widget.kind),
                      showEnd: state.entries.isEmpty,
                      endLabel: _words
                          ? strings.officialBlockingEmptyKeywords
                          : strings.officialBlockingEmptyPosts,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
}

class _AddBlockDialog extends StatefulWidget {
  const _AddBlockDialog({required this.words, required this.submit});
  final bool words;
  final Future<void> Function((String, bool, bool)) submit;
  @override
  State<_AddBlockDialog> createState() => _AddBlockDialogState();
}

class _AddBlockDialogState extends State<_AddBlockDialog> {
  final _controller = EmojiSafeTextEditingController();
  bool _statuses = true, _interactions = true;
  bool _saving = false, _failed = false;
  bool get _valid {
    final text = _controller.text.trim();
    return widget.words
        ? text.isNotEmpty && text.length <= 10 && (_statuses || _interactions)
        : isPositiveNumericId(text);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_valid || _saving) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await widget.submit((_controller.text.trim(), _statuses, _interactions));
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    return PopScope(
      canPop: !_saving,
      child: AppDialog(
          title: Text(widget.words
              ? strings.officialBlockingAddKeyword
              : strings.officialBlockingAddPost),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    controller: _controller,
                    enabled: !_saving,
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submit(),
                    maxLength: widget.words ? 10 : null,
                    onChanged: (_) => setState(() {}),
                    keyboardType: widget.words
                        ? TextInputType.text
                        : TextInputType.number,
                    decoration: InputDecoration(
                        labelText: widget.words
                            ? strings.officialBlockingKeywordLabel
                            : strings.officialBlockingPostIdLabel)),
                if (widget.words) ...[
                  AppCheckboxRow(
                      contentPadding: EdgeInsets.zero,
                      title: strings.officialBlockingScopePosts,
                      subtitle: strings.officialBlockingExpires30Days,
                      value: _statuses,
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _statuses = value)),
                  AppCheckboxRow(
                      contentPadding: EdgeInsets.zero,
                      title: strings.officialBlockingScopeInteractions,
                      subtitle: strings.officialBlockingScopeInteractionsHint,
                      value: _interactions,
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _interactions = value)),
                ] else
                  Text(strings.officialBlockingPostEffectHint),
                if (_failed) Text(strings.officialBlockingInputRetained),
              ]),
            ),
          ),
          actions: [
            TextButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: Text(strings.cancel)),
            FilledButton(
                onPressed: _valid && !_saving ? _submit : null,
                child: Text(_saving
                    ? strings.filterSaving
                    : strings.officialBlockingConfirmAction)),
          ]),
    );
  }
}
