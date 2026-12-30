/// Official article (ttarticle) loading as HTML, with detail-JSON fallbacks.
/// Only the desktop origin receives session cookies, and responses never
/// update the session.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import '../../feed/feed_data.dart';
import '../../performance/fast_patterns.dart';
import '../weibo_site.dart';
import 'transport_connection.dart';
import 'transport_policy.dart';

final _mobileUserAgent = RegExp(r'Mobile|iPhone|Android', caseSensitive: false);

const _articleGateHosts = {
  'passport.weibo.com',
  'visitor.passport.weibo.cn',
  'login.sina.com.cn',
  'media.weibo.cn',
  'm.weibo.cn',
};

const _articleBodyLimit = 4 * 1024 * 1024;

extension TransportArticleReads on TransportConnection {
  Future<String?> fetchArticleHtml(Uri uri) async {
    final id = articleIdFromUrl(uri);
    if (id == null || session.site != WeiboSite.desktop) return null;
    final generation = session.generation;
    if (!session.canOpenContent || session.restoreFailed) return null;
    if (!session.isReadyForRequests) {
      await session.restore();
      if (session.generation != generation ||
          session.restoreFailed ||
          !session.canOpenContent) {
        return null;
      }
    }
    final coordinator = this.coordinator;
    var acquired = false;
    try {
      await coordinator.acquire(
          checkCurrent: () => checkGeneration(generation));
      acquired = true;
      if (session.generation != generation ||
          session.restoreFailed ||
          !session.canOpenContent) return null;
      checkOpen();
      final snapshot = session.isReadyForRequests ? session.snapshot : null;
      final cookieHeader = snapshot?.cookieHeader ?? '';
      final rawUa = snapshot?.userAgent ?? '';
      final userAgent = rawUa.isNotEmpty && !_mobileUserAgent.hasMatch(rawUa)
          ? rawUa
          : WeiboSite.desktopUserAgent;
      var target = uri.host == 'weibo.com'
          ? uri.removeFragment().replace(scheme: 'https', port: 443)
          : Uri.https('weibo.com', '/ttarticle/p/show', {'id': id});
      var shouldTryDetailJson = false;
      String? fallbackHtml;
      for (var redirects = 0; redirects <= 2; redirects++) {
        if (session.generation != generation || coordinator.isRateLimited)
          return null;
        final request = await openRequest(client.getUrl(target), generation);
        request.headers.set(HttpHeaders.userAgentHeader, userAgent);
        request.headers.set(HttpHeaders.acceptHeader,
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8');
        request.headers
            .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
        applyBrowserHeaders(request.headers, userAgent, target,
            siteOriginUri(WeiboSite.desktop),
            navigation: true);
        final sentCookies =
            target.host == session.site.host && cookieHeader.isNotEmpty;
        if (sentCookies) {
          request.headers.set(HttpHeaders.cookieHeader, cookieHeader);
        }
        if (coordinator.isRateLimited) {
          request.abort();
          return null;
        }
        final response = await closeRequest(request);
        final limited = coordinator.scheduler.observeHttpLimit(response);
        if (session.generation != generation ||
            (limited && response.statusCode != 200)) {
          discardResponse(response);
          return null;
        }
        if (sentCookies) _checkArticleAuth(response, target, generation);
        if (isRedirectStatus(response.statusCode)) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          discardResponse(response);
          if (location == null || location.isEmpty) return null;
          final next = target.resolve(location);
          if (articleIdFromUrl(next) == id) {
            if (redirects == 2) return null;
            target = next.removeFragment().replace(scheme: 'https', port: 443);
            continue;
          }
          if (!_isWeiboArticleGateHost(next)) return null;
          shouldTryDetailJson = true;
          break;
        }
        if (response.statusCode != 200 ||
            response.headers.contentType?.mimeType != 'text/html') {
          discardResponse(response);
          shouldTryDetailJson = true;
          break;
        }
        final body = await readBody(response, limit: _articleBodyLimit);
        if (session.generation != generation) return null;
        if (body != null && _hasUsableArticleHtml(body)) {
          coordinator.noteSuccess();
          return body;
        }
        fallbackHtml = body;
        shouldTryDetailJson = true;
        break;
      }
      if (shouldTryDetailJson &&
          session.generation == generation &&
          !coordinator.isRateLimited) {
        final detail = await _getArticleDetailJson(
            id, generation, userAgent, cookieHeader);
        if (session.generation != generation) return null;
        return detail ?? fallbackHtml;
      }
      return null;
    } on FormatException {
      return null;
    } catch (_) {
      if (session.generation != generation) return null;
      rethrow;
    } finally {
      if (acquired) {
        coordinator.release();
        if (coordinator.isRateLimited) await coordinator.scheduler.persisted;
      }
    }
  }

  void _checkArticleAuth(
      HttpClientResponse response, Uri target, int generation) {
    final status = response.statusCode;
    final location = isRedirectStatus(status)
        ? response.headers.value(HttpHeaders.locationHeader)
        : null;
    if (status == 401 ||
        status == 403 ||
        (location != null &&
            _isWeiboArticleGateHost(target.resolve(location)))) {
      coordinator.invalidateIdentityCache();
      session.reportAuthenticationRejection(generation);
    }
  }

