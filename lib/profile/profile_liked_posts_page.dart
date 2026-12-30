import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../detail/post_detail_api.dart';
import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_controller.dart';
import '../feed/feed_data.dart';
import '../feed/feed_list.dart';
import '../l10n/app_localizations.dart';
import '../l10n/copy.dart';
import '../performance/fast_patterns.dart';
import '../ui/app_ui.dart';
import '../widgets/status_bar_scroll_to_top.dart';

Future<FeedPage> fetchProfileLikedPostsPage({
  required String uid,
  required Future<Map<String, dynamic>> Function(Uri) getJson,
  FeedCursor? cursor,
}) async {
  if (!isAsciiDigits(uid)) throw const FeedException(Copy.invalidUserId);
  var page = integer(cursor?.parameters['page']) ?? 1;
  for (var attempt = 0; attempt < 3; attempt++, page++) {
    final Map<String, dynamic> json;
    try {
      json = await getJson(Uri.https('weibo.com', '/ajax/statuses/likelist', {
        'uid': uid,
        'page': '$page',
        'with_total': 'true',
      }));
      requireSuccess(json);
    } on FeedException catch (error) {
      if (error.httpStatus == 403 &&
          !error.rateLimited &&
          !error.needsSession) {
        return const FeedPage(posts: []);
      }
      rethrow;
    }
    final data = asMap(json['data']);
    final rows = data['list'];
    if (rows is! List) {
      throw const FeedException(Copy.noUsableContentReturnedTryAgainLater);
    }
    final activeRows =
        rows.where((row) => integer(asMap(row)['deleted']) != 1).toList();
    final count = integer(json['count'] ?? data['count']) ?? 0;
    final total =
        integer(data['total_number'] ?? data['total'] ?? json['total']) ?? 0;
    final last = integer(json['total_page'] ?? data['total_page']) ??
        (count > 0 && total > 0 ? (total / count).ceil() : null);
    final hasNext = last != null
        ? page < last
        : rows.length >= 10 && weiboFlag(data['bottom_tips_visible']) != true;
    final parsed = FeedPage.fromJson({
      'ok': 1,
      'data': {'statuses': activeRows},
    });
    if (hasNext && rows.isNotEmpty && parsed.posts.isEmpty) continue;
    return FeedPage(
        posts: parsed.posts,
        filteredAds: parsed.filteredAds,
        next: hasNext ? FeedCursor({'page': '${page + 1}'}) : null);
  }
  throw const FeedException(Copy.noUsableContentReturnedTryAgainLater);
}

class ProfileLikedPostsPage extends StatefulWidget {
  const ProfileLikedPostsPage(
      {super.key,
      required this.uid,
      required this.getJson,
      required this.detailApi});
  final String uid;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final PostDetailApi detailApi;

  @override
  State<ProfileLikedPostsPage> createState() => _ProfileLikedPostsPageState();
}

class _ProfileLikedPostsPageState extends State<ProfileLikedPostsPage> {
  final _scroll = ScrollController();
  late final _feed = FeedController(
    diagnostics: DiagnosticLog.app,
    diagnosticTarget: DiagnosticTarget.likes,
    diagnosticSource: DiagnosticSource.desktop,
    load: (cursor) => fetchProfileLikedPostsPage(
        uid: widget.uid, getJson: widget.getJson, cursor: cursor),
  );

  @override
  void initState() {
    super.initState();
    unawaited(_feed.refresh());
  }

  @override
  void dispose() {
    _feed.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final key = 'profile-liked-posts:${widget.uid}';
    return StatusBarScrollToTop(
        controller: () => _scroll,
        child: Scaffold(
          appBar: AppPageBar(title: Text(strings.profileLikedPosts)),
          body: FeedList(
              key: ValueKey(key),
              controller: _feed,
              scrollController: _scroll,
              storageKey: key,
              enableReturnToReading: false,
              hasSession: true,
              emptyTitle: Copy.noLikedPostsYet,
              onOpenSession: () => unawaited(_feed.refresh()),
              detailApi: widget.detailApi),
        ));
  }
}
