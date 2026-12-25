import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';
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

Future<void> _pumpUntil(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 40 && !ready(); i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pumpAndSettle();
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
    final client = _RedirectClient();
    _overrideGlobalHttp((_) => client);
    await _tapLabel(tester, _richLine('原帖 查看图片'), '查看图片');
    await _pumpUntil(tester, () => find.byType(ImageViewer).evaluate().isNotEmpty);
    expect(client.requested, contains(Uri.parse(_short)));
    final viewer = tester.widget<ImageViewer>(find.byType(ImageViewer));
    expect(viewer.images.single.fullUrl, _image);
  });

  testWidgets('long posts without a marker show an inline full-text link',
      (tester) async {
    var opened = false;
    await tester.pumpWidget(_app(PostCard(
      post: const WeiboPost(
          id: '123', author: '读者', text: '还有后续', isLongText: true),
      showMetrics: false,
      showFullTextLink: true,
      onOpen: () => opened = true,
    )));
    expect(find.byType(TextButton), findsNothing);
    final line = _richLine('还有后续……查看全文');
    final label = _span(line, '查看全文');
    expect(label.style?.color, _primary);
    expect(label.style?.fontWeight, FontWeight.w500);
    expect(label.recognizer, isNotNull);
    await _tapLabel(tester, line, '查看全文');
    expect(opened, isTrue);
  });

  testWidgets('full-text link reuses ellipsis and preserves image offsets',
      (tester) async {
    var opened = false;
    await tester.pumpWidget(_app(PostCard(
      post: const WeiboPost(
        id: '123',
        author: '读者',
        text: '看图 查看图片… ',
        shortLinks: {'3:7': _short},
        isLongText: true,
      ),
      showMetrics: false,
      showFullTextLink: true,
      onOpen: () => opened = true,
    )));
    final line = _richLine('看图 查看图片…查看全文');
    final image = _span(line, '查看图片');
    expect(image.style?.color, _primary);
    expect(image.recognizer, isNotNull);
    expect(_span(line, '查看全文').recognizer, isNotNull);
    await _tapLabel(tester, line, '查看全文');
    expect(opened, isTrue);
  });

  testWidgets('detail layout skips the generated full-text link', (tester) async {
    await tester.pumpWidget(_app(const PostCard(
      post: WeiboPost(
          id: '123', author: '读者', text: '还有后续', isLongText: true),
      showMetrics: false,
      showFullTextLink: true,
      detailLayout: true,
    )));
    expect(_richLine('还有后续'), findsOneWidget);
    expect(_richLine('还有后续……查看全文'), findsNothing);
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

  test('repost sinaurl and photo.weibo.com inline image links unwrap natively',
      () {
    const picId = '006B6f2Uly1h1234567890j30u0140abc';
    final expectedPicUrl = weiboImageFromPicId(picId)!.viewerUrl;
    final sinaurl =
        'https://weibo.cn/sinaurl?u=${Uri.encodeComponent(_image)}';
    final photoUrl = 'https://photo.weibo.com/h5/index/index?pic_id=$picId';
    final post = WeiboPost.fromJson({
      'idstr': '123',
      'text_raw': '什么意思 查看图片 查看图片 //@读者:大佬',
      'text': '什么意思 <a href="$sinaurl">查看图片</a> '
          '<a href="$photoUrl">查看图片</a> //@读者:大佬',
    });
    expect(post.shortLinks['5:9'], _image);
    expect(post.shortLinks['10:14'], expectedPicUrl);
  });

  test('url_struct with wrapped sinaurl or pic_ids resolves inline image', () {
    const picId = '006B6f2Uly1h1234567890j30u0140abc';
    final wrapped =
        'https://weibo.cn/sinaurl?toasturl=${Uri.encodeComponent(_otherImage)}';
    final wrappedPost = WeiboPost.fromJson({
      'text_raw': '看图 $_short',
      'url_struct': [
        {'short_url': _short, 'long_url': wrapped, 'url_title': '查看图片'},
      ],
    });
    expect(wrappedPost.text, '看图 查看图片');
    expect(wrappedPost.shortLinks, {'3:7': _otherImage});

    final picIdPost = WeiboPost.fromJson({
      'text_raw': '看图 $_short',
      'url_struct': [
        {
          'short_url': _short,
          'url_title': '查看图片',
          'pic_ids': [picId],
        },
      ],
    });
    expect(picIdPost.text, '看图 查看图片');
    expect(picIdPost.shortLinks, {'3:7': weiboImageFromPicId(picId)!.viewerUrl});
  });

  testWidgets(
      'wrapped sinaurl and pic_id links open ImageViewer without calling onOpenWeb',
      (tester) async {
    const picId = '006B6f2Uly1h1234567890j30u0140abc';
    final sinaurl =
        'https://weibo.cn/sinaurl?u=${Uri.encodeComponent(_image)}';
    final photoUrl = 'https://photo.weibo.com/h5/index/index?pic_id=$picId';
    final webCalls = <Uri>[];

    await tester.pumpWidget(_app(PostEmbedScope(
      onOpenWeb: (_, uri) async => webCalls.add(uri),
      child: Builder(
        builder: (context) => Column(
          children: [
            TextButton(
              onPressed: () => openInlineImageLink(context, Uri.parse(sinaurl)),
              child: const Text('sinaurl'),
            ),
            TextButton(
              onPressed: () =>
                  openInlineImageLink(context, Uri.parse(photoUrl)),
              child: const Text('photo'),
            ),
          ],
        ),
      ),
    )));

    await tester.tap(find.text('sinaurl'));
    await tester.pumpAndSettle();
    final firstViewer = find.byType(ImageViewer);
    expect(firstViewer, findsOneWidget);
    Navigator.of(tester.element(firstViewer)).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('photo'));
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsOneWidget);
    expect(webCalls, isEmpty);
  });

  testWidgets(
      'multi-hop t.cn -> weibo.cn/sinaurl -> photo HTML opens native ImageViewer',
      (tester) async {
    const hopUrl = 'https://weibo.cn/sinaurl?toast=1';
    const htmlPage = 'https://photo.weibo.com/123/wbphoto/large/mid/456';
    final webCalls = <Uri>[];

    final client = _ScriptedClient({
      Uri.parse(_short): _ScriptedResponse(
        statusCode: HttpStatus.found,
        location: hopUrl,
      ),
      Uri.parse(hopUrl): _ScriptedResponse(
        statusCode: HttpStatus.found,
        location: htmlPage,
      ),
      Uri.parse(htmlPage): _ScriptedResponse(
        statusCode: HttpStatus.ok,
        contentType: ContentType.html,
        body: '<html><img src="$_otherImage"></html>',
      ),
    });
    _overrideGlobalHttp((_) => client);

    await tester.pumpWidget(_app(PostEmbedScope(
      onOpenWeb: (_, uri) async => webCalls.add(uri),
      child: PostBodyText(
        post: WeiboPost(
          id: '123',
          author: '作者',
          text: '原帖 查看图片',
          shortLinks: const {'3:7': _short},
        ),
      ),
    )));

    await _tapLabel(tester, _richLine('原帖 查看图片'), '查看图片');
    await _pumpUntil(tester, () => find.byType(ImageViewer).evaluate().isNotEmpty);

    expect(
      client.requested.take(3).toList(),
      [Uri.parse(_short), Uri.parse(hopUrl), Uri.parse(htmlPage)],
    );
    final viewer = tester.widget<ImageViewer>(find.byType(ImageViewer));
    expect(viewer.images.single.viewerUrl, _otherImage);
    expect(webCalls, isEmpty);
  });

  testWidgets('non-Weibo 查看图片 anchor does not classify as image link',
      (tester) async {
    expect(isPostImageLink(Uri.parse('https://example.com/a')), isFalse);
    final post = WeiboPost.fromJson({
      'idstr': '789',
      'text': '外链 <a href="https://example.com/a">查看图片</a>',
    });
    final webCalls = <Uri>[];
    await tester.pumpWidget(_app(PostEmbedScope(
      onOpenWeb: (_, uri) async => webCalls.add(uri),
      child: PostCard(post: post, showMetrics: false),
    )));

    await _tapLabel(tester, _richLine('外链 查看图片'), '查看图片');
    await tester.pumpAndSettle();

    expect(find.byType(ImageViewer), findsNothing);
    expect(webCalls, [Uri.parse('https://example.com/a')]);
  });
}

