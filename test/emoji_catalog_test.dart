import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/emoji/emoji_catalog.dart';
import 'package:flutterweibo/reading/media_cache.dart';

const newUrl = 'https://h5.sinaimg.cn/m/emoticon/icon/default/new.png';
const renderUrl = 'https://h5.sinaimg.cn/m/emoticon/icon/default/render.png';

void main() {
  final baseline = File('assets/weibo_emoji_baseline.json').readAsStringSync();

  test('baseline preserves render-only codes and bracketed text', () {
    final catalog = EmojiCatalog.decode(baseline)!;
    expect(catalog.entries.length, 308);
    expect(catalog.entries.values.where((entry) => entry.visible).length, 280);
    expect(catalog.entries.values.where((entry) => entry.asset != null).length,
        308);
    expect(catalog.entries['[宇航员]']?.visible, isFalse);
    expect(catalog.pickerGroups['常用'], contains('[微笑]'));
    expect(catalog.pickerGroups['常用'], isNot(contains('[宇航员]')));
    expect(catalog.pickerGroups.keys, containsAll(['常用', '其他', '影视']));
    expect(catalog.segment('→_→').single.emoji?.asset, isNotNull);
    final segments = catalog.segment('开头[宇航员][未知表情]🙂');
    expect(segments.map((part) => part.text).join(), '开头[宇航员][未知表情]🙂');
    expect(segments.where((part) => part.emoji != null).single.text, '[宇航员]');
  });

  test('desktop updates keep history and preserve bundled picker entries', () {
    final catalog = EmojiCatalog.decode(baseline)!;
    final now = DateTime.utc(2026, 11, 12);
    final updated = catalog.updateDesktop({
      'ok': 1,
      'data': {
        'emoticon': {
          'ZH_CN': {
            '常用': [
              {'phrase': '[新表情]', 'url': newUrl},
              {'phrase': '[外部图]', 'url': 'https://example.invalid/emoji.png'},
            ],
            '仅解析': [
              {'phrase': '[旧短码]', 'url': newUrl},
            ],
          },
        },
        'emoticonRender': {'[新表情]': renderUrl},
      },
    }, now)!;
    expect(updated.entries['[新表情]']?.url, renderUrl);
    expect(updated.entries['[新表情]']?.visible, isTrue);
    expect(updated.entries['[旧短码]']?.visible, isFalse);
    expect(updated.entries['[微笑]']?.url, catalog.entries['[微笑]']?.url);
    expect(updated.entries['[微笑]']?.visible, isTrue);
    expect(updated.entries['[微笑]']?.category, '常用');
    expect(updated.entries['[微笑]']?.asset, catalog.entries['[微笑]']!.asset);
    expect(updated.entries['[宇航员]']?.visible, isFalse);
    expect(updated.entries['[宇航员]']?.asset, isNotNull);
    expect(updated.entries['[外部图]'], isNull);
    final restored = EmojiCatalog.decode(updated.encode())!;
    expect(restored.updatedAt, now);
    expect(
        restored.pickerGroups['常用'], ['[新表情]', ...catalog.pickerGroups['常用']!]);
    expect(catalog.updateDesktop({'ok': 1, 'data': {}}, now), isNull);
  });

  test(
      'updateDesktop handles nested maps, sparse objects, metadata, query URLs, and emoticonRender maps',
      () {
    final catalog = EmojiCatalog.decode(baseline)!;
    final now = DateTime.utc(2026, 12, 9);
    const waUrl =
        'https://face.t.sinajs.cn/t4/appstyle/expression/ext/normal/e3/2018new_weixioa02_org.png?v=1';
    const gifUrl =
        'https://img.t.sinajs.cn/t6/style/images/face/a.gif?from=web';
    final updated = catalog.updateDesktop({
      'ok': 1,
      'data': {
        'emoticon': {
          'ZH_CN': {
            '': {
              'sub': [
                {'phrase': '[哇]', 'url': waUrl},
              ],
              'version': 2,
            },
            '小表情': {
              '0': {'value': '[期待]', 'icon': gifUrl},
              '2': {'phrase': '[祈祷]', 'url': waUrl},
            },
            '仅解析': {
              'nested': [
                {'phrase': '[旧解析]', 'url': waUrl},
              ],
            },
          },
        },
        'emoticonRender': {
          '[祈祷]': {'url': gifUrl},
          '[补丁]': waUrl,
        },
      },
    }, now)!;

    expect(updated.entries['[哇]']?.visible, isTrue);
    expect(updated.entries['[哇]']?.url, waUrl);
    expect(updated.entries['[哇]']?.category, '常用');
    expect(updated.entries['[期待]']?.visible, isTrue);
    expect(updated.entries['[期待]']?.url, gifUrl);
    expect(updated.entries['[祈祷]']?.url, gifUrl);
    expect(updated.entries['[祈祷]']?.visible, isTrue);
    expect(updated.entries['[补丁]']?.url, waUrl);
    expect(updated.entries['[补丁]']?.visible, isFalse);
    expect(updated.entries['[旧解析]']?.visible, isFalse);
    expect(updated.pickerGroups['常用']!.first, '[哇]');
    expect(updated.pickerGroups['小表情'], ['[期待]', '[祈祷]']);
  });

  test(
      'updateDesktop preserves visible and bundled emojis even when parse-only entries exceed 4000',
      () {
    final catalog = EmojiCatalog.decode(baseline)!;
    final now = DateTime.utc(2026, 12, 9);
    const waUrl =
        'https://face.t.sinajs.cn/t4/appstyle/expression/ext/normal/e3/2018new_weixioa02_org.png';
    final parseOnly = [
      for (var i = 0; i < 4500; i++) {'phrase': '[历史$i]', 'url': waUrl},
    ];
    final updated = catalog.updateDesktop({
      'ok': 1,
      'data': {
        'emoticon': {
          'ZH_CN': {
            '仅解析': parseOnly,
            '默认': [
              {'phrase': '[哇]', 'url': waUrl},
              {'phrase': '[淡淡的]', 'url': waUrl},
            ],
          },
        },
      },
    }, now)!;

    expect(updated.entries.length, lessThanOrEqualTo(EmojiCatalog.maxEntries));
    expect(updated.entries['[哇]']?.visible, isTrue);
    expect(updated.entries['[淡淡的]']?.visible, isTrue);
    expect(updated.pickerGroups['默认'], ['[哇]', '[淡淡的]']);
    // Bundled offline assets remain available even when parse-only list is huge.
    expect(updated.entries['[微笑]']?.visible, isTrue);
    expect(updated.entries['[微笑]']?.category, '常用');
    expect(updated.entries['[微笑]']?.asset, catalog.entries['[微笑]']!.asset);
    expect(updated.entries['[宇航员]']?.visible, isFalse);
    expect(updated.entries['[宇航员]']?.asset, isNotNull);
  });

  test('restore repairs demoted mobile classics in dated caches', () {
    final bundled = EmojiCatalog.decode(baseline)!;
    final cache = EmojiCatalog.empty.updateDesktop({
      'ok': 1,
      'data': {
        'emoticon': {
          '默认': [
            {'phrase': '[新表情]', 'url': newUrl}
          ],
          '仅解析': [
            for (final token in ['[噢耶]', '[大毛微笑]', '→_→'])
              {'phrase': token, 'url': renderUrl},
          ],
        },
      },
    }, DateTime.utc(2026))!;
    final restored = bundled.restore(cache);
    for (final token in ['[噢耶]', '[大毛微笑]', '→_→']) {
      expect(restored.entries[token]!.visible, isTrue);
      expect(restored.entries[token]!.url, renderUrl);
      expect(restored.entries[token]!.asset, bundled.entries[token]!.asset);
    }
    for (final token in ['[宇航员]', '[过招]']) {
      expect(restored.entries[token]!.visible, isFalse);
    }
  });

  const themes = ['哆啦A梦', '小黄人', '愤怒的小鸟', '罗小黑', '影视'];
  Map<String, String> row(String name, String file) => {
        'phrase': '[$name]',
        'url': 'https://face.t.sinajs.cn/face/$file',
      };
  final catalog = EmojiCatalog.empty.updateDesktop({
    'ok': 1,
    'data': {
      'emoticon': {
        'ZH_CN': {
          for (final (i, title)
              in ['PC热门表情', '默认', '常用', '其他', '心情', 'Emoji', ...themes].indexed)
            title: [row('表情$i', '$i.png')],
          '仅解析': [
            row('大毛球', 'old.png'),
            row('毛球笑', '2021_a.png'),
            row('昔涟', '2025_b.png?v=1'),
            row('昔漣', '2025_b.png'),
            row('Cyrene', '2025_b.png?v=2'),
            row('毛球', '2023_c.png'),
            row('毛球别名', '2023_c.png?v=1'),
            row('重复', '0.png?v=2'),
            row('移动', 'old_mobile.png'),
          ],
        },
      },
    },
  }, DateTime.utc(2026))!;

  test('picker consolidates categories and ranks unique hidden images', () {
    final sections = catalog.pickerSectionsFor();
    expect(catalog.pickerSectionsFor(languageCode: 'zh'), same(sections));
    expect(sections.popular, ['[表情0]', '[表情1]', '[表情2]']);
    expect(sections.others, ['[表情3]', '[表情4]', '[表情5]']);
    expect(sections.themes.map((section) => section.title), themes);
    expect(sections.more, ['[昔涟]', '[毛球]', '[毛球笑]', '[移动]', '[大毛球]']);
    expect(
        catalog.pickerSectionsFor(languageCode: 'en').more.first, '[Cyrene]');
  });

  test('search ranks all aliases before deduplicating by image', () {
    expect(catalog.searchTokens(' [毛球] '), ['[毛球]', '[毛球笑]', '[大毛球]']);
    expect(catalog.searchTokens('cyrene'), ['[Cyrene]']);
    expect(catalog.searchTokens('昔漣'), ['[昔漣]']);
    expect(catalog.searchTokens('昔'), ['[昔涟]']);
    expect(catalog.searchTokens('小黄人'), ['[表情7]']);
    expect(catalog.searchTokens('[]'), isEmpty);
    expect(catalog.searchTokens('不存在'), isEmpty);
  });

  test('allowedUrl and MediaCache.allowed permit sinajs emoji CDNs safely', () {
    const validFace =
        'https://face.t.sinajs.cn/t4/appstyle/expression/ext/normal/e3/2018new_weixioa02_org.png?v=1';
    const validImg = 'https://img.t.sinajs.cn/t6/style/images/face/a.gif';
    const userPhoto = 'https://wx1.sinaimg.cn/orj360/photo.jpg';
    const externalEmoji = 'https://example.invalid/expression/a.png';

    expect(EmojiCatalog.allowedUrl(validFace), validFace);
    expect(EmojiCatalog.allowedUrl(validImg), validImg);
    expect(EmojiCatalog.allowedUrl(userPhoto), isNull);
    expect(EmojiCatalog.allowedUrl(externalEmoji), isNull);

    expect(MediaCache.allowed(Uri.parse(validFace)), isTrue);
    expect(MediaCache.allowed(Uri.parse(validImg)), isTrue);
    expect(MediaCache.allowed(Uri.parse(externalEmoji)), isFalse);
  });
}
