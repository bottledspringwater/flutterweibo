import 'dart:convert';

class EmojiEntry {
  const EmojiEntry._(this.url, this.visible, this.asset, [this.category]);
  final String url;
  final bool visible;
  final String? asset;
  final String? category;
}

class EmojiCatalog {
  EmojiCatalog._(Map<String, EmojiEntry> entries, {this.updatedAt})
      : entries = Map.unmodifiable(entries);

  static final empty = EmojiCatalog._({});
  static const maxEntries = 4000;
  // The archived mobile picker inserts this one code without brackets.
  static final _token = RegExp(r'\[[^\[\]\r\n]{1,32}\]|→_→');
  static final _asset = RegExp(r'^assets/weibo_emoji/[a-f0-9]{64}\.png$');
  final Map<String, EmojiEntry> entries;
  final DateTime? updatedAt;

  static const _bundledGroups = {
    'default': '常用',
    'others': '其他',
    'movies': '影视',
    'doraemon': '哆啦A梦',
    'lxh': '罗小黑',
    'emoji': 'Emoji',
  };

  Map<String, List<String>> get pickerGroups {
    final groups = <String, List<String>>{};
    for (final item in entries.entries) {
      final emoji = item.value;
      if (!emoji.visible) continue;
      final path = Uri.parse(emoji.url).pathSegments;
      final category = emoji.category ??
          (path.length > 1 ? _bundledGroups[path[path.length - 2]] : null) ??
          '常用';
      (groups[category] ??= []).add(item.key);
    }
    return groups;
  }

  static bool isToken(Object? value) {
    if (value is! String) return false;
    final match = _token.matchAsPrefix(value);
    return match != null && match.end == value.length;
  }

  /// Accept only CDN image paths used for Weibo emoji, with no URL credentials.
  static String? allowedUrl(Object? value) {
    if (value is! String || value.length > 512) return null;
    final uri = Uri.tryParse(value.startsWith('//') ? 'https:$value' : value);
    if (uri == null ||
        !['https', 'http'].contains(uri.scheme) ||
        uri.hasPort ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty ||
        !RegExp(r'\.(png|gif|webp|jpe?g)$', caseSensitive: false)
            .hasMatch(uri.path)) {
      return null;
    }
    final path = uri.path;
    final allowed = switch (uri.host) {
      'h5.sinaimg.cn' => path.startsWith('/m/emoticon/icon/'),
      'face.t.sinajs.cn' => path.startsWith('/t4/appstyle/expression/'),
      'img.t.sinajs.cn' => path.startsWith('/t4/appstyle/expression/') ||
          path.startsWith('/t6/style/images/face/'),
      _ => false,
    };
    return allowed ? uri.replace(scheme: 'https').toString() : null;
  }

  static EmojiCatalog? decode(String encoded) {
    try {
      final data = jsonDecode(encoded);
      if (data is! Map || data['version'] != 1) return null;
      final rows = data['entries'];
      if (rows is! List || rows.length > maxEntries) return null;
      final entries = <String, EmojiEntry>{};
      for (final row in rows) {
        if (row is! Map || !isToken(row['token'])) continue;
        final url = allowedUrl(row['url']);
        if (url == null) continue;
        final asset = row['asset'];
        final category = row['category'];
        entries[row['token'] as String] = EmojiEntry._(
          url,
          row['visible'] == true,
          asset is String && _asset.hasMatch(asset) ? asset : null,
          category is String && category.isNotEmpty && category.length <= 40
              ? category
              : null,
        );
      }
      if (entries.isEmpty) return null;
      final time = data['updatedAt'];
      return EmojiCatalog._(entries,
          updatedAt: time is String ? DateTime.tryParse(time) : null);
    } on FormatException {
      return null;
    }
  }

  String encode() => jsonEncode({
        'version': 1,
        if (updatedAt != null)
          'updatedAt': updatedAt!.toUtc().toIso8601String(),
        'entries': [
          for (final item in entries.entries)
            {
              'token': item.key,
              'url': item.value.url,
              'visible': item.value.visible,
              if (item.value.category case final category?)
                'category': category,
            },
        ],
      });

