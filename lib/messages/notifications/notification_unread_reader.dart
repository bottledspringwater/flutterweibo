import 'dart:convert';
import 'dart:io' as io;
import 'package:clock/clock.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../session/cookie_backup.dart';
import '../../session/web_session.dart';
import '../../session/request_scheduler.dart';
import '../../session/weibo_site.dart';
import '../../session/weibo_transport.dart';
import '../chat/chat_conversation_prefs.dart';
import '../chat_api.dart';
import '../unread_counts.dart';
import 'notification_types.dart';

/// This store has no native WebView methods and never mutates the secure backup.
class _FrozenCookies extends SessionCookieStore {
  _FrozenCookies(this.cookies, this.agent);
  final List<Cookie> cookies;
  final String agent;
  @override
  Future<List<Cookie>> read(InAppWebViewController? controller) async =>
      cookies;
  @override
  Future<String> userAgent() async => agent;
  @override
  Future<void> write(io.Cookie cookie) async {}
  @override
  Future<bool> clear() async => false;
}

class NotificationUnreadReader {
  static const groupFallbackInterval = Duration(minutes: 15);
  static const foregroundGroupFallbackInterval = Duration(minutes: 5);

  NotificationUnreadReader({CookieBackup? backup, this.request})
      : backup = backup ?? SecureCookieBackup(WeiboSite.mobile);
  final CookieBackup backup;
  final Future<Map<String, dynamic>> Function(Uri, SessionSnapshot)? request;
  WeiboTransport? _transport;
  bool _closed = false;

  /// The saved cookies now belong to another account (or the reader was
  /// closed mid-read). This is not a server-side session expiry: the
  /// background runner reports it as `sessionChanged` and leaves the newly
  /// active account's periodic job alone
  /// (see `NotificationBackgroundRunner.isAccountChange`).
  static const accountChanged =
      FeedException(Copy.yourAccountHasChanged, needsSession: true);
  static String? _fingerprint(List<Cookie> cookies) {
    final value = cookies.where((c) => c.name == 'SUB').firstOrNull?.value;
    return value == null
        ? null
        : sha256.convert(utf8.encode('$value')).toString();
  }

  Future<UnreadCounts> read(
    NotificationIdentity identity, {
    Set<NotificationKind>? enabledKinds,
    NotificationInboxBaseline? baseline,
    DateTime? now,
    Duration groupPollInterval = groupFallbackInterval,
    bool forceInbox = false,
  }) =>
      _withSession(identity, (fetchJson) async {
        final result = await UnreadCounts.fetch(fetchJson, identity.uid);
        final muted = await mutedKeys(identity.uid);
        if (_closed) throw accountChanged;
        try {
          return await supplementInbox(result, enabledKinds, fetchJson,
              baseline: baseline,
              now: now,
              groupPollInterval: groupPollInterval,
              forceInbox: forceInbox,
              mutedConversationKeys: muted);
        } catch (error) {
          if (stopsFetch(error)) rethrow;
          return withoutMutedKinds(result, muted);
        }
      });

  static Future<Set<String>> mutedKeys(String uid) async {
    try {
      return await ChatConversationPrefs.readMutedKeysForUid(uid);
    } catch (_) {
      return const {};
    }
  }

  Future<T> _withSession<T>(
      NotificationIdentity identity,
      Future<T> Function(Future<Map<String, dynamic>> Function(Uri))
          action) async {
    if (_closed) throw StateError('Notification reader closed');
    final cookies = await backup.read();
    final session = WebSession(
        requestScope: RequestScope.persistent(() => identity.fingerprint,
            scopePrefix: 'mobile')
          ..verified(identity.uid),
        store: _FrozenCookies(cookies, identity.userAgent));
    try {
      await session.restore();
      if (_closed || session.loginFingerprint != identity.fingerprint)
        throw accountChanged;
      final snapshot = session.snapshot;
      _transport = WeiboTransport(session);
      Future<Map<String, dynamic>> fetchJson(Uri uri) =>
          request?.call(uri, snapshot) ??
          _transport!.getJson(uri, restoreSession: false, background: true);
      final result = await action(fetchJson);
      final saved = await backup.read();
      if (_closed || _fingerprint(saved) != identity.fingerprint)
        throw accountChanged;
      return result;
    } finally {
      _transport?.close();
      _transport = null;
      session.dispose();
    }
  }

  Future<({String title, String body})?> readSnippet(
      NotificationIdentity identity, NotificationKind kind) async {
    if (_closed) return null;
    try {
      return await _withSession(
          identity, (getJson) => fetchInteractionSnippet(getJson, kind));
    } catch (_) {
      return null;
    }
  }

  static Future<({String title, String body})?> fetchInteractionSnippet(
      Future<Map<String, dynamic>> Function(Uri) getJson,
      NotificationKind kind) async {
    final path = switch (kind) {
      NotificationKind.comments => '/message/cmt',
      NotificationKind.mentions => '/message/mentionsAt',
      _ => null,
    };
    if (path == null) return null;
    try {
      final json = await getJson(Uri.https('m.weibo.cn', path, {'page': '1'}))
          .timeout(const Duration(seconds: 3));
      if (json['ok'] != 1 && json['ok'] != true) return null;
      final data = json['data'];
      final rows = data is List ? data : asMap(data)['data'];
      if (rows is! List || rows.isEmpty) return null;
      final row = asMap(rows.first);
      String compact(dynamic value, int limit) => value is String
          ? String.fromCharCodes(plainText(value).trim().runes.take(limit))
          : '';
      final title = compact(asMap(row['user'])['screen_name'], 40);
      final body = compact(row['text'], 120);
      return title.isEmpty || body.isEmpty ? null : (title: title, body: body);
    } catch (_) {
      return null;
    }
  }

