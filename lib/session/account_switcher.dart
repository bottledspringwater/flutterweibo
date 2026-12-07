import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../reading/cached_image.dart';
import '../ui/app_ui.dart';
import 'saved_accounts_store.dart';

/// A non-null result with no account starts the additional login flow.
typedef AccountSwitcherChoice = ({SavedAccount? account});

Future<AccountSwitcherChoice?> showAccountSwitcher(
  BuildContext context, {
  required List<SavedAccount> accounts,
  required String? activeUid,
}) {
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));
  return showAppBottomSheet<AccountSwitcherChoice>(
    context,
    title: strings.switchAccount,
    builder: (context) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        AppSection(children: [
          for (final account in accounts)
            Semantics(
              selected: account.uid == activeUid,
              child: AppRow(
                leading: CachedAvatar(radius: 20, url: account.avatarUrl),
                title: account.screenName.isEmpty
                    ? account.uid
                    : account.screenName,
                subtitle:
                    account.uid == activeUid ? strings.currentAccount : null,
                trailing: account.uid == activeUid
                    ? Icon(Icons.check,
                        color: Theme.of(context).colorScheme.primary)
                    : null,
                haptic: false,
                onTap: () {
                  unawaited(AppHaptics.selection(context));
                  Navigator.of(context)
                      .pop<AccountSwitcherChoice>((account: account));
                },
              ),
            ),
          AppRow(
            icon: Icons.add,
            title: strings.addAccount,
            haptic: false,
            onTap: () {
              unawaited(AppHaptics.selection(context));
              Navigator.of(context).pop<AccountSwitcherChoice>((account: null));
            },
          ),
        ]),
      ],
    ),
  );
}
