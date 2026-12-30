import 'package:flutter/foundation.dart';
import '../feed/feed_data.dart';
import '../reading/reading_position.dart';
import '../reading/reading_store.dart';
import 'profile_cache.dart';
import 'profile_sections.dart';

enum ProfilePostFilter { all, original, liked }

class ProfileReadingEntry {
  const ProfileReadingEntry(
      {required this.scope,
      required this.section,
      required this.originalOnly,
      required this.position,
      required this.page,
      this.filter,
      ProfilePostFilter? postFilter})
      : postFilter = postFilter ??
            (originalOnly ? ProfilePostFilter.original : ProfilePostFilter.all);
  final ProfilePostFilter postFilter;
  final String scope, section;
  final String? filter;
  final bool originalOnly;
  final ReadingPosition position;
  final ProfileSectionPage page;
  Map<String, dynamic> toJson() => {
        'scope': scope,
        'section': section,
        'filter': filter,
        'original': originalOnly,
        if (postFilter == ProfilePostFilter.liked) 'postFilter': 'liked',
        'position': position.toJson(),
        'page': ProfileCache.encodePage(page),
      };
  static ProfileReadingEntry? fromJson(Object? raw) {
    try {
      final p = asMap(raw), position = ReadingPosition.fromJson(p['position']);
      final page = ProfileCache.decodePage(asMap(p['page']));
      if (position == null ||
          page == null ||
          p['scope'] is! String ||
          p['section'] is! String) return null;
      return ProfileReadingEntry(
          scope: p['scope'] as String,
          section: p['section'] as String,
          filter: p['filter'] as String?,
          originalOnly: p['original'] == true,
          postFilter:
              p['postFilter'] == 'liked' ? ProfilePostFilter.liked : null,
          position: position,
          page: page);
    } catch (_) {
      return null;
    }
  }
}

/// Preferences survive cache eviction; resumable windows share the normal quota.
class ProfileReading extends ChangeNotifier {
  ProfileReading(this.store, this.owner, this.uid)
      : _generation = store.generation;
  final ReadingStore store;
  final String owner, uid;
  final int _generation;
  bool loaded = false, recording = true, show = true, _disposed = false;
  (bool, bool) _savedOptions = (true, true);
  int _revision = 0;
  final entries = <String, ProfileReadingEntry>{};
  String? lastScope;
  LatestSeenPost? latestSeen;
  String get _prefix => 'profile:$uid:reading-';
  bool get isCurrent =>
      !_disposed && store.isCurrent(owner, _generation) && owner != uid;
  ProfileReadingEntry? get latest => entries[lastScope];
  Future<void> load() async {
    try {
      final values = await Future.wait([
        store.loadSharedSnapshot(owner, '${_prefix}options'),
        store.loadSharedSnapshot(owner, '${_prefix}positions'),
        store.loadSharedSnapshot(owner, '${_prefix}latest-seen'),
      ]);
      if (!isCurrent) return;
      _savedOptions =
          (values[0]['record'] != false, values[0]['show'] != false);
      recording = _savedOptions.$1;
      show = _savedOptions.$2;
      for (final raw in (values[1]['entries'] as List? ?? [])) {
        final entry = ProfileReadingEntry.fromJson(raw);
        if (entry != null && entries.length < 16) entries[entry.scope] = entry;
      }
      latestSeen = LatestSeenPost.fromJson(values[2]);
      lastScope = values[1]['last'] as String?;
    } catch (_) {/* Missing or old snapshots keep safe defaults. */}
    if (!isCurrent) return;
    loaded = true;
    notifyListeners();
  }

  Future<void> setOptions({bool? record, bool? display}) async {
    if (!loaded || !isCurrent) return;
    final revision = ++_revision;
    final options = (record ?? recording, display ?? show);
    recording = options.$1;
    show = options.$2;
    final pending = store.saveSharedSnapshot(
        owner, '${_prefix}options', {'record': options.$1, 'show': options.$2},
        protect: true, expectedGeneration: _generation);
    notifyListeners();
    try {
      await pending;
      if (isCurrent) _savedOptions = options;
    } catch (_) {
      if (isCurrent && revision == _revision) {
        recording = _savedOptions.$1;
        show = _savedOptions.$2;
        notifyListeners();
      }
      rethrow;
    }
  }

  Future<void> remember(ProfileReadingEntry entry) async {
    if (!loaded || !isCurrent || !recording) return;
    entries.remove(entry.scope);
    entries[entry.scope] = entry;
    while (entries.length > 16) entries.remove(entries.keys.first);
    lastScope = entry.scope;
    await store.saveSharedSnapshot(
        owner,
        '${_prefix}positions',
        {
          'last': lastScope,
          'entries': entries.values.map((e) => e.toJson()).toList(),
        },
        expectedGeneration: _generation);
  }

  Future<void> rememberLatestSeen(LatestSeenPost post) async {
    if (!loaded || !isCurrent || !recording || !post.isNewerThan(latestSeen)) {
      return;
    }
    final previous = latestSeen;
    latestSeen = post;
    try {
      await store.advanceSharedSnapshot(
          owner, '${_prefix}latest-seen', post.toJson(),
          shouldReplace: (saved) =>
              post.isNewerThan(LatestSeenPost.fromJson(saved ?? const {})),
          expectedGeneration: _generation);
    } catch (_) {
      if (identical(latestSeen, post)) latestSeen = previous;
      rethrow;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
