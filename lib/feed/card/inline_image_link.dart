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
  PostImage? resolvedImage = _directInlinePostImage(uri);
  if (resolvedImage == null) {
    final unwrapped = unwrapWeiboInlineRedirectUrl(uri.toString());
    final initial = unwrapped != null ? (Uri.tryParse(unwrapped) ?? uri) : uri;
    resolvedImage = _directInlinePostImage(initial);
    if (resolvedImage == null &&
        (initial.host == 't.cn' || isPostImageLink(initial))) {
      resolvedImage = await _resolveImageLinkRedirect(initial);
    } else if (resolvedImage == null) {
      final url = initial.toString();
      resolvedImage =
          PostImage(thumbnailUrl: url, fullUrl: url).withLargeFallback();
    }
  }
  if (!context.mounted ||
      route?.isCurrent == false ||
      stillActive?.call() == false) {
    return;
  }
  if (resolvedImage == null) {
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
  final image = resolvedImage;
  unawaited(Navigator.of(context).push(MediaViewerRoute<void>(
    builder: (_) => ImageViewer(
      images: [image],
      initialIndex: 0,
    ),
  )));
}

PostImage? _directInlinePostImage(Uri uri) {
  final unwrapped = unwrapWeiboInlineRedirectUrl(uri.toString());
  final target = unwrapped != null ? (Uri.tryParse(unwrapped) ?? uri) : uri;
  if (isPostImageUrl(target) && target.host != 't.cn') {
    final url = target.toString();
    return PostImage(thumbnailUrl: url, fullUrl: url).withLargeFallback();
  }
  final picId = extractWeiboPicIdFromUri(target);
  if (picId != null) {
    return weiboImageFromPicId(picId);
  }
  return null;
}

bool _isAllowedInlineRedirectHost(Uri uri) {
  if (uri.hasPort) return false;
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

({PostImage? image, Uri? nextUri}) _extractImageOrRedirectFromHtml(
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
    final direct = _directInlinePostImage(resolved);
    if (direct != null) return (image: direct, nextUri: null);
    if (_isAllowedInlineRedirectHost(resolved)) {
      return (image: null, nextUri: resolved);
    }
  }

  // 2. Check og:image / sinaimg.cn image assets in HTML (skipping icons/avatars).
  final ogImage = _ogImagePattern.firstMatch(body);
  if (ogImage != null) {
    final candidate = imageUrl(ogImage.group(1)?.replaceAll('&amp;', '&'));
    if (candidate != null && !_isUiAssetImageUrl(candidate)) {
      return (
        image: PostImage(thumbnailUrl: candidate, fullUrl: candidate)
            .withLargeFallback(),
        nextUri: null,
      );
    }
  }

  final sinaImgMatches =
      _sinaImagePattern.allMatches(body.replaceAll(r'\/', '/'));
  for (final m in sinaImgMatches) {
    final candidate = imageUrl(m[0]);
    if (candidate != null && !_isUiAssetImageUrl(candidate)) {
      return (
        image: PostImage(thumbnailUrl: candidate, fullUrl: candidate)
            .withLargeFallback(),
        nextUri: null,
      );
    }
  }

  // 3. Check embedded pic_id / pid in JSON blobs on photo.weibo.com pages.
  final picIdMatch = _embeddedPicIdPattern.firstMatch(body);
  if (picIdMatch != null) {
    final direct = weiboImageFromPicId(picIdMatch.group(1)!);
    if (direct != null) return (image: direct, nextUri: null);
  }
  return (image: null, nextUri: null);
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

Future<PostImage?> _resolveImageLinkRedirect(Uri uri) async {
  const timeout = Duration(seconds: 8);
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    var current = uri.replace(scheme: 'https');
    final seen = <Uri>{};
    for (var hop = 0; hop < 5; hop++) {
      final direct = _directInlinePostImage(current);
      if (direct != null) return direct;
      if (!seen.add(current)) return null;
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
          return PostImage(thumbnailUrl: url, fullUrl: url).withLargeFallback();
        }
        final subtype = response.headers.contentType?.subType.toLowerCase();
        if (subtype == null || subtype == 'html' || subtype == 'plain') {
          final body = await _readInlineHtmlSnippet(response);
          final extracted = _extractImageOrRedirectFromHtml(body, current);
          if (extracted.image != null) return extracted.image;
          if (extracted.nextUri != null) {
            current = extracted.nextUri!.replace(scheme: 'https');
            continue;
          }
          return null;
        }
        unawaited(discard());
        return null;
      }
      if (!_redirectStatusCodes.contains(response.statusCode)) {
        unawaited(discard());
        return null;
      }
      final location = response.headers.value(HttpHeaders.locationHeader);
      unawaited(discard());
      if (location == null) return null;
      final resolvedNext = current.resolve(location);
      if (webUrl(resolvedNext.toString()) == null) return null;
      final unwrapped = unwrapWeiboInlineRedirectUrl(resolvedNext.toString());
      final next = unwrapped != null
          ? (Uri.tryParse(unwrapped) ?? resolvedNext)
          : resolvedNext;
      final directNext = _directInlinePostImage(next);
      if (directNext != null) return directNext;
      if (!_isAllowedInlineRedirectHost(next)) return null;
      current = next.replace(scheme: 'https');
    }
  } on Exception {
    return null;
  } finally {
    client.close(force: true);
  }
  return null;
}
