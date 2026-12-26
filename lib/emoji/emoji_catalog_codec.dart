final _imageExtension =
    RegExp(r'\.(png|gif|webp|jpe?g)$', caseSensitive: false);

abstract final class EmojiCatalogCodec {
  // The archived mobile picker inserts this one code without brackets.
  static final tokenPattern = RegExp(r'\[[^\[\]\r\n]{1,32}\]|→_→');
  static bool isToken(Object? value) {
    if (value is! String) return false;
    final match = tokenPattern.matchAsPrefix(value);
    return match != null && match.end == value.length;
  }

  /// Accept only CDN image paths used for Weibo emoji, with no URL credentials.
  static String? allowedUrl(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.length > 512) return null;
    final uri =
        Uri.tryParse(trimmed.startsWith('//') ? 'https:$trimmed' : trimmed);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.hasPort ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty ||
        !_imageExtension.hasMatch(uri.path)) {
      return null;
    }
    final host = uri.host;
    final path = uri.path;
    final hasEmojiSegment = path.contains('/emoticon/') ||
        path.contains('/expression/') ||
        path.contains('/face/');
    final allowed = switch (host) {
      'face.t.sinajs.cn' => true,
      'h5.sinaimg.cn' => path.startsWith('/m/emoticon/') || hasEmojiSegment,
      'img.t.sinajs.cn' => hasEmojiSegment,
      _ => (host.endsWith('.sinaimg.cn') || host.endsWith('.sinajs.cn')) &&
          hasEmojiSegment,
    };
    return allowed ? uri.replace(scheme: 'https').toString() : null;
  }

  static void collectEmojiRows(
    Object? node,
    List<Map<Object?, Object?>> out, {
    int depth = 0,
  }) {
    if (depth > 8 || node == null) return;
    if (node is List) {
      for (final item in node) {
        collectEmojiRows(item, out, depth: depth + 1);
      }
      return;
    }
    if (node is Map) {
      if (isToken(node['phrase'] ?? node['value'])) {
        out.add(node);
        return;
      }
      for (final value in node.values) {
        collectEmojiRows(value, out, depth: depth + 1);
      }
    }
  }

  static String? optionalCategoryName(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    return trimmed.length <= 40 ? trimmed : trimmed.substring(0, 40);
  }

  static ({
    Map rawGroups,
    Object? zhGroups,
    Object? enGroups,
    Map data,
    Map<String, String> enCategoryByToken,
    Map<String, String> enCategoryByUrl,
  })? desktopGroups(Map<String, dynamic> response, String? languageCode) {
    if (response['ok'] != 1 &&
        response['ok'] != true &&
        response['ok'] != '1') {
      return null;
    }
    final data = response['data'];
    final emoticon = data is Map ? data['emoticon'] : null;
    if (emoticon is! Map || emoticon.isEmpty) return null;

    final zhGroups = emoticon['ZH_CN'] ??
        emoticon['zh_cn'] ??
        emoticon['ZH_TW'] ??
        emoticon['zh_tw'];
    final enGroups = emoticon['EN'] ??
        emoticon['en'] ??
        emoticon['EN_US'] ??
        emoticon['en_us'];
    final preferEn =
        languageCode != null && languageCode.toLowerCase().startsWith('en');

    final enCategoryByToken = <String, String>{};
    final enCategoryByUrl = <String, String>{};
    if (enGroups is Map && enGroups.isNotEmpty) {
      final rows = <Map<Object?, Object?>>[];
      for (final group in enGroups.entries) {
        if (group.key == '仅解析') continue;
        final enCategory = optionalCategoryName(group.key);
        if (enCategory == null) continue;
        rows.clear();
        collectEmojiRows(group.value, rows);
        for (final row in rows) {
          final rawToken = row['phrase'] ?? row['value'];
          if (isToken(rawToken)) {
            enCategoryByToken.putIfAbsent(rawToken as String, () => enCategory);
          }
          final url = allowedUrl(row['url'] ?? row['icon']);
          if (url != null) {
            enCategoryByUrl.putIfAbsent(url, () => enCategory);
          }
        }
      }
    }

    Object? rawGroups = preferEn && enGroups is Map && enGroups.isNotEmpty
        ? enGroups
        : (zhGroups ??
            (enGroups is Map && enGroups.isNotEmpty ? enGroups : null));
    if (rawGroups is! Map) {
      if (emoticon.values.any((value) => value is List)) {
        rawGroups = emoticon;
      } else {
        rawGroups = emoticon.values.whereType<Map>().firstOrNull;
      }
    }
    if (rawGroups is! Map || rawGroups.isEmpty) return null;

    return (
      rawGroups: rawGroups,
      zhGroups: zhGroups,
      enGroups: enGroups,
      data: data as Map,
      enCategoryByToken: enCategoryByToken,
      enCategoryByUrl: enCategoryByUrl
    );
  }
}
