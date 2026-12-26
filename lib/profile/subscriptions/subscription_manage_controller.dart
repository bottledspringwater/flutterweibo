import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/emoji/safe_emoji_text.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/profile/subscription_store.dart';
import 'package:flutterweibo/profile/subscriptions/subscription_accounts_helper.dart';
import 'package:flutterweibo/profile/subscriptions_api.dart';

class SubscriptionManageController {
  SubscriptionManageController({
    required this.api,
    required this.store,
    required this.isMounted,
    required this.isCurrent,
    required this.notify,
    required this.onSaveFailure,
  });

  final SubscriptionsApi api;
  final SubscriptionStore store;
  final bool Function() isMounted;
  final bool Function() isCurrent;
  final VoidCallback notify;
  final VoidCallback onSaveFailure;

  final search = EmojiSafeTextEditingController();
  final searchFocus = FocusNode();
  final following = <String, SubscriptionUser>{};
  final results = <String, SubscriptionUser>{};
  // An observation applies until the shared selection snapshot changes.
  final latestIdentities = <String, SubscriptionIdentityObservation>{};

  bool managing = false;
  bool accountsLoading = false;
  bool accountsAttempted = false;
  bool accountsMore = true;
  bool retryReset = true;
  String? followCursor;
  String? savingId;
  int accountPage = 1;
  int _request = 0;
  Object? accountError;
  Timer? _debounce;

  String get query => search.text.trim();
  bool get debounceActive => _debounce?.isActive == true;

  void pruneObservedIdentities(Map<String, UserIdentity> saved) {
    latestIdentities
        .removeWhere((id, observed) => !identical(observed.saved, saved[id]));
  }

  void open({required bool initializing}) {
    if (initializing || managing) return;
    managing = true;
    notify();
    if (!accountsAttempted) unawaited(loadAccounts(reset: true));
  }

  void close({required VoidCallback onClosed}) {
    _debounce?.cancel();
    _request++;
    search.clear();
    searchFocus.unfocus();
    managing = false;
    accountsLoading = false;
    accountError = null;
    following.clear();
    results.clear();
    followCursor = null;
    accountPage = 1;
    accountsMore = true;
    accountsAttempted = false;
    notify();
    onClosed();
  }

  void onQueryChanged({required ScrollController scroll}) {
    _debounce?.cancel();
    _request++;
    managing = true;
    results.clear();
    accountsMore = true;
    accountPage = 1;
    accountsLoading = false;
    accountError = null;
    followCursor = null;
    if (query.isEmpty) following.clear();
    notify();
    if (scroll.hasClients) scroll.jumpTo(0);
    _debounce = Timer(
      const Duration(milliseconds: 300),
      () => loadAccounts(reset: true),
    );
  }

  void onSubmitted() {
    _debounce?.cancel();
    searchFocus.unfocus();
    open(initializing: false);
    unawaited(loadAccounts(reset: true));
  }

  Future<void> loadAccounts({bool reset = false}) async {
    if (accountsLoading || (!reset && !accountsMore)) return;
    final activeQuery = query;
    final revision = ++_request;
    final page = reset ? 1 : accountPage;
    final cursor = reset ? null : followCursor;
    accountsLoading = true;
    accountError = null;
    retryReset = reset;
    notify();
    try {
      final result = await fetchSubscriptionAccountsPage(
        api: api,
        query: activeQuery,
        page: page,
        cursor: cursor,
      );
      if (!isCurrent() ||
          revision != _request ||
          activeQuery != query ||
          !managing) {
        return;
      }
      final saved = {for (final user in store.users) user.id: user.identity};
      final target = activeQuery.isEmpty ? following : results;
      final oldIds = target.keys.toSet();
      if (reset) target.clear();
      for (final user in result.users) {
        if (user.id == api.uid) continue;
        if (user.identity.known) {
          final cached = saved[user.id];
          latestIdentities[user.id] = (
            identity: user.identity.supplementFrom(
              observedSubscriptionIdentity(latestIdentities, user.id, cached),
            ),
            saved: cached,
          );
        }
        target[user.id] = user;
      }
      accountsMore = result.more &&
          (reset || target.keys.any((id) => !oldIds.contains(id)));
      followCursor = result.nextCursor;
      accountPage = page + 1;
      accountsAttempted = true;
      notify();
      final identities = {
        for (final user in result.users)
          if (user.id != api.uid && user.identity.known) user.id: user.identity,
      };
      try {
        await store.updateIdentities(
          identities,
          isCurrent: () => isCurrent() && revision == _request,
        );
      } catch (_) {
        if (isMounted() && revision == _request) onSaveFailure();
      }
    } catch (error) {
      if (isMounted() && revision == _request) {
        accountError = error is FeedException
            ? error.displayMessage
            : Copy.unableToLoadUsers;
        notify();
      }
    } finally {
      if (isMounted() && revision == _request) {
        accountsLoading = false;
        notify();
      }
    }
  }

  Future<void> toggleUser(SubscriptionUser user, bool enabled) async {
    if (!isCurrent() || savingId != null) return;
    savingId = user.id;
    notify();
    try {
      await store.setSubscribed(user, enabled);
    } catch (_) {
      if (isMounted()) onSaveFailure();
    } finally {
      if (isMounted()) {
        savingId = null;
        notify();
      }
    }
  }

  Future<void> includeSpecial(bool enabled) async {
    if (!isCurrent()) return;
    try {
      await store.setIncludeSpecial(enabled);
    } catch (_) {
      if (isMounted()) onSaveFailure();
    }
  }

  ({List<SubscriptionUser> users, Map<String, SubscriptionUser> savedById})
      resolveVisible() => resolveVisibleSubscriptionUsers(
            query: query,
            storeUsers: store.users,
            following: following,
            results: results,
            latestIdentities: latestIdentities,
          );

  void dispose() {
    _request++;
    _debounce?.cancel();
    search.dispose();
    searchFocus.dispose();
  }
}
