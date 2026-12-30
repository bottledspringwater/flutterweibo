import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import '../performance/background_work.dart';
import 'transport/transport_policy.dart' show hardRateStatuses;

/// Counters only. Never retain addresses, account identifiers or message data.
class RequestStats {
  static final app = RequestStats();
  int admitted = 0,
      queued = 0,
      denied = 0,
      merged = 0,
      hits = 0,
      limits = 0,
      cancelled = 0;
  final _sources = <String, int>{};
  void admit(String? source) {
    admitted++;
    final key = switch (source) {
      'desktop' || 'mobile' || 'webim' => source!,
      _ => 'other',
    };
    _sources.update(key, (v) => v + 1, ifAbsent: () => 1);
  }

  String summary() => 'requests.process admitted=$admitted queued=$queued '
      'merged=$merged cacheHits=$hits denied=$denied cancelled=$cancelled limits=$limits '
      'mobile=${_sources['mobile'] ?? 0} desktop=${_sources['desktop'] ?? 0} webim=${_sources['webim'] ?? 0}';
}

Duration? retryDelay(String? value) {
  if (value == null) return null;
  final raw = value.trim();
  const maximum = Duration(hours: 2);
  final seconds = int.tryParse(raw);
  if (seconds != null) {
    if (seconds <= 0) return null;
    return seconds > maximum.inSeconds ? maximum : Duration(seconds: seconds);
  }
  try {
    final delay = HttpDate.parse(raw).difference(clock.now());
    if (delay.isNegative) return null;
    return delay > maximum ? maximum : delay;
  } catch (_) {
    return null;
  }
}

Duration? serverDelay(HttpClientResponse response) {
  try {
    return retryDelay(response.headers.value(HttpHeaders.retryAfterHeader));
  } catch (_) {
    return null;
  }
}

/// Separate the account's budget from site-specific cookies and cached bodies.
class RequestScope {
  RequestScope(this.fingerprint,
      {this.directory, this.scopePrefix = 'account'});
  final String scopePrefix;
  String _sessionOwner(String key) =>
      scopePrefix == 'account' ? 'session-$key' : '$scopePrefix-session-$key';
  String _accountOwner(String uid) =>
      scopePrefix == 'account' ? 'account-$uid' : '$scopePrefix-account-$uid';
  final String? Function() fingerprint;
  final Future<Directory> Function()? directory;
  final _sessions = <String?, RequestScheduler>{};
  final _users = <String, RequestScheduler>{};
  RequestScheduler get current {
    final key = fingerprint();
    return _sessions.putIfAbsent(
        key,
        () => RequestScheduler(
            directory: directory,
            owner: key == null ? null : _sessionOwner(key)));
  }

  // An expected account may have lost its cookies. Check its own deadline
  // without treating any new cookies as verified or sharing an anonymous gate.
  RequestScheduler forRenewal(String uid) => _users.putIfAbsent(uid,
      () => RequestScheduler(directory: directory, owner: _accountOwner(uid)));

  void verified(String uid) {
    final key = fingerprint();
    if (key == null || uid.isEmpty) return;
    final gate = current;
    final previous = _users[uid];
    if (previous != null && previous != gate) gate.inherit(previous);
    _users[uid] = gate;
    gate.addOwner(_accountOwner(uid));
  }

  static RequestScope persistent(String? Function() fingerprint,
          {String scopePrefix = 'account'}) =>
      RequestScope(fingerprint,
          scopePrefix: scopePrefix, directory: getApplicationSupportDirectory);
}

/// Retain a queued read as long as any coalesced caller still wants it.
/// Scope is deliberately restricted to GETs, never a submitted mutation.
class ReadDemand {
  static final _key = Object();
  final _callers = <bool Function()?>[];
  static T whileCurrent<T>(bool Function()? current, T Function() body) =>
      current == null ? body() : runZoned(body, zoneValues: {_key: current});
  void join() => _callers.add(Zone.current[_key] as bool Function()?);
  void check() {
    if (!_callers.any((active) => active?.call() != false)) {
      RequestStats.app.cancelled++;
      throw const FeedException(Copy.yourAccountHasChanged,
          kind: FeedErrorKind.accountChanged);
    }
  }
}

enum RequestPriority {
  write,
  visible,
  paging,
  supplemental,
  unread,
  maintenance
}

