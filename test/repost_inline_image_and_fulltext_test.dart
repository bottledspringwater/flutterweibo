import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

const _image = 'https://wx1.sinaimg.cn/large/abc.jpg';
const _otherImage = 'https://wx2.sinaimg.cn/large/def.jpg';
const _short = 'https://t.cn/Photo';
const _primary = Color(0xff1746a2);

Widget _app(Widget body) => MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData(colorScheme: const ColorScheme.light(primary: _primary)),
      home: Scaffold(body: body),
    );

Finder _richLine(String value) => find.byWidgetPredicate((widget) =>
    widget is RichText &&
    widget.text.toPlainText(includePlaceholders: false) == value);

TextSpan _span(Finder line, String label) {
  final text = (line.evaluate().single.widget as RichText).text;
  TextSpan? match;
  text.visitChildren((span) {
    if (span is TextSpan && span.text == label) {
      match = span;
      return false;
    }
    return true;
  });
  expect(match, isNotNull);
  return match!;
}

Future<void> _tapLabel(WidgetTester tester, Finder line, String label) async {
  final paragraph = tester.renderObject<RenderParagraph>(line);
  final start = paragraph.text.toPlainText().lastIndexOf(label);
  final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: start + label.length));
  await tester.tapAt(paragraph.localToGlobal(boxes.first.toRect().center));
}

void main() {
  test('repost HTML preserves each image anchor through a snapshot', () {
    final post = WeiboPost.fromJson({
      'idstr': '123',
      'text_raw': '转发',
      'retweeted_status': {
        'idstr': '456',
        'text': '查看图片 //@读者：<a href="$_image">查看图片</a> '
            '<a href="$_otherImage"><span class="url-icon">'
            '<img src="//h5.sinaimg.cn/image.png" alt=""></span>'
            '<span class="surl-text">查看图片</span></a>',
      },
    });
    final quote = postFromSnapshot(postToSnapshot(post)).retweet!;
    expect(quote.text, '查看图片 //@读者：查看图片 查看图片');
    expect(quote.shortLinks, {'11:15': _image, '16:20': _otherImage});
  });

  test('image entities preserve the image behind raw URLs and visible labels',
      () {
    final entities = [
      {'short_url': _short, 'long_url': _image, 'url_title': '查看图片'}
    ];
    for (final value in ['原帖 $_short', '原帖 $_image', '原帖 查看图片']) {
      final post = WeiboPost.fromJson({
        'text_raw': value,
        'url_struct': entities,
      });
      expect(post.text, '原帖 查看图片');
      expect(post.shortLinks, {'3:7': _image});
    }
  });

  testWidgets('image links in the post and repost open the native viewer',
      (tester) async {
    final post = WeiboPost.fromJson({
      'idstr': '123',
      'text_raw': '原帖 查看图片',
      'text': '原帖 <a href="$_otherImage">查看图片</a>',
      'retweeted_status': {
        'idstr': '456',
        'text': '引用 <a href="$_image">查看图片</a>',
      },
    });
    var openedPosts = 0;
    await tester.pumpWidget(_app(PostCard(
      post: post,
      showMetrics: false,
      onOpen: () => openedPosts++,
      onOpenRetweet: (_) => openedPosts++,
    )));

    final icons = tester.widgetList<Icon>(find.byIcon(Icons.image_outlined));
    expect(icons, hasLength(2));
    expect(icons.map((icon) => icon.color), everyElement(_primary));
    for (final (body, url) in [
      ('引用 查看图片', _image),
      ('原帖 查看图片', _otherImage),
    ]) {
      final line = _richLine(body);
      final label = _span(line, '查看图片');
      expect(label.style?.color, _primary);
      expect(label.style?.fontWeight, FontWeight.w500);
      await _tapLabel(tester, line, '查看图片');
      await tester.pumpAndSettle();
      final viewer = find.byType(ImageViewer);
      expect(tester.widget<ImageViewer>(viewer).images.single.fullUrl, url);
      Navigator.of(tester.element(viewer)).pop();
      await tester.pumpAndSettle();
    }
    expect(openedPosts, 0);
  });

  testWidgets('a t.cn image short link opens its redirected image',
      (tester) async {
    await tester.pumpWidget(_app(const PostCard(
      post: WeiboPost(
        id: '123',
        author: '读者',
        text: '原帖 查看图片',
        shortLinks: {'3:7': _short},
      ),
      showMetrics: false,
    )));
    expect(find.byIcon(Icons.image_outlined), findsOneWidget);
    final label = _span(_richLine('原帖 查看图片'), '查看图片');
    expect(label.style?.color, _primary);
    expect(label.recognizer, isNotNull);
    await HttpOverrides.runZoned(
      () async {
        await _tapLabel(tester, _richLine('原帖 查看图片'), '查看图片');
        await tester.pumpAndSettle();
        final viewer = tester.widget<ImageViewer>(find.byType(ImageViewer));
        expect(viewer.images.single.fullUrl, _image);
      },
      createHttpClient: (_) => _RedirectClient(),
    );
  });

  testWidgets('long posts without a marker keep the separate full-text button',
      (tester) async {
    var opened = false;
    await tester.pumpWidget(_app(PostCard(
      post: const WeiboPost(
          id: '123', author: '读者', text: '还有后续', isLongText: true),
      showMetrics: false,
      showFullTextLink: true,
      onOpen: () => opened = true,
    )));
    await tester.tap(find.text('查看全文'));
    expect(opened, isTrue);
  });

  for (final suffix in ['...全文', '…全文', ' 全文']) {
    testWidgets('trailing $suffix opens the corresponding post',
        (tester) async {
      final post = WeiboPost.fromJson({
        'idstr': '123',
        'text_raw': '原帖$suffix',
        'isLongText': true,
        'retweeted_status': {
          'idstr': '456',
          'text': '//@读者：转发$suffix',
        },
      });
      final opened = <String>[];
      await tester.pumpWidget(_app(PostCard(
        post: post,
        showMetrics: false,
        showFullTextLink: true,
        onOpen: () => opened.add(post.id),
        onOpenRetweet: (quote) => opened.add(quote.id),
      )));

      expect(find.text('查看全文'), findsNothing);
      for (final prefix in ['原帖', '//@读者：转发']) {
        final line = _richLine('$prefix$suffix');
        final label = _span(line, '全文');
        expect(label.style?.color, _primary);
        expect(label.style?.fontWeight, FontWeight.w500);
        expect(label.recognizer, isNotNull);
        await _tapLabel(tester, line, '全文');
      }
      expect(opened, ['123', '456']);
    });
  }
}

class _RedirectClient extends Fake implements HttpClient {
  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    expect(url, Uri.parse(_short));
    return _RedirectRequest();
  }

  @override
  void close({bool force = false}) {}
}

class _RedirectRequest extends Fake implements HttpClientRequest {
  @override
  bool followRedirects = true;

  @override
  Future<HttpClientResponse> close() async => _RedirectResponse();
}

class _RedirectResponse extends Fake implements HttpClientResponse {
  @override
  int get statusCode => HttpStatus.found;

  @override
  HttpHeaders get headers => _RedirectHeaders();
}

class _RedirectHeaders extends Fake implements HttpHeaders {
  @override
  String? value(String name) =>
      name == HttpHeaders.locationHeader ? _image : null;
}
