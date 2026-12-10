import 'package:flutter/widgets.dart';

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
    RegExp(r'(?:%[0-9A-Fa-f]{2})+'),
    (match) {
      try {
        return Uri.decodeComponent(match[0]!);
      } on ArgumentError {
        return match[0]!;
      } on FormatException {
        return match[0]!;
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
  final host = uri.host.toLowerCase();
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
    if (uri.path == '/k' || uri.path.startsWith('/k/')) {
      final raw = uri.pathSegments.length >= 2
          ? _safeDecodePercent(uri.pathSegments.sublist(1).join('/')).trim()
          : '';
      if (raw.isNotEmpty) {
        return raw.startsWith('#') && raw.endsWith('#') ? raw : '#$raw#';
      }
    }
    if (uri.path == '/search' || uri.path == '/n') {
      final q = uri.queryParameters['q']?.trim();
      if (q != null && q.isNotEmpty) return q;
      final cid = uri.queryParameters['containerid'] ?? '';
      if (cid.startsWith('231522')) {
        final match = RegExp(r'q=([^&]+)').firstMatch(cid);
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
