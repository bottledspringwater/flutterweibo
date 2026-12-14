import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/messages/chat_remote_api.dart';
import 'package:flutterweibo/messages/message_sync.dart';
import 'package:flutterweibo/sharing/share_menu.dart';
import 'package:flutterweibo/text/mention_links.dart';
import 'package:flutterweibo/text/topic_links.dart';
import 'package:material_ui/material_ui.dart';

const _postUrl = 'https://m.weibo.cn/detail/123';
const _message = {'id': '501', 'sender_id': '2', 'sender_screen_name': 'Alice'};

class _ChatFixture {
  final writes = <(String, Map<String, String>)>[];
  final forwarded = <String>[];
  final mentions = <String>[];
  final topics = <String>[];
  var groupReads = 0;
  Map<String, dynamic> writeResult = {'result': true};

  Future<void> open(
    WidgetTester tester,
    Map<String, dynamic> row, {
    bool group = false,
    List<Map<String, dynamic>> webImRows = const [],
    Future<Uri?> Function(Uri)? resolveShortLink,
  }) async {
    final remote = ChatRemoteApi(
      uid: '1',
      get: (path, args) async {
        expect(path, '/webim/groupchat/query_message.json');
        expect(args, {'id': '90', 'convert_emoji': '1', 'count': '40'});
        groupReads++;
        return {'messages': webImRows};
      },
      post: (path, fields) async {
        writes.add((path, Map.of(fields)));
        return writeResult;
      },
    );
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (uri) async {
        if (uri.path == '/statuses/show') {
          return {
            'ok': 1,
            'data': {
              'idstr': '123',
              'user': {'idstr': '4', 'screen_name': 'Post author'},
              'text_raw': 'Post preview',
            },
          };
        }
        final older = uri.queryParameters.containsKey('max_mid') ||
            uri.queryParameters.containsKey('max_id');
        return {
          'ok': 1,
          'data': {
            'msgs': older ? [] : [row]
          },
        };
      },
    );
    await tester.pumpWidget(MaterialApp(
      locale: Locale(group ? 'zh' : 'en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: ShareScope(
        onSendToChat: (_, text) async => forwarded.add(text),
        child: MentionLinkScope(
          onOpen: (mention) => mentions.add(mention.name),
          child: TopicLinkScope(
            onOpen: topics.add,
            child: PostEmbedScope(
              onOpenWeb: (_, __) {},
              resolveShortLink: resolveShortLink,
              child: ChatThread(
                api: api,
                remote: remote,
                chat: (
                  id: group ? '90' : '2',
                  group: group,
                  request: false,
                  title: 'Chat',
                  preview: '',
                  unread: 0,
                  avatar: null,
                  ext: null,
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }
}

final _bubble = find.byKey(const ValueKey('chat-bubble-501'));
final _menu = find.byType(BottomSheet);
final _composer = find.byType(TextField);
Finder _action(String text) =>
    find.descendant(of: _menu, matching: find.text(text));

Future<void> _openActions(WidgetTester tester) async {
  await tester.longPress(_bubble);
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, String label) async {
  await tester.tap(_action(label));
  await tester.pumpAndSettle();
}

Future<void> _tapSpan(
    WidgetTester tester, Finder body, String text, String span) async {
  final rich = find.descendant(of: body, matching: find.byType(RichText));
  final paragraph = tester.renderObject<RenderParagraph>(rich);
  final start = text.indexOf(span);
  final box = paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: start + 1, extentOffset: start + 2),
      )
      .single;
  await tester.tapAt(paragraph.localToGlobal(box.toRect().center));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shared post hides a redundant URL and forwards the post link',
      (tester) async {
    final fixture = _ChatFixture();
    await fixture.open(tester, {
      ..._message,
      'text': ' https://weibo.com/status/123 ',
      'url_struct': [
        {'url_long': _postUrl, 'title': 'Shared post'}
      ],
    });
    expect(find.text('Post preview'), findsOneWidget);
    expect(find.byType(EmojiText), findsNothing);
    expect(find.text('https://weibo.com/status/123'), findsNothing);
    await _openActions(tester);
    await _choose(tester, 'Forward');
    expect(fixture.forwarded, ['http://weibo.com/4/1Z']);
  });

  testWidgets('a post shared with commentary keeps the bubble text',
      (tester) async {
    final fixture = _ChatFixture();
    const text = '看看这条 $_postUrl';
    await fixture.open(tester, {..._message, 'text': text});
    expect(find.text('Post preview'), findsOneWidget);
    expect(find.text(text), findsOneWidget);
  });

  testWidgets('mention and topic spans open inline with no link cards',
      (tester) async {
    const text = '@Alice 看看 #话题#';
    final fixture = _ChatFixture();
    await fixture.open(tester, {
      ..._message,
      'text': '<a href="/n/Alice">@Alice</a> 看看 <a href="/k/topic">#话题#</a>',
    });
    final body = find.descendant(of: _bubble, matching: find.byType(EmojiText));
    expect(tester.widget<EmojiText>(body).text, text);
    expect(find.descendant(of: _bubble, matching: find.byType(TextButton)),
        findsNothing);
    await _tapSpan(tester, body, text, '@Alice');
    await _tapSpan(tester, body, text, '#话题#');
    expect(fixture.mentions, ['Alice']);
    expect(fixture.topics, ['#话题#']);
  });

  testWidgets('a short link resolved to a mention leaves only the inline label',
      (tester) async {
    final fixture = _ChatFixture();
    await fixture.open(
      tester,
      {..._message, 'text': '<a href="https://t.cn/ref">@Alice</a>'},
      resolveShortLink: (uri) async {
        expect(uri, Uri.parse('https://t.cn/ref'));
        return Uri.parse('https://m.weibo.cn/u/123');
      },
    );
    final body = find.descendant(of: _bubble, matching: find.byType(EmojiText));
    expect(tester.widget<EmojiText>(body).text, '@Alice');
    expect(find.text('https://t.cn/ref'), findsNothing);
    await _tapSpan(tester, body, '@Alice', '@Alice');
    expect(fixture.mentions, ['Alice']);
  });

  testWidgets(
      'received DM supports copy, quote, forward and confirmed deletion',
      (tester) async {
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final fixture = _ChatFixture();
    await fixture.open(tester, {..._message, 'text': 'Hello'});
    await _openActions(tester);
    for (final label in ['Copy', 'Reply', 'Forward', 'Delete']) {
      expect(_action(label), findsOneWidget);
    }
    expect(_action('Recall'), findsNothing);
    expect(_action('React'), findsNothing);
    await _choose(tester, 'Copy');
    expect(copied, 'Hello');
    expect(find.text('Copied'), findsOneWidget);

    await tester.enterText(_composer, 'Unsent draft');
    await tester.pump();
    await _openActions(tester);
    await _choose(tester, 'Reply');
    const expected =
        '「@Alice:Hello」\n- - - - - - - - - - - - - - -\nUnsent draft';
    final controller = tester.widget<TextField>(_composer).controller!;
    expect(controller.text, expected);
    expect(controller.selection.extentOffset, expected.length);
    await _openActions(tester);
    await _choose(tester, 'Reply');
    expect(controller.text, expected);

    await _openActions(tester);
    await _choose(tester, 'Forward');
    expect(fixture.forwarded, ['Hello']);
    await _openActions(tester);
    await _choose(tester, 'Delete');
    expect(find.text('Delete this message?'), findsOneWidget);
    expect(fixture.writes, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(fixture.writes.single.$1, '/webim/2/direct_messages/destroy.json');
    expect(fixture.writes.single.$2, {'id': '501'});
    expect(_bubble, findsNothing);
    expect(find.text('Hello'), findsNothing);
  });

  testWidgets('recent own DM can be recalled', (tester) async {
    final fixture = _ChatFixture();
    await fixture.open(tester, {
      ..._message,
      'sender_id': '1',
      'text': 'Recent',
      'time': DateTime.now().millisecondsSinceEpoch,
    });
    await _openActions(tester);
    expect(_action('Recall'), findsOneWidget);
    await _choose(tester, 'Recall');
    expect(fixture.writes.single.$1, '/webim/2/direct_messages/recall.json');
    expect(fixture.writes.single.$2, {'id': '501'});
    expect(find.text('Message recalled'), findsOneWidget);
    expect(find.byType(DeletedMessageLabel), findsOneWidget);
    expect(_bubble, findsNothing);
    expect(find.text('Recent'), findsNothing);
  });

  testWidgets('own DM older than three minutes hides recall', (tester) async {
    final fixture = _ChatFixture();
    await fixture.open(tester, {
      ..._message,
      'sender_id': '1',
      'text': 'Old',
      'time': DateTime.now()
          .subtract(const Duration(minutes: 4))
          .millisecondsSinceEpoch,
    });
    await _openActions(tester);
    expect(_action('Recall'), findsNothing);
    expect(_action('Delete'), findsOneWidget);
  });

  testWidgets('group reaction picker and pills toggle the count and selection',
      (tester) async {
    final fixture = _ChatFixture();
    await fixture.open(
      tester,
      {
        ..._message,
        'text': 'Group',
        'time': DateTime.now().millisecondsSinceEpoch
      },
      group: true,
      webImRows: [
        {
          'mid': '501',
          'attitude_info': {
            'attitudes': [
              {'name': '[赞]', 'count': 2, 'selected': 0}
            ],
          },
        },
      ],
    );
    expect(fixture.groupReads, 1);
    final like = find.byKey(const ValueKey('chat-reaction-501-赞'));
    final timestamp = find.byKey(const ValueKey('chat-time-501'));
    expect(tester.getTopLeft(like).dy,
        greaterThan(tester.getBottomLeft(_bubble).dy));
    expect(tester.getBottomLeft(like).dy,
        lessThan(tester.getTopLeft(timestamp).dy));
    Finder count(String value) =>
        find.descendant(of: like, matching: find.text(' $value'));
    Color? pillColor() =>
        tester.element(like).findAncestorWidgetOfExactType<Material>()?.color;
    final unselectedColor = pillColor();
    expect(count('2'), findsOneWidget);
    await _openActions(tester);
    await _choose(tester, '表态');
    expect(
        find.byKey(const ValueKey('chat-react-option-doge')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-react-option-赞')));
    await tester.pumpAndSettle();
    expect(count('3'), findsOneWidget);
    expect(pillColor(),
        Theme.of(tester.element(like)).colorScheme.primaryContainer);
    await tester.tap(like);
    await tester.pumpAndSettle();
    expect(count('2'), findsOneWidget);
    expect(pillColor(), unselectedColor);
    expect(fixture.writes.map((request) => request.$1),
        everyElement('/webim/groupchat/attitude.json'));
    expect(fixture.writes.map((request) => request.$2), [
      {'gid': '90', 'mid': '501', 'attitude': '赞', 'type': '1'},
      {'gid': '90', 'mid': '501', 'attitude': '赞', 'type': '2'},
    ]);

    fixture.writeResult = {'result': false};
    await tester.tap(like);
    await tester.pumpAndSettle();
    expect(find.text('表态失败，请重试'), findsOneWidget);
    expect(count('2'), findsOneWidget);
    expect(pillColor(), unselectedColor);
  });

  testWidgets(
      'unsupported text-only message renders localized fallback in English instead of blank bubble',
      (tester) async {
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (uri) async {
        final older = uri.queryParameters.containsKey('max_mid') ||
            uri.queryParameters.containsKey('max_id');
        return {
          'ok': 1,
          'data': {
            'msgs': older
                ? []
                : [
                    {
                      'id': '601',
                      'sender_id': '2',
                      'sender_screen_name': '微博用户',
                      'text': '此消息类型暂不支持显示',
                    },
                    {
                      'id': '602',
                      'sender_id': '2',
                      'sender_screen_name': 'Alice',
                      'text': '此消息类型暂不支持显示',
                      'url_struct': [
                        {'url_long': _postUrl, 'title': 'Shared post'},
                      ],
                    },
                  ],
          },
        };
      },
    );

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: ChatThread(
        api: api,
        chat: (
          id: '90',
          group: true,
          request: false,
          title: '群聊',
          preview: '此消息类型暂不支持显示',
          unread: 0,
          avatar: null,
          ext: null,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // AppBar title, group sender fallback, and text-only unsupported bubble are localized.
    expect(find.text('Group chat'), findsOneWidget);
    expect(find.text('Weibo user'), findsOneWidget);
    expect(find.text('This message type is not supported yet'), findsOneWidget);
    expect(find.text('此消息类型暂不支持显示'), findsNothing);
    expect(find.text('群聊'), findsNothing);
    expect(find.text('微博用户'), findsNothing);

    // The message WITH a shared link still suppresses the redundant placeholder text.
    final bubble602 = find.byKey(const ValueKey('chat-bubble-602'));
    expect(
      find.descendant(
        of: bubble602,
        matching: find.text('This message type is not supported yet'),
      ),
      findsNothing,
    );
  });

  testWidgets('ChatInbox localizes fallback title and preview sentinels in English',
      (tester) async {
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (uri) async {
        if (uri.path == '/message/msglist') {
          return {
            'ok': 1,
            'data': [
              {
                'scheme': '/message/chat?uid=2',
                'user': {'id': '2', 'screen_name': ''},
                'text': '此消息类型暂不支持显示',
                'unread': 0,
              },
              {
                'scheme': '/message/chat?gid=99',
                'title': '',
                'text': 'Hello group',
                'unread': 0,
              },
            ],
          };
        }
        return {'ok': 1, 'data': []};
      },
    );

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: ChatInbox(api: api)),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Weibo user'), findsOneWidget);
    expect(find.text('Group chat'), findsOneWidget);
    expect(find.text('This message type is not supported yet'), findsOneWidget);
    expect(find.text('微博用户'), findsNothing);
    expect(find.text('群聊'), findsNothing);
    expect(find.text('此消息类型暂不支持显示'), findsNothing);
  });
}
