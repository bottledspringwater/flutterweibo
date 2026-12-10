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

  test('desktop updates keep history and only show current picker entries', () {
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
    expect(updated.entries['[微笑]']?.visible, isFalse);
    expect(updated.entries['[外部图]'], isNull);
    final restored = EmojiCatalog.decode(updated.encode())!;
    expect(restored.updatedAt, now);
    expect(restored.pickerGroups, {
      '常用': ['[新表情]']
    });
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
    expect(updated.pickerGroups['常用'], ['[哇]']);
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
    expect(updated.entries['[宇航员]']?.asset, isNotNull);
    expect(updated.entries['[微笑]']?.asset, isNotNull);
    expect(updated.entries['[微笑]']?.visible, isFalse);
  });

  test('allowedUrl and MediaCache.allowed permit sinajs emoji CDNs safely', () {
    const validFace =
        'https://face.t.sinajs.cn/t4/appstyle/expression/ext/normal/e3/2018new_weixioa02_org.png?v=1';
    const validImg =
        'https://img.t.sinajs.cn/t6/style/images/face/a.gif';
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
