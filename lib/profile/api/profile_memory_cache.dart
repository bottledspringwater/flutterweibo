import 'package:clock/clock.dart';

import 'profile_models.dart';

/// Short-lived in-memory cache for profile mutual/common relationship summaries
/// and lists, keyed by `(ownerUid, targetUid)` so sessions stay isolated.
abstract final class ProfileRelationCache {
  static ProfileDetailRelation? readDetail(
          String? ownerUid, String targetUid) =>
      ProfileMemoryCache.forTarget(ownerUid, targetUid)?._values['detail']
          as ProfileDetailRelation?;

  static void writeDetail(
      String? ownerUid, String targetUid, ProfileDetailRelation value) {
    ProfileMemoryCache.forTarget(ownerUid, targetUid)?._values['detail'] =
        value;
  }

  static ProfileCommonFollowsOverview? readCommon(
          String? ownerUid, String targetUid) =>
      ProfileMemoryCache.forTarget(ownerUid, targetUid)?._values['common']
          as ProfileCommonFollowsOverview?;

  static void writeCommon(
      String? ownerUid, String targetUid, ProfileCommonFollowsOverview value) {
    ProfileMemoryCache.forTarget(ownerUid, targetUid)?._values['common'] =
        value;
  }

  static void clear() => ProfileMemoryCache.clear();
}

/// Entries expire together. Removing an entry also detaches in-flight writes.
class ProfileMemoryCache {
  ProfileMemoryCache._() : created = clock.now();
  static const ttl = Duration(minutes: 3);
  static final _entries = <(String, String), ProfileMemoryCache>{};
  final DateTime created;
  final _values = <Object, Object>{};

  static ProfileMemoryCache? forTarget(String? viewer, String uid) {
    if (viewer == null || viewer.isEmpty) return null;
    final key = (viewer, uid);
    var entry = _entries.remove(key);
    final age = entry == null ? null : clock.now().difference(entry.created);
    if (age == null || age.isNegative || age >= ttl)
      entry = ProfileMemoryCache._();
    if (_entries.length >= 30) _entries.remove(_entries.keys.first);
    return _entries[key] = entry!;
  }

  static void invalidate(String? viewer, [String? uid]) {
    if (viewer == null) return;
    _entries.removeWhere(
        (key, _) => key.$1 == viewer && (uid == null || key.$2 == uid));
  }

  static void clear() {
    _entries.clear();
  }

  Future<T> read<T extends Object>(
      Object key, Future<T> Function() load) async {
    final hit = _values[key];
    if (hit != null) return hit as T;
    final value = await load();
    _values[key] = value;
    return value;
  }
}