RequestPriority readPriority(Uri uri, {bool background = false}) {
  if (uri.path == '/api/remind/unread') return RequestPriority.unread;
  if (background) return RequestPriority.maintenance;
  if (const {
    '/ajax/profile/detail',
    '/ajax/profile/info',
    '/ajax/statuses/longtext',
    '/statuses/extend',
    '/api/config/list',
    '/ajax/feed/allGroups'
  }.contains(uri.path)) return RequestPriority.supplemental;
  final params = uri.queryParameters;
  if ((int.tryParse(params['page'] ?? '') ?? 1) > 1 ||
      const ['max_id', 'since_id', 'next_cursor'].any((key) =>
          params[key] != null && params[key] != '0' && params[key] != ''))
    return RequestPriority.paging;
  return RequestPriority.visible;
}

class RequestScheduler {
  RequestScheduler({this.directory, String? owner}) {
    if (owner != null) addOwner(owner);
  }
  final Future<Directory> Function()? directory;
  final _owners = <String>{};
  final _queues = [
    for (final _ in RequestPriority.values) Queue<Completer<void>>()
  ];
  int _active = 0, _strikes = 0, _revision = 0;
  DateTime? _until, _serverUntil, _last;
  int get pauseRevision => _revision;

  bool _extendServer(DateTime? until) {
    if (until == null ||
        !until.isAfter(clock.now()) ||
        (_serverUntil != null && !until.isAfter(_serverUntil!))) return false;
    _serverUntil = until;
    return true;
  }

  bool get isRateLimited => _until?.isAfter(clock.now()) == true;
  DateTime? get rateLimitedUntil => isRateLimited ? _until : null;
  Future<void> _persisted = Future.value();
  Future<void> get persisted => _persisted;
  void addOwner(String key) {
    if (directory == null) return;
    if (_owners.add(sha256.convert(utf8.encode(key)).toString()) &&
        isRateLimited) _save();
  }

  void inherit(RequestScheduler other) {
    var changed = _extendServer(other._serverUntil);
    if (other.isRateLimited &&
        (_until == null || other._until!.isAfter(_until!))) {
      _until = other._until;
      _strikes = other._strikes;
      changed = true;
    }
    if (changed) {
      _save();
    }
  }

  // Independent files per deadline prevent a racing background worker from
  // shortening a newer pause. Only a timestamp is stored, never a cookie or UID.
  Directory? _root;
  Future<Directory> _folder(String hash) async {
    final root = _root ??= await directory!();
    return Directory('${root.path}/request-pauses/$hash');
  }

  void _save() {
    final names = [
      if (_until != _serverUntil) '${_until!.millisecondsSinceEpoch}',
      if (_hasServerPause) 's_${_serverUntil!.millisecondsSinceEpoch}',
    ];
    final owners = _owners.toList();
    _persisted = _persisted.then((_) async {
      for (final hash in owners) {
        try {
          final dir = await _folder(hash);
          await dir.create(recursive: true);
          for (final name in names) {
            await File('${dir.path}/$name').create();
          }
        } on Object {
          // Memory protection remains effective if storage fails.
        }
      }
    });
  }

  Future<void> _restore() async {
    for (final hash in _owners.toList()) {
      try {
        final dir = await _folder(hash);
        if (!await dir.exists()) continue;
        await for (final file in dir.list(followLinks: false)) {
          final name = file.uri.pathSegments.last;
          final server = name.startsWith('s_');
          final ms = int.tryParse(server ? name.substring(2) : name);
          if (ms == null || file is! File) continue;
          final until = DateTime.fromMillisecondsSinceEpoch(ms);
          if (!until.isAfter(clock.now())) {
            await file.delete();
          } else {
            if (server) _extendServer(until);
            if (_until == null || until.isAfter(_until!)) _until = until;
          }
        }
      } on Object {
        // Best effort when the device is locked.
      }
    }
  }

  /// Record each HTTP directive once, even when the body also signals a limit.
  /// A successful response still belongs to the caller, including on writes.
  bool observeHttpLimit(HttpClientResponse response) =>
      _observeLimit(response.statusCode, serverDelay(response));

  bool observeWebViewLimit(int? status, Map<String, String>? headers) {
    final retry = headers?.entries
        .where((e) => e.key.toLowerCase() == HttpHeaders.retryAfterHeader)
        .firstOrNull
        ?.value;
    return _observeLimit(status, retryDelay(retry));
  }

  bool observeLoginResult(Object? value) {
    if (value is! Map || value['rateLimited'] != true) return false;
    final seconds = value['retryAfterSeconds'];
    noteRateLimit(
        seconds is num && seconds.isFinite && seconds > 0
            ? retryDelay('${seconds.ceil()}')
            : null,
        true);
    return true;
  }

  bool _observeLimit(int? status, Duration? delay) {
    if (delay == null && !hardRateStatuses.contains(status)) {
      return false;
    }
    noteRateLimit(delay, true);
    return true;
  }

