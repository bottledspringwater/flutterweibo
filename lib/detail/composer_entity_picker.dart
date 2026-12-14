import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import '../feed/feed_data.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';

enum ComposerEntity {
  mention,
  topic;

  String actionLabel(AppLocalizations strings) =>
      this == mention ? strings.composerMention : strings.composerTopic;

  String? name(String text) {
    final value = (this == mention
            ? text.trim().replaceFirst(RegExp(r'^@'), '')
            : text.trim().replaceAll(RegExp(r'^#+|#+$'), ''))
        .trim();
    if (value.isEmpty ||
        value.contains(
            this == mention ? RegExp(r'[@#\s]') : RegExp(r'[#\r\n]'))) {
      return null;
    }
    return value;
  }

  String token(String name) => this == mention ? '@$name' : '#$name#';

  Future<List<String>> suggest(
      Future<Map<String, dynamic>> Function(Uri) getJson, String query) async {
    final json = await getJson(Uri.https(
        'm.weibo.cn',
        this == mention ? '/api/search/atusers' : '/api/suggest/shotspot',
        {'keyword': query, if (this == mention) 'page': '1'}));
    requireSuccess(json);
    final data = json['data'];
    final rows = this == mention ? asMap(data)['users'] : data;
    if (rows is! List) return const [];
    final result = <String>{};
    for (final row in rows) {
      final item = asMap(row);
      final value = this == mention ? item['screen_name'] : item['title'];
      if (value is! String) continue;
      if (name(value) case final candidate?) result.add(candidate);
    }
    return result.take(12).toList();
  }
}

class ComposerEntityPicker extends StatefulWidget {
  const ComposerEntityPicker({super.key, required this.entity, this.getJson});

  final ComposerEntity entity;
  final Future<Map<String, dynamic>> Function(Uri)? getJson;

  @override
  State<ComposerEntityPicker> createState() => _ComposerEntityPickerState();
}

class _ComposerEntityPickerState extends State<ComposerEntityPicker> {
  Timer? _debounce;
  int _revision = 0;
  String? _name;
  bool _loading = false;
  bool _failed = false;
  List<String> _suggestions = const [];

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _changed(String text) {
    final revision = ++_revision;
    _debounce?.cancel();
    final name = widget.entity.name(text);
    final getJson = widget.getJson;
    setState(() {
      _name = name;
      _loading = name != null && getJson != null;
      _failed = false;
      _suggestions = const [];
    });
    if (name == null || getJson == null) return;
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final result = await widget.entity.suggest(getJson, name);
        if (mounted && revision == _revision) {
          setState(() {
            _suggestions = result;
            _loading = false;
          });
        }
      } catch (_) {
        if (mounted && revision == _revision) {
          setState(() {
            _failed = true;
            _loading = false;
          });
        }
      }
    });
  }

  void _choose(String name) =>
      Navigator.of(context).pop(widget.entity.token(name));

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: .78,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                TextField(
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    labelText: widget.entity == ComposerEntity.mention
                        ? strings.composerMentionSearch
                        : strings.composerTopicSearch,
                  ),
                  onChanged: _changed,
                ),
                if (_loading) const LinearProgressIndicator(),
                Expanded(
                  child: ListView(
                    children: [
                      if (_name case final name?)
                        TextButton(
                          onPressed: () => _choose(name),
                          child: Text(strings
                              .composerInsertTyped(widget.entity.token(name))),
                        ),
                      for (final suggestion in _suggestions)
                        ListTile(
                          title: SafeEmojiText(widget.entity.token(suggestion)),
                          onTap: () => _choose(suggestion),
                        ),
                      if (_failed)
                        const ListTile(
                          title: UiText(
                              Copy.searchFailedCheckYourConnectionAndTry),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
