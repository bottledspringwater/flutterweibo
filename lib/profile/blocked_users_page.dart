import '../reading/cached_image.dart';
import 'package:material_ui/material_ui.dart';

import '../detail/post_actions.dart';
import '../emoji/safe_emoji_text.dart';
import '../feed/feed_data.dart';
import '../l10n/app_localizations.dart';
import '../identity/user_name.dart';
import '../l10n/ui_text.dart';
import '../widgets/auto_pagination.dart';
import '../ui/app_ui.dart';

class BlockedUsersPage extends StatefulWidget {
  const BlockedUsersPage({super.key, required this.actions});
  final PostActionsApi actions;
  @override
  State<BlockedUsersPage> createState() => _BlockedUsersPageState();
}

class _BlockedUsersPageState extends State<BlockedUsersPage> {
  final _users = <String, BlockedUser>{};
  String? _owner;
  int _page = 1;
  bool _loading = false, _more = true, _retryRefresh = true;
  String? _removing;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load(refresh: true);
  }

  Future<void> _load({bool refresh = false}) async {
    if (_loading || _removing != null || (!refresh && !_more)) return;
    setState(() {
      _loading = true;
      _error = null;
      _retryRefresh = refresh;
    });
    try {
      final result = await widget.actions
          .blockedUsers(refresh ? 1 : _page, expectedOwner: _owner);
      if (!mounted) return;
      setState(() {
        _owner = result.owner;
        if (refresh) _users.clear();
        final added =
            result.users.any((user) => !_users.containsKey(user.name));
        for (final user in result.users) {
          _users[user.name] = user;
        }
        _more = result.more && added;
        _page = refresh ? 2 : _page + 1;
      });
    } catch (error) {
      if (mounted)
        setState(() => _error = error is FeedException
            ? error.displayMessage
            : Copy.unableToLoadUsers);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _remove(BlockedUser user) async {
    final owner = _owner;
    if (_loading || _removing != null || owner == null) return;
    final strings = AppLocalizations.of(context)!;
    final confirmed = await showAppConfirmDialog(
      context,
      title: strings.unblockUser,
      message: strings.unblockUserConfirm(user.name),
      cancelLabel: ui(context, Copy.cancel),
      confirmLabel: strings.unblockUser,
    );
    if (!mounted || confirmed != true || _removing != null) return;
    setState(() => _removing = user.name);
    var removed = false;
    try {
      await widget.actions
          .unblockUser(screenName: user.name, expectedOwner: owner);
      if (mounted) {
        setState(() => _users.remove(user.name));
        removed = true;
        showAppToast(context, strings.userUnblocked,
            tone: AppToastTone.success);
      }
    } catch (error) {
      if (mounted)
        showAppToast(
            context,
            ui(
                context,
                error is FeedException
                    ? error.displayMessage
                    : strings.filterSaveFailed),
            tone: AppToastTone.error);
    } finally {
      if (mounted) setState(() => _removing = null);
    }
    // Removal shifts page boundaries. Re-read page 1 before continuing.
    if (mounted && removed) await _load(refresh: true);
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppPageBar(title: Text(strings.weiboBlockedUsers)),
      body: AppRefreshIndicator(
        onRefresh: () => _load(refresh: true),
        child: AutoPagination(
          enabled: !_loading && _removing == null && _more && _error == null,
          progress: (_page, _users.length),
          onLoadMore: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: appPagePadding(context),
            children: [
              if (_users.isNotEmpty)
                AppSection(children: [
                  for (final user in _users.values)
                    AppRow(
                      leading: CachedAvatar(
                        url: user.avatar,
                        child: user.avatar == null
                            ? const Icon(Icons.person_outline)
                            : null,
                      ),
                      titleWidget:
                          UserName(name: user.name, identity: user.identity),
                      subtitleWidget: user.description.isEmpty
                          ? null
                          : SafeEmojiText(user.description),
                      trailing: TextButton(
                          onPressed: _loading || _removing != null
                              ? null
                              : () => _remove(user),
                          child: Text(_removing == user.name
                              ? strings.filterSaving
                              : strings.unblockUser)),
                    ),
                ]),
              PaginationFooter(
                  loading: _loading,
                  hasMore: _more,
                  error: _error,
                  onLoadMore: _load,
                  onRetry: () => _load(refresh: _retryRefresh),
                  showEnd: _users.isEmpty,
                  endLabel: strings.noBlockedUsers),
            ],
          ),
        ),
      ),
    );
  }
}
