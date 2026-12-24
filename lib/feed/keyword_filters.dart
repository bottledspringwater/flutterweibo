import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../settings/app_preferences_store.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../detail/post_actions.dart';
import '../detail/text_translation.dart';
import '../emoji/safe_emoji_text.dart';
import '../profile/blocked_users_page.dart';
import '../profile/weibo_official_filters.dart';
import '../profile/weibo_official_filters_view.dart';
import '../settings/official_blocking.dart';
import '../settings/official_blocking_page.dart';
import 'feed_data.dart';
import '../ui/app_ui.dart';

enum ContentFilterType { reposts, images, videos, textOnly }

enum FilterReason {
  keyword,
  account,
  contentType,
  officialKeyword,
  officialPost
}

typedef FilterMatch = ({FilterReason reason, String value});

class _FilterSettings {
  const _FilterSettings(
      {this.words = const [],
      this.accounts = const {},
      this.types = const {},
      this.showPlaceholder = true});
  final List<String> words;
  final Map<String, String> accounts;
  final Set<ContentFilterType> types;
  final bool showPlaceholder;

  _FilterSettings copyWith(
          {List<String>? words,
          Map<String, String>? accounts,
          Set<ContentFilterType>? types,
          bool? showPlaceholder}) =>
      _FilterSettings(
        words: words ?? this.words,
        accounts: accounts ?? this.accounts,
        types: types ?? this.types,
        showPlaceholder: showPlaceholder ?? this.showPlaceholder,
      );
}

class KeywordFilters extends ValueNotifier<List<String>> {
  KeywordFilters() : super(const []);

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _legacyKey = 'weibo.feed.keyword_filters';
  static const _key = 'weibo.feed.content_filters.v2';
  late final _restored = _restore();
  Future<void> _pending = Future.value();
  _FilterSettings _settings = const _FilterSettings();
  bool _disposed = false;
  Object? _restoreError;
  int revision = 0;
  WeiboOfficialFilters? _official;
  int? _officialRuleRevision;
  WeiboOfficialFilters? get official => _official;

  void bindOfficial(WeiboOfficialFilters? service) {
    if (_disposed || identical(_official, service)) return;
    _official?.removeListener(_officialChanged);
    _official = service;
    service?.addListener(_officialChanged);
    _officialRuleRevision = service?.ruleRevision;
    revision++;
    notifyListeners();
  }

  void _officialChanged() {
    final next = _official?.ruleRevision;
    if (next == _officialRuleRevision) return;
    _officialRuleRevision = next;
    revision++;
    notifyListeners();
  }

  Map<String, String> get accounts => Map.unmodifiable(_settings.accounts);
  Set<ContentFilterType> get types => Set.unmodifiable(_settings.types);
  bool get showPlaceholder => _settings.showPlaceholder;

  static String clean(String text) =>
      text.trim().replaceAll(RegExp(r'\s+'), ' ');
  static String _normalize(String text) => clean(text).toLowerCase();

  FilterMatch? matchText(String text) {
    final normalized = _normalize(text);
    for (final word in value) {
      if (normalized.contains(word.toLowerCase())) {
        return (reason: FilterReason.keyword, value: word);
      }
    }
    return null;
  }

  FilterMatch? matchAccount(String? uid) => _settings.accounts.containsKey(uid)
      ? (reason: FilterReason.account, value: _settings.accounts[uid]!)
      : null;

  FilterMatch? match(WeiboPost post, {bool includeOfficial = true}) {
    final account =
        matchAccount(post.authorUid) ?? matchAccount(post.retweet?.authorUid);
    if (account != null) return account;
    final keyword = matchText(post.text) ?? matchText(post.retweet?.text ?? '');
    if (keyword != null) return keyword;
    final original = post.retweet;
    final official = includeOfficial ? _official : null;
    final snapshot = official?.snapshot;
    if (official != null && snapshot != null) {
      if (snapshot.posts.containsKey(post.id) ||
          snapshot.posts.containsKey(original?.id)) {
        return (reason: FilterReason.officialPost, value: '');
      }
      final time = official.now();
      final body = _normalize(post.text);
      final quoted = _normalize(original?.text ?? '');
      for (final word in snapshot.words) {
        if (!word.appliesToFeed(time)) continue;
        final normalized = _normalize(word.text);
        if (normalized.isNotEmpty &&
            (body.contains(normalized) || quoted.contains(normalized))) {
          return (reason: FilterReason.officialKeyword, value: word.text);
        }
      }
    }
    final matched = <ContentFilterType>{
      if (original != null) ContentFilterType.reposts,
      if (post.images.isNotEmpty || (original?.images.isNotEmpty ?? false))
        ContentFilterType.images,
      if (post.videos.isNotEmpty || (original?.videos.isNotEmpty ?? false))
        ContentFilterType.videos,
      if (original == null && post.images.isEmpty && post.videos.isEmpty)
        ContentFilterType.textOnly,
    };
    for (final type in ContentFilterType.values) {
      if (_settings.types.contains(type) && matched.contains(type)) {
        return (reason: FilterReason.contentType, value: type.name);
      }
    }
    return null;
  }

