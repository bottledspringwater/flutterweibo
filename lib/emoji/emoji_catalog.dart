import 'dart:convert';

class EmojiEntry {
  const EmojiEntry._(
    this.url,
    this.visible,
    this.asset, [
    this.category,
    this.categoryEn,
  ]);
  final String url;
  final bool visible;
  final String? asset;
  final String? category;
  final String? categoryEn;
}

typedef EmojiThemeSection = ({String title, List<String> tokens});

class EmojiPickerSections {
  const EmojiPickerSections({
    required this.popular,
    required this.others,
    required this.themes,
    required this.more,
  });

  final List<String> popular;
  final List<String> others;
  final List<EmojiThemeSection> themes;
  final List<String> more;

  bool get isEmpty =>
      popular.isEmpty && others.isEmpty && themes.isEmpty && more.isEmpty;
}

class EmojiCatalog {
  EmojiCatalog._(Map<String, EmojiEntry> entries, {this.updatedAt})
      : entries = Map.unmodifiable(entries);

  static final empty = EmojiCatalog._({});
  static const maxEntries = 12000;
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

  static String? _bundledCategoryForUrl(String url) {
    final segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
    return segments.length > 1
        ? _bundledGroups[segments[segments.length - 2]]
        : null;
  }

  static String _normalizedUrl(String url) {
    final q = url.indexOf('?');
    final hash = url.indexOf('#');
    if (q >= 0 && (hash < 0 || q < hash)) return url.substring(0, q);
    return hash < 0 ? url : url.substring(0, hash);
  }

  static String _inner(String token) =>
      token.length >= 2 && token.startsWith('[') && token.endsWith(']')
          ? token.substring(1, token.length - 1)
          : token;

  static const _popularCategories = {
    'PC热门表情',
    '热门',
    '默认',
    '常用',
    'Default',
    'Popular'
  };
  static const _otherCategories = {
    '其他',
    '心情',
    'Emoji',
    'Other',
    'Others',
    'Mood'
  };
  static final _year = RegExp(r'^(20\d\d)_');
  EmojiPickerSections? _sectionsZh;
  EmojiPickerSections? _sectionsEn;

  EmojiPickerSections pickerSectionsFor({String? languageCode}) {
    if (languageCode?.toLowerCase().startsWith('en') == true) {
      return _sectionsEn ??= _buildSections(preferEn: true);
    }
    return _sectionsZh ??= _buildSections(preferEn: false);
  }

  EmojiPickerSections _buildSections({required bool preferEn}) {
    final popular = <String>[];
    final others = <String>[];
    final themes = <String, List<String>>{};
    final visibleUrls = <String>{};
    for (final MapEntry(key: token, value: emoji) in entries.entries) {
      if (!emoji.visible) continue;
      visibleUrls.add(_normalizedUrl(emoji.url));
      final zh = emoji.category ?? _bundledCategoryForUrl(emoji.url) ?? '常用';
      final display = preferEn && emoji.categoryEn?.isNotEmpty == true
          ? emoji.categoryEn!
          : zh;
      if (_popularCategories.contains(zh) ||
          _popularCategories.contains(display)) {
        popular.add(token);
      } else if (_otherCategories.contains(zh) ||
          _otherCategories.contains(display)) {
        others.add(token);
      } else {
        (themes[display] ??= []).add(token);
      }
    }
    return EmojiPickerSections(
      popular: List.unmodifiable(popular),
      others: List.unmodifiable(others),
      themes: List.unmodifiable([
        for (final group in themes.entries)
          (title: group.key, tokens: List<String>.unmodifiable(group.value)),
      ]),
      more: _moreTokens(visibleUrls, preferEn: preferEn),
    );
  }

