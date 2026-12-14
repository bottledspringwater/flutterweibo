import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/sharing/share_menu.dart';
import 'package:flutterweibo/sharing/media_share_menu.dart';
import 'package:flutterweibo/sharing/share_content.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

void main() {
  const post = WeiboPost(id: '123', author: 'Author', text: 'Body #topic# 😀');
  Future<void> open(WidgetTester tester,
      {SystemShare? share,
      WeiboPost sharedPost = post,
      Future<void> Function(BuildContext, String)? onSendToChat}) async {
    await tester.pumpWidget(ShareScope(
        systemShare: share,
        onSendToChat: onSendToChat,
        child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates
            ],
            home: Scaffold(body: PostCard(post: sharedPost)))));
    expect(find.byTooltip('Share'), findsNothing);
    await tester.longPress(find.text(sharedPost.text));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
  }

  testWidgets('only posts offer a long image preview', (tester) async {
    await open(tester);
    expect(find.text('Long image'), findsOneWidget);
    await tester.tap(find.text('Long image'));
    await tester.pumpAndSettle();
    expect(find.text('Long image'), findsOneWidget);
    expect(find.text('m.weibo.cn/detail/123'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
          body: ShareButton(
        content: ShareContent.profile('123', 'Author'),
      )),
    ));
    await tester.tap(find.byTooltip('Share'));
    await tester.pumpAndSettle();
    expect(find.text('Long image'), findsNothing);
    expect(find.text('Copy link'), findsOneWidget);
  });

  testWidgets('post sheet previews the author and sends to Weibo chat',
      (tester) async {
    String? sent;
    await open(tester, onSendToChat: (_, text) async => sent = text);
    expect(find.text('@Author'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('Body #topic# 😀')),
        findsOneWidget);
    await tester.tap(find.text('Send in Weibo'));
    await tester.pumpAndSettle();
    expect(sent, 'https://m.weibo.cn/detail/123');
  });

  testWidgets('Send in Weibo uses the native URL and Copy link uses mobile',
      (tester) async {
    const sharedPost = WeiboPost(
        id: '5371373963970679',
        authorUid: '6575819332',
        author: 'Author',
        text: 'Shared post');
    String? sent;
    String? copied;
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    await open(tester,
        sharedPost: sharedPost, onSendToChat: (_, text) async => sent = text);
    await tester.tap(find.text('Send in Weibo'));
    await tester.pumpAndSettle();
    expect(sent, 'http://weibo.com/6575819332/RtWLigEXd');

    await tester.longPress(find.text(sharedPost.text));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    expect(copied, 'https://m.weibo.cn/detail/5371373963970679');
  });

  testWidgets('video sheet retains the original-video action', (tester) async {
    var openings = 0;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: MediaShareMenu(
          url: 'https://example.org/video.mp4',
          video: true,
          onOpenOriginal: () => openings++,
        ),
      ),
    ));
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    expect(find.text('Share video'), findsOneWidget);
    await tester.tap(find.text('Open original video'));
    await tester.pumpAndSettle();
    expect(openings, 1);
  });

  testWidgets('timeline shares full text or link with the same menu',
      (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData')
        copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await open(tester);
    await tester.tap(find.text('Copy post text'));
    await tester.pumpAndSettle();
    expect(copied, post.text);
    await tester.longPress(find.text(post.text));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    expect(copied, 'https://m.weibo.cn/detail/123');
  });
  testWidgets('system share uses text, has an anchor and cancellation is quiet',
      (tester) async {
    ShareParams? params;
    await open(tester, share: (value) async {
      params = value;
      return const ShareResult('', ShareResultStatus.dismissed);
    });
    await tester.tap(find.text('More sharing'));
    await tester.pumpAndSettle();
    expect(params?.text,
        '@Author\n\nBody #topic# 😀\n\nhttps://m.weibo.cn/detail/123');
    expect(params?.sharePositionOrigin?.isEmpty, isFalse);
    expect(find.byType(SnackBar), findsNothing);
  });
  testWidgets('share sheet scrolls in a short window at large text size',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ShareScope(
        onSendToChat: (_, __) async {},
        child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates
            ],
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: child!),
            home: Scaffold(
                body: ShareButton(content: ShareContent.post(post))))));
    await tester.tap(find.byTooltip('Share'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