  bool hides(WeiboPost post) => match(post) != null;
  Future<void> initialize() => _restored;

  Future<void> _restore() async {
    try {
      final saved =
          await AppPreferencesStore.instance.read(_key, legacy: _storage);
      final decoded = saved == null ? null : jsonDecode(saved);
      if (saved != null && decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid filter preferences');
      }
      final json = decoded as Map<String, dynamic>?;
      final words = json?['words'] ??
          jsonDecode(await AppPreferencesStore.instance
                  .read(_legacyKey, legacy: _storage) ??
              '[]');
      if (words is! List ||
          (json?['accounts'] != null && json!['accounts'] is! Map) ||
          (json?['types'] != null && json!['types'] is! List)) {
        throw const FormatException('Invalid filter preferences');
      }
      final accounts = asMap(json?['accounts']);
      final rawTypes = json?['types'];
      final settings = _FilterSettings(
        words: words
            .whereType<String>()
            .map(clean)
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList(),
        accounts: {
          for (final entry in accounts.entries)
            if (RegExp(r'^[1-9]\d*$').hasMatch(entry.key) &&
                entry.value is String)
              entry.key: clean(entry.value as String)
        },
        types: {
          for (final type in ContentFilterType.values)
            if (rawTypes is List && rawTypes.contains(type.name)) type
        },
        showPlaceholder: json?['showPlaceholder'] != false,
      );
      if (!_disposed) _apply(settings);
    } catch (error) {
      _restoreError = error;
    }
  }

  void _apply(_FilterSettings settings) {
    _settings = settings;
    revision++;
    value = List.unmodifiable(settings.words);
  }

  Future<void> add(String text) => _edit((settings) {
        final word = clean(text);
        if (word.isEmpty ||
            settings.words
                .any((existing) => _normalize(existing) == _normalize(word)))
          return settings;
        return settings.copyWith(words: [...settings.words, word]);
      });

  Future<void> rename(String previous, String text) => _edit((settings) {
        final word = clean(text);
        if (word.isEmpty ||
            !settings.words.contains(previous) ||
            settings.words.any((other) =>
                other != previous && _normalize(other) == _normalize(word))) {
          return settings;
        }
        return settings.copyWith(
          words: [
            for (final old in settings.words) old == previous ? word : old
          ],
        );
      });

  Future<void> remove(String word) => _edit((settings) =>
      settings.copyWith(words: [...settings.words]..remove(word)));

  Future<void> muteAccount(String uid, String name) {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(uid) || clean(name).isEmpty) {
      return Future.error(const FormatException('Invalid account'));
    }
    return _edit((settings) =>
        settings.copyWith(accounts: {...settings.accounts, uid: clean(name)}));
  }

  Future<void> unmuteAccount(String uid) => _edit((settings) =>
      settings.copyWith(accounts: {...settings.accounts}..remove(uid)));

  Future<void> setType(ContentFilterType type, bool enabled) =>
      _edit((settings) {
        final types = {...settings.types};
        if (enabled) {
          types.add(type);
        } else {
          types.remove(type);
        }
        return settings.copyWith(types: types);
      });

  Future<void> setShowPlaceholder(bool enabled) =>
      _edit((settings) => settings.copyWith(showPlaceholder: enabled));

  Future<void> restoreLocalRules({
    required List<String> words,
    required Map<String, String> accounts,
    required Set<ContentFilterType> types,
    required bool showPlaceholder,
  }) =>
      _edit((_) => _FilterSettings(
            words: words.map(clean).toSet().toList(),
            accounts: accounts.map((uid, name) => MapEntry(uid, clean(name))),
            types: types,
            showPlaceholder: showPlaceholder,
          ));

  Future<void> _edit(_FilterSettings Function(_FilterSettings) update) {
    final write = _pending.then((_) async {
      await _restored;
      if (_disposed) return;
      if (_restoreError != null) throw _restoreError!;
      final next = update(_settings);
      if (identical(next, _settings)) return;
      await AppPreferencesStore.instance.write(
        _key,
        jsonEncode({
          'words': next.words,
          'accounts': next.accounts,
          'types': [for (final type in next.types) type.name],
          'showPlaceholder': next.showPlaceholder,
        }),
        legacy: _storage,
      );
      if (!_disposed) _apply(next);
    });
    _pending = write.catchError((Object _) {});
    return write;
  }

  @override
  void dispose() {
    _disposed = true;
    _official?.removeListener(_officialChanged);
    super.dispose();
  }
}

