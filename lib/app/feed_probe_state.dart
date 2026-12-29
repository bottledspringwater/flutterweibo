import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart' as secure;
import 'package:material_ui/material_ui.dart';

import '../detail/original_post_draft.dart';
import '../detail/post_detail_api.dart';
import '../diagnostics/diagnostic_log.dart';
import '../feed/account_library_api.dart';
import '../feed/desktop_feed_api.dart';
import '../feed/feed_data.dart';
import '../feed/weibo_api.dart';
import '../messages/message_cache.dart';
import '../messages/messages_api.dart';
import '../messages/webim_transport.dart';
import '../navigation/client_shell.dart';
import '../performance/background_work.dart';
import '../performance/fast_patterns.dart';
import '../profile/profile_api.dart';
import '../profile/profile_cache.dart';
import '../profile/subscription_store.dart';
import '../search/search_history_store.dart';
import '../session/account_session.dart';
import '../session/guest_cookie_bootstrap.dart';
import '../session/login_sessions.dart';
import '../session/saved_accounts_store.dart';
import '../session/session_credential_vault.dart';
import '../session/sso_session_renewer.dart';
import '../session/web_session.dart';
import '../session/weibo_site.dart';
import '../session/weibo_transport.dart';
import 'feed_probe_page.dart';

final _savedAccountPattern = RegExp(r'^([1-9]\d*):([a-f0-9]{64})$');

const draftStorage = secure.FlutterSecureStorage(
  aOptions: secure.AndroidOptions(
      resetOnError: false, storageNamespace: 'weibo_drafts'),
  iOptions: secure.IOSOptions(
      accountName: 'weibo_drafts',
      accessibility: secure.KeychainAccessibility.first_unlock_this_device),
);

