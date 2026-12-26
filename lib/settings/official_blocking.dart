import 'package:flutter/foundation.dart';

import '../performance/fast_patterns.dart';
import '../feed/feed_data.dart';

typedef OfficialBlockingOwner = (String, int, int);

enum OfficialBlockingKind { keywords, posts }

/// Server entries remain separate from locally authored filters. In particular,
/// a keyword's display scope is not a machine-readable permission or expiry.
class OfficialBlockingEntry {
  OfficialBlockingEntry._(this.id, this.title, this.description, this.raw);
  final String id, title, description;
  final Map<String, dynamic> raw;

  factory OfficialBlockingEntry.fromJson(
      OfficialBlockingKind kind, Map<String, dynamic> json) {
    final rawId =
        kind == OfficialBlockingKind.keywords ? json['title_sub'] : json['mid'];
    final id = rawId is String || rawId is int ? '$rawId' : '';
    if (id.trim().isEmpty ||
        (kind == OfficialBlockingKind.posts &&
            !isPositiveNumericId(id))) {
      throw const FormatException('Invalid official blocking entry');
    }
    final title = json['title_sub'];
    final description =
        json[kind == OfficialBlockingKind.keywords ? 'desc' : 'desc1'];
    if ((title != null && title is! String) ||
        (description != null && description is! String)) {
      throw const FormatException('Invalid official blocking description');
    }
    return OfficialBlockingEntry._(
        id,
        title is String ? plainText(title) : '',
        description is String ? plainText(description) : '',
        Map.unmodifiable(json));
  }
}

class OfficialBlockingState {
  List<OfficialBlockingEntry> _entries = const [];
  List<OfficialBlockingEntry> get entries => _entries;
  bool loading = false, hasMore = true, stale = false;
  Object? error;
  DateTime? checkedAt;
  int page = 1;
  int revision = 0;
  bool _retryRefresh = true;
  final _cursors = <String>{};
}

/// On-demand official directories. No timer, local-filter edits, or disk cache.
/// All account/session checks bracket reads and writes; callers should provide
/// a guarded transport to repeat the final check after transport token lookup.
class OfficialBlockingSettings extends ChangeNotifier {
  OfficialBlockingSettings({
    required this.owner,
    required Future<Map<String, dynamic>> Function(Uri) getJson,
    this.onRulesChanged,
    Future<Map<String, dynamic>> Function(Uri, Map<String, String>)? postForm,
    Future<Map<String, dynamic>> Function(
            Uri, Map<String, String>, void Function())?
        guardedPostForm,
    Future<Map<String, dynamic>> Function(Uri, Map<String, dynamic>)? postJson,
    Future<Map<String, dynamic>> Function(
            Uri, Map<String, dynamic>, void Function())?
        guardedPostJson,
    DateTime Function()? now,
  })  : _getJson = getJson,
        _postForm = postForm,
        _guardedPostForm = guardedPostForm,
        _postJson = postJson,
        _guardedPostJson = guardedPostJson,
        _now = now ?? DateTime.now;

  final OfficialBlockingOwner? Function() owner;
  final VoidCallback? onRulesChanged;
  final Future<Map<String, dynamic>> Function(Uri) _getJson;
  final Future<Map<String, dynamic>> Function(Uri, Map<String, String>)?
      _postForm;
  final Future<Map<String, dynamic>> Function(
      Uri, Map<String, String>, void Function())? _guardedPostForm;
  final Future<Map<String, dynamic>> Function(Uri, Map<String, dynamic>)?
      _postJson;
  final Future<Map<String, dynamic>> Function(
      Uri, Map<String, dynamic>, void Function())? _guardedPostJson;
  final DateTime Function() _now;
  OfficialBlockingOwner? _owner;
  final _states = <OfficialBlockingKind, OfficialBlockingState>{};
  bool _disposed = false;
  String? _removing;
  String? get removing => owner() == _owner ? _removing : null;
  bool get canRemove => _postForm != null || _guardedPostForm != null;
  bool get canAddKeyword => _postJson != null || _guardedPostJson != null;

  OfficialBlockingState state(OfficialBlockingKind kind) => owner() == _owner
      ? _states.putIfAbsent(kind, OfficialBlockingState.new)
      : OfficialBlockingState();

