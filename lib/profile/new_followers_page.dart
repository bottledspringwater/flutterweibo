import '../ui/app_ui.dart';
import '../reading/cached_image.dart';
import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import '../feed/feed_data.dart';
import '../identity/user_name.dart';
import '../l10n/ui_text.dart';
import '../widgets/auto_pagination.dart';
import 'new_followers_api.dart';
import 'profile_page.dart';

class NewFollowersPage extends StatefulWidget {
  const NewFollowersPage(
      {super.key,
      required this.api,
      this.embedded = false,
      this.active = true,
      this.refreshOnActivate = false,
      this.onFirstPageLoaded,
      this.onFirstPageViewed});
  final NewFollowersApi api;
  final bool embedded, active, refreshOnActivate;
  final ValueChanged<NewFollowersResult>? onFirstPageLoaded;
  final ValueChanged<NewFollowersResult>? onFirstPageViewed;

  @override
  State<NewFollowersPage> createState() => _NewFollowersPageState();
}

class _NewFollowersPageState extends State<NewFollowersPage> {
  final _users = <String, NewFollower>{};
  int _page = 1, _generation = 0;
  int? _firstPageUnreadCount;
  bool _loading = false, _more = true, _retryRefresh = true;
  Object? _error;
  NewFollowersResult? _unviewedFirstPage;
  String _tips = '';

  @override
  void initState() {
    super.initState();
    _load(refresh: true);
  }

  @override
  void didUpdateWidget(NewFollowersPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api.uid != widget.api.uid ||
        oldWidget.api.newFollowerCount != widget.api.newFollowerCount) {
      _generation++;
      _users.clear();
      _unviewedFirstPage = null;
      _page = 1;
      _firstPageUnreadCount = null;
      _loading = false;
      _more = true;
      _tips = '';
      _load(refresh: true);
    } else if (widget.active &&
        !oldWidget.active &&
        widget.refreshOnActivate &&
        _unviewedFirstPage == null &&
        _error == null) {
      _load(refresh: true);
    }
  }

  Future<void> _load({bool refresh = false}) async {
    if (_loading || (!refresh && !_more)) return;
    final generation = _generation;
    final page = refresh ? 1 : _page;
    setState(() {
      _loading = true;
      _error = null;
      _retryRefresh = refresh;
    });
    try {
      final result = await widget.api.fetch(page,
          firstPageUnreadCount: refresh ? null : _firstPageUnreadCount);
      if (!mounted || generation != _generation) return;
      setState(() {
        if (refresh) {
          _users.clear();
          _unviewedFirstPage = result;
          _firstPageUnreadCount = result.requestedUnreadCount ?? 0;
        }
        final before = _users.length;
        for (final user in result.users) {
          _users[user.id] = user.withIdentity(
              user.identity.supplementFrom(_users[user.id]?.identity));
        }
        _more = result.hasMore && _users.length > before;
        _page = page + 1;
        _tips = result.tips;
      });
      if (refresh) widget.onFirstPageLoaded?.call(result);
    } catch (error) {
      if (mounted && generation == _generation)
        setState(() => _error = error is FeedException
            ? error.displayMessage
            : Copy.unableToLoadNewFollowers);
    } finally {
      if (mounted && generation == _generation)
        setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = _unviewedFirstPage;
    if (widget.active &&
        ModalRoute.isCurrentOf(context) != false &&
        pending != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            widget.active &&
            identical(_unviewedFirstPage, pending) &&
            ModalRoute.isCurrentOf(context) != false) {
          _unviewedFirstPage = null;
          widget.onFirstPageViewed?.call(pending);
        }
      });
    }
    final body = AppRefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: AutoPagination(
        key: ValueKey((widget.api.uid, widget.api.newFollowerCount)),
        enabled: widget.active && !_loading && _error == null && _more,
        progress: (widget.api.uid, _page, _users.length),
        onLoadMore: () => _load(),
        child: ListView(
          key: PageStorageKey(
              ('newFollowers', widget.api.uid, widget.api.newFollowerCount)),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (_tips.isNotEmpty)
              Padding(padding: const EdgeInsets.all(16), child: Text(_tips)),
            for (final user in _users.values)
              AppRow(
                padding: const EdgeInsets.symmetric(
                    horizontal: appPageGutter, vertical: 8),
                leading: CachedAvatar(
                  url: user.avatar,
                  child: const Icon(Icons.person_outline),
                ),
                titleWidget: UserName(name: user.name, identity: user.identity),
                subtitleWidget: user.description.isEmpty && user.source.isEmpty
                    ? null
                    : SafeEmojiText([user.description, user.source]
                        .where((text) => text.isNotEmpty)
                        .join('\n')),
                onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(
                    builder: (_) => ProfilePage(
                        uid: user.id,
                        getJson: widget.api.getJson,
                        initialName: user.name,
                        initialAvatar: user.avatar))),
              ),
            PaginationFooter(
              loading: _loading,
              hasMore: _more,
              error: _error,
              onLoadMore: () => _load(),
              onRetry: () => _load(refresh: _retryRefresh),
              endLabel:
                  _users.isEmpty ? Copy.noNewFollowers : Copy.youReAllCaughtUp,
            ),
          ],
        ),
      ),
    );
    return widget.embedded
        ? body
        : Scaffold(
            appBar: AppPageBar(title: const UiText(Copy.newFollowers)),
            body: body);
  }
}
