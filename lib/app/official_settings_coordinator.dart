import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../feed/feed_data.dart';
import '../l10n/ui_text.dart';
import '../messages/notifications/notification_platform.dart';
import '../messages/notifications/notification_settings_page.dart';
import '../messages/notifications/weibo_notification_settings.dart';
import '../profile/follow_groups.dart';
import '../profile/follow_groups_page.dart';
import '../profile/profile_api.dart';
import '../profile/weibo_official_filters.dart';
import '../settings/official_blocking.dart';
import '../settings/official_preferences_settings.dart';
import '../settings/official_profile_page.dart';
import '../settings/official_profile_settings.dart';
import '../settings/official_profile_web_page.dart';
import '../settings/official_settings_page.dart';
import 'board_catalog_cache.dart';
import 'feed_probe_state.dart';

mixin OfficialSettingsCoordinator on FeedProbeState, BoardCatalogCoordinator {
  void openNotificationSettings() {
    final runtime = widget.notifications;
    if (runtime == null) return;
    Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => NotificationSettingsPage(
            settings: runtime.settings,
            official: officialNotificationSettings,
            openSystemSettings: runtime.delivery is NotificationPlatform
                ? (runtime.delivery as NotificationPlatform).openSettings
                : null)));
  }

  late final officialNotificationSettings = WeiboNotificationSettings(
      owner: () => !changingSession &&
              accountSession.isLoggedIn &&
              accountSession.uid != null
          ? (
              accountSession.uid!,
              mobileSession.generation,
              desktopSession.generation
            )
          : null,
      getJson: getSessionJson);
  (String, int, int)? get _officialOwner => !changingSession &&
          accountSession.isLoggedIn &&
          accountSession.uid != null
      ? (
          accountSession.uid!,
          mobileSession.generation,
          desktopSession.generation
        )
      : null;
  bool get _hasDesktopCredential => desktopSession.loginFingerprint != null;

  late final officialFilters = WeiboOfficialFilters(
      owner: () => _officialOwner,
      hasDesktopCredential: () => _hasDesktopCredential,
      getJson: getSessionJson);
  late final followGroups = FollowGroups(
      owner: () => _officialOwner,
      hasDesktopCredential: () => _hasDesktopCredential,
      getJson: getSessionJson,
      guardedPostJson: (uri, fields, beforeSend) =>
          desktopTransport.postJson(uri, fields, beforeSend: beforeSend),
      guardedPostForm: (uri, fields, beforeSend) =>
          desktopTransport.postForm(uri, fields, beforeSend: beforeSend),
      invalidateDirectory: invalidateDirectory,
      onGroupsChanged: () {
        if (mounted) {
          unawaited(discoverBoards(force: true, directoryInvalidated: true));
        }
      });

  Future<void> openFollowGroups() async {
    if (followGroups.owner == null) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => FollowGroupsPage(
              groups: followGroups,
              readingStore: widget.reading,
              timelineRefreshPageLimit: timelinePageLimit.value,
              detailApi: detailApi,
            )));
    if (mounted) unawaited(discoverBoards(force: true));
  }

  late final officialPreferences = OfficialPreferencesSettings(
      owner: () => _officialOwner, getJson: getSessionJson);
  late final officialBlocking = OfficialBlockingSettings(
      onRulesChanged: () {
        ProfileMemoryCache.invalidate(_officialOwner?.$1);
        unawaited(officialFilters.refresh(supersede: true));
      },
      owner: () => _officialOwner,
      getJson: getSessionJson,
      guardedPostJson: (uri, fields, beforeSend) =>
          desktopTransport.postJson(uri, fields, beforeSend: beforeSend),
      guardedPostForm: (uri, fields, beforeSend) =>
          desktopTransport.postForm(uri, fields, beforeSend: beforeSend));
  late final officialProfile = OfficialProfileSettings(
      owner: () => _officialOwner,
      getJson: getSessionJson,
      guardedPostJson: (uri, fields, beforeSend) =>
          desktopTransport.postJson(uri, fields, beforeSend: beforeSend));
  void officialAccountChanged() {
    followGroups.accountChanged();
    if (!startupServicesPending && widget.filters != null) {
      unawaited(officialFilters.syncAccount());
    }
    officialPreferences.accountChanged();
    officialBlocking.accountChanged();
    officialProfile.accountChanged();
  }

  void openOfficialSettings() {
    Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) =>
            OfficialSettingsPage(preferences: officialPreferences)));
  }

  Future<void> openOfficialProfile() async {
    final owner = _officialOwner;
    if (owner == null) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => OfficialProfilePage(
        settings: officialProfile,
        onOpenOfficialEditor: _openOfficialProfileWeb,
      ),
    ));
    ProfileMemoryCache.invalidate(owner.$1, owner.$1);
    if (mounted && _officialOwner == owner)
      await accountSession.refreshProfile();
  }

  Future<void> _openOfficialProfileWeb() async {
    final owner = _officialOwner;
    if (owner == null) return;
    final identity = await getSessionJson(
        Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
    requireSuccess(identity);
    if (!mounted || _officialOwner != owner) return;
    if ('${identity['data']}' != owner.$1) {
      throw const FeedException(Copy.yourDesktopLoginBelongsToADifferent);
    }
    await desktopSession.restore();
    if (!mounted || _officialOwner != owner || desktopSession.restoreFailed)
      return;
    if (!desktopSession.isReadyForRequests) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => OfficialProfileWebPage(
            identity: Listenable.merge(
                [accountSession, mobileSession, desktopSession]),
            isCurrent: () => mounted && _officialOwner == owner,
            userAgent: desktopSession.snapshot.userAgent)));
    if (mounted && _officialOwner == owner) await officialProfile.refresh();
  }

  void officialNotificationChanged() {
    if (mounted) setState(() {});
  }
}