/// Session services and identity shared by the coordinators for one feed page.
abstract class FeedProbeState extends State<FeedProbePage>
    with WidgetsBindingObserver {
  WebSession get mobileSession => widget.session;
  late final desktopSession =
      widget.desktopSession ?? WebSession(site: WeiboSite.desktop);
  late final loginSessions = LoginSessions([mobileSession, desktopSession]);
  late final ssoVault =
      widget.ssoVault ?? widget.ssoRenewer?.ssoVault ?? SsoCookieVault();
  SilentSsoRenewer? ownedSsoRenewer;
  late final ssoRenewer = widget.ssoRenewer ??
      (ownedSsoRenewer = SilentSsoRenewer(
          mobileSession: mobileSession,
          desktopSession: desktopSession,
          ssoVault: ssoVault,
          restoreSavedSso: _restoreSavedSsoForUid));
  late final savedAccounts = widget.savedAccounts ?? SavedAccountsStore();
  late final draftsBox = widget.draftsBox ?? DraftsBoxStore(draftStorage);
  late final draftSessionChanges =
      Listenable.merge([mobileSession, accountSession]);
  String? get draftOwner =>
      changingSession ? null : accountSession.verifiedUid ?? messageUid;
  ({
    String uid,
    int generation,
    String fingerprint,
    Future<bool> verified
  })? desktopAccountCheck;

  late final guestCookies = GuestCookieBootstrap(mobileSession);
  late final transport =
      WeiboTransport(mobileSession, diagnostics: DiagnosticLog.app);
  late final desktopTransport =
      WeiboTransport(desktopSession, diagnostics: DiagnosticLog.app);
  late final desktopApi = DesktopFeedApi(getJson: desktopTransport.getJson);
  final subscriptionStores = <String, SubscriptionStore>{};
  late final libraryApi = AccountLibraryApi(
      getJson: desktopTransport.getJson,
      postForm: desktopTransport.postForm,
      generation: () => desktopSession.generation);
  late final webIm =
      WebImTransport(session: desktopSession, owner: () => messageUid);
  late final detailApi = PostDetailApi(
      getJson: getSessionJson,
      canReadDesktopMedia: () =>
          accountSession.isLoggedIn &&
          desktopSession.loginFingerprint != null &&
          !desktopTransport.isRateLimited);
  late final weiboApi = WeiboApi(getJson: getSessionJson);
  ({int generation, String? serverUid, bool needsSession})? lastAccountConfig;
  final Set<String> _otherSavedFingerprints = {};
  void otherSavedFingerprintsClear() => _otherSavedFingerprints.clear();

  Future<void> _restoreSavedSsoForUid(String uid) async {
    try {
      final accounts = await savedAccounts.load();
      final match = accounts.where((a) => a.uid == uid).firstOrNull;
      if (match == null) return;
      final restored = usableSsoCookies([
        ...match.ssoCookies,
        ...match.desktopCookies,
        ...match.mobileCookies.where((c) => c.name != 'SUB'),
      ]);
      if (restored.isNotEmpty) {
        await ssoVault.restoreToNative(restored);
      }
    } catch (_) {
      // Saved-account fallback is optional; continue with existing vault state.
    }
  }

  late final accountSession = AccountSession(
      session: mobileSession,
      silentRenew: (expectedUid) => ssoRenewer.renewMobile(expectedUid),
      wasRenewTransient: () => ssoRenewer.lastMobileTransient,
      knownUid: () => offlineMessageUid != null &&
              (mobileSession.loginFingerprint == null ||
                  mobileSession.loginFingerprint == offlineMessageFingerprint ||
                  !_otherSavedFingerprints
                      .contains(mobileSession.loginFingerprint))
          ? offlineMessageUid
          : null,
      getJson: (uri) async {
        final generation = mobileSession.generation;
        try {
          final json = await transport.getJson(uri,
              restoreSession: false, bypassCache: true);
          if (mobileSession.generation == generation) {
            final ok = json['ok'];
            final data = asMap(json['data']);
            final login = data['login'];
            final serverUid = (ok == 1 || ok == true) &&
                    (login == true || login == 1 || login == '1')
                ? '${data['uid'] ?? ''}'
                : null;
            lastAccountConfig = (
              generation: generation,
              serverUid: isPositiveNumericId(serverUid) ? serverUid : null,
              needsSession: ok == -100 || ok == '-100',
            );
          }
          return json;
        } on FeedException catch (error) {
          if (mobileSession.generation == generation &&
              error.needsSession &&
              !error.rateLimited) {
            lastAccountConfig = (
              generation: generation,
              serverUid: null,
              needsSession: true,
            );
          }
          rethrow;
        }
      },
      diagnostics: DiagnosticLog.app,
      fetchProfile: _loadAccountProfile);

  Future<UserProfile> _loadAccountProfile(String uid) async {
    final reading = widget.reading;
    final cache = reading == null ? null : ProfileCache(reading, uid, uid);
    try {
      return await ProfileApi(getJson: getSessionJson).fetch(uid);
    } catch (_) {
      final cached = await cache?.loadProfile();
      if (cached != null) return cached;
      rethrow;
    }
  }

  late final messagesApi = MessagesApi(
      getJson: getSessionJson,
      getDesktopJson: desktopTransport.getJson,
      expectedUid: () => accountSession.uid,
      sessionGeneration: () =>
          (mobileSession.generation, desktopSession.generation),
      diagnostics: DiagnosticLog.app);
  // Each transport uses the session and request allowlist for its own host.
  Future<Map<String, dynamic>> getSessionJson(Uri uri) =>
      uri.host == 'weibo.com'
          ? desktopTransport.getJson(uri)
          : transport.getJson(uri);

  String? displayedUid;
  late final messageCache = MessageCache(reading: widget.reading);
  static const _messageIdentity = 'message_cache_owner';
  static const _vaultIdentity = 'identity.$_messageIdentity';
  String? offlineMessageUid, offlineMessageFingerprint;
  Future<void> messageIdentityWrites = Future.value();

  String? get messageUid => changingSession
      ? null
      : accountSession.isLoggedIn
          ? accountSession.uid
          : (accountSession.status == AccountStatus.unavailable ||
                      accountSession.status == AccountStatus.expired ||
                      accountSession.status == AccountStatus.restoring) &&
                  offlineMessageFingerprint != null &&
                  offlineMessageFingerprint == mobileSession.loginFingerprint
              ? offlineMessageUid
              : null;

  Future<void> saveMessageOwner(String? uid, {bool ignoreFailure = true}) {
    final fingerprint = uid == null ? null : mobileSession.loginFingerprint;
    offlineMessageUid = uid;
    offlineMessageFingerprint = fingerprint;
    final operation = messageIdentityWrites.then((_) async {
      final vault = SessionCredentialVault.instance;
      if (uid == null || fingerprint == null) {
        await vault.delete(_vaultIdentity,
            legacy: draftStorage, legacyKey: _messageIdentity);
      } else {
        await vault.write(_vaultIdentity, '$uid:$fingerprint',
            legacy: draftStorage, legacyKey: _messageIdentity);
      }
    });
    messageIdentityWrites = operation.catchError((Object _) {});
    return ignoreFailure ? messageIdentityWrites : operation;
  }

  (String, int, int)? verifiedTimelineSession;

  int defaultHomeFeed = 1;
  bool landingReady = false;
  int homeNavigationRequest = 0;
  int shellNavigationId = 0;
  ShellNavigationRequest? shellNavigationRequest;
  final notificationSyncRevisions = <MessageKind, int>{};
  int homeFeedSessionRevision = 0;
  int? activeFeed;
  bool coldStartFeedPending = true;
  int? skippedColdStartFeed;
  int restoreAttempt = 0;
  bool changingSession = false;

  int sessionGeneration = 0;
  int observedDesktopGeneration = 0;
  String? sessionFingerprint;
  String? desktopCredentialsFingerprint;
  bool restoring = true;
  Future<void>? restoreFuture;
  bool startupServicesPending = true;
  final startupTimers = <Timer>[];
  final resumeWork = ForegroundResumeWork();
  bool foregroundRecheck = false;
  bool welcomeOpen = false;
  bool welcomeChecked = false;
  bool pendingWelcomeOnStartup = false;
  bool pendingWelcomeCheck = false;
  bool deferredLandingServices = false;

  Future<void> readMessageOwner(int attempt) async {
    try {
      await messageIdentityWrites;
      final saved = await SessionCredentialVault.instance.read(_vaultIdentity,
          legacy: draftStorage, legacyKey: _messageIdentity);
      final owner = _savedAccountPattern.firstMatch(saved ?? '');
      var resolvedUid = owner?.group(1);
      var resolvedFingerprint = owner?.group(2);
      final otherFingerprints = <String>{};
      final currentFingerprint = mobileSession.loginFingerprint;
      if (resolvedUid == null ||
          (currentFingerprint != null &&
              currentFingerprint != resolvedFingerprint)) {
        try {
          final accounts = await savedAccounts.load();
          for (final account in accounts) {
            if (resolvedUid == null &&
                currentFingerprint != null &&
                account.loginFingerprint == currentFingerprint) {
              resolvedUid = account.uid;
              resolvedFingerprint = account.loginFingerprint;
            } else if (resolvedUid != null && account.uid != resolvedUid) {
              otherFingerprints.add(account.loginFingerprint);
            }
          }
        } catch (_) {
          // Ignore saved-accounts storage failures during offline identity lookup.
        }
      }
      if (mounted &&
          attempt == restoreAttempt &&
          !changingSession &&
          offlineMessageUid == null &&
          resolvedUid != null &&
          resolvedFingerprint != null) {
        setState(() {
          _otherSavedFingerprints
            ..clear()
            ..addAll(otherFingerprints);
          offlineMessageUid = resolvedUid;
          offlineMessageFingerprint = resolvedFingerprint;
        });
      } else if (mounted &&
          attempt == restoreAttempt &&
          !changingSession &&
          otherFingerprints.isNotEmpty) {
        _otherSavedFingerprints
          ..clear()
          ..addAll(otherFingerprints);
      }
    } catch (_) {
      // Offline access requires an owner previously verified on this device.
    }
  }

  final searchHistory = SearchHistoryStore();
}