  List<String> _moreTokens(Set<String> visibleUrls, {required bool preferEn}) {
    final aliases = <String, List<String>>{};
    for (final item in entries.entries) {
      if (item.value.visible) continue;
      final url = _normalizedUrl(item.value.url);
      if (!visibleUrls.contains(url)) (aliases[url] ??= []).add(item.key);
    }
    final ranked = <({String token, int year, int modern, int index})>[];
    for (final (index, group) in aliases.entries.indexed) {
      final token = group.value.firstWhere(
        (token) => _inner(token).codeUnits.every((c) => c < 128) == preferEn,
        orElse: () => group.value.first,
      );
      final url = group.key;
      final filename = url.substring(url.lastIndexOf('/') + 1);
      final year =
          int.tryParse(_year.firstMatch(filename)?.group(1) ?? '') ?? 0;
      final modern =
          filename.contains('_mobile') || url.contains('/m/emoticon/');
      ranked.add(
          (token: token, year: year, modern: modern ? 1 : 0, index: index));
    }
    ranked.sort((a, b) {
      if (a.year != b.year) return b.year.compareTo(a.year);
      if (a.modern != b.modern) return b.modern.compareTo(a.modern);
      return a.index.compareTo(b.index);
    });
    return List.unmodifiable(ranked.map((item) => item.token));
  }

  List<String> searchTokens(String query, {String? languageCode}) {
    final q = query
        .trim()
        .replaceAll('[', '')
        .replaceAll(']', '')
        .trim()
        .toLowerCase();
    if (q.isEmpty) return const [];
    // Ordered buckets preserve catalog order within each tier and visibility.
    final buckets = List.generate(8, (_) => <String>[]);
    bool matches(String? category) =>
        category?.toLowerCase().contains(q) == true;
    for (final MapEntry(key: token, value: emoji) in entries.entries) {
      final inner = _inner(token).toLowerCase();
      final int tier;
      if (inner == q) {
        tier = 0;
      } else if (inner.startsWith(q)) {
        tier = 1;
      } else if (inner.contains(q)) {
        tier = 2;
      } else if (matches(emoji.category) ||
          matches(emoji.categoryEn) ||
          matches(_bundledCategoryForUrl(emoji.url))) {
        tier = 3;
      } else {
        continue;
      }
      buckets[tier * 2 + (emoji.visible ? 0 : 1)].add(token);
    }
    final seen = <String>{};
    return [
      for (final bucket in buckets)
        for (final token in bucket)
          if (seen.add(_normalizedUrl(entries[token]!.url))) token,
    ];
  }

  Map<String, List<String>> get pickerGroups => pickerGroupsFor();

