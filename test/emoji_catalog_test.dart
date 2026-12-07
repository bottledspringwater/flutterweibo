import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/emoji/emoji_catalog.dart';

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
}