  void accountChanged() {
    if (owner() == _owner) return;
    _owner = owner();
    _states.clear();
    _removing = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _check(OfficialBlockingOwner expected) {
    if (_disposed || owner() != expected || _owner != expected) {
      throw StateError('Account changed');
    }
  }

  Future<void> _session(OfficialBlockingOwner expected) async {
    _check(expected);
    final mobile = await _getJson(Uri.https('m.weibo.cn', '/api/config'));
    _check(expected);
    requireSuccess(mobile);
    final data = asMap(mobile['data']);
    if (weiboFlag(data['login']) != true || '${data['uid']}' != expected.$1) {
      throw StateError('Mobile account mismatch');
    }
    final desktop = await _getJson(
        Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
    _check(expected);
    if (weiboFlag(desktop['ok']) != true ||
        '${desktop['data']}' != expected.$1) {
      throw StateError('Desktop account mismatch');
    }
  }

  Future<({List<OfficialBlockingEntry> entries, String? cursor})> _read(
      OfficialBlockingKind kind,
      int page,
      OfficialBlockingOwner expected) async {
    _check(expected);
    final words = kind == OfficialBlockingKind.keywords;
    final json = await _getJson(Uri.https(
        'weibo.com',
        '/ajax/setting/${words ? 'getFilteredWords' : 'getFilteredStatus'}',
        words ? null : {'page': '$page'}));
    _check(expected);
    requireSuccess(json);
    final rows = json['card_group'];
    final next = json['next_cursor'];
    if (rows is! List || (next != null && next is! String && next is! int)) {
      throw const FormatException('Invalid official blocking response');
    }
    final entries = <String, OfficialBlockingEntry>{};
    if (words && next != null && '$next' != '0' && '$next'.isNotEmpty) {
      // The official keyword page has no continuation parameter. Do not guess
      // one, or silently publish a partial snapshot as a complete directory.
      throw const FormatException('Unsupported keyword continuation');
    }
    for (final row in rows) {
      if (row is! Map<String, dynamic>) {
        throw const FormatException('Invalid official blocking card');
      }
      final entry = OfficialBlockingEntry.fromJson(kind, row);
      entries[entry.id] = entry;
    }
    return (
      entries: entries.values.toList(),
      cursor: next == null || '$next' == '0' || '$next'.isEmpty ? null : '$next'
    );
  }

  void _apply(OfficialBlockingState state,
      ({List<OfficialBlockingEntry> entries, String? cursor}) result,
      {required bool refresh, required OfficialBlockingKind kind}) {
    final rows = {
      if (!refresh)
        for (final e in state.entries) e.id: e
    };
    final added = result.entries.any((e) => !rows.containsKey(e.id));
    for (final entry in result.entries) {
      rows[entry.id] = entry;
    }
    if (refresh) state._cursors.clear();
    state.hasMore = kind == OfficialBlockingKind.posts &&
        added &&
        result.cursor != null &&
        !state._cursors.contains(result.cursor);
    if (result.cursor != null) state._cursors.add(result.cursor!);
    state._entries = List.unmodifiable(rows.values);
    state.page = refresh ? 2 : state.page + 1;
    state.revision++;
    state.checkedAt = _now();
    state.stale = false;
    state.error = null;
  }

  Future<void> retry(OfficialBlockingKind kind) =>
      load(kind, refresh: state(kind)._retryRefresh);

  Future<void> load(OfficialBlockingKind kind, {bool refresh = false}) async {
    if (_disposed) return;
    accountChanged();
    final expected = _owner;
    if (expected == null) return;
    final current = state(kind);
    if (current.loading || _removing != null || (!refresh && !current.hasMore))
      return;
    current.loading = true;
    current.error = null;
    current._retryRefresh = refresh;
    _notify();
    try {
      await _session(expected);
      final result = await _read(kind, refresh ? 1 : current.page, expected);
      _apply(current, result, refresh: refresh, kind: kind);
    } catch (error) {
      if (owner() == expected && !_disposed) {
        current.error = error;
        current.stale = current.checkedAt != null;
      }
    } finally {
      if (owner() == expected && !_disposed) {
        current.loading = false;
        _notify();
      }
    }
  }

  Future<void> remove(
      OfficialBlockingKind kind, OfficialBlockingEntry entry) async {
    final expected = _owner;
    final current = state(kind);
    if (expected == null ||
        owner() != expected ||
        !canRemove ||
        _removing != null ||
        current.loading ||
        !current.entries.any((e) => identical(e, entry))) {
      throw StateError('Blocking directory changed');
    }
    _removing = entry.id;
    _notify();
    try {
      await _session(expected);
      _check(expected);
      final words = kind == OfficialBlockingKind.keywords;
      final uri = Uri.https('weibo.com',
          '/ajax/setting/${words ? 'deleteFilteredWords' : 'deleteFilteredStatus'}');
      final body = {words ? 'value' : 'status_id': entry.id};
      final json = _guardedPostForm != null
          ? await _guardedPostForm(uri, body, () => _check(expected))
          : await _postForm!(uri, body);
      _check(expected);
      requireSuccess(json);
      onRulesChanged?.call();
      // Absence from page one cannot confirm a later-page removal. Re-read the
      // known page range to its terminal cursor before publishing any changes.
      // If it now extends further, retain the previous snapshot as unconfirmed
      // rather than silently discarding rows or starting an unbounded crawl.
      final entries = <String, OfficialBlockingEntry>{};
      final cursors = <String>{};
      final knownPages = current.page > 1 ? current.page - 1 : 1;
      for (var page = 1; page <= knownPages; page++) {
        final result = await _read(kind, page, expected);
        if (result.entries
            .any((e) => e.id == entry.id || entries.containsKey(e.id))) {
          throw StateError('Removal unconfirmed');
        }
        for (final row in result.entries) {
          entries[row.id] = row;
        }
        if (result.cursor == null) {
          _apply(current, (entries: entries.values.toList(), cursor: null),
              refresh: true, kind: kind);
          current.page = page + 1;
          return;
        }
        if (result.entries.isEmpty || !cursors.add(result.cursor!)) {
          throw StateError('Removal readback incomplete');
        }
      }
      throw StateError('Removal readback incomplete');
    } catch (error) {
      if (owner() == expected && !_disposed) {
        current.stale = current.checkedAt != null;
      }
      rethrow;
    } finally {
      if (owner() == expected && !_disposed) {
        _removing = null;
        _notify();
      }
    }
  }

  Future<void> addKeyword(String value,
      {required bool statuses,
      required bool interactions,
      required OfficialBlockingOwner expectedOwner}) async {
    final word = value.trim();
    if (word.isEmpty || word.length > 10 || (!statuses && !interactions)) {
      throw const FormatException('Invalid official keyword');
    }
    await _create(
        OfficialBlockingKind.keywords,
        word,
        '/ajax/setting/updateBlockWords',
        {
          'value': word,
          'status': statuses ? 1 : 0,
          'comment': interactions ? 1 : 0
        },
        expectedOwner);
  }

  Future<void> blockPost(String id,
      {required OfficialBlockingOwner expectedOwner}) async {
    if (!isPositiveNumericId(id)) {
      throw const FormatException('Invalid post ID');
    }
    await _create(OfficialBlockingKind.posts, id, '/ajax/statuses/filterWeibo',
        {'id': id}, expectedOwner);
  }

  Future<void> _create(OfficialBlockingKind kind, String id, String path,
      Map<String, dynamic> body, OfficialBlockingOwner expected) async {
    if (owner() != expected) throw StateError('Account changed');
    accountChanged();
    final current = state(kind);
    final jsonWrite = kind == OfficialBlockingKind.keywords;
    if (!(jsonWrite ? canAddKeyword : canRemove) ||
        current.loading ||
        _removing != null) {
      throw StateError('Blocking directory unavailable');
    }
    _removing = id;
    _notify();
    try {
      await _session(expected);
      _check(expected);
      final uri = Uri.https('weibo.com', path);
      final Map<String, dynamic> json;
      if (jsonWrite) {
        json = _guardedPostJson != null
            ? await _guardedPostJson(uri, body, () => _check(expected))
            : await _postJson!(uri, body);
      } else {
        final form = Map<String, String>.from(body);
        json = _guardedPostForm != null
            ? await _guardedPostForm(uri, form, () => _check(expected))
            : await _postForm!(uri, form);
      }
      _check(expected);
      requireSuccess(json);
      onRulesChanged?.call();
      final result = await _read(kind, 1, expected);
      if (!result.entries.any((e) => e.id == id)) {
        throw StateError('Creation unconfirmed');
      }
      _apply(current, result, refresh: true, kind: kind);
    } catch (_) {
      if (owner() == expected && !_disposed) {
        current.stale = current.checkedAt != null;
      }
      rethrow;
    } finally {
      if (owner() == expected && !_disposed) {
        _removing = null;
        _notify();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
