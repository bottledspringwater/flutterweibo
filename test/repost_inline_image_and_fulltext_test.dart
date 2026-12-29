import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/app/content_link_router.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/feed/weibo_live_api.dart';
import 'package:flutterweibo/messages/chat_links.dart';
import 'package:flutterweibo/supertopics/supertopic_link.dart';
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

const _ids = [
  '00336wGHly1ikf8k96cr2j60xc3dq1k902',
  '00336wGHly1ikf8k9yorpj60xc3rm4qp02',
  '00336wGHly1ikf8kadxfvj60xc1r7tnt02',
  '00336wGHly1ikf8kb07nbj60xc2vhtx602',
  '00336wGHly1ikf8kcbr7zj60xc7p67wi02',
];
const _album =
    'https://photo.weibo.com/h5/comment/compic_id/1022:2329755380687756267163';
const _fid = '1034:5380717874708492';
const _mid = '5380718014238277';
const _videoPage = 'https://video.weibo.com/show?fid=$_fid';

class _Router with ContentLinkRouter {
  final web = <Uri>[];
  final lookups = <(String, PostVideo)>[];
  PostVideo? playable;

  @override
  Future<void> openContentWeb(BuildContext context, Uri target) async =>
      web.add(target);

  @override
  Future<PostVideo?> resolveLinkedVideo(String mid, PostVideo video) async {
    lookups.add((mid, video));
    return playable;
  }

  Widget app(Widget child) =>
      _app(Builder(builder: (ctx) => buildContentScopes(ctx, child)));
}

void _watchExternalLaunches(WidgetTester tester) {
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final calls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
      (call) async {
    calls.add(call.method);
    return true;
  });
  addTearDown(() {
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    expect(calls, isEmpty);
  });
}

void _expectAlbum(WidgetTester tester) {
  final viewer = tester.widget<ImageViewer>(find.byType(ImageViewer));
  expect(viewer.images.map((image) => image.picId), _ids);
  expect(viewer.images.map((image) => image.fullUrl),
      everyElement(contains('/mw2000/')));
}