class _TestHttpOverrides extends HttpOverrides {
  _TestHttpOverrides(this._factory);
  final HttpClient Function(SecurityContext?) _factory;

  @override
  HttpClient createHttpClient(SecurityContext? context) => _factory(context);
}

void _overrideGlobalHttp(HttpClient Function(SecurityContext?) factory) {
  final previous = HttpOverrides.current;
  HttpOverrides.global = _TestHttpOverrides(factory);
  addTearDown(() => HttpOverrides.global = previous);
}

class _RedirectClient extends Fake implements HttpClient {
  final List<Uri> requested = <Uri>[];

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requested.add(url);
    if (url == Uri.parse(_short)) {
      return _RedirectRequest(_RedirectResponse(
        statusCode: HttpStatus.found,
        location: _image,
      ));
    }
    return _RedirectRequest(_RedirectResponse(statusCode: HttpStatus.notFound));
  }

  @override
  void close({bool force = false}) {}
}

class _ScriptedClient extends Fake implements HttpClient {
  _ScriptedClient(this.responses);
  final Map<Uri, HttpClientResponse> responses;
  final List<Uri> requested = <Uri>[];

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requested.add(url);
    final response = responses[url];
    if (response != null) {
      return _RedirectRequest(response);
    }
    return _RedirectRequest(_RedirectResponse(statusCode: HttpStatus.notFound));
  }

  @override
  void close({bool force = false}) {}
}

class _RedirectRequest extends Fake implements HttpClientRequest {
  _RedirectRequest(this._response);
  final HttpClientResponse _response;

  @override
  bool followRedirects = true;

  @override
  final HttpHeaders headers = _RedirectHeaders();

  @override
  Future<HttpClientResponse> close() async => _response;
}

class _RedirectResponse extends Fake implements HttpClientResponse {
  _RedirectResponse({
    required this.statusCode,
    this.location,
  });

  @override
  final int statusCode;

  final String? location;

  @override
  late final HttpHeaders headers = _RedirectHeaders(location: location);

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      const Stream<List<int>>.empty().listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );
}

class _ScriptedResponse extends Fake implements HttpClientResponse {
  _ScriptedResponse({
    required this.statusCode,
    this.location,
    this.contentType,
    this.body = '',
  });

  @override
  final int statusCode;

  final String? location;
  final ContentType? contentType;
  final String body;

  @override
  late final HttpHeaders headers =
      _RedirectHeaders(location: location, contentType: contentType);

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      Stream<List<int>>.value(utf8.encode(body)).listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );
}

class _RedirectHeaders extends Fake implements HttpHeaders {
  _RedirectHeaders({this.location, this.contentType});
  final String? location;
  @override
  final ContentType? contentType;

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  String? value(String name) =>
      name == HttpHeaders.locationHeader ? location : null;
}