String contentFilterLabel(AppLocalizations strings, ContentFilterType type) =>
    switch (type) {
      ContentFilterType.reposts => strings.filterReposts,
      ContentFilterType.images => strings.filterImages,
      ContentFilterType.videos => strings.filterVideos,
      ContentFilterType.textOnly => strings.filterTextOnly,
    };

class KeywordFilterScope extends InheritedNotifier<KeywordFilters> {
  const KeywordFilterScope(
      {super.key, required KeywordFilters filters, required super.child})
      : super(notifier: filters);

  static KeywordFilters? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<KeywordFilterScope>()
      ?.notifier;
}

enum _PostBlockAction { account, keyword }

Future<void> showPostBlockMenu(
        BuildContext context, KeywordFilters filters, WeiboPost post) =>
    showEntryBlockMenu(
      context,
      filters,
      uid: post.authorUid,
      author: post.author,
    );

Future<void> showEntryBlockMenu(
  BuildContext context,
  KeywordFilters filters, {
  String? uid,
  required String author,
}) async {
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('zh'));
  final choice = await showAppActionSheet<_PostBlockAction>(
    context,
    title: strings.feedBlock,
    subtitle: strings.feedBlockLocalHelp,
    actions: [
      if (uid != null &&
          RegExp(r'^[1-9]\d*$').hasMatch(uid) &&
          author.trim().isNotEmpty)
        AppSheetAction(
          value: _PostBlockAction.account,
          label: strings.filterMuteAccount,
          icon: Icons.person_off_outlined,
        ),
      AppSheetAction(
        value: _PostBlockAction.keyword,
        label: strings.filterAddKeyword,
        icon: Icons.text_fields,
      ),
    ],
  );
  if (choice == null || !context.mounted) return;
  final toastContext = Navigator.of(context).context;
  try {
    final String message;
    if (choice == _PostBlockAction.account) {
      await filters.muteAccount(uid!, author);
      message = strings.filterAccountMuted;
    } else {
      final text = await _showKeywordDialog(context, strings);
      if (!context.mounted || text == null || text.trim().isEmpty) return;
      await filters.add(text);
      message = strings.keywordFilterAdded;
    }
    if (toastContext.mounted) {
      showAppToast(toastContext, message, tone: AppToastTone.success);
    }
  } catch (_) {
    if (toastContext.mounted) {
      showAppToast(toastContext, strings.filterSaveFailed,
          tone: AppToastTone.error);
    }
  }
}

class FilterableSelection extends StatefulWidget {
  const FilterableSelection(
      {super.key, required this.child, this.enableTranslation = false});
  final Widget child;
  final bool enableTranslation;

  @override
  State<FilterableSelection> createState() => _FilterableSelectionState();
}

class _FilterableSelectionState extends State<FilterableSelection> {
  String _selected = '';

  @override
  Widget build(BuildContext context) {
    final filters = KeywordFilterScope.of(context);
    if (filters == null && !widget.enableTranslation) {
      return SelectionArea(child: widget.child);
    }
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    return SelectionArea(
      onSelectionChanged: (selection) => _selected = selection?.plainText ?? '',
      contextMenuBuilder: (context, selection) {
        final selected = _selected;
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
                      showAppToast(this.context, strings.keywordFilterFailed,
                          tone: AppToastTone.error);
                    }
                  }
                },
              ),
          ],
        );
      },
      child: widget.child,
    );
  }
}

class KeywordFiltersPage extends StatefulWidget {
  const KeywordFiltersPage(
      {super.key, required this.filters, this.officialBlocking});
  final KeywordFilters filters;
  final OfficialBlockingSettings? officialBlocking;

  @override
  State<KeywordFiltersPage> createState() => _KeywordFiltersPageState();
}

class _KeywordFiltersPageState extends State<KeywordFiltersPage> {
  bool _saving = false;