  Future<String?> _getArticleDetailJson(
      String id, int generation, String userAgent, String cookieHeader) async {
    final desktop =
        Uri.https('weibo.com', '/ttarticle/x/m/aj/detail', {'id': id});
    final card =
        Uri.https('card.weibo.com', '/article/m/aj/detail', {'id': id});
    final attempts = [
      (desktop, cookieHeader),
      if (cookieHeader.isNotEmpty) (desktop, ''),
      (card, ''),
    ];
    for (final (target, cookie) in attempts) {
      if (session.generation != generation || isRateLimited) return null;
      final isCard = target == card;
      try {
        final request = await openRequest(client.getUrl(target), generation);
        final referer = isCard
            ? Uri.https('card.weibo.com', '/article/m/show/id/$id')
            : Uri.https('weibo.com', '/ttarticle/x/m/show');
        request.headers
          ..set(HttpHeaders.userAgentHeader, userAgent)
          ..set(HttpHeaders.acceptHeader,
              isCard ? 'application/json' : 'application/json, text/plain, */*')
          ..set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage)
          ..set(HttpHeaders.refererHeader, referer.toString())
          ..set('X-Requested-With', 'XMLHttpRequest');
        applyBrowserHeaders(request.headers, userAgent, target, referer);
        if (cookie.isNotEmpty) {
          request.headers.set(HttpHeaders.cookieHeader, cookie);
        }
        if (coordinator.isRateLimited) {
          request.abort();
          return null;
        }
        final response = await closeRequest(request);
        final limited = coordinator.scheduler.observeHttpLimit(response);
        if (limited && response.statusCode != 200) {
          discardResponse(response);
          return null;
        }
        if (cookie.isNotEmpty && session.generation == generation) {
          _checkArticleAuth(response, target, generation);
        }
        if (session.generation != generation || response.statusCode != 200) {
          discardResponse(response);
        } else {
          final body = await readBody(response, limit: _articleBodyLimit);
          if (session.generation != generation) return null;
          Object? decoded;
          if (body != null && body.trimLeft().startsWith('{')) {
            try {
              decoded = jsonDecode(body);
            } on FormatException {
              decoded = null;
            }
          }
          if (decoded is Map<String, dynamic>) {
            final code = decoded['code'];
            final restricted = restrictedResponse(decoded) ||
                (decoded['errno'] == null &&
                    decoded['error_code'] == null &&
                    decoded['ok'] == null &&
                    code != null &&
                    code != 100000 &&
                    code != '100000' &&
                    restrictedResponse(
                        <String, dynamic>{...decoded, 'error_code': code}));
            if (restricted) {
              if (!limited) coordinator.noteRateLimit(null, true);
              return null;
            }
          }
          final data = decoded is Map<String, dynamic> &&
                  (decoded['code'] == '100000' || decoded['code'] == 100000) &&
                  decoded['data'] is Map
              ? asMap(decoded['data'])
              : null;
          final content = data?['content'];
          if (data != null &&
              (articleDetailIsLocked(data) ||
                  (content is String &&
                      _hasReadableArticleContent(
                          dom.Element.tag('div')..innerHtml = content)))) {
            coordinator.noteSuccess();
            return body;
          }
          if (limited) return null;
        }
      } on FormatException {
        // A gate can return HTML even for a JSON request.
      } on IOException {
        // The next public request may still succeed.
      } on TimeoutException {
        // Continue only while the original session is current.
      }
      if (coordinator.isRateLimited) return null;
    }
    return null;
  }
}

bool _isWeiboArticleGateHost(Uri uri) =>
    ((uri.scheme == 'https' && uri.port == 443) ||
        (uri.scheme == 'http' && uri.port == 80)) &&
    uri.userInfo.isEmpty &&
    _articleGateHosts.contains(uri.host);

bool _hasUsableArticleHtml(String body) {
  final document = html.parse(body);
  if (document.querySelector(
          '.paywall, .article-paywall, .artical_pay, .article_pay, .vip_article_pay, [data-paywall="true"]') !=
      null) {
    return false;
  }
  final vplus = document.querySelector('#vplus_payread');
  if (vplus != null &&
      weiboFlag(vplusPayreadData(document)['pay_status']) != true) {
    return false;
  }
  final root = document
          .querySelector('.WB_editor_iframe, .WB_editor_iframe_new') ??
      document.querySelector(
          '#article_content, .article-content, .article_content, .articalContent');
  return root != null && _hasReadableArticleContent(root);
}

bool _hasVisibleText(String text) {
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (!isWhitespaceChar(unit) &&
        (unit < 0x200b || unit > 0x200d) &&
        unit != 0xfeff) {
      return true;
    }
  }
  return false;
}

bool _hasVisibleDomText(dom.Element root) {
  final stack = <dom.Node>[root];
  while (stack.isNotEmpty) {
    final node = stack.removeLast();
    for (final child in node.nodes) {
      if (child is dom.Text) {
        if (_hasVisibleText(child.data)) return true;
      } else if (child.nodes.isNotEmpty) {
        stack.add(child);
      }
    }
  }
  return false;
}

bool _hasReadableArticleContent(dom.Element root) {
  for (final element in root.querySelectorAll(
      'script, style, iframe, noscript, button, [hidden], .artical_add_box, .DCI_v2')) {
    element.remove();
  }
  return _hasVisibleDomText(root) || root.querySelector('img') != null;
}
