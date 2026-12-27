import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../session/weibo_site.dart';
import '../../ui/app_ui.dart';
import '../feed_data.dart';
import '../image_viewer.dart';
import '../media_viewer_surface.dart';
import '../post_embed_cards.dart';

// Hoisted interstitial-page patterns: compiled once instead of per redirect hop.
final _metaRefreshPattern = RegExp(
  r'''<meta[^>]+http-equiv=["']?refresh["']?[^>]+content=["'][^"']*url=([^"'\s>]+)''',
  caseSensitive: false,
);
final _jsRedirectPattern = RegExp(
  r'''(?:location\.replace|window\.location(?:\.href)?\s*=|location\.href\s*=)\s*\(?\s*["']([^"']+)["']''',
  caseSensitive: false,
);
final _ogImagePattern = RegExp(
  r'''<meta[^>]+(?:property|name)=["']og:image["'][^>]+content=["']([^"']+)["']''',
  caseSensitive: false,
);
final _sinaImagePattern = RegExp(
  r'''(?:https?:)?//(?:wx|ww|ss|n)[0-9]*\.sinaimg\.cn/(?:large|mw2000|mw1024|mw690|bmiddle|orj360|orj480|wap720|wap360)/[A-Za-z0-9_.-]+(?:\.(?:jpg|jpeg|png|gif|webp))?''',
  caseSensitive: false,
);
final _embeddedPicIdPattern = RegExp(
  r'''["'](?:pic_id|pid)["']\s*:\s*["']([A-Za-z0-9]{20,64})["']''',
);

const _redirectStatusCodes = {301, 302, 303, 307, 308};

Future<void> openInlineImageLink(
  BuildContext context,
  Uri uri, {
  bool Function()? stillActive,
}) async {
  final route = ModalRoute.of(context);
  final images = await resolveInlinePostImages(uri);
  if (!context.mounted ||
      route?.isCurrent == false ||
      stillActive?.call() == false) {
    return;
  }
  if (images.isEmpty) {
    final embed = PostEmbedScope.of(context);
    if (embed != null) {
      embed.onOpenWeb(context, uri);
    } else {
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(Localizations.localeOf(context));
      showAppToast(context, strings.imageFailedToLoadTapToRetry,
          tone: AppToastTone.error);
    }
    return;
  }
  unawaited(Navigator.of(context).push(MediaViewerRoute<void>(
    builder: (_) => ImageViewer(
      images: images,
      initialIndex: 0,
    ),
  )));
}

Future<List<PostImage>> resolveInlinePostImages(Uri uri) async {
  final images = weiboImagesFromInlineUri(uri);
  if (images.isNotEmpty) return images;
  final raw = unwrapWeiboInlineRedirectUrl(uri.toString());
  if (raw == null) return const [];
  final target = Uri.parse(raw);
  if (!_isAllowedInlineRedirectHost(target) || !isPostImageLink(target))
    return const [];
  return _resolveImageLinkRedirect(target);
}

bool _isAllowedInlineRedirectHost(Uri uri) {
  if (uri.hasPort ||
      uri.userInfo.isNotEmpty ||
      !const {'http', 'https'}.contains(uri.scheme)) return false;
  final host = uri.host.toLowerCase();
  return host == 't.cn' ||
      host == 'weibo.cn' ||
      host.endsWith('.weibo.cn') ||
      host == 'weibo.com' ||
      host.endsWith('.weibo.com');
}

Future<String> _readInlineHtmlSnippet(HttpClientResponse response) async {
  final builder = BytesBuilder(copy: false);
  final completer = Completer<void>();
  late StreamSubscription<List<int>> sub;
  sub = response.listen(
    (chunk) {
      if (builder.length < 65536) {
        builder.add(chunk);
      }
      if (builder.length >= 65536) {
        unawaited(sub.cancel().then<void>((_) {}, onError: (_) {}));
        if (!completer.isCompleted) completer.complete();
      }
    },
    onDone: () {
      if (!completer.isCompleted) completer.complete();
    },
    onError: (_) {
      if (!completer.isCompleted) completer.complete();
    },
    cancelOnError: true,
  );
  await completer.future.timeout(
    const Duration(seconds: 4),
    onTimeout: () =>
        unawaited(sub.cancel().then<void>((_) {}, onError: (_) {})),
  );
  return utf8.decode(builder.takeBytes(), allowMalformed: true);
}