  Future<void> _save(Future<void> Function() action) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action();
    } catch (_) {
      if (mounted)
        showAppToast(context, AppLocalizations.of(context)!.filterSaveFailed,
            tone: AppToastTone.error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editWord([String? previous]) async {
    final strings = AppLocalizations.of(context)!;
    final text = await _showKeywordDialog(context, strings, previous);
    if (mounted && text != null && text.trim().isNotEmpty) {
      await _save(() => previous == null
          ? widget.filters.add(text)
          : widget.filters.rename(previous, text));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final filters = widget.filters;
    final actions = PostActions.maybeOf(context);
    final official = filters.official;
    return Scaffold(
      appBar: AppBar(title: Text(strings.settingsBlocking)),
      body: ValueListenableBuilder(
        valueListenable: filters,
        builder: (context, words, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            AppSection(children: [
              AppSwitchRow(
                title: strings.filterPlaceholder,
                subtitle: strings.filterPlaceholderHelp,
                value: filters.showPlaceholder,
                onChanged: _saving
                    ? null
                    : (value) => _save(() => filters.setShowPlaceholder(value)),
              ),
            ]),
            const SizedBox(height: 18),
            AppSection(title: strings.localFilterRules, children: [
              AppRow(
                  icon: Icons.add,
                  title: strings.filterAddKeyword,
                  onTap: _saving ? null : _editWord,
                  showChevron: false),
              for (final word in words)
                AppRow(
                    title: word,
                    onTap: _saving ? null : () => _editWord(word),
                    trailing: IconButton(
                      tooltip: strings.removeKeywordFilter,
                      icon: const Icon(Icons.close),
                      onPressed: _saving
                          ? null
                          : () => _save(() => filters.remove(word)),
                    )),
            ]),
            const SizedBox(height: 18),
            if (widget.officialBlocking != null ||
                (actions != null && actions.canBlock)) ...[
              AppSection(
                  title: strings.settingsOfficialBlockingGroup,
                  children: [
                    if (widget.officialBlocking case final blocking?) ...[
                      AppRow(
                        icon: Icons.filter_alt_outlined,
                        title: strings.settingsOfficialBlockedKeywords,
                        onTap: () =>
                            Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => OfficialBlockingPage(
                              settings: blocking,
                              kind: OfficialBlockingKind.keywords),
                        )),
                      ),
                      AppRow(
                        icon: Icons.hide_source,
                        title: strings.settingsOfficialBlockedPosts,
                        onTap: () =>
                            Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => OfficialBlockingPage(
                              settings: blocking,
                              kind: OfficialBlockingKind.posts),
                        )),
                      ),
                    ],
                    if (actions != null && actions.canBlock)
                      AppRow(
                        icon: Icons.block_outlined,
                        title: strings.weiboBlockedUsers,
                        onTap: () =>
                            Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => BlockedUsersPage(actions: actions),
                        )),
                      ),
                  ]),
              const SizedBox(height: 18),
            ],
            if (official != null && widget.officialBlocking == null) ...[
              OfficialFiltersSection(service: official),
              const SizedBox(height: 18),
            ],
            AppSection(title: strings.filterAccounts, children: [
              if (filters.accounts.isEmpty)
                AppRow(title: strings.filterAccountsHelp),
              for (final entry in filters.accounts.entries)
                AppRow(
                    title: entry.value,
                    trailing: IconButton(
                      tooltip: strings.filterUnmuteAccount,
                      icon: const Icon(Icons.close),
                      onPressed: _saving
                          ? null
                          : () => _save(() => filters.unmuteAccount(entry.key)),
                    )),
            ]),
            const SizedBox(height: 18),
            AppSection(
                title: strings.settingsFilterHideContentTypes,
                children: [
                  for (final type in ContentFilterType.values)
                    AppSwitchRow(
                      title: contentFilterLabel(strings, type),
                      value: filters.types.contains(type),
                      onChanged: _saving
                          ? null
                          : (value) =>
                              _save(() => filters.setType(type, value)),
                    ),
                ]),
            SizedBox(height: MediaQuery.paddingOf(context).bottom),
          ],
        ),
      ),
    );
  }
}

Future<String?> _showKeywordDialog(
        BuildContext context, AppLocalizations strings,
        [String? previous]) =>
    showAppBottomSheet<String>(
      context,
      title: previous == null
          ? strings.filterAddKeyword
          : strings.filterEditKeyword,
      builder: (_) => _KeywordDialog(previous: previous, strings: strings),
    );

class _KeywordDialog extends StatefulWidget {
  const _KeywordDialog({this.previous, required this.strings});
  final AppLocalizations strings;
  final String? previous;
  @override
  State<_KeywordDialog> createState() => _KeywordDialogState();
}

class _KeywordDialogState extends State<_KeywordDialog> {
  late final _controller = EmojiSafeTextEditingController(text: widget.previous);
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    void submit() => Navigator.pop(context, _controller.text);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(hintText: strings.filterKeywordHint),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => submit(),
          ),
          const SizedBox(height: 12),
          FilledButton(
              onPressed: submit,
              child: Text(widget.previous == null
                  ? strings.filterAddKeyword
                  : strings.saveChanges)),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(strings.cancel)),
        ],
      ),
    );
  }
}