  Map<String, List<String>> pickerGroupsFor({String? languageCode}) {
    final preferEn =
        languageCode != null && languageCode.toLowerCase().startsWith('en');
    final groups = <String, List<String>>{};
    for (final item in entries.entries) {
      final emoji = item.value;
      if (!emoji.visible) continue;
      final enCategory = preferEn ? emoji.categoryEn : null;
      final category = (enCategory != null && enCategory.isNotEmpty)
          ? enCategory
          : (emoji.category ?? _bundledCategoryForUrl(emoji.url) ?? '常用');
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
    if (value is! String) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.length > 512) return null;
    final uri =
        Uri.tryParse(trimmed.startsWith('//') ? 'https:$trimmed' : trimmed);
    if (uri == null ||
        !['https', 'http'].contains(uri.scheme) ||
        uri.hasPort ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty ||
        !RegExp(r'\.(png|gif|webp|jpe?g)$', caseSensitive: false)
            .hasMatch(uri.path)) {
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

  static EmojiCatalog? decode(String encoded) {
    try {
      final data = jsonDecode(encoded);
      if (data is! Map || data['version'] != 1) return null;
      final rows = data['entries'];
      if (rows is! List) return null;
      final entries = <String, EmojiEntry>{};
      for (final row in rows) {
        if (entries.length >= maxEntries) break;
        if (row is! Map || !isToken(row['token'])) continue;
        final url = allowedUrl(row['url']);
        if (url == null) continue;
        final asset = row['asset'];
        final category = row['category'];
        final categoryEn = row['categoryEn'];
        entries[row['token'] as String] = EmojiEntry._(
          url,
          row['visible'] == true,
          asset is String && _asset.hasMatch(asset) ? asset : null,
          category is String && category.isNotEmpty && category.length <= 40
              ? category
              : null,
          categoryEn is String &&
                  categoryEn.isNotEmpty &&
                  categoryEn.length <= 40
              ? categoryEn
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
              if (item.value.categoryEn case final categoryEn?)
                'categoryEn': categoryEn,
            },
        ],
      });

  static EmojiEntry _preserveBundled(EmojiEntry bundled, EmojiEntry? remote) =>
      EmojiEntry._(
        remote?.url ?? bundled.url,
        bundled.visible,
        bundled.asset,
        bundled.category ??
            remote?.category ??
            _bundledCategoryForUrl(bundled.url) ??
            '常用',
        bundled.categoryEn ?? remote?.categoryEn,
      );

  EmojiCatalog restore(EmojiCatalog cache) {
    final merged = <String, EmojiEntry>{};
    for (final item in cache.entries.entries) {
      if (!item.value.visible) continue;
      if (merged.length >= maxEntries) break;
      merged[item.key] = EmojiEntry._(
        item.value.url,
        true,
        entries[item.key]?.asset,
        item.value.category,
        item.value.categoryEn,
      );
    }
    for (final item in entries.entries) {
      if (item.value.asset == null || merged.containsKey(item.key)) continue;
      if (merged.length >= maxEntries) break;
      merged[item.key] = cache.updatedAt == null || item.value.visible
          ? _preserveBundled(item.value, cache.entries[item.key])
          : EmojiEntry._(item.value.url, false, item.value.asset);
    }
    for (final item in cache.entries.entries) {
      if (merged.containsKey(item.key)) continue;
      if (merged.length >= maxEntries) break;
      merged[item.key] = EmojiEntry._(
        item.value.url,
        item.value.visible,
        entries[item.key]?.asset,
        item.value.category,
        item.value.categoryEn,
      );
    }
    for (final item in entries.entries) {
      if (merged.containsKey(item.key)) continue;
      if (merged.length >= maxEntries) break;
      merged[item.key] = cache.updatedAt == null
          ? item.value
          : EmojiEntry._(item.value.url, false, item.value.asset);
    }
    return EmojiCatalog._(merged, updatedAt: cache.updatedAt);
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

  static void _collectEmojiRows(
    Object? node,
    List<Map<Object?, Object?>> out, {
    int depth = 0,
  }) {
    if (depth > 8 || node == null) return;
    if (node is List) {
      for (final item in node) {
        _collectEmojiRows(item, out, depth: depth + 1);
      }
      return;
    }
    if (node is Map) {
      if (isToken(node['phrase'] ?? node['value'])) {
        out.add(node);
        return;
      }
      for (final value in node.values) {
        _collectEmojiRows(value, out, depth: depth + 1);
      }
    }
  }

  static String? _optionalCategoryName(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    return trimmed.length <= 40 ? trimmed : trimmed.substring(0, 40);
  }

  EmojiCatalog? updateDesktop(
    Map<String, dynamic> response,
    DateTime now, {
    String? languageCode,
  }) {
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
      for (final group in enGroups.entries) {
        if (group.key == '仅解析') continue;
        final enCategory = _optionalCategoryName(group.key);
        if (enCategory == null) continue;
        final rows = <Map<Object?, Object?>>[];
        _collectEmojiRows(group.value, rows);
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

    final incoming = <String, EmojiEntry>{};
    for (final group in rawGroups.entries) {
      if (group.key == '仅解析') continue;
      final category = _optionalCategoryName(group.key) ?? '常用';
      final rows = <Map<Object?, Object?>>[];
      _collectEmojiRows(group.value, rows);
      for (final row in rows) {
        final rawToken = row['phrase'] ?? row['value'];
        if (!isToken(rawToken)) continue;
        final token = rawToken as String;
        final url =
            allowedUrl(row['url'] ?? row['icon']) ?? entries[token]?.url;
        if (url == null) continue;
        final previous = incoming[token];
        if (previous == null && incoming.length >= maxEntries) continue;
        final rowCatEn =
            _optionalCategoryName(row['categoryEn'] ?? row['category_en']);
        final categoryEn = previous?.categoryEn ??
            (identical(rawGroups, enGroups)
                ? category
                : (rowCatEn ??
                    enCategoryByToken[token] ??
                    enCategoryByUrl[url]));
        incoming[token] = EmojiEntry._(
          previous?.url ?? url,
          true,
          entries[token]?.asset,
          previous?.category ?? category,
          categoryEn,
        );
      }
    }
    if (!incoming.values.any((entry) => entry.visible)) return null;

    final overrides = (data as Map)['emoticonRender'];
    if (overrides is Map) {
      for (final item in overrides.entries) {
        if (!isToken(item.key)) continue;
        final rawUrl = item.value is Map
            ? ((item.value as Map)['url'] ?? (item.value as Map)['icon'])
            : item.value;
        final url = allowedUrl(rawUrl);
        if (url == null) continue;
        final token = item.key as String;
        final existing = incoming[token];
        if (existing == null && incoming.length >= maxEntries) continue;
        incoming[token] = EmojiEntry._(
          url,
          existing?.visible ?? false,
          entries[token]?.asset,
          existing?.category,
          existing?.categoryEn,
        );
      }
    }

    final parseOnlySources = <Map>[
      rawGroups,
      if (zhGroups is Map && !identical(zhGroups, rawGroups)) zhGroups,
    ];
    for (final sourceMap in parseOnlySources) {
      for (final group in sourceMap.entries) {
        final isParseOnly =
            group.key == '仅解析' || !identical(sourceMap, rawGroups);
        if (!isParseOnly) continue;
        final rows = <Map<Object?, Object?>>[];
        _collectEmojiRows(group.value, rows);
        for (final row in rows) {
          if (incoming.length >= maxEntries) break;
          final rawToken = row['phrase'] ?? row['value'];
          if (!isToken(rawToken)) continue;
          final token = rawToken as String;
          if (incoming.containsKey(token)) continue;
          final url =
              allowedUrl(row['url'] ?? row['icon']) ?? entries[token]?.url;
          if (url == null) continue;
          incoming[token] = EmojiEntry._(url, false, entries[token]?.asset);
        }
      }
    }

    final merged = <String, EmojiEntry>{};
    for (final item in incoming.entries) {
      if (!item.value.visible) continue;
      if (merged.length >= maxEntries) break;
      merged[item.key] = item.value;
    }
    for (final item in entries.entries) {
      if (item.value.asset == null || merged.containsKey(item.key)) continue;
      if (merged.length >= maxEntries) break;
      final remote = incoming[item.key];
      merged[item.key] = item.value.visible
          ? _preserveBundled(item.value, remote)
          : EmojiEntry._(
              remote?.url ?? item.value.url, false, item.value.asset);
    }
    for (final item in incoming.entries) {
      if (merged.containsKey(item.key)) continue;
      if (merged.length >= maxEntries) break;
      merged[item.key] = item.value;
    }
    for (final item in entries.entries) {
      if (merged.containsKey(item.key)) continue;
      if (merged.length >= maxEntries) break;
      merged[item.key] = EmojiEntry._(item.value.url, false, null);
    }
    return EmojiCatalog._(merged, updatedAt: now);
  }

  List<({String text, EmojiEntry? emoji})> segment(
    String text, {
    Map<String, String> observed = const {},
  }) {
    if (!text.contains('[') && !text.contains('→_→')) {
      return text.isEmpty ? const [] : [(text: text, emoji: null)];
    }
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