({List<PostImage> images, Uri? nextUri}) _extractImagesOrRedirectFromHtml(
  String body,
  Uri baseUri,
) {
  // 1. Check meta/JS redirects (often used by t.cn / sinaurl interstitials).
  final metaRefresh = _metaRefreshPattern.firstMatch(body);
  final jsRedirect = _jsRedirectPattern.firstMatch(body);
  for (final raw in [metaRefresh?.group(1), jsRedirect?.group(1)]) {
    if (raw == null || raw.isEmpty) continue;
    final cleaned = raw.replaceAll(r'\/', '/').replaceAll('&amp;', '&');
    final resolved = baseUri.resolve(cleaned);
    if (webUrl(resolved.toString()) == null) continue;
    final direct = weiboImagesFromInlineUri(resolved);
    if (direct.isNotEmpty) return (images: direct, nextUri: null);
    if (_isAllowedInlineRedirectHost(resolved)) {
      return (images: const <PostImage>[], nextUri: resolved);
    }
  }

  // Avoid mistaking previews or video posters on ordinary posts for albums.
  if (baseUri.host != 'photo.weibo.com' && baseUri.host != 't.cn') {
    return (images: const <PostImage>[], nextUri: null);
  }
  final images = <String, PostImage>{};
  void add(PostImage image) => images.putIfAbsent(image.viewerUrl, () => image);
  for (final match
      in _sinaImagePattern.allMatches(body.replaceAll(r'\/', '/'))) {
    final url = imageUrl(match[0]);
    if (url == null || _isUiAssetImageUrl(url)) continue;
    weiboImagesFromInlineUri(Uri.parse(url)).forEach(add);
  }
  for (final match in _embeddedPicIdPattern.allMatches(body)) {
    final url = encodeWeiboMultiPicUri([match[1]!]);
    if (url != null) weiboImagesFromInlineUri(Uri.parse(url)).forEach(add);
  }
  if (images.isEmpty) {
    final og = _ogImagePattern.firstMatch(body);
    final url = imageUrl(og?.group(1)?.replaceAll('&amp;', '&'));
    if (url != null && !_isUiAssetImageUrl(url)) {
      weiboImagesFromInlineUri(Uri.parse(url)).forEach(add);
    }
  }
  return (images: images.values.toList(), nextUri: null);
}

bool _isUiAssetImageUrl(String url) {
  final lower = url.toLowerCase();
  return lower.contains('avatar') ||
      lower.contains('favicon') ||
      lower.contains('emoticon') ||
      lower.contains('/face/') ||
      lower.contains('/default_') ||
      lower.contains('timeline_card_small');
}

Future<List<PostImage>> _resolveImageLinkRedirect(Uri uri) async {
  const timeout = Duration(seconds: 8);
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    var current = uri.replace(scheme: 'https');
    final seen = <Uri>{};
    for (var hop = 0; hop < 5; hop++) {
      final direct = weiboImagesFromInlineUri(current);
      if (direct.isNotEmpty) return direct;
      if (!seen.add(current)) return const [];
      final request = await client.getUrl(current).timeout(timeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.refererHeader, 'https://m.weibo.cn/');
      request.headers
          .set(HttpHeaders.userAgentHeader, WeiboSite.mobileUserAgent);
      request.headers
          .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
      final response = await request.close().timeout(timeout);
      Future<void> discard() =>
          response.listen((_) {}).cancel().then<void>((_) {}, onError: (_) {});
      if (response.statusCode == HttpStatus.ok) {
        if (response.headers.contentType?.primaryType == 'image') {
          unawaited(discard());
          final url = current.toString();
          return [
            PostImage(thumbnailUrl: url, fullUrl: url).withLargeFallback()
          ];
        }
        final subtype = response.headers.contentType?.subType.toLowerCase();
        if (subtype == null || subtype == 'html' || subtype == 'plain') {
          final body = await _readInlineHtmlSnippet(response);
          final extracted = _extractImagesOrRedirectFromHtml(body, current);
          if (extracted.images.isNotEmpty) return extracted.images;
          if (extracted.nextUri != null) {
            current = extracted.nextUri!.replace(scheme: 'https');
            continue;
          }
          return const [];
        }
        unawaited(discard());
        return const [];
      }
      if (!_redirectStatusCodes.contains(response.statusCode)) {
        unawaited(discard());
        return const [];
      }
      final location = response.headers.value(HttpHeaders.locationHeader);
      unawaited(discard());
      if (location == null) return const [];
      final resolvedNext = current.resolve(location);
      if (webUrl(resolvedNext.toString()) == null) return const [];
      final unwrapped = unwrapWeiboInlineRedirectUrl(resolvedNext.toString());
      final next = unwrapped != null
          ? (Uri.tryParse(unwrapped) ?? resolvedNext)
          : resolvedNext;
      final directNext = weiboImagesFromInlineUri(next);
      if (directNext.isNotEmpty) return directNext;
      if (!_isAllowedInlineRedirectHost(next)) return const [];
      current = next.replace(scheme: 'https');
    }
  } on Exception {
    return const [];
  } finally {
    client.close(force: true);
  }
  return const [];
}
