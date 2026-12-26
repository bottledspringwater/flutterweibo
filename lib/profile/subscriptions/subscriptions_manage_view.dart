import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/emoji/safe_emoji_text.dart';
import 'package:flutterweibo/identity/user_name.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/profile/subscriptions_api.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/widgets/auto_pagination.dart';

class SubscriptionSearchField extends StatelessWidget {
  const SubscriptionSearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.hintText,
    required this.clearTooltip,
    required this.onChanged,
    required this.onSubmitted,
  });

  final EmojiSafeTextEditingController controller;
  final FocusNode focusNode;
  final String hintText;
  final String clearTooltip;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: appPageGutter,
        vertical: 8,
      ),
      child: AppSearchField(
        controller: controller,
        focusNode: focusNode,
        capsule: true,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        hintText: hintText,
        clearTooltip: clearTooltip,
        clearIcon: Icons.clear,
      ),
    );
  }
}

class SubscriptionsManageView extends StatelessWidget {
  const SubscriptionsManageView({
    super.key,
    required this.uid,
    required this.embedded,
    required this.query,
    required this.topContentInset,
    required this.padding,
    required this.scrollController,
    required this.accountsLoading,
    required this.debounceActive,
    required this.accountsMore,
    required this.accountError,
    required this.accountPage,
    required this.followCursor,
    required this.users,
    required this.savedById,
    required this.savingId,
    required this.includeSpecial,
    required this.strings,
    this.header,
    required this.onRefresh,
    required this.onLoadMore,
    required this.onRetry,
    required this.onToggleIncludeSpecial,
    required this.onToggleUser,
  });

  final String uid;
  final bool embedded;
  final String query;
  final double topContentInset;
  final EdgeInsets? padding;
  final ScrollController scrollController;
  final bool accountsLoading;
  final bool debounceActive;
  final bool accountsMore;
  final Object? accountError;
  final int accountPage;
  final String? followCursor;
  final List<SubscriptionUser> users;
  final Map<String, SubscriptionUser> savedById;
  final String? savingId;
  final bool includeSpecial;
  final AppLocalizations strings;
  final Widget? header;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onLoadMore;
  final VoidCallback onRetry;
  final ValueChanged<bool> onToggleIncludeSpecial;
  final void Function(SubscriptionUser user, bool enabled) onToggleUser;

  @override
  Widget build(BuildContext context) {
    final leading = <Widget>[
      if (header != null) header!,
      if (query.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: appPageGutter,
            vertical: 8,
          ),
          child: AppSection(children: [
            AppSwitchRow(
              title: strings.subscriptionIncludeSpecial,
              value: includeSpecial,
              onChanged: onToggleIncludeSpecial,
            ),
          ]),
        ),
    ];
    // Keep the inline search field mounted as its query changes.
    final listKey = embedded ? '' : query;
    return AppRefreshIndicator(
      key: ValueKey(('subscription-accounts', uid, listKey)),
      onRefresh: onRefresh,
      edgeOffset: topContentInset,
      child: AutoPagination(
        enabled: !accountsLoading &&
            accountError == null &&
            accountsMore &&
            !debounceActive,
        progress: (query, accountPage, followCursor, users.length),
        onLoadMore: onLoadMore,
        child: ListView.builder(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          key: PageStorageKey('subscription-accounts:$uid:$listKey'),
          controller: scrollController,
          padding: padding,
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: leading.length + users.length + 1,
          itemBuilder: (context, index) {
            if (index < leading.length) return leading[index];
            index -= leading.length;
            if (index == users.length) {
              return PaginationFooter(
                loading: accountsLoading || debounceActive,
                hasMore: accountsMore,
                error: accountError,
                onLoadMore: onLoadMore,
                onRetry: onRetry,
                endLabel: users.isEmpty
                    ? (query.isEmpty
                        ? strings.subscriptionsEmpty
                        : strings.noResultsFound)
                    : Copy.youReAllCaughtUp,
              );
            }
            final user = users[index];
            final subscribed = savedById.containsKey(user.id);
            return AppRow(
              padding: const EdgeInsets.symmetric(
                horizontal: appPageGutter,
                vertical: 8,
              ),
              leading: CachedAvatar(
                url: user.avatar,
                child: const Icon(Icons.person_outline),
              ),
              titleWidget: UserName(name: user.name, identity: user.identity),
              trailing: savingId == user.id
                  ? const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : TextButton(
                      onPressed: savingId != null
                          ? null
                          : () => onToggleUser(user, !subscribed),
                      child: Text(
                        subscribed
                            ? strings.subscriptionRemove
                            : strings.subscriptionAdd,
                      ),
                    ),
            );
          },
        ),
      ),
    );
  }
}
