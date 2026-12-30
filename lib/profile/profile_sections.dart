import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import '../performance/fast_patterns.dart';
import 'sections/profile_section_content.dart';
import 'sections/profile_section_models.dart';

export 'sections/profile_section_models.dart';

final _containerIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,300}$');

class ProfileSectionsApi {
  ProfileSectionsApi({required this.getJson});
  final Future<Map<String, dynamic>> Function(Uri) getJson;

  static bool isAccountChanged(Object error) =>
      error is FeedException &&
      (error.effectiveKind == FeedErrorKind.accountChanged ||
          error.displayMessage == Copy.yourAccountHasChanged ||
          error.displayMessage == Copy.yourLoginHasChangedTryAgain2 ||
          error.displayMessage == Copy.yourLoginHasChangedRefreshToCheck2 ||
          error.displayMessage == Copy.yourLoginHasChangedRefreshToCheck ||
          error.displayMessage == Copy.yourLoginHasChangedTryAgain);

  Future<ProfileSectionPage> _fetchMobileContainer(
    String uid,
    String containerId,
    ProfileSectionContent content, {
    FeedCursor? cursor,
    bool tagFallbackContainer = false,
  }) async {
    final data = await _request('m.weibo.cn', '/api/container/getIndex', {
      'type': 'uid',
      'value': uid,
      'containerid': containerId,
      'openApp': '0',
      ...?cursor?.parameters,
    });
    content.collect(data['cards']);
    final info = asMap(data['cardlistInfo'] ?? data['pageInfo']);
    content.addLink('', info['scheme']);
    final since = _continuation(info['since_id'], zeroEnds: true);
    final page = integer(info['page']);
    final rawNext = since != null
        ? {'since_id': since}
        : page != null && page > 0
            ? {'page': '$page'}
            : null;
    final next = rawNext == null
        ? null
        : FeedCursor({
            ...rawNext,
            if (tagFallbackContainer) 'containerid': containerId,
          });
    return content.page(_progress(next, cursor));
  }

  Future<ProfileSectionPage> fetch(String uid, ProfileSection section,
      {FeedCursor? cursor}) async {
    if (!isAsciiDigits(uid)) {
      throw const FeedException(Copy.invalidUserId);
    }
    final name = section.desktopName ?? section.id;
    final content = ProfileSectionContent(
        filterLikedActivity: name == 'feed',
        album: const {'album', 'albumDetail'}.contains(name) ||
            const {'相册', 'album', 'photos'}
                .contains(section.label.trim().toLowerCase()));
    // Server containers take precedence over equivalent desktop renderers.
    if ((section.container?.isNotEmpty ?? false) &&
        !const {'albumDetail', 'videoCollection'}
            .contains(section.desktopName)) {
      return _fetchMobileContainer(uid, section.container!, content,
          cursor: cursor);
    }
    final fallback = section.fallbackContainer;
    if (cursor != null &&
        fallback != null &&
        fallback.isNotEmpty &&
        cursor.parameters['containerid'] == fallback) {
      return _fetchMobileContainer(uid, fallback, content,
          cursor: cursor, tagFallbackContainer: true);
    }

    late final ProfileSectionPage desktopPage;
    try {
      desktopPage =
          await _fetchDesktop(uid, section, name, content, cursor: cursor);
    } catch (desktopError) {
      final expired = desktopError is FeedException &&
          desktopError.needsSession &&
          !desktopError.rateLimited &&
          desktopError.effectiveKind == FeedErrorKind.sessionExpired;
      if (stopsFetch(desktopError) &&
          !(expired &&
              cursor == null &&
              fallback != null &&
              fallback.isNotEmpty)) rethrow;
      if (cursor == null &&
          !isAccountChanged(desktopError) &&
          fallback != null &&
          fallback.isNotEmpty) {
        try {
          return await _fetchMobileContainer(
            uid,
            fallback,
            ProfileSectionContent(
                filterLikedActivity: name == 'feed', album: content.album),
            tagFallbackContainer: true,
          );
        } catch (mobileError) {
          if (stopsFetch(mobileError) || isAccountChanged(mobileError)) rethrow;
          if (content.posts.isNotEmpty ||
              content.images.isNotEmpty ||
              content.links.isNotEmpty) {
            return content.page(null);
          }
        }
      }
      rethrow;
    }
    if (cursor == null &&
        (name == 'home' || name == 'select') &&
        desktopPage.posts.isEmpty &&
        desktopPage.images.isEmpty &&
        desktopPage.links.isEmpty &&
        fallback != null &&
        fallback.isNotEmpty) {
      try {
        return await _fetchMobileContainer(
          uid,
          fallback,
          ProfileSectionContent(
              filterLikedActivity: name == 'feed', album: content.album),
          tagFallbackContainer: true,
        );
      } catch (mobileError) {
        if (stopsFetch(mobileError) || isAccountChanged(mobileError)) rethrow;
      }
    }
    return desktopPage;
  }

