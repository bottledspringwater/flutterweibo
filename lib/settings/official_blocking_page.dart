import 'package:material_ui/material_ui.dart';

import '../ui/app_ui.dart';

import '../emoji/safe_emoji_text.dart';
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
  String _text(String zh, String en) =>
      Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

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
    final confirmed = await showAppDialog<bool>(
      context,
      builder: (context) => AppDialog(
        title: Text(AppLocalizations.of(context)!.unblockUser),
        content: Text(_words
            ? _text('解除“${entry.title}”的所有官方屏蔽？本地过滤会保留。',
                'Remove all official blocks for "${entry.title}"? Local filters are kept.')
            : _text('解除这条微博的官方屏蔽？', 'Unblock this post on Weibo?')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel)),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(AppLocalizations.of(context)!.unblockUser)),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    try {
      await settings.remove(kind, entry);
    } catch (_) {
      if (mounted) {
        showAppToast(
            context,
            _text('结果未确认，请刷新查看。',
                'Unable to confirm the change. Refresh to check.'),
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
          final settings = widget.settings;
          final state = settings.state(widget.kind);
          final busy = state.loading || settings.removing != null;
          return Scaffold(
            appBar: AppBar(
                title: Text(_words
                    ? _text('微博官方关键词', 'Weibo keyword blocks')
                    : _text('微博官方单帖屏蔽', 'Weibo blocked posts'))),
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
                  key: PageStorageKey(widget.kind),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    ListTile(
                        subtitle: Text(_words
                            ? _text('来自微博。微博中屏蔽有效期为 30 天，具体到期时间未知。',
                                'From Weibo. Post keyword blocks last 30 days; expiry dates are unavailable.')
                            : _text('来自微博，仅管理官方单帖屏蔽。',
                                'Official Weibo post blocks.'))),
                    if (_words ? settings.canAddKeyword : settings.canRemove)
                      ListTile(
                          leading: const Icon(Icons.add),
                          title: Text(_words
                              ? _text('添加关键词', 'Add keyword')
                              : _text('屏蔽单条微博', 'Block a post')),
                          onTap: busy ? null : _add),
                    if (state.stale)
                      ListTile(
                          subtitle: Text(_text('显示上次读取的内容，请刷新确认。',
                              'Showing the previous result. Refresh to check.'))),
                    for (final entry in state.entries)
                      ListTile(
                        title: SafeEmojiText(entry.title.isNotEmpty
                            ? entry.title
                            : _text('微博 ${entry.id}', 'Post ${entry.id}')),
                        subtitle: SafeEmojiText(entry.description.isNotEmpty
                            ? entry.description
                            : _words
                                ? _text('屏蔽范围未知', 'Scope unavailable')
                                : _text('微博内容不可用', 'Post content unavailable')),
                        trailing: settings.canRemove
                            ? TextButton(
                                onPressed: busy ? null : () => _remove(entry),
                                child: Text(settings.removing == entry.id
                                    ? AppLocalizations.of(context)!.filterSaving
                                    : AppLocalizations.of(context)!
                                        .unblockUser))
                            : null,
                      ),
                    PaginationFooter(
                      loading: state.loading,
                      hasMore: state.hasMore,
                      error: state.error == null
                          ? null
                          : _text('读取失败，请重试。', 'Unable to load. Try again.'),
                      onLoadMore: () => settings.load(widget.kind),
                      onRetry: () => settings.retry(widget.kind),
                      showEnd: state.entries.isEmpty,
                      endLabel: _words
                          ? _text('暂无官方关键词屏蔽', 'No official keyword blocks')
                          : _text('暂无官方单帖屏蔽', 'No official post blocks'),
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
  final _controller = TextEditingController();
  bool _statuses = true, _interactions = true;
  bool _saving = false, _failed = false;
  String _text(String zh, String en) =>
      Localizations.localeOf(context).languageCode == 'zh' ? zh : en;
  bool get _valid {
    final text = _controller.text.trim();
    return widget.words
        ? text.isNotEmpty && text.length <= 10 && (_statuses || _interactions)
        : RegExp(r'^[1-9]\d*$').hasMatch(text);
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
  Widget build(BuildContext context) => PopScope(
        canPop: !_saving,
        child: AppDialog(
            title: Text(widget.words
                ? _text('添加官方关键词屏蔽', 'Add Weibo keyword block')
                : _text('屏蔽单条微博', 'Block a post')),
            content: SizedBox(
              width: 360,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                      controller: _controller,
                      enabled: !_saving,
                      autofocus: true,
                      maxLength: widget.words ? 10 : null,
                      onChanged: (_) => setState(() {}),
                      keyboardType: widget.words
                          ? TextInputType.text
                          : TextInputType.number,
                      decoration: InputDecoration(
                          labelText: widget.words
                              ? _text('关键词', 'Keyword')
                              : _text('微博 ID', 'Post ID'))),
                  if (widget.words) ...[
                    AppCheckboxRow(
                        title: _text('微博', 'Posts'),
                        subtitle: _text('有效期 30 天', 'Expires after 30 days'),
                        value: _statuses,
                        onChanged: _saving
                            ? null
                            : (value) => setState(() => _statuses = value)),
                    AppCheckboxRow(
                        title: _text('互动', 'Interactions'),
                        subtitle: _text('评论、转发和未关注人私信',
                            'Comments, reposts and messages from non-followed accounts'),
                        value: _interactions,
                        onChanged: _saving
                            ? null
                            : (value) => setState(() => _interactions = value)),
                  ] else
                    Text(_text('这条微博将在“我的首页”中屏蔽。',
                        'This post will be blocked in My Home.')),
                  if (_failed)
                    Text(_text('结果未确认，请刷新查看。输入已保留。',
                        'Unable to confirm the change. Your input has been kept.')),
                ]),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  child: Text(
                      MaterialLocalizations.of(context).cancelButtonLabel)),
              FilledButton(
                  onPressed: _valid && !_saving ? _submit : null,
                  child: Text(_saving
                      ? AppLocalizations.of(context)!.filterSaving
                      : _text('屏蔽', 'Block'))),
            ]),
      );
}
