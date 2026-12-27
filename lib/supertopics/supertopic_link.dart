import 'package:flutter/widgets.dart';
import 'package:html/parser.dart' as html;

class SuperTopicLinkScope extends InheritedWidget {
  const SuperTopicLinkScope(
      {super.key, required this.onOpen, required super.child});
  final ValueChanged<String> onOpen;
  static ValueChanged<String>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SuperTopicLinkScope>()?.onOpen;
  @override
  bool updateShouldNotify(SuperTopicLinkScope oldWidget) =>
      oldWidget.onOpen != onOpen;
}

Map<String, String> parseSuperTopicLinks(String markup) {
  final links = <String, String>{};
  for (final anchor in html.parseFragment(markup).querySelectorAll('a[href]')) {
    final id = superTopicContainerId(anchor.attributes['href']);
    final label = anchor.text.trim();
    if (id != null && label.isNotEmpty) links[label] = id;
  }
  return Map.unmodifiable(links);
}

final _superTopicContainerPattern = RegExp(r'^100808[A-Za-z0-9_-]+$');
final _unsafeLinkChars = RegExp(r'[\x00-\x20\\]');

bool isSuperTopicContainer(String value) =>
    _superTopicContainerPattern.hasMatch(value);

/// Recognizes explicit supertopic page links, never ordinary #topic# links.
String? superTopicContainerId(Object? value) {
  if (value is! String || _unsafeLinkChars.hasMatch(value)) return null;
  final uri = Uri.tryParse(value.startsWith('//')
      ? 'https:$value'
      : value.startsWith('/')
          ? 'https://m.weibo.cn$value'
          : value);
  if (uri == null || uri.userInfo.isNotEmpty) return null;
  String? id;
  try {
    if (uri.queryParameters['lcardid']?.toLowerCase() == 'frompoi' ||
        uri.queryParameters['extparam']?.toLowerCase() == 'frompoi')
      return null;
    if (uri.scheme == 'sinaweibo' && uri.host == 'pageinfo') {
      id = uri.queryParameters['containerid'];
    } else if (['http', 'https'].contains(uri.scheme) &&
        (!uri.hasPort || uri.port == (uri.scheme == 'https' ? 443 : 80)) &&
        ['m.weibo.cn', 'weibo.com', 'www.weibo.com'].contains(uri.host)) {
      if (uri.path == '/p/index') id = uri.queryParameters['containerid'];
      if (uri.pathSegments.length == 2 &&
          ['p', 'page'].contains(uri.pathSegments.first)) {
        id ??= uri.pathSegments.last;
      }
    }
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
  return id != null &&
          !id.toLowerCase().contains('_-_lbs') &&
          isSuperTopicContainer(id)
      ? id
      : null;
}