void main() {
  final fx = Uri.parse(
      'https://mapp.api.weibo.cn/fx/ba242b24e86a65e16f1e16033b041ce1.html');
  const destination = 'https://m.weibo.cn/status/5377459008832479';
  test('fx accepts only official shortener URLs and defers image resolution',
      () {
    expect(isWeiboShortenerUri(fx), isTrue);
    expect(
        isWeiboShortenerChatUrl('http://share.api.weibo.cn/fx/abc_12'), isTrue);
    for (final uri in [
      null,
      fx.replace(port: 8080),
      fx.replace(userInfo: 'u'),
      fx.replace(scheme: 'ftp'),
      fx.replace(host: 'example.org'),
      fx.replace(path: '/fx/short'),
      fx.replace(path: '/fx/abcdef.jpg')
    ]) {
      expect(isWeiboShortenerUri(uri), isFalse);
    }
    expect(isPostImageLink(fx), isTrue);
    expect(weiboImagesFromInlineUri(fx), isEmpty);
  });
  test('raw fx URL uses the label and destination from url_struct', () {
    final post = WeiboPost.fromJson({
      'idstr': '5381459194153430',
      'text_raw': '转发 $fx',
      'url_struct': [
        {
          'short_url': fx.toString(),
          'long_url': destination,
          'url_title': '网页链接'
        }
      ],
    });
    expect(post.text, '转发 网页链接');
    expect(post.shortLinks.values.single, destination);
  });
  test('fx ignores redirects beyond 16 KiB and blocked wrapped targets',
      () async {
    for (final body in [
      "${' ' * 16384}location.replace('$destination')",
      'location.replace("https://weibo.cn/sinaurl?u=http%3A%2F%2Flocalhost")',
    ]) {
      final client = _ScriptedClient({
        fx: _ScriptedResponse(statusCode: 200, body: body),
      });
      expect(
          await WeiboLiveApi(clientFactory: () => client)
              .resolveShortLinkRedirect(fx),
          isNull);
      expect(client.requested, [fx]);
    }
  });
  for (final body in [
    null,
    '<meta http-equiv="refresh" content="0;url=$destination">',
    'window.location.href = "$destination"',
  ]) {
    test('fx resolves ${body ?? "HTTP Location"} without fetching the post',
        () async {
      final client = _ScriptedClient({
        fx: _ScriptedResponse(
            statusCode: body == null ? 302 : 200,
            location: body == null ? destination : null,
            contentType: ContentType.html,
            body: body ?? ''),
      });
      final api = WeiboLiveApi(clientFactory: () => client);
      expect(await api.resolveShortLinkRedirect(fx), Uri.parse(destination));
      expect(client.requested, [fx]);
    });
  }

  group('inline album recovery', () {
    const id = '5380716074632878';
    final mobile = {
      'idstr': id,
      'text':
          '转发 <a href="https://wx2.sinaimg.cn/large/${_ids.first}.jpg">查看图片</a> 后文',
    };
    final desktop = {
      'idstr': id,
      'text_raw': '转发 $_short 后文',
      'url_struct': [
        {
          'short_url': _short,
          'url_title': '查看5张图片',
          'long_url': _album,
          'pic_ids': _ids,
        }
      ],
    };
    void expectAlbum(WeiboPost post) {
      expect(post.text, '转发 查看5张图片 后文');
      expect(
          weiboImagesFromInlineUri(Uri.parse(post.shortLinks.values.single))
              .map((image) => image.picId),
          _ids);
    }

    test('only replaces matching bodies with richer links', () {
      final single = WeiboPost.fromJson(mobile);
      final album = WeiboPost.fromJson(desktop);
      expect(single.text, '转发 查看图片 后文');
      expect(single.shortLinks, hasLength(1));
      expectAlbum(reconcilePostMedia(single, album));
      final expanded = postFromSnapshot({
        ...postToSnapshot(single),
        'text': '${single.text} 完整内容',
      });
      final kept = reconcilePostMedia(expanded, album);
      expect(kept.text, expanded.text);
      expect(kept.shortLinks, single.shortLinks);
    });

    test('detail requests desktop only for unresolved single links', () async {
      final paths = <String>[];
      final api = PostDetailApi(
          canReadDesktopMedia: () => true,
          getJson: (uri) async {
            paths.add('${uri.host}${uri.path}');
            return uri.host == 'weibo.com'
                ? desktop
                : {'ok': 1, 'data': mobile};
          });
      final detail = await api.fetchPost(id);
      expect(
          paths, ['m.weibo.cn/statuses/show', 'weibo.com/ajax/statuses/show']);
      expectAlbum(detail.post);
      paths.clear();
      expectAlbum((await api.fetchPost(id, initial: detail.post)).post);
      expect(paths, ['m.weibo.cn/statuses/show']);
    });
  });

  test('photo labels, ordered IDs and query parameters round trip', () {
    for (final label in [
      '查看图片',
      '查看动图',
      '实况图片',
      '图片评论',
      '评论配图',
      ' 查看 5 张图片 '
    ]) {
      expect(isInlinePostImageLabel(label), isTrue);
    }
    expect(isInlinePostImageLabel('查看5张图片说明'), isFalse);
    final encoded = encodeWeiboMultiPicUri(['bad', ..._ids, _ids.first],
        basePhotoUri: Uri.parse('$_album?from=feed'));
    final uri = Uri.parse(encoded!);
    expect(uri.queryParameters['from'], 'feed');
    expect(extractWeiboPicIdsFromUri(uri), _ids);
    expect(
        extractWeiboPicIdsFromUri(
            Uri.https('photo.weibo.com', '/', {'pids': _ids.join(' ')})),
        _ids);
    expect(encodeWeiboMultiPicUri(['invalid']), isNull);
    expect(encodeWeiboMultiPicUri([_ids.first]),
        weiboImageFromPicId(_ids.first)!.viewerUrl);
  });

  testWidgets('5380716074632878 keeps all five photos across snapshot and tap',
      (tester) async {
    _watchExternalLaunches(tester);
    const short = 'http://t.cn/AX8yyM9V';
    const before = '//@蘸盐:回复@赌棍夫妇_阿龙:[思考][思考][思考] ';
    const after = ' //@赌棍夫妇_阿龙:';
    final body = '$before<a target="_blank" data-pids=${_ids.join(',')} '
        'href="https://wx2.sinaimg.cn/large/${_ids.first}.jpg">'
        '<img class="icon-link" title="$short" src="https://h5.sinaimg.cn/upload/2015/01/21/20/timeline_card_small_photo_default.png"/>查看5张图片</a>$after';
    for (final count in [5, 1, 0]) {
      final post = WeiboPost.fromJson({
        'idstr': '5380716074632878',
        'user': {'screen_name': '阿诚的白日梦'},
        'text_raw': '$before$short$after',
        'text': body,
        if (count > 0)
          'url_struct': [
            {
              'url_title': '查看5张图片',
              'url_type_pic': 'timeline_card_small_photo.png',
              'short_url': short,
              'long_url': _album,
              'pic_ids': _ids.take(count).toList(),
              'pic_infos': {
                for (final id in _ids.take(count).toList().reversed)
                  id: {
                    'large': {'url': 'https://wx2.sinaimg.cn/large/$id.jpg'}
                  }
              }
            }
          ]
      });
      final restored = postFromSnapshot(postToSnapshot(post));
      expect(restored.text, '${before}查看5张图片$after');
      final uri = Uri.parse(restored.shortLinks.values.single);
      expect(extractWeiboPicIdsFromUri(uri), _ids);
      if (count != 5) continue;
      expect(uri.path, Uri.parse(_album).path);
      final web = <Uri>[];
      await tester.pumpWidget(_app(PostEmbedScope(
          onOpenWeb: (_, url) async => web.add(url),
          child: PostBodyText(post: restored))));
      expect(find.byIcon(Icons.image_outlined), findsOneWidget);
      final line = find.byWidgetPredicate((widget) =>
          widget is RichText && widget.text.toPlainText().contains('查看5张图片'));
      await _tapLabel(tester, line, '查看5张图片');
      await tester.pumpAndSettle();
      _expectAlbum(tester);
      expect(web, isEmpty);
    }
  });

  for (final viaShort in [true, false]) {
    testWidgets('compic HTML opens all photos, short redirect = $viaShort',
        (tester) async {
      final router = _Router();
      _watchExternalLaunches(tester);
      final client = _ScriptedClient({
        Uri.parse(_short): _ScriptedResponse(statusCode: 302, location: _album),
        Uri.parse(_album): _ScriptedResponse(
            statusCode: 200,
            contentType: ContentType.html,
            body: [
              for (final id in [..._ids, _ids.first])
                '<div class="img-box"><img src="https://wx2.sinaimg.cn/bmiddle/$id.jpg"></div>'
            ].join()),
      });
      await tester.pumpWidget(router.app(Builder(
          builder: (ctx) => TextButton(
              onPressed: () => viaShort
                  ? openInlineImageLink(ctx, Uri.parse(_short))
                  : PostEmbedScope.of(ctx)!.onOpenWeb(ctx, Uri.parse(_album)),
              child: const Text('open')))));
      _overrideGlobalHttp((_) => client);
      await tester.tap(find.text('open'));
      await _pumpUntil(
          tester, () => find.byType(ImageViewer).evaluate().isNotEmpty);
      _expectAlbum(tester);
      expect(client.requested, contains(Uri.parse(_album)));
      expect(router.web, isEmpty);
    });
  }

  testWidgets(
      'pageinfo supertopics bypass web links while POIs upgrade to HTTPS',
      (tester) async {
    const cid = '100808c3366543ab47f5f29ea19cbe8bfc36f5';
    const scheme = 'sinaweibo://pageinfo?containerid=$cid';
    for (final suffix in [
      '_-_lbs',
      '_-_LBS_more',
      '&lcardid=frompoi',
      '&extparam=FROMPOI'
    ]) {
      expect(superTopicContainerId('$scheme$suffix'), isNull);
    }
    final post = WeiboPost.fromJson({
      'text_raw': '$_short https://t.cn/place',
      'url_struct': [
        {
          'short_url': _short,
          'long_url': '',
          'ori_url': '$scheme&extparam=LBS48',
          'url_title': '星空超话'
        },
        {
          'short_url': 'https://t.cn/place',
          'long_url': 'http://weibo.com/p/10010112345',
          'ori_url': scheme,
          'title': '韩国·首尔',
          'object_type': 'place'
        }
      ],
    });
    expect(post.text, '#星空[超话]# 韩国·首尔');
    expect(post.superTopicLinks, {'星空超话': cid, '#星空[超话]#': cid});
    expect(post.shortLinks, hasLength(1));
    final router = _Router();
    await tester.pumpWidget(router.app(PostBodyText(post: post)));
    final line = find.byWidgetPredicate((widget) =>
        widget is RichText && widget.text.toPlainText().contains('韩国·首尔'));
    await _tapLabel(tester, line, '韩国·首尔');
    await tester.pumpAndSettle();
    expect(router.web.single.toString(), 'https://weibo.com/p/10010112345');
  });

  testWidgets(
      'TV page gets the matched retweet owner without replacing an explicit mid',
      (tester) async {
    final taps = <Uri>[];
    for (final query in ['', '?mid=12345']) {
      final post = WeiboPost(
          id: '10001',
          author: '作者',
          text: '看视频',
          shortLinks: {'0:3': 'https://weibo.com/tv/show/$_fid$query'},
          retweet: const WeiboPost(
              id: _mid,
              author: '原作者',
              text: '引用',
              videos: [
                PostVideo(title: '视频', pageUrl: _videoPage, objectId: _fid)
              ]));
      await tester.pumpWidget(_app(PostEmbedScope(
          onOpenWeb: (_, uri) async => taps.add(uri),
          child: PostBodyText(post: post))));
      await _tapLabel(tester, _richLine(post.text), post.text);
      await tester.pump();
      expect(taps.last.queryParameters['mid'], query.isEmpty ? _mid : '12345');
    }
  });

  testWidgets('video owner from ori_url or actionlog routes to native viewer',
      (tester) async {
    final router = _Router();
    for (final original in [false, true]) {
      final post = WeiboPost.fromJson({
        'text_raw': '片段 $_short',
        'url_struct': [
          {
            'short_url': _short,
            'long_url': _videoPage,
            'url_title': '微博视频',
            'object_type': 'video',
            if (original)
              'ori_url': 'sinaweibo://video/vvs?mid=$_mid&object_id=$_fid'
            else
              'actionlog': {'ext': 'a|mid:$_mid|b'}
          }
        ],
      });
      expect(Uri.parse(post.shortLinks.values.single).queryParameters['mid'],
          _mid);
      if (original)
        router.playable = const PostVideo(
            title: '微博视频',
            objectId: _fid,
            pageUrl: _videoPage,
            streamUrl: 'https://example.invalid/video.mp4');
      await tester.pumpWidget(router.app(PostBodyText(post: post)));
      await _tapLabel(tester, _richLine(post.text), '微博视频');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(router.lookups.last.$1, _mid);
      expect(router.lookups.last.$2.objectId, _fid);
      expect(router.web, hasLength(1));
      expect(router.web.single.queryParameters.containsKey('mid'), isFalse);
      if (original) expect(find.byType(VideoViewer), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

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
    await _pumpUntil(
        tester, () => find.byType(ImageViewer).evaluate().isNotEmpty);
    expect(client.requested, contains(Uri.parse(_short)));
    final viewer = tester.widget<ImageViewer>(find.byType(ImageViewer));
    expect(viewer.images.single.fullUrl, _image);
  });

  test('detects truncation without a raw suffix', () {
    for (final fields in [
      {
        'continue_tag': {'id': 1}
      },
      {
        'longText': {'longTextContent': '完整正文'}
      },
      {'text': '正文<a href="/status/123">全文</a>'},
      {'text': '正文<a href="#" data-url="/detail/123"> 查看全文 </a>'},
      {'text': '正文<span class="expand">展开</span>'},
    ]) {
      final post = WeiboPost.fromJson({'text_raw': '正文', ...fields});
      expect(post.isLongText, isTrue, reason: '$fields');
    }
    expect(
        WeiboPost.fromJson({
          'text': '<a href="/article/123">全文</a><span>展开</span>',
        }).isLongText,
        isFalse);
  });

  test('detail expansion clears both truncation maps', () async {
    final api = PostDetailApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'idstr': '123',
                'isLongText': true,
                'longText': {'longTextContent': '完整正文'},
                'continue_tag': {'id': 1},
              },
            });
    final detail = await api.fetchPost('123');
    expect(detail.post.text, '完整正文');
    expect(detail.post.isLongText, isFalse);
  });

  testWidgets('invisible suffixes leave a single tappable marker',
      (tester) async {
    for (final (text, expected, label) in [
      ('正文 \u200b\u200b\u200b', '正文……查看全文', '查看全文'),
      ('正文…全文\u200b', '正文…全文', '全文'),
    ]) {
      var opened = false;
      await tester.pumpWidget(_app(PostCard(
        post: WeiboPost(id: '123', author: '作者', text: text, isLongText: true),
        showMetrics: false,
        onOpen: () => opened = true,
      )));
      final line = _richLine(expected);
      expect(_span(line, label).recognizer, isNotNull);
      await _tapLabel(tester, line, label);
      expect(opened, isTrue);
    }
  });

  testWidgets('collapsed ellipsis does not inherit a hidden link',
      (tester) async {
    final base = '文' * 140;
    await tester.pumpWidget(_app(PostCard(
      post: WeiboPost(
        id: '123',
        author: '作者',
        text: '${base}链接${'后' * 50}',
        shortLinks: {'140:142': _short},
      ),
      showMetrics: false,
      onOpen: () {},
    )));
    final line = _richLine('$base……查看全文');
    final body = find.ancestor(of: line, matching: find.byType(EmojiText));
    expect(tester.widget<EmojiText>(body).webLinks, isEmpty);
    expect(_span(line, '查看全文').recognizer, isNotNull);
  });

  testWidgets('cached previews protect tokens and detail keeps the full body',
      (tester) async {
    final prefix = '文' * 138;
    final tail = '后' * 55;
    for (final token in ['网页链接', '[微笑]', '@读者甲', '@É·读者', '#话题#', 'e\u0301' * 3]) {
      final text = '$prefix$token $tail';
      final post = postFromSnapshot(postToSnapshot(WeiboPost(
        id: '123',
        author: '作者',
        text: text,
        shortLinks: {if (token == '网页链接') '138:142': _short},
      )));
      var opened = false;
      await tester.pumpWidget(_app(PostCard(
        post: post,
        showMetrics: false,
        onOpen: () => opened = true,
      )));
      final base = token.startsWith('e') ? prefix + 'e\u0301' * 2 : prefix;
      final line = _richLine('$base……查看全文');
      expect(_span(line, '查看全文').recognizer, isNotNull);
      await _tapLabel(tester, line, '查看全文');
      expect(opened, isTrue);
      await tester.pumpWidget(_app(PostCard(
        post: post,
        showMetrics: false,
        detailLayout: true,
      )));
      expect(_richLine(text), findsOneWidget);
    }
  });

  testWidgets('preview uses six lines or eight for short lines',
      (tester) async {
    for (final (line, count) in [('一二三四五六七八', 6), ('短句', 8)]) {
      final text = List.filled(10, line).join('\n');
      final base = List.filled(count, line).join('\n');
      await tester.pumpWidget(_app(PostCard(
        post: WeiboPost(id: '123', author: '作者', text: text),
        showMetrics: false,
      )));
      expect(_richLine('$base……查看全文'), findsOneWidget);
    }
  });

  testWidgets('long posts without a marker show an inline full-text link',
      (tester) async {
    var opened = false;
    await tester.pumpWidget(_app(PostCard(
      post: const WeiboPost(
          id: '123', author: '读者', text: '还有后续', isLongText: true),
      showMetrics: false,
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

  testWidgets('detail layout skips the generated full-text link',
      (tester) async {
    await tester.pumpWidget(_app(const PostCard(
      post: WeiboPost(id: '123', author: '读者', text: '还有后续', isLongText: true),
      showMetrics: false,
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
    final sinaurl = 'https://weibo.cn/sinaurl?u=${Uri.encodeComponent(_image)}';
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
    expect(
        picIdPost.shortLinks, {'3:7': weiboImageFromPicId(picId)!.viewerUrl});
  });

  testWidgets(
      'wrapped sinaurl and pic_id links open ImageViewer without calling onOpenWeb',
      (tester) async {
    const picId = '006B6f2Uly1h1234567890j30u0140abc';
    final sinaurl = 'https://weibo.cn/sinaurl?u=${Uri.encodeComponent(_image)}';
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
    await _pumpUntil(
        tester, () => find.byType(ImageViewer).evaluate().isNotEmpty);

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
