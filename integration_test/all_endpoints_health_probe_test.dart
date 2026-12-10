// Throttled read-only health check for all major Weibo API endpoints using the
// app's real transport & API classes. Always run with --no-uninstall --no-pub.
// Never logs UIDs, cookies, nicknames, message bodies, or post content.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/diagnostics/diagnostic_log.dart';
import 'package:flutterweibo/emoji/emoji_catalog_store.dart';
import 'package:flutterweibo/feed/desktop_feed_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/feed/weibo_api.dart';
import 'package:flutterweibo/feed/weibo_live_api.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/notifications/weibo_notification_preferences.dart';
import 'package:flutterweibo/messages/unread_counts.dart';
import 'package:flutterweibo/messages/webim_transport.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/profile/profile_sections.dart';
import 'package:flutterweibo/search/hot_search_api.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';
import 'package:flutterweibo/settings/official_preferences.dart';
import 'package:flutterweibo/supertopics/supertopic_api.dart';

const _throttle = Duration(milliseconds: 1500);
const _maxConsecutiveRateLimits = 3;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('read-only live endpoint health probe with throttling',
      (tester) async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    await tester.runAsync(() async {
      final log = DiagnosticLog();
      final mobileSession = WebSession(site: WeiboSite.mobile);
      final desktopSession = WebSession(site: WeiboSite.desktop);
      final mobileTransport = WeiboTransport(mobileSession, diagnostics: log);
      final desktopTransport = WeiboTransport(desktopSession, diagnostics: log);

      final results = <Map<String, Object?>>[];
      var consecutiveRateLimits = 0;
      var circuitBroken = false;
      var probeCount = 0;

      void emit(Map<String, Object?> entry) {
        results.add(entry);
        debugPrint('HEALTH_PROBE ${jsonEncode(entry)}');
      }

      Future<T?> probe<T>(
        String group,
        String name,
        String source,
        String path,
        Future<T> Function() action, {
        int? Function(T value)? countOf,
        String? skipReason,
      }) async {
        final safePath = DiagnosticLog.sanitizePath(path) ?? path;
        if (skipReason != null) {
          emit({
            'group': group,
            'name': name,
            'source': source,
            'path': safePath,
            'status': 'skipped',
            'reason': skipReason,
          });
          return null;
        }
        if (circuitBroken) {
          emit({
            'group': group,
            'name': name,
            'source': source,
            'path': safePath,
            'status': 'skipped',
            'reason': 'rate_limit_circuit_breaker',
          });
          return null;
        }
        if (probeCount > 0) {
          await Future<void>.delayed(_throttle);
        }
        probeCount++;
        final sw = Stopwatch()..start();
        try {
          final value = await action();
          sw.stop();
          consecutiveRateLimits = 0;
          final count = countOf != null ? countOf(value) : null;
          final status = count == 0 ? 'empty' : 'pass';
          emit({
            'group': group,
            'name': name,
            'source': source,
            'path': safePath,
            'status': status,
            'http': 200,
            if (count != null) 'count': count,
            'ms': sw.elapsedMilliseconds,
          });
          return value;
        } on FeedException catch (e) {
          sw.stop();
          final kind = e.effectiveKind;
          if (e.rateLimited ||
              kind == FeedErrorKind.rateLimited ||
              kind == FeedErrorKind.wafChallenge) {
            consecutiveRateLimits++;
            if (consecutiveRateLimits >= _maxConsecutiveRateLimits) {
              circuitBroken = true;
            }
          } else {
            consecutiveRateLimits = 0;
          }
          emit({
            'group': group,
            'name': name,
            'source': source,
            'path': safePath,
            'status': 'fail',
            'http': e.httpStatus,
            'weiboCode': e.weiboCode,
            'ms': sw.elapsedMilliseconds,
            'errorKind': kind.name,
            'errorType': e.errorType,
            'diagnosticTag': e.diagnosticTag,
            'needsSession': e.needsSession,
            'rateLimited': e.rateLimited,
          });
          return null;
        } catch (e) {
          sw.stop();
          consecutiveRateLimits = 0;
          emit({
            'group': group,
            'name': name,
            'source': source,
            'path': safePath,
            'status': 'fail',
            'ms': sw.elapsedMilliseconds,
            'errorKind': 'unexpected',
            'errorType': DiagnosticLog.sanitizeErrorType('${e.runtimeType}') ??
                'Error',
          });
          return null;
        }
      }

      try {
        // 1. Identity & Sessions
        await mobileSession.restore();
        await desktopSession.restore();

        String myUid = '';
        var mobileLoggedIn = false;
        await probe<Map<String, dynamic>>(
          'identity',
          'mobileConfig',
          'mobile',
          '/api/config',
          () => mobileTransport.getJson(Uri.https('m.weibo.cn', '/api/config')),
          countOf: (json) {
            final data = asMap(json['data']);
            final uid = '${data['uid'] ?? ''}';
            if (weiboFlag(data['login']) == true &&
                RegExp(r'^[1-9]\d*$').hasMatch(uid)) {
              myUid = uid;
              mobileLoggedIn = true;
              return 1;
            }
            return 0;
          },
        );
        expect(mobileLoggedIn, isTrue,
            reason:
                'Device app session must be signed in on m.weibo.cn (--no-uninstall).');

        var sameAccount = false;
        await probe<Map<String, dynamic>>(
          'identity',
          'desktopUidConfig',
          'desktop',
          '/ajax/statuses/config',
          () => desktopTransport.getJson(
              Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'})),
          countOf: (json) {
            final dUid = '${json['data'] ?? ''}';
            sameAccount = myUid.isNotEmpty && dUid == myUid;
            return sameAccount ? 1 : 0;
          },
        );

        // 2. Home Boards & Feeds
        final boardsApi = HomeBoardsApi(mobileTransport.getJson);
        final desktopBoardsApi = HomeBoardsApi(desktopTransport.getJson);
        await probe(
          'feed',
          'mobileConfigChannels',
          'mobile',
          '/api/config/list',
          () => boardsApi.mobileConfig(),
          countOf: (m) => m.length,
        );
        await probe(
          'feed',
          'mobileFollowGroups',
          'mobile',
          '/api/config/list',
          () => boardsApi.discoverMobile(signedIn: true),
          countOf: (l) => l.length,
        );
        await probe(
          'feed',
          'desktopFollowGroups',
          'desktop',
          '/ajax/feed/allGroups',
          () => desktopBoardsApi.desktopFollowGroups(),
          countOf: (l) => l.length,
        );

        final weiboApi = WeiboApi(getJson: mobileTransport.getJson);
        final desktopFeedApi =
            DesktopFeedApi(getJson: desktopTransport.getJson);

        final hotPage = await probe(
          'feed',
          'mobileHotFeed',
          'mobile',
          '/api/feed/trendtop',
          () => weiboApi.fetchFeed(FeedKind.hot),
          countOf: (p) => p.posts.length,
        );
        final recPage = await probe(
          'feed',
          'mobileRecommendedFeed',
          'mobile',
          '/api/container/getIndex',
          () => weiboApi.fetchFeed(FeedKind.recommended),
          countOf: (p) => p.posts.length,
        );
        final followPage = await probe(
          'feed',
          'mobileFollowingFeed',
          'mobile',
          '/feed/friends',
          () => weiboApi.fetchFeed(FeedKind.following),
          countOf: (p) => p.posts.length,
        );
        final latestPage = await probe(
          'feed',
          'desktopLatestFeed',
          'desktop',
          '/ajax/feed/friendstimeline',
          () => desktopFeedApi.fetchFeed(latest: true),
          countOf: (p) => p.posts.length,
        );
        await probe(
          'feed',
          'desktopUnreadFollowingFeed',
          'desktop',
          '/ajax/feed/unreadfriendstimeline',
          () => desktopFeedApi.fetchFeed(latest: false),
          countOf: (p) => p.posts.length,
        );

        // Pick sanitized sample IDs in memory (never printed).
        final candidatePosts = <WeiboPost>[
          ...?hotPage?.posts,
          ...?recPage?.posts,
          ...?followPage?.posts,
          ...?latestPage?.posts,
        ];
        final validPosts = candidatePosts
            .where((p) => RegExp(r'^[1-9]\d*$').hasMatch(p.id))
            .toList();
        WeiboPost? pickWhere(bool Function(WeiboPost) test) {
          for (final p in validPosts) {
            if (test(p)) return p;
          }
          return null;
        }

        final activePost = pickWhere((p) =>
                p.comments > 0 &&
                p.reposts > 0 &&
                p.likes > 0 &&
                (p.authorUid?.isNotEmpty ?? false)) ??
            pickWhere((p) =>
                p.comments > 0 &&
                p.reposts > 0 &&
                (p.authorUid?.isNotEmpty ?? false)) ??
            pickWhere((p) => p.comments > 0 || p.reposts > 0) ??
            (validPosts.isNotEmpty ? validPosts.first : null);
        final samplePost = activePost;
        final samplePostId = samplePost?.id;
        final zeroRepostPost = pickWhere(
            (p) => p.id != samplePostId && p.reposts == 0);
        final zeroCommentPost = pickWhere((p) =>
            p.id != samplePostId &&
            p.comments == 0 &&
            (p.authorUid?.isNotEmpty ?? false));
        final sampleAuthorUid =
            candidatePosts
                .map((p) => p.authorUid)
                .whereType<String>()
                .firstWhere(
                    (uid) => RegExp(r'^[1-9]\d*$').hasMatch(uid) && uid != myUid,
                    orElse: () => myUid);
        PostLive? sampleLive;
        for (final p in candidatePosts) {
          if (p.live != null) {
            sampleLive = p.live;
            break;
          }
        }

        // 3. Post Detail, Comments, Sub-replies, Reposts, Likes, Emoji & Live
        final detailApi = PostDetailApi(
          getJson: (uri) => uri.host == WeiboSite.desktop.host
              ? desktopTransport.getJson(uri)
              : mobileTransport.getJson(uri),
          canReadDesktopMedia: () => sameAccount,
        );
        PostDetail? detail;
        if (samplePostId != null && samplePostId.isNotEmpty) {
          detail = await probe(
            'detail',
            'mobilePostShow',
            'mobile',
            '/statuses/show',
            () => detailApi.fetchPost(samplePostId),
            countOf: (d) => d.post.id.isNotEmpty ? 1 : 0,
          );
          final detailAuthor = detail?.post.authorUid ?? samplePost?.authorUid;
          final hotEntries = await probe(
            'detail',
            'hotComments',
            sameAccount ? 'desktop' : 'mobile',
            sameAccount ? '/ajax/statuses/buildComments' : '/comments/hotflow',
            () => detailApi.fetchEntries(
              samplePostId,
              DetailTab.comments,
              order: DetailOrder.hot,
              authorUid: detailAuthor,
            ),
            countOf: (e) => e.entries.length,
          );
          await probe(
            'detail',
            'timeComments',
            'desktop',
            '/ajax/statuses/buildComments',
            () => detailApi.fetchEntries(
              samplePostId,
              DetailTab.comments,
              order: DetailOrder.time,
              authorUid: detailAuthor,
            ),
            countOf: (e) => e.entries.length,
            skipReason:
                detailAuthor == null ? 'missing_sample_author_uid' : null,
          );
          DetailEntry? commentWithReplies;
          if (hotEntries != null) {
            for (final entry in hotEntries.entries) {
              if ((entry.replyCount ?? 0) > 0 && entry.id.isNotEmpty) {
                commentWithReplies = entry;
                break;
              }
            }
            if (commentWithReplies == null && hotEntries.entries.isNotEmpty) {
              commentWithReplies = hotEntries.entries.first;
            }
          }
          await probe(
            'detail',
            'subReplies',
            sameAccount ? 'desktop' : 'mobile',
            sameAccount
                ? '/ajax/statuses/buildComments'
                : '/comments/hotFlowChild',
            () => detailApi.fetchReplies(
              commentWithReplies!.id,
              authorUid: detailAuthor,
            ),
            countOf: (e) => e.entries.length,
            skipReason: commentWithReplies == null
                ? 'no_comment_sample_in_hot_comments'
                : null,
          );
          await probe(
            'detail',
            'reposts',
            'mobile',
            '/api/statuses/repostTimeline',
            () => detailApi.fetchEntries(
              samplePostId,
              DetailTab.reposts,
              authorUid: detailAuthor,
            ),
            countOf: (e) => e.entries.length,
          );
          await probe(
            'detail',
            'detailLikes',
            'mobile',
            '/api/attitudes/show',
            () => detailApi.fetchEntries(
              samplePostId,
              DetailTab.likes,
              authorUid: detailAuthor,
            ),
            countOf: (e) => e.entries.length,
          );
        }
        await probe(
          'detail',
          'emptyRepostsControl',
          'mobile',
          '/api/statuses/repostTimeline',
          () => detailApi.fetchEntries(zeroRepostPost!.id, DetailTab.reposts),
          countOf: (e) => e.entries.length,
          skipReason:
              zeroRepostPost == null ? 'no_zero_repost_post_in_sample' : null,
        );
        await probe(
          'detail',
          'emptyTimeCommentsControl',
          'desktop',
          '/ajax/statuses/buildComments',
          () => detailApi.fetchEntries(
            zeroCommentPost!.id,
            DetailTab.comments,
            order: DetailOrder.time,
            authorUid: zeroCommentPost.authorUid,
          ),
          countOf: (e) => e.entries.length,
          skipReason:
              zeroCommentPost == null ? 'no_zero_comment_post_in_sample' : null,
        );

        final emojiStore = EmojiCatalogStore();
        await emojiStore.initialize();
        await probe(
          'media_emoji',
          'desktopEmojiCatalog',
          'desktop',
          '/ajax/statuses/config',
          () => emojiStore.refreshDesktop(
            () => desktopTransport.getJson(
              Uri.https('weibo.com', '/ajax/statuses/config'),
              backgroundDecode: true,
            ),
            force: true,
          ),
          countOf: (_) => emojiStore.catalog.entries.length,
          skipReason: sameAccount ? null : 'desktop_session_mismatch',
        );

        final liveApi = WeiboLiveApi(
          getDesktopJson:
              sameAccount ? desktopTransport.getJson : null,
        );
        await probe(
          'media_emoji',
          'liveRoom',
          'desktop',
          '/l/!/2/wblive/room/show_pc_live.json',
          () => liveApi.fetchRoom(
            sampleLive!.liveId,
            originalUri: Uri.tryParse(sampleLive.pageUrl ?? ''),
          ),
          countOf: (r) => r.streamUrl != null || r.title.isNotEmpty ? 1 : 0,
          skipReason: sampleLive == null ? 'no_live_post_in_feed_sample' : null,
        );

        // 4. Profile, Relations & Profile Sections
        final profileApi = ProfileApi(
          getJson: (uri) => uri.host == WeiboSite.desktop.host
              ? desktopTransport.getJson(uri)
              : mobileTransport.getJson(uri),
        );
        await probe(
          'profile',
          'mobileSelfProfile',
          'mobile',
          '/api/container/getIndex',
          () => profileApi.fetch(myUid),
          countOf: (p) => p.sections.length,
        );
        final otherProfile = await probe(
          'profile',
          'mobileUserProfile',
          'mobile',
          '/api/container/getIndex',
          () => profileApi.fetch(sampleAuthorUid),
          countOf: (p) => p.sections.length,
        );
        await probe(
          'profile',
          'desktopUserProfile',
          'desktop',
          '/ajax/profile/info',
          () => profileApi.fetchDesktop(sampleAuthorUid),
          countOf: (p) => p.sections.length,
          skipReason: sameAccount ? null : 'desktop_session_mismatch',
        );
        await probe(
          'profile',
          'desktopProfileDetail',
          'desktop',
          '/ajax/profile/detail',
          () => profileApi.fetchDesktopDetail(sampleAuthorUid),
          countOf: (r) => r.followedByFollowing.users.length,
          skipReason: sameAccount ? null : 'desktop_session_mismatch',
        );
        await probe(
          'profile',
          'mobileCommonFollows',
          'mobile',
          '/api/container/getIndex',
          () => profileApi.fetchMobileKnownFollowers(sampleAuthorUid),
          countOf: (g) => g.users.length,
          skipReason: sampleAuthorUid == myUid ? 'sample_is_self' : null,
        );
        final sectionsApi = ProfileSectionsApi(
          getJson: (uri) => uri.host == WeiboSite.desktop.host
              ? desktopTransport.getJson(uri)
              : mobileTransport.getJson(uri),
        );
        final extraSection = otherProfile?.sections.firstWhere(
          (s) => !s.isPosts && (s.container?.isNotEmpty ?? false),
          orElse: () => const ProfileSection(id: '', label: ''),
        );
        await probe(
          'profile',
          'profileSectionPage',
          'mobile',
          '/api/container/getIndex',
          () => sectionsApi.fetch(sampleAuthorUid, extraSection!),
          countOf: (p) => p.posts.length + p.images.length + p.links.length,
          skipReason: (extraSection == null || extraSection.id.isEmpty)
              ? 'no_non_post_section'
              : null,
        );

        // 5. Search & SuperTopics
        final hotSearchApi = HotSearchApi(desktopTransport.getJson);
        await probe(
          'search',
          'desktopHotSearch',
          'desktop',
          '/ajax/side/hotSearch',
          () => hotSearchApi.fetch(HotSearchBoard.realtime),
          countOf: (l) => l.length,
        );
        final searchApi = SearchApi(
          getJson: (uri) => uri.host == WeiboSite.desktop.host
              ? desktopTransport.getJson(uri)
              : mobileTransport.getJson(uri),
          getSearchHtml: desktopTransport.getSearchHtml,
          profileUid: sampleAuthorUid,
        );
        for (final (kind, name, src, path) in [
          (SearchKind.posts, 'searchPosts', 'mobile', '/api/container/getIndex'),
          (SearchKind.realtime, 'searchRealtime', 'mobile', '/api/container/getIndex'),
          (SearchKind.images, 'searchImages', 'mobile', '/api/container/getIndex'),
          (SearchKind.videos, 'searchVideos', 'mobile', '/api/container/getIndex'),
          (SearchKind.users, 'searchUsers', 'mobile', '/api/container/getIndex'),
          (SearchKind.superTopics, 'searchSuperTopics', 'mobile', '/api/container/getIndex'),
        ]) {
          await probe(
            'search',
            name,
            src,
            path,
            () => searchApi.scopedSearch('天气', kind, page: 1),
            countOf: (r) =>
                r.posts.length + r.users.length + r.topics.length,
          );
        }
        await probe(
          'search',
          'searchHtmlSWeibo',
          'search',
          '/weibo',
          () => desktopTransport
              .getSearchHtml(Uri.https('s.weibo.com', '/weibo', {'q': '天气'})),
          countOf: (html) => html.isNotEmpty ? 1 : 0,
          skipReason: sameAccount ? null : 'desktop_session_mismatch',
        );

        final superTopicApi = SuperTopicApi(
          getJson: (uri) => uri.host == WeiboSite.desktop.host
              ? desktopTransport.getJson(uri)
              : mobileTransport.getJson(uri),
          expectedUid: () => myUid,
        );
        final followedTopics = await probe(
          'supertopics',
          'followedSuperTopics',
          'desktop',
          '/ajax/profile/topicContent',
          () => superTopicApi.followed(),
          countOf: (p) => p.topics.length,
          skipReason: sameAccount ? null : 'desktop_session_mismatch',
        );
        final firstTopic = followedTopics != null && followedTopics.topics.isNotEmpty
            ? followedTopics.topics.first
            : null;
        await probe(
          'supertopics',
          'superTopicFeed',
          'mobile',
          '/api/container/getIndex',
          () => superTopicApi.fetch(firstTopic!.id),
          countOf: (p) => p.feed.posts.length,
          skipReason: (firstTopic == null || firstTopic.id.isEmpty)
              ? 'no_followed_supertopic'
              : null,
        );

        // 6. Messages, Chat & Official Preferences
        await probe(
          'messages',
          'remindUnread',
          'mobile',
          '/api/remind/unread',
          () => UnreadCounts.fetch(mobileTransport.getJson, myUid),
          countOf: (_) => 1,
        );
        final messagesApi = MessagesApi(
          getJson: mobileTransport.getJson,
          getDesktopJson: desktopTransport.getJson,
          expectedUid: () => myUid,
          sessionGeneration: () => mobileSession.generation,
          diagnostics: log,
        );
        await probe(
          'messages',
          'inboxCommentsReceived',
          'dual',
          '/message/cmt',
          () => messagesApi.fetch(MessageKind.comments, 1,
              commentCategory: CommentCategory.received),
          countOf: (p) => p.items.length,
        );
        await probe(
          'messages',
          'inboxCommentsSent',
          'dual',
          '/message/myCmt',
          () => messagesApi.fetch(MessageKind.comments, 1,
              commentCategory: CommentCategory.sent),
          countOf: (p) => p.items.length,
        );
        await probe(
          'messages',
          'inboxMentionsPosts',
          'dual',
          '/message/mentionsAt',
          () => messagesApi.fetch(MessageKind.reposts, 1,
              mentionCategory: MentionCategory.posts),
          countOf: (p) => p.items.length,
        );
        await probe(
          'messages',
          'inboxMentionsComments',
          'dual',
          '/message/mentionsCmt',
          () => messagesApi.fetch(MessageKind.reposts, 1,
              mentionCategory: MentionCategory.comments),
          countOf: (p) => p.items.length,
        );
        await probe(
          'messages',
          'inboxLikes',
          'dual',
          '/message/attitude',
          () => messagesApi.fetch(MessageKind.likes, 1),
          countOf: (p) => p.items.length,
        );

        final chatApi = ChatApi(
          getJson: mobileTransport.getJson,
          uid: myUid,
          sendText: (_, __) async {},
        );
        await probe(
          'messages',
          'chatMsgList',
          'mobile',
          '/message/msglist',
          () => chatApi.conversations(1),
          countOf: (r) => r.items.length,
        );
        await probe(
          'messages',
          'chatNoteList',
          'mobile',
          '/message/notelist',
          () => chatApi.conversations(1, requests: true),
          countOf: (r) => r.items.length,
        );
        final webIm = WebImTransport(
          session: desktopSession,
          owner: () => myUid,
          diagnostics: log,
        );
        try {
          await probe(
            'messages',
            'webimBilateralFriends',
            'webim',
            '/webim/query_bilateral_friends.json',
            () => webIm.get('/webim/query_bilateral_friends.json', const {}, myUid),
            countOf: (m) => m['friends'] is List ? (m['friends'] as List).length : 0,
            skipReason: sameAccount ? null : 'desktop_session_mismatch',
          );
        } finally {
          webIm.dispose();
        }

        final officialPrefs = OfficialPreferencesApi(desktopTransport.getJson);
        await probe(
          'settings',
          'officialPreferences',
          'desktop',
          '/ajax/setting/getSettings',
          () => officialPrefs.fetch(myUid),
          countOf: (_) => 1,
          skipReason: sameAccount ? null : 'desktop_session_mismatch',
        );
        final notifPrefs =
            WeiboNotificationPreferencesApi(desktopTransport.getJson);
        await probe(
          'settings',
          'notificationPreferences',
          'desktop',
          '/ajax/message/remind',
          () => notifPrefs.fetch(myUid),
          countOf: (_) => 1,
          skipReason: sameAccount ? null : 'desktop_session_mismatch',
        );

        final pass = results.where((r) => r['status'] == 'pass').length;
        final empty = results.where((r) => r['status'] == 'empty').length;
        final fail = results.where((r) => r['status'] == 'fail').length;
        final skipped = results.where((r) => r['status'] == 'skipped').length;
        final failures = results
            .where((r) => r['status'] == 'fail')
            .map((r) => {
                  'name': r['name'],
                  'source': r['source'],
                  'path': r['path'],
                  'http': r['http'],
                  'weiboCode': r['weiboCode'],
                  'errorKind': r['errorKind'],
                  'diagnosticTag': r['diagnosticTag'],
                })
            .toList();

        debugPrint('HEALTH_SUMMARY ${jsonEncode({
              'total': results.length,
              'pass': pass,
              'empty': empty,
              'fail': fail,
              'skipped': skipped,
              'circuitBroken': circuitBroken,
              'failures': failures,
            })}');
      } finally {
        mobileTransport.close();
        desktopTransport.close();
        mobileSession.dispose();
        desktopSession.dispose();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 6)));
}