  EmojiCatalog restore(EmojiCatalog cache) {
    final merged = <String, EmojiEntry>{
      for (final item in entries.entries)
        item.key: cache.updatedAt == null
            ? item.value
            : EmojiEntry._(item.value.url, false, item.value.asset),
      for (final item in cache.entries.entries)
        item.key: EmojiEntry._(item.value.url, item.value.visible,
            entries[item.key]?.asset, item.value.category),
    };
    return merged.length <= maxEntries
        ? EmojiCatalog._(merged, updatedAt: cache.updatedAt)
        : this;
  }

  EmojiCatalog learn(Map<String, String> observed) {
    final additions = <String, EmojiEntry>{};
    for (final item in observed.entries) {
      if (entries.length + additions.length >= maxEntries) break;
      if (entries.containsKey(item.key) || !isToken(item.key)) continue;
      final url = allowedUrl(item.value);
      if (url != null) additions[item.key] = EmojiEntry._(url, false, null);
    }
    return additions.isEmpty
        ? this
        : EmojiCatalog._({...entries, ...additions}, updatedAt: updatedAt);
  }

  EmojiCatalog? updateDesktop(Map<String, dynamic> response, DateTime now) {
    if (response['ok'] != 1 && response['ok'] != true) return null;
    final data = response['data'];
    final emoticon = data is Map ? data['emoticon'] : null;
    final groups = emoticon is Map ? emoticon['ZH_CN'] : null;
    if (groups is! Map || groups.isEmpty) return null;

    final incoming = <String, EmojiEntry>{};
    for (final group in groups.entries) {
      final rows = group.value;
      final name = group.key;
      final category =
          name is String && name.isNotEmpty && name.length <= 40 ? name : null;
      if (rows is! List || rows.length > maxEntries) return null;
      for (final row in rows) {
        if (row is! Map || !isToken(row['phrase'])) continue;
        final token = row['phrase'] as String;
        final url = allowedUrl(row['url']) ?? entries[token]?.url;
        if (url == null) continue;
        final previous = incoming[token];
        final visible = name != '仅解析';
        incoming[token] = EmojiEntry._(
          previous?.url ?? url,
          visible || previous?.visible == true,
          entries[token]?.asset,
          previous?.category ?? (visible ? category : null),
        );
        if (incoming.length > maxEntries) return null;
      }
    }
    if (!incoming.values.any((entry) => entry.visible)) return null;
    final overrides = (data as Map)['emoticonRender'];
    if (overrides is Map) {
      if (overrides.length > maxEntries) return null;
      for (final item in overrides.entries) {
        if (!isToken(item.key)) continue;
        final url = allowedUrl(item.value);
        if (url == null) continue;
        final token = item.key as String;
        incoming[token] = EmojiEntry._(url, incoming[token]?.visible ?? false,
            entries[token]?.asset, incoming[token]?.category);
      }
    }
    final merged = <String, EmojiEntry>{
      for (final item in entries.entries)
        item.key: EmojiEntry._(item.value.url, false, item.value.asset),
      ...incoming,
    };
    return merged.length <= maxEntries
        ? EmojiCatalog._(merged, updatedAt: now)
        : null;
  }

  List<({String text, EmojiEntry? emoji})> segment(
    String text, {
    Map<String, String> observed = const {},
  }) {
    final segments = <({String text, EmojiEntry? emoji})>[];
    var offset = 0;
    for (final match in _token.allMatches(text)) {
      final token = match.group(0)!;
      final known = entries[token];
      final url = known == null ? allowedUrl(observed[token]) : null;
      final emoji =
          known ?? (url == null ? null : EmojiEntry._(url, false, null));
      if (emoji == null) continue;
      if (match.start > offset) {
        segments.add((text: text.substring(offset, match.start), emoji: null));
      }
      segments.add((text: token, emoji: emoji));
      offset = match.end;
    }
    if (offset < text.length) {
      segments.add((text: text.substring(offset), emoji: null));
    }
    return segments;
  }
}
