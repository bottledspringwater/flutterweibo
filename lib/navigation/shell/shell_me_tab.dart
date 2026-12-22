import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../identity/user_identity.dart';
import '../../identity/user_name.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../reading/cached_image.dart';
import '../../ui/app_ui.dart';
import '../client_shell.dart' show ClientShell;
import 'client_shell_controller.dart';
import 'client_shell_preferences.dart';
import 'shell_settings_page.dart';
import 'shell_support_widgets.dart';

enum _AccountAction { login, logout }

extension ShellMeTab on ClientShellController {
  bool get embeddedAccount =>
      widget.authenticated && widget.accountPageBuilder != null;

  Widget meTab() => TickerMode(
        enabled: currentDestination == ShellPage.account,
        child: AppRefreshSlot(
          controller: accountRefreshController,
          child: embeddedAccount
              ? Builder(
                  builder: (context) => widget.accountPageBuilder!(
                    context,
                    accountScroll,
                    () => unawaited(openSettings()),
                  ),
                )
              : Builder(builder: _accountPage),
        ),
      );
  String? get accountDisplayName {
    final name = widget.accountProfile?.name.trim();
    if (name != null && name.isNotEmpty) return name;
    final fallback = widget.accountName?.trim();
    return fallback == null || fallback.isEmpty ? null : fallback;
  }

  Future<void> showAccount() async {
    final action = await showAppActionSheet<_AccountAction>(
      context,
      title: accountDisplayName ?? ui(context, Copy.accountAndLogin),
      subtitle: ui(context, widget.accountStatus),
      actions: [
        AppSheetAction(
          value: _AccountAction.login,
          label: shellStrings(context).signInAgain,
          icon: Icons.login,
        ),
        AppSheetAction(
          value: _AccountAction.logout,
          label: ui(context, Copy.logOut),
          icon: Icons.logout,
          destructive: true,
          hapticOnSelect: false,
        ),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case _AccountAction.login:
        widget.onLogin();
      case _AccountAction.logout:
        await confirmLogout(context);
      case null:
        break;
    }
  }

  Future<void> confirmLogout(BuildContext context) async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: ui(context, Copy.logOutOfWeibo),
      message: widget.onSwitchAccount == null
          ? ui(context, Copy.thisRemovesSavedLoginsForBothWeibo)
          : shellStrings(context).logoutSavedAccountMessage,
      cancelLabel: ui(context, Copy.cancel),
      confirmLabel: ui(context, Copy.logOut),
      destructive: true,
    );
    if (mounted && context.mounted && confirmed) await widget.onClearSession();
  }

  Widget _accountIdentity(BuildContext context) {
    final name = widget.authenticated ? accountDisplayName : null;
    final profile = widget.authenticated ? widget.accountProfile : null;
    final url = profile?.avatar?.trim();
    final uri = url == null ? null : Uri.tryParse(url);
    final hasAvatar = uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty;
    final strings = shellStrings(context);
    final authenticated = widget.authenticated;
    final identity = AppPressable(
      onPressed: authenticated ? widget.onProfile : null,
      child: Row(children: [
        CachedAvatar(
          radius: 25,
          url: hasAvatar ? url : null,
          child:
              name == null ? null : Text(name.characters.first.toUpperCase()),
        ),
        const SizedBox(width: 12),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (name == null)
            UiText(authenticated ? Copy.myPosts : Copy.weiboAccount)
          else
            UserName(
                name: name,
                identity: profile?.identity ?? const UserIdentity()),
          if (authenticated || !widget.accountRestoring)
            UiText(widget.accountStatus,
                style: Theme.of(context).textTheme.bodySmall),
        ])),
      ]),
    );
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(children: [
        Expanded(child: identity),
        if (authenticated && widget.onEditProfile != null) ...[
          const SizedBox(width: 8),
          TextButton(
            onPressed: widget.onEditProfile,
            style: TextButton.styleFrom(
                foregroundColor: colors.onSurface,
                backgroundColor: colors.surfaceContainerHigh),
            child: Text(strings.settingsEditProfileShort),
          ),
        ],
      ]),
    );
  }

  Widget switchAccountRow(AppLocalizations strings, {String? value}) => AppRow(
        value: value,
        icon: Icons.switch_account_outlined,
        title: strings.switchAccount,
        haptic: false,
        onTap: widget.onSwitchAccount,
      );

  Widget _peopleRow(BuildContext context, AppLocalizations strings) {
    final profile = widget.accountProfile;
    final unread = widget.unread.followers ?? 0;
    final following = profile?.following;
    final followers = profile?.followers;
    return AppRow(
      icon: Icons.people_outline,
      title: strings.followingAndFollowers,
      subtitle: following == null && followers == null
          ? null
          : [
              if (following != null)
                strings.following0(uiCount(context, following)),
              if (followers != null)
                strings.followers0(uiCount(context, followers)),
            ].join(' · '),
      trailing: unread > 0
          ? Semantics(
              label: strings.newFollowers,
              child: Badge(label: Text(unread > 99 ? '99+' : '$unread')),
            )
          : null,
      onTap: widget.onPeople,
    );
  }

  /// Guest (or fallback) 「我的」: identity, account switching and login.
  /// Signed-in users get the unified profile from [ClientShell.accountPageBuilder].
  Widget _accountPage(BuildContext context) {
    final strings = shellStrings(context);
    final authenticated = widget.authenticated;
    return ListView(
      controller: accountScroll,
      padding: appPagePadding(context, top: 12, bottom: 24),
      children: [
        AppSection(children: [
          _accountIdentity(context),
          if (widget.onSwitchAccount != null) switchAccountRow(strings),
          if (!authenticated)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
              child: SizedBox(
                width: double.infinity,
                child: switch ((
                  widget.accountRestoring,
                  widget.accountUnavailable && widget.onRetryVerify != null
                )) {
                  (true, _) => Row(children: [
                      const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 10),
                      Expanded(child: UiText(widget.accountStatus)),
                    ]),
                  (false, true) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton(
                            onPressed: widget.onRetryVerify,
                            child: Text(strings.retryVerifyLogin)),
                        TextButton(
                            onPressed: widget.onLogin,
                            child: Text(strings.signInOnWeb)),
                      ],
                    ),
                  _ => FilledButton(
                      onPressed: widget.onLogin,
                      child: const UiText(Copy.logInToWeibo)),
                },
              ),
            ),
        ]),
        if (authenticated &&
            (widget.onPeople != null || widget.onFollowGroups != null)) ...[
          const SizedBox(height: 18),
          AppSection(children: [
            if (widget.onPeople != null) _peopleRow(context, strings),
            if (widget.onFollowGroups != null)
              AppRow(
                  icon: Icons.group_work_outlined,
                  title: strings.followGroupsTitle,
                  onTap: widget.onFollowGroups),
          ]),
        ],
        if (authenticated &&
            (widget.onAccountLibrary != null ||
                widget.onOfflineLibrary != null)) ...[
          const SizedBox(height: 18),
          AppSection(children: [
            if (widget.onAccountLibrary != null)
              AppRow(
                  icon: Icons.bookmark_outline,
                  title: ui(context, Copy.bookmarksAndLikes),
                  onTap: widget.onAccountLibrary),
            if (widget.onOfflineLibrary != null)
              AppRow(
                  icon: Icons.offline_pin_outlined,
                  title: strings.offlineAndHistory,
                  onTap: widget.onOfflineLibrary),
          ]),
        ],
      ],
    );
  }
}
