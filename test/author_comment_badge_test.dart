import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/comment_images.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/detail/sub_comment_sheet.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/identity/user_name.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

typedef _Json = Map<String, dynamic>;

_Json _entry(String id, String text, {String uid = '42', String name = '博主'}) =>
    {
      'idstr': id,
      'text': text,
      'user': {'idstr': uid, 'screen_name': name},
    };

Future<void> _open(WidgetTester tester, List<_Json> comments,
    {List<_Json> replies = const [], String language = 'zh'}) async {
  final api = PostDetailApi(getJson: (uri) async {
    _Json page(List<_Json> rows) => {
          'ok': 1,
          'data': {'data': rows, 'max': 0},
        };
    switch (uri.path) {
      case '/statuses/show':
        return {'ok': 1, 'data': _entry('100', '原帖')};
      case '/comments/hotflow':
        return page(comments);
      case '/comments/hotFlowChild':
        return {'ok': 1, 'total_number': replies.length, 'data': replies};
      case '/api/statuses/repostTimeline':
        return page([_entry('201', '转发正文', name: '转发者')]);
      case '/api/attitudes/show':
        return page([_entry('202', '', name: '点赞者')]);
      default:
        return {'ok': 0};
    }
  });
  await tester.pumpWidget(MaterialApp(
    locale: Locale(language),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: PostDetailPage(
      initial:
          const WeiboPost(id: '100', author: '博主', authorUid: '42', text: '原帖'),
      api: api,
    ),
  ));
  await tester.pumpAndSettle();
}

Finder _badges(Finder parent) =>
    find.descendant(of: parent, matching: find.byType(PostAuthorBadge));

Finder _thread(String id) => find.byWidgetPredicate(
    (widget) => widget is ThreadCommentRow && widget.entry.id == id);

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  test('UID matching trims both sides and rejects absent identities', () {
    expect(isSameWeiboUid(' 42', '42 '), isTrue);
    expect(isSameWeiboUid(null, null), isFalse);
    expect(isSameWeiboUid(' ', ''), isFalse);
    expect(isSameWeiboUid('42', '420'), isFalse);
  });

  for (final (language, label) in [('zh', '作者'), ('en', 'Author')]) {
    testWidgets(
        'only the post author gets a localized comment pill ($language)',
        (tester) async {
      await _open(
          tester,
          [
            _entry('1', '本人评论', name: '改名后的博主'),
            _entry('2', '同名用户', uid: '43'),
          ],
          language: language);
      expect(find.text('同名用户'), findsOneWidget);
      final badge = find.byType(PostAuthorBadge);
      expect(tester.widget<PostAuthorBadge>(badge).compact, isFalse);
      expect(find.descendant(of: badge, matching: find.text(label)),
          findsOneWidget);
      final name = tester.widget<UserName>(
          find.ancestor(of: badge, matching: find.byType(UserName)));
      expect(name.name, '改名后的博主');
    });
  }

  testWidgets('reposts and likes from the same UID stay unmarked',
      (tester) async {
    await _open(tester, [_entry('1', '本人评论')]);
    expect(find.byType(PostAuthorBadge), findsOneWidget);
    for (final (tab, name) in [('转发 0', '转发者'), ('赞 0', '点赞者')]) {
      await _tap(tester, tab);
      expect(find.text(name), findsOneWidget);
      expect(find.byType(PostAuthorBadge), findsNothing);
    }
  });

  testWidgets(
      'collapsed text and photo-only replies keep compact pills beside long names',
      (tester) async {
    const name = '这是一段很长很长需要省略的微博昵称';
    await _open(tester, [
      {
        ..._entry('1', '主评', uid: '43'),
        'reply_count': 9,
        'comments': [
          _entry('11', '文字预览', name: name),
          {
            ..._entry('12', '', name: name),
            'pic': {'url': 'https://wx1.sinaimg.cn/large/photo.jpg'}
          },
        ],
      }
    ]);
    expect(find.text('文字预览'), findsOneWidget);
    expect(find.byType(CommentInlineImageChip), findsOneWidget);
    for (final id in ['11', '12']) {
      final badge = _badges(find.byKey(ValueKey(id)));
      expect(tester.widget<PostAuthorBadge>(badge).compact, isTrue);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('expanded inline replies only mark the post author',
      (tester) async {
    await _open(tester, [
      {
        ..._entry('1', '主评', uid: '43'),
        'reply_count': 4,
      }
    ], replies: [
      _entry('11', '本人回复'),
      for (var i = 12; i <= 14; i++) _entry('$i', '其他回复$i', uid: '43'),
    ]);
    await _tap(tester, '查看 4 条回复');
    expect(tester.widget<ThreadCommentRow>(_thread('11')).inline, isTrue);
    expect(
        tester.widget<PostAuthorBadge>(_badges(_thread('11'))).compact, isTrue);
    expect(_thread('12'), findsOneWidget);
    expect(find.byType(PostAuthorBadge), findsOneWidget);
  });

  testWidgets(
      'drawer and chain mark root, loaded reply and missing author summary',
      (tester) async {
    await _open(tester, [
      {
        ..._entry('1', '主评'),
        'reply_count': 9,
      }
    ], replies: [
      {..._entry('11', '焦点回复'), 'reply_comment': _entry('10', '未加载的上级回复')},
      for (var i = 12; i <= 19; i++) _entry('$i', '其他回复$i', uid: '43'),
    ]);
    await _tap(tester, '查看全部 9 条回复');
    expect(_badges(find.byType(SubCommentSheet)), findsNWidgets(2));
    for (final id in ['1', '11']) {
      expect(tester.widget<PostAuthorBadge>(_badges(_thread(id))).compact,
          isFalse);
    }
    expect(_thread('12'), findsOneWidget);
    expect(_badges(_thread('12')), findsNothing);
    await _tap(tester, '焦点回复');
    await _tap(tester, '查看对话链');
    final chain = find.byKey(const ValueKey('sub-comment-chain-11'));
    expect(_badges(chain), findsNWidgets(3));
    expect(_badges(_thread('11')), findsOneWidget);
    final summary = find.byKey(const ValueKey('missing-chain-node-10'));
    expect(tester.widget<PostAuthorBadge>(_badges(summary)).compact, isTrue);
    expect(tester.takeException(), isNull);
  });
}