  Future<ProfileSectionPage> _fetchDesktop(
    String uid,
    ProfileSection section,
    String name,
    ProfileSectionContent content, {
    FeedCursor? cursor,
  }) async {
    final page = integer(cursor?.parameters['page']) ?? 1;
    final value = cursor?.parameters['cursor'] ?? '0';
    switch (name) {
      case 'home':
      case 'select':
        if (cursor == null) {
          try {
            final featured = await _request(
                'weibo.com', '/ajax/profile/featuredetail', {'uid': uid});
            for (final type in const ['mblog', 'video', 'topic']) {
              final block = asMap(featured[type]);
              content.collect(block['list']);
              final rows = block['list'];
              if (weiboFlag(block['hasMore']) == true ||
                  (rows is List &&
                      (integer(block['total']) ?? 0) > rows.length)) {
                content.addLink(
                    plainText('${block['title'] ?? ''}'),
                    Uri.https('weibo.com', '/u/page/feature/$uid/$type')
                        .toString());
              }
            }
          } catch (error) {
            if (stopsFetch(error) || isAccountChanged(error)) rethrow;
          }
        }
        try {
          final data = await _request('weibo.com', '/ajax/profile/myhot',
              {'uid': uid, 'page': '$page', 'feature': '2'});
          content.collect(data['list']);
          return content.page(_pageNext(data['list'], page, cursor));
        } catch (error) {
          if (stopsFetch(error) || isAccountChanged(error)) rethrow;
          if (cursor == null &&
              (section.fallbackContainer?.isEmpty ?? true) &&
              (content.posts.isNotEmpty ||
                  content.images.isNotEmpty ||
                  content.links.isNotEmpty)) {
            return content.page(null);
          }
          rethrow;
        }
      case 'feed':
      case 'article':
        var currentPage = page;
        String? currentSince = cursor?.parameters['since_id'];
        for (var attempt = 0; attempt < 3; attempt++) {
          final data = await _request('weibo.com', '/ajax/statuses/mymblog', {
            'uid': uid,
            'page': '$currentPage',
            'feature': name == 'article' ? '10' : '0',
            if (currentSince != null) 'since_id': currentSince,
          });
          final rows = data['list'];
          if (rows is! List) {
            throw const FeedException(
                Copy.noUsableContentReturnedTryAgainLater);
          }
          content.collect(rows);
          if (rows.isNotEmpty &&
              content.posts.isEmpty &&
              rows.any((r) {
                final map = asMap(r);
                return integer(map['deleted']) != 1 &&
                    !isWeiboCommercialAd(map) &&
                    !(content.filterLikedActivity &&
                        isWeiboLikedActivityRow(map));
              })) {
            throw const FeedException(
                Copy.noUsableContentReturnedTryAgainLater);
          }
          if (weiboFlag(data['bottom_tips_visible']) == true)
            return content.page(null);
          final since = _continuation(data['since_id'], zeroEnds: true);
          if (rows.isEmpty && (since == null || since == currentSince))
            return content.page(null);
          if (content.posts.isEmpty &&
              rows.isNotEmpty &&
              since != null &&
              since != currentSince &&
              attempt < 2) {
            currentPage++;
            currentSince = since;
            continue;
          }
          return content.page(FeedCursor({
            'page': '${currentPage + 1}',
            if (since != null) 'since_id': since
          }));
        }
        return content.page(null);
      case 'audio':
      case 'newVideo':
      case 'videoLikes':
      case 'miniVideo':
      case 'video':
        final endpoint = switch (name) {
          'audio' => '/ajax/profile/getAudioList',
          'newVideo' => '/ajax/profile/getWaterFallContent',
          'videoLikes' => '/ajax/profile/getLikeList',
          'miniVideo' => '/ajax/profile/gettinyvideo',
          _ => '/ajax/profile/getprofilevideolist',
        };
        final data = await _request('weibo.com', endpoint, {
          name == 'audio' ? 'profile_uid' : 'uid': uid,
          'cursor': value,
          if (name == 'miniVideo') 'count': '20',
        });
        final rows = data['list'];
        if (rows is List) {
          for (final raw in rows) {
            final row = asMap(raw);
            content.collect(name == 'video' ? row['video_detail_vo'] : row);
          }
        }
        final nextValue = _continuation(data['next_cursor']);
        return content.page(_progress(
            nextValue == null ? null : FeedCursor({'cursor': nextValue}),
            cursor));
      case 'albumDetail':
        final data =
            await _request('weibo.com', '/ajax/profile/getAlbumDetail', {
          'containerid': section.container!,
          'since_id': cursor?.parameters['since_id'] ?? '0'
        });
        content.collect(data['list']);
        final nextValue = _continuation(data['since_id'], zeroEnds: true);
        return content.page(_progress(
            nextValue == null ? null : FeedCursor({'since_id': nextValue}),
            cursor));
      case 'videoCollection':
        final data =
            await _request('weibo.com', '/ajax/profile/getCollectionList', {
          'cid': section.container!,
          'cursor': cursor?.parameters['cursor'] ?? '',
          'tab_code': '0',
          'has_header': '${cursor == null}'
        });
        content.collect(data['list']);
        // The official default collection view is a single chapter overview.
        return content.page(null);
      case 'album':
        final since = cursor?.parameters['sinceid'] ?? '0';
        final data = await _request('weibo.com', '/ajax/profile/getImageWall', {
          'uid': uid,
          'sinceid': since,
          'has_album': '${since == '0'}',
        });
        for (final raw in (data['album_list'] is List
            ? data['album_list'] as List
            : const [])) {
          final album = asMap(raw);
          final rawId = album['containerid'];
          final id = rawId is String
              ? rawId.replaceFirst('&background=ffffff', '')
              : rawId;
          if (id is String && _containerIdPattern.hasMatch(id)) {
            content.addLink(
                plainText('${album['pic_title'] ?? album['title'] ?? ''}'),
                Uri.https('weibo.com', '/ajax/profile/getAlbumDetail',
                    {'containerid': id}).toString(),
                imageUrl(album['pic']));
          } else {
            content.collect(raw);
          }
        }
        content.collect(data['list']);
        final nextValue = _continuation(data['since_id'], zeroEnds: true);
        return content.page(_progress(
            nextValue == null ? null : FeedCursor({'sinceid': nextValue}),
            cursor));
      case 'superTopic':
        final data = await _request(
            'weibo.com', '/ajax/profile/getSuperTopicInfo', {'owner_uid': uid});
        content.collect(asMap(data['soul'])['statuses']);
        final hot = asMap(data['hot']);
        content.collect(hot['statuses']);
        content.addLink('', hot['url']);
        return content.page(null);
      default:
        throw const FeedException(Copy.noUsableContentReturnedTryAgainLater);
    }
  }

  Future<Map<String, dynamic>> _request(
      String host, String path, Map<String, String> parameters) async {
    final json = await getJson(Uri.https(host, path, parameters));
    requireSuccess(json);
    if (json['data'] is! Map)
      throw const FeedException(Copy.noUsableContentReturnedTryAgainLater);
    return asMap(json['data']);
  }

  static FeedCursor? _pageNext(Object? rows, int page, FeedCursor? previous) =>
      rows is List && rows.isNotEmpty
          ? _progress(FeedCursor({'page': '${page + 1}'}), previous)
          : null;

  static String? _continuation(Object? raw, {bool zeroEnds = false}) {
    if (raw != null && raw is! String && raw is! int)
      throw const FeedException(Copy.noUsableContentReturnedTryAgainLater);
    final text = raw?.toString() ?? '';
    return text.isEmpty || text == '-1' || (zeroEnds && text == '0')
        ? null
        : text;
  }

  static FeedCursor? _progress(FeedCursor? next, FeedCursor? previous) =>
      next?.sameAs(previous) == true ? null : next;
}
