import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/image_viewer.dart';

void main() {
  test('mobile and desktop prefer supplied original over large', () {
    for (final data in [
      {
        'pics': [
          {
            'url': 'https://x.test/low.jpg',
            'large': {'url': 'https://x.test/large.jpg'},
            'original': {'url': 'https://x.test/original.jpg'}
          }
        ]
      },
      {
        'pic_ids': ['a'],
        'pic_infos': {
          'a': {
            'thumbnail': {'url': 'https://x.test/low.jpg'},
            'large': {'url': 'https://x.test/large.jpg'},
            'original': {'url': 'https://x.test/original.jpg'}
          }
        }
      },
    ]) {
      final image = WeiboPost.fromJson(data).images.single;
      expect(image.thumbnailUrl, 'https://x.test/low.jpg');
      expect(image.fullUrl, 'https://x.test/original.jpg');
    }
  });

  test('skips duplicate preview and handles absent picture sizes', () {
    const preview = 'https://x.test/preview.jpg';
    const high = 'https://x.test/high.jpg';
    const original = 'https://x.test/original.jpg';
    PostImage parse(Map<String, dynamic> info) => WeiboPost.fromJson({
          'pic_ids': ['a'],
          'pic_infos': {'a': info},
        }).images.single;

    final image = parse({
      'bmiddle': {'url': preview},
      'large': {'url': preview},
      'mw2000': {'url': high},
      'original': {'url': original},
    });
    expect(image.viewerUrl, high);
    expect(image.fullUrl, original);
    expect(
        parse({
          'bmiddle': {'url': preview},
          'original': {'url': original},
        }).viewerUrl,
        original);
    final single = parse({
      'thumbnail': {'url': preview},
    });
    expect(single.viewerUrl, preview);
    expect(single.fullUrl, preview);
  });

  testWidgets('opens next quality above preview and upgrades only on tap',
      (tester) async {
    const mobileMiddle = 'https://x.test/mobile-middle.jpg';
    const mobileFull = 'https://x.test/mobile-original.jpg';
    const desktopLarge = 'https://x.test/desktop-large.jpg';
    const desktopFull = 'https://x.test/desktop-original.jpg';
    final mobile = WeiboPost.fromJson({
      'pics': [
        {
          'url': 'https://x.test/mobile-preview.jpg',
          'bmiddle': {'url': mobileMiddle},
          'large': {'url': 'https://x.test/mobile-large.jpg'},
          'original': {'url': mobileFull},
        },
      ],
    }).images.single;
    final desktop = WeiboPost.fromJson({
      'pic_ids': ['a'],
      'pic_infos': {
        'a': {
          'thumbnail': {'url': 'https://x.test/desktop-small.jpg'},
          'bmiddle': {'url': 'https://x.test/desktop-preview.jpg'},
          'large': {'url': desktopLarge},
          'original': {'url': desktopFull},
        },
      },
    }).images.single;

    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ImageViewer(images: [mobile, desktop], initialIndex: 0)));
    Iterable<String> urls() => tester
        .widgetList<Image>(find.byType(Image))
        .map((image) => (image.image as NetworkImage).url);
    expect(urls(), contains(mobileMiddle));
    expect(urls(), isNot(contains(mobile.thumbnailUrl)));
    expect(urls(), isNot(contains(mobileFull)));

    expect(find.byTooltip('下载'), findsOneWidget);
    await tester.tap(find.text('查看原图'));
    await tester.pump();
    expect(urls(), contains(mobileFull));

    await tester.drag(find.byType(PageView), const Offset(-700, 0));
    await tester.pumpAndSettle();
    expect(urls(), contains(desktopLarge));
    expect(urls(), isNot(contains(desktop.thumbnailUrl)));
    expect(urls(), isNot(contains(desktopFull)));
  });
}
