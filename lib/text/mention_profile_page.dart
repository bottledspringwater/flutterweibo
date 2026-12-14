import 'package:material_ui/material_ui.dart';

import '../detail/post_detail_api.dart';
import '../feed/feed_data.dart';
import '../l10n/ui_text.dart';
import '../profile/profile_page.dart';
import '../search/search_api.dart';
import '../search/search_page.dart';
import 'mention_links.dart';

/// Resolve only an exact, unique nickname. Search ordering is not identity.
class MentionUserResolver {
  const MentionUserResolver(this.api);
  final SearchApi api;

  Future<SearchUser?> resolve(String name) async {
    final result = await api.search(name, SearchKind.users);
    final exact = <String, SearchUser>{
      for (final user in result.users)
        if (user.name == name && RegExp(r'^[1-9]\d*$').hasMatch(user.uid))
          user.uid: user,
    };
    return exact.length == 1 ? exact.values.single : null;
  }
}

class MentionProfilePage extends StatefulWidget {
  const MentionProfilePage(
      {super.key,
      required this.target,
      required this.getJson,
      required this.searchJson,
      required this.generation,
      this.buildSearchPage,
      this.onOpenSession});
  final MentionTarget target;
  final Future<Map<String, dynamic>> Function(Uri) getJson, searchJson;
  final int Function() generation;
  final Widget Function(String query)? buildSearchPage;
  final Future<void> Function()? onOpenSession;
  @override
  State<MentionProfilePage> createState() => _MentionProfilePageState();
}

class _MentionProfilePageState extends State<MentionProfilePage> {
  bool _loading = false, _search = false;
  SearchUser? _user;
  Object? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  Future<void> _resolve() async {
    if (_loading) return;
    final request = ++_request;
    final generation = widget.generation();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final user =
          await MentionUserResolver(SearchApi(getJson: widget.searchJson))
              .resolve(widget.target.name);
      if (!mounted || request != _request) return;
      if (generation != widget.generation()) {
        throw const FeedException(Copy.yourLoginHasChangedTryAgain);
      }
      setState(() {
        _user = user;
        _search = user == null;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() => _error = generation != widget.generation()
          ? Copy.yourLoginHasChangedTryAgain
          : error is FeedException
              ? error.displayMessage
              : Copy.searchFailedCheckYourConnectionAndTry);
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_user case final user?) {
      return ProfilePage(
          uid: user.uid,
          initialName: user.name,
          initialAvatar: user.avatar,
          getJson: widget.getJson);
    }
    if (_search) {
      if (widget.buildSearchPage case final build?) {
        return build(widget.target.name);
      }
      return SearchPage(
          api: SearchApi(getJson: widget.searchJson),
          detailApi: PostDetailApi(getJson: widget.getJson),
          initialQuery: widget.target.name,
          initialKind: SearchKind.users,
          sessionGeneration: widget.generation,
          onOpenSession: widget.onOpenSession,
          onOpenUser: (uid) => Navigator.of(context).push<void>(
              MaterialPageRoute(
                  builder: (_) =>
                      ProfilePage(uid: uid, getJson: widget.getJson))));
    }
    return Scaffold(
      appBar: AppBar(title: Text('@${widget.target.name}')),
      body: Center(
          child: _loading
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (_error != null)
                      UiText(_error!, textAlign: TextAlign.center),
                    TextButton(
                        onPressed: _resolve, child: const UiText(Copy.retry)),
                  ]))),
    );
  }
}