  static UnreadCounts withoutMutedKinds(
      UnreadCounts counts, Set<String> muted) {
    if ((counts.direct ?? 0) > 0 && muted.any((key) => key.startsWith('dm:')))
      counts = counts.withDirect(null);
    if ((counts.groups ?? 0) > 0 &&
        muted.any((key) => key.startsWith('group:')))
      counts = counts.withGroups(null);
    return counts.withChatPreviews(const [], inboxFetched: false);
  }

  static Future<UnreadCounts> supplementInbox(
      UnreadCounts counts,
      Set<NotificationKind>? enabledKinds,
      Future<Map<String, dynamic>> Function(Uri) fetchJson,
      {bool onlyMissingDirect = false,
      NotificationInboxBaseline? baseline,
      bool forceInbox = false,
      DateTime? now,
      Duration groupPollInterval = groupFallbackInterval,
      Set<String> mutedConversationKeys = const {}}) async {
    final rawDirect = counts.direct;
    final rawGroups = counts.groups;
    final wantGroups = enabledKinds?.contains(NotificationKind.groups) == true;
    final wantDirect = enabledKinds?.contains(NotificationKind.direct) == true;
    if (!wantGroups && !wantDirect) return counts;
    final currentSig =
        NotificationInboxBaseline.signatureForMutedKeys(mutedConversationKeys);
    if (!forceInbox && baseline != null && baseline.lastInboxReadAtMs > 0) {
      final ageMs = (now ?? baseline.clock?.call() ?? clock.now())
              .millisecondsSinceEpoch -
          baseline.lastInboxReadAtMs;
      final expired = ageMs >= groupPollInterval.inMilliseconds;
      final mutedChanged = baseline.mutedSignature != null &&
          baseline.mutedSignature != currentSig;
      final hasMutedDm = mutedConversationKeys.any((k) => k.startsWith('dm:'));
      final hasMutedGroup =
          mutedConversationKeys.any((k) => k.startsWith('group:'));
      // Missing counters can trigger several inbox reads on resume. Reuse
      // only a recent successful read for the same mute settings.
      final reuseMissingDirect = rawDirect == null &&
          baseline.lastRawDirect == null &&
          baseline.directCounter != null &&
          baseline.mutedSignature == currentSig &&
          ageMs >= 0 &&
          ageMs < const Duration(minutes: 1).inMilliseconds &&
          !expired;
      final needsDirect = wantDirect &&
          (mutedChanged ||
              (rawDirect == null
                  ? !reuseMissingDirect
                  : rawDirect > 0 &&
                      (rawDirect != baseline.lastRawDirect ||
                          (hasMutedDm && expired))));
      final needsGroups = wantGroups &&
          (mutedChanged ||
              (rawGroups != null
                  ? rawGroups > 0 &&
                      (rawGroups != baseline.lastRawGroups ||
                          (hasMutedGroup && expired))
                  : expired));
      if (!needsDirect && !needsGroups) {
        // The saved counters already exclude muted conversations.
        if (wantDirect &&
            (reuseMissingDirect ||
                (rawDirect != null &&
                    rawDirect > 0 &&
                    rawDirect == baseline.lastRawDirect)) &&
            baseline.directCounter != null) {
          counts = counts.withDirect(baseline.directCounter);
        }
        if (wantGroups &&
            rawGroups != null &&
            rawGroups > 0 &&
            rawGroups == baseline.lastRawGroups &&
            baseline.groupsCounter != null) {
          counts = counts.withGroups(baseline.groupsCounter);
        }
        return counts.withInboxMetadata(
            inboxFetched: false,
            mutedSignature: (currentSig,),
            rawDirect: (rawDirect,),
            rawGroups: (rawGroups,));
      }
    } else if (!forceInbox &&
        baseline == null &&
        onlyMissingDirect &&
        mutedConversationKeys.isEmpty &&
        !(wantGroups && rawGroups == null) &&
        !(wantDirect && rawDirect == null)) {
      return counts;
    }
    final json = await fetchJson(
        Uri.https('m.weibo.cn', '/message/msglist', {'page': '1'}));
    final totals = ChatApi.parseInboxUnreadTotals(json,
        mutedConversationKeys: mutedConversationKeys);
    if (totals == null) return withoutMutedKinds(counts, mutedConversationKeys);
    final summaries = ChatApi.parseInboxUnreadSummaries(json,
        mutedConversationKeys: mutedConversationKeys);
    if (mutedConversationKeys.isNotEmpty) {
      final all = ChatApi.parseInboxUnreadTotals(json)!;
      int adjusted(int count, int raw, int filtered) =>
          (count - (raw - filtered)).clamp(filtered, 0x7fffffff);
      if (wantDirect && (counts.direct != null || all.direct > totals.direct)) {
        counts = counts.withDirect(
            adjusted(counts.direct ?? 0, all.direct, totals.direct));
      }
      if (wantGroups && counts.groups != null) {
        counts = counts
            .withGroups(adjusted(counts.groups!, all.groups, totals.groups));
      }
    }
    return counts
        .supplementInboxTotals(totals,
            includeGroups: wantGroups, includeDirect: wantDirect)
        .withChatPreviews(summaries,
            inboxFetched: true,
            mutedSignature: (currentSig,),
            rawDirect: (rawDirect,),
            rawGroups: (rawGroups,));
  }

  void close() {
    _closed = true;
    _transport?.close();
  }
}