  void noteRateLimit([Duration? retryAfter, bool serverConfirmed = false]) {
    RequestStats.app.limits++;
    _revision++;
    final delay = Duration(minutes: 1 << _strikes.clamp(0, 5));
    _strikes++;
    final next = clock
        .now()
        .add(retryAfter != null && retryAfter > delay ? retryAfter : delay);
    final serverChanged =
        (serverConfirmed || retryAfter != null) && _extendServer(next);
    final extended = _until == null || next.isAfter(_until!);
    if (extended) _until = next;
    if (extended || serverChanged) _save();
    for (final queue in _queues) {
      while (queue.isNotEmpty) {
        queue.removeFirst().completeError(_denied());
      }
    }
  }

  // A 403 can be identified as a challenge only after decoding its body.
  // Promote that response without charging another backoff strike.
  void confirmServerPause(DateTime deadline) {
    if (!_extendServer(deadline)) return;
    _revision++;
    if (_until == null || deadline.isAfter(_until!)) _until = deadline;
    _save();
  }

  Duration? get remainingServerPause {
    final remaining = _serverUntil?.difference(clock.now());
    return remaining != null && remaining > Duration.zero ? remaining : null;
  }

  bool get _hasServerPause => remainingServerPause != null;

  /// Silent web sign-in runs outside the HTTP queue. Check the same persisted
  /// deadlines before opening a WebView, including after a cold start.
  Future<bool> hasServerPause() async {
    if (!_hasServerPause && _owners.isNotEmpty) {
      await (_persisted = _persisted.then((_) => _restore()));
    }
    return _hasServerPause;
  }

  /// A successful login can resolve an ambiguous authentication failure.
  /// Only natural expiry can remove a server deadline.
  Future<void> clearAuthRateLimit({int? upToRevision}) {
    final revision = upToRevision ?? _revision;
    if (_revision != revision) return _persisted;
    final owners = _owners.toList();
    _persisted = _persisted.then((_) async {
      if (_revision != revision) return;
      await _restore();
      if (_revision != revision) return;
      if (_hasServerPause) {
        _until = _serverUntil;
      } else {
        _until = _serverUntil = null;
        _strikes = 0;
      }
      for (final hash in owners) {
        try {
          final dir = await _folder(hash);
          if (!await dir.exists()) continue;
          await for (final entry in dir.list(followLinks: false)) {
            if (_revision != revision) return;
            final name = entry.uri.pathSegments.last;
            if (entry is File && int.tryParse(name) != null) {
              await entry.delete();
            }
          }
        } on Object {
          // Storage may be unavailable or another reader may have removed the pause.
        }
      }
    });
    return _persisted;
  }

  void noteSuccess() {
    if (!isRateLimited) _strikes = 0;
  }

  FeedException _denied() {
    RequestStats.app.denied++;
    return FeedException(Copy.weiboRateLimitedTryAgainLater,
        localPauseUntilMs: rateLimitedUntil?.millisecondsSinceEpoch,
        rateLimited: true,
        kind: FeedErrorKind.rateLimited);
  }

  void check() {
    if (isRateLimited) throw _denied();
  }

  void release() {
    for (final queue in _queues) {
      if (queue.isNotEmpty) {
        queue.removeFirst().complete();
        return;
      }
    }
    _active--;
  }

  Future<void> acquire(
      {required void Function() checkCurrent,
      bool background = false,
      String? endpoint,
      String? source,
      RequestPriority? priority}) async {
    final revision = _revision;
    void guard() {
      checkCurrent();
      if (revision != _revision || isRateLimited) throw _denied();
    }

    guard();
    if (_active >= 2) {
      final waiter = Completer<void>();
      RequestStats.app.queued++;
      _queues[(priority ??
                  (background
                      ? RequestPriority.unread
                      : RequestPriority.visible))
              .index]
          .add(waiter);
      await waiter.future;
    } else {
      _active++;
    }
    try {
      guard();
      if (_owners.isNotEmpty) {
        await (_persisted = _persisted.then((_) => _restore()));
      }
      guard();
      if (useBackgroundWork) {
        final now = clock.now();
        final spacing = Duration(
            milliseconds: background
                ? 150
                : source == 'webim'
                    ? 120
                    : 50);
        final next = _last?.add(spacing);
        _last = next != null && next.isAfter(now) ? next : now;
        final delay = _last!.difference(now);
        if (delay > Duration.zero) await Future<void>.delayed(delay);
        guard();
      }
      RequestStats.app.admit(source);
    } catch (_) {
      release();
      rethrow;
    }
  }
}
