/// Per-session read coordination: scheduler gate, in-flight request merging,
/// and the short-lived identity/directory response cache.
library;

import 'package:clock/clock.dart';

import '../../feed/feed_data.dart';
import '../../performance/fast_patterns.dart';
import '../request_scheduler.dart';
import '../weibo_site.dart';

final class InFlightJsonRead {
  InFlightJsonRead(this.result, this.demand);

  final Future<Map<String, dynamic>> result;
  final ReadDemand demand;
  bool shared = false;
}

class SessionTransportCoordinator {
  SessionTransportCoordinator(this.scheduler);
  final RequestScheduler scheduler;
  static const identityCacheTtl = Duration(minutes: 5);

  /// Reads currently on the wire, keyed by (generation, cache key or URI).
  final inFlight = <(int, String), InFlightJsonRead>{};
  final _identityCache = <String,
      ({int generation, DateTime expiresAt, Map<String, dynamic> payload})>{};

  bool get isRateLimited => scheduler.isRateLimited;
  DateTime? get rateLimitedUntil => scheduler.rateLimitedUntil;
  void noteRateLimit([Duration? delay, bool serverConfirmed = false]) =>
      scheduler.noteRateLimit(delay, serverConfirmed);
  void noteSuccess() => scheduler.noteSuccess();
  void release() => scheduler.release();
  Future<void> acquire(
          {required void Function() checkCurrent,
          bool background = false,
          String? endpoint,
          String? source,
          RequestPriority? priority}) =>
      scheduler.acquire(
          checkCurrent: checkCurrent,
          background: background,
          source: source,
          endpoint: endpoint,
          priority: priority);

  void invalidateIdentityCache([String? key]) {
    if (key == null) {
      _identityCache.clear();
    } else {
      _identityCache.remove(key);
    }
  }

  int directoryRevision = 0;
  void invalidateDirectory() {
    directoryRevision++;
    _identityCache.removeWhere((key, _) => key.startsWith('directory:'));
  }

  String? identityCacheKey(WeiboSite site, Uri uri) {
    if (uri.path == '/api/config/list' || uri.path == '/ajax/feed/allGroups') {
      return 'directory:$directoryRevision:$uri';
    }
    if (site == WeiboSite.desktop &&
        uri.path == '/ajax/statuses/config' &&
        uri.queryParameters['type'] == 'uid') {
      return 'desktop:uid';
    }
    if (site == WeiboSite.mobile &&
        uri.path == '/api/config' &&
        !uri.hasQuery) {
      return 'mobile:config';
    }
    return null;
  }

  Map<String, dynamic>? readIdentity(String key, int generation) {
    final entry = _identityCache[key];
    if (entry == null) return null;
    if (entry.generation != generation ||
        !clock.now().isBefore(entry.expiresAt)) {
      _identityCache.remove(key);
      return null;
    }
    return cloneJsonMap(entry.payload);
  }

  void writeIdentity(
    String key,
    WeiboSite site,
    int generation,
    Map<String, dynamic> json,
  ) {
    if (json['ok'] != 1 && json['ok'] != true) return;
    final isDirectory = key.startsWith('directory:');
    if (isDirectory && !key.startsWith('directory:$directoryRevision:')) return;
    final data = asMap(json['data']);
    final valid = isDirectory
        ? (data['channel'] is List ||
            (json['groups'] ?? data['groups']) is List)
        : switch (site) {
            WeiboSite.mobile => weiboFlag(data['login']) == true &&
                isPositiveNumericId('${data['uid'] ?? ''}'),
            WeiboSite.desktop => isPositiveNumericId('${json['data'] ?? ''}'),
          };
    if (!valid) return;
    _identityCache[key] = (
      generation: generation,
      expiresAt: clock.now().add(identityCacheTtl),
      payload: cloneJsonMap(json),
    );
  }
}

Object? _cloneJson(Object? value) {
  if (value is Map) {
    return <String, dynamic>{
      for (final entry in value.entries)
        entry.key is String ? entry.key as String : '${entry.key}':
            _cloneJson(entry.value),
    };
  }
  if (value is List) {
    return <dynamic>[for (final item in value) _cloneJson(item)];
  }
  return value;
}

/// Deep copy so cached or shared payloads are never mutated by callers.
Map<String, dynamic> cloneJsonMap(Map<String, dynamic> json) =>
    <String, dynamic>{
      for (final entry in json.entries) entry.key: _cloneJson(entry.value),
    };
