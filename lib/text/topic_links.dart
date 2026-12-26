import 'package:flutter/widgets.dart';

final _encodedBytes = RegExp(r'(?:%[0-9A-Fa-f]{2})+');

final _containerQuery = RegExp(r'q=([^&]+)');

class TopicLinkScope extends InheritedWidget {
  const TopicLinkScope({
    super.key,
    required this.onOpen,
    required super.child,
  });

  final ValueChanged<String> onOpen;

  static ValueChanged<String>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TopicLinkScope>()?.onOpen;

  @override
  bool updateShouldNotify(TopicLinkScope oldWidget) =>
      oldWidget.onOpen != onOpen;
}

/// Extracts a searchable Weibo `#topic#` or keyword query from an ordinary
/// topic/search URL so tapping it can open the native search page.
String? weiboTopicQueryFromUri(Uri? uri) {
  if (uri == null) return null;
  try {
    return _extractWeiboTopicQuery(uri);
  } on ArgumentError {
    return null;
  } on FormatException {
    return null;
  }
}

String _safeDecodePercent(String value) {
  if (!value.contains('%')) return value;
  return value.replaceAllMapped(
    _encodedBytes,
    (match) {
      final encoded = match[0]!;
      try {
        return Uri.decodeComponent(encoded);
      } on ArgumentError {
        return encoded;
      } on FormatException {
        return encoded;
      }
    },
  );
}

String? _extractWeiboTopicQuery(Uri uri) {
  if (!const {'http', 'https'}.contains(uri.scheme) ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  if (uri.hasPort && uri.port != (uri.scheme == 'https' ? 443 : 80)) {
    return null;
  }
  final host = uri.host;
  if (host == 's.weibo.com' && uri.path.startsWith('/weibo')) {
    final q = uri.queryParameters['q']?.trim();
    if (q != null && q.isNotEmpty) return q;
    final segments = uri.pathSegments;
    if (segments.length >= 2 && segments.first == 'weibo') {
      final raw = _safeDecodePercent(segments[1]).trim();
      if (raw.isNotEmpty) return raw;
    }
    return null;
  }
  if (const {'m.weibo.cn', 'weibo.com', 'www.weibo.com'}.contains(host)) {
    final path = uri.path;
    if (path == '/k' || path.startsWith('/k/')) {
      final segments = uri.pathSegments;
      final raw = segments.length >= 2
          ? _safeDecodePercent(segments.length == 2
                  ? segments[1]
                  : segments.skip(1).join('/'))
              .trim()
          : '';
      if (raw.isNotEmpty) {
        return raw.startsWith('#') && raw.endsWith('#') ? raw : '#$raw#';
      }
    }
    if (path == '/search' || path == '/n') {
      final parameters = uri.queryParameters;
      final q = parameters['q']?.trim();
      if (q != null && q.isNotEmpty) return q;
      final cid = parameters['containerid'] ?? '';
      if (cid.startsWith('231522')) {
        final match = _containerQuery.firstMatch(cid);
        if (match != null) {
          final decoded = _safeDecodePercent(match[1]!).trim();
          if (decoded.isNotEmpty) return decoded;
        }
      }
    }
  }
  return null;
}

bool isWeiboTopicSearchUri(Uri? uri) => weiboTopicQueryFromUri(uri) != null;
