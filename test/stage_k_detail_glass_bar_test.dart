import 'dart:ui' show Tristate;

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/detail_action_bar_settings.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_actions_settings.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/sharing/share_menu.dart';
import 'package:flutterweibo/ui/app_ui.dart';

const _post = WeiboPost(id: '123', author: '作者', text: '测试正文');
final _capsule = find.byKey(const Key('detail-action-bar'));
Finder _inCapsule(Finder matching) =>
    find.descendant(of: _capsule, matching: matching);

Future<void> _openDetail(
  WidgetTester tester, {
  bool reduceTransparency = false,
  bool canRepost = true,
  bool includeLikeStatus = true,
  List<String>? writes,
  int comments = 0,
}) async {
  var liked = false;
  final api = PostDetailApi(getJson: (uri) async {
    if (uri.path == '/statuses/show') {
      return {
        'ok': 1,
        'data': {
          'idstr': _post.id,
          'text': _post.text,
          'can_repost': canRepost,
          if (includeLikeStatus) 'attitudes_status': liked ? 1 : 0,
        },
      };
    }
    return {
      'ok': 1,
      'data': {
        'max': 0,
        'data': [
          for (var index = 1; index <= comments; index++)
            {
              'id': '$index',
              'text': '第 $index 条评论',
              'user': {'screen_name': '读者'},
            },
        ],
      },
    };
  });
  await tester.pumpWidget(PostActions(
    api: PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'st': 'test-token', 'login': true},
      },
      postForm: (uri, _) async {
        writes?.add(uri.path);
        if (uri.path == '/api/attitudes/create') liked = true;
        if (uri.path == '/api/attitudes/destroy') liked = false;
        return {'ok': 1};
      },
    ),
    child: MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (_, child) => GlassAccessibilityScope(
        reduceTransparency: reduceTransparency,
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => AppRow(
            title: '打开详情',
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => PostDetailPage(initial: _post, api: api),
            )),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('打开详情'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await AppHaptics.load();
    await DetailActionBarSettings.load();
    await FeedActionsSettings.load();
  });

  testWidgets('detail AppBar keeps Back, Share and More with no initial title',
      (tester) async {
    await _openDetail(tester);
    final bar = find.byType(AppBar);
    expect(tester.widget<AppBar>(bar).title, isNull);
    final back =
        find.descendant(of: bar, matching: find.byType(GlassCircleButton));
    final bookmark = find.descendant(
        of: bar, matching: find.byKey(const ValueKey('detail-top-bookmark')));
    final share = find.descendant(of: bar, matching: find.byType(ShareButton));
    final more = find.descendant(of: bar, matching: find.byTooltip('更多操作'));
    expect(back, findsOneWidget);
    expect(bookmark, findsNothing);
    expect(share, findsOneWidget);
    expect(more, findsOneWidget);
    final group =
        find.descendant(of: bar, matching: find.byType(GlassActionGroup));
    expect(group, findsOneWidget);
    expect(find.ancestor(of: share, matching: group), findsOneWidget);
    expect(find.ancestor(of: more, matching: group), findsOneWidget);
    final center = tester.getCenter(bar).dx;
    expect(tester.getCenter(back).dx, lessThan(center));
    expect(tester.getCenter(share).dx, greaterThan(center));
    expect(tester.getCenter(more).dx, greaterThan(tester.getCenter(share).dx));
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.byType(PostDetailPage), findsNothing);
  });

  testWidgets('docked bar retains quick-reply pill, tooltips, semantics, haptics and behavior',
      (tester) async {
    await AppHaptics.setMode(AppHapticMode.all);
    final feedback = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          feedback.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    final writes = <String>[];
    await _openDetail(tester, writes: writes);
    feedback.clear();
    expect(_inCapsule(find.text('写评论…')), findsOneWidget);
    expect(_inCapsule(find.byIcon(Icons.image_outlined)), findsOneWidget);
    for (final (label, icon) in [
      ('转发', Icons.repeat_rounded),
      ('赞', Icons.favorite_border_rounded),
      ('收藏', Icons.bookmark_border_rounded),
    ]) {
      expect(_inCapsule(find.byIcon(icon)), findsOneWidget);
      expect(_inCapsule(find.byTooltip(label)), findsOneWidget);
      expect(_inCapsule(find.bySemanticsLabel(label)), findsOneWidget);
    }
    expect(_inCapsule(find.byTooltip('评论')), findsOneWidget);
    expect(_inCapsule(find.bySemanticsLabel('评论')), findsOneWidget);

    await tester.tap(_inCapsule(find.byTooltip('转发')));
    await tester.pumpAndSettle();
    expect(feedback, ['HapticFeedbackType.selectionClick']);
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pumpAndSettle();
    expect(writes.single, '/api/statuses/repost');

    feedback.clear();
    await tester.tap(_inCapsule(find.byTooltip('评论')));
    await tester.pumpAndSettle();
    expect(feedback, ['HapticFeedbackType.selectionClick']);
    await tester.enterText(find.byType(TextField), '一条新评论');
    await tester.pump();
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pumpAndSettle();
    expect(writes.last, '/api/comments/create');

    feedback.clear();
    await tester.tap(_inCapsule(find.byTooltip('赞')));
    await tester.pumpAndSettle();
    expect(feedback, ['HapticFeedbackType.lightImpact']);
    expect(writes.last, '/api/attitudes/create');
    expect(_inCapsule(find.byIcon(Icons.favorite_rounded)), findsOneWidget);
    expect(_inCapsule(find.byTooltip('已赞')), findsOneWidget);
    final likedSemantics = _inCapsule(find.bySemanticsLabel('已赞'));
    expect(likedSemantics, findsOneWidget);
    expect(
      tester
          .getSemantics(likedSemantics)
          .getSemanticsData()
          .flagsCollection
          .isToggled,
      Tristate.isTrue,
    );
    final heart = tester.widget<Icon>(
      _inCapsule(find.byIcon(Icons.favorite_rounded)),
    );
    expect(heart.color, const Color(0xffc52543));

    await tester.tap(_inCapsule(find.byTooltip('已赞')));
    await tester.pumpAndSettle();
    expect(writes.last, '/api/attitudes/destroy');
    expect(
        _inCapsule(find.byIcon(Icons.favorite_border_rounded)), findsOneWidget);
  });

  testWidgets('detail can like a post without a reported like status',
      (tester) async {
    final writes = <String>[];
    await _openDetail(tester, includeLikeStatus: false, writes: writes);

    await tester.tap(_inCapsule(find.byTooltip('赞')));
    await tester.pumpAndSettle();

    expect(writes, ['/api/attitudes/create']);
    expect(_inCapsule(find.byTooltip('已赞')), findsOneWidget);
  });

  testWidgets('docked bar stays anchored at bottom while last comment clears it',
      (tester) async {
    await _openDetail(tester, comments: 20);
    final surface = _capsule;
    expect(surface, findsOneWidget);
    final rect = tester.getRect(surface);
    expect(rect.left, 0);
    expect(rect.height, greaterThanOrEqualTo(52));
    expect(
        tester.getCenter(_inCapsule(find.byKey(const ValueKey('action-like')))).dx,
        greaterThan(
            tester.getCenter(_inCapsule(find.byKey(const ValueKey('action-comment')))).dx));
    expect(
        find.descendant(
          of: find.byType(PostDetailPage),
          matching: find.byType(BackdropFilter),
        ),
        findsNWidgets(2));
    final scroll =
        tester.widget<CustomScrollView>(find.byType(CustomScrollView));
    scroll.controller!.jumpTo(scroll.controller!.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(tester.getRect(surface), rect);
    expect(tester.getBottomRight(find.text('第 20 条评论')).dy, lessThan(rect.top));
  });

  testWidgets('appearance selection docks action icons left and survives a reload',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: ClientShell(
        authenticated: true,
        accountStatus: 'Connected',
        onClearSession: () async {},
        feedBuilder: (_, __) => const SizedBox.shrink(),
        onFeedSelected: (_) {},
        onLogin: () {},
        onProfile: () {},
        onSearch: (_, __) {},
      ),
    ));
    await tester.tap(find.byTooltip('Me'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Post detail action');
    await tester.pumpAndSettle();
    final row = find.widgetWithText(AppRow, 'Post detail action bar');
    await tester.scrollUntilVisible(row, 150,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    expect(tester.widget<AppRow>(row).value, 'Bottom right (default)');
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bottom left'));
    await tester.pumpAndSettle();
    expect(tester.widget<AppRow>(row).value, 'Bottom left');
    expect(DetailActionBarSettings.side.value, DetailActionBarSide.left);

    const storage = FlutterSecureStorage();
    final saved = await storage.readAll();
    FlutterSecureStorage.setMockInitialValues({});
    await DetailActionBarSettings.load();
    expect(DetailActionBarSettings.side.value, DetailActionBarSide.right);
    await _openDetail(tester);
    expect(
        tester.getCenter(_inCapsule(find.byKey(const ValueKey('action-like')))).dx,
        greaterThan(
            tester.getCenter(_inCapsule(find.byKey(const ValueKey('action-comment')))).dx));
    FlutterSecureStorage.setMockInitialValues(saved);
    await DetailActionBarSettings.load();
    await tester.pumpAndSettle();
    expect(
        tester.getCenter(_inCapsule(find.byKey(const ValueKey('action-like')))).dx,
        lessThan(
            tester.getCenter(_inCapsule(find.byKey(const ValueKey('action-comment')))).dx));
  });

  testWidgets('reduced transparency uses an opaque docked surface',
      (tester) async {
    await _openDetail(tester, reduceTransparency: true, canRepost: false);
    expect(_inCapsule(find.byType(GlassContainer)), findsNothing);
    final box = tester.widget<DecoratedBox>(
      find.descendant(of: _capsule, matching: find.byType(DecoratedBox)).first,
    );
    expect(
      find.descendant(
        of: find.byType(PostDetailPage),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );
    expect((box.decoration as BoxDecoration).color!.a, 1);
    expect(_inCapsule(find.byType(BackdropFilter)), findsNothing);
    final repost = tester.widget<Semantics>(_inCapsule(find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == '转发',
    )));
    expect(repost.properties.enabled, isFalse);
  });

  testWidgets(
      'detail action bar repost, comment, and like require long press when enabled',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await FeedActionsSettings.load();
    await FeedActionsSettings.setLongPressActions(true);
    addTearDown(() async {
      FlutterSecureStorage.setMockInitialValues({});
      await FeedActionsSettings.load();
    });
    final writes = <String>[];
    await _openDetail(tester, writes: writes);

    final repost = _inCapsule(find.byKey(const ValueKey('action-repost')));
    final comment = _inCapsule(find.byKey(const ValueKey('action-comment')));
    final like = _inCapsule(find.byKey(const ValueKey('action-like')));

    await tester.tap(repost);
    await tester.pump();
    expect(find.byType(ActionComposer), findsNothing);
    expect(find.text('请长按转发、评论或点赞'), findsOneWidget);

    await tester.tap(comment);
    await tester.pump();
    expect(find.byType(ActionComposer), findsNothing);

    await tester.tap(like);
    await tester.pump();
    expect(writes, isEmpty);
    expect(find.text('请长按转发、评论或点赞'), findsOneWidget);

    await tester.longPress(like);
    await tester.pumpAndSettle();
    expect(writes, ['/api/attitudes/create']);

    await tester.longPress(repost);
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);
    Navigator.of(tester.element(find.byType(ActionComposer))).pop();
    await tester.pumpAndSettle();

    await tester.longPress(comment);
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);
  });

  testWidgets(
      'quick empty exit from detail action bar offers to enable long-press repost & comment',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await FeedActionsSettings.load();
    addTearDown(() async {
      FlutterSecureStorage.setMockInitialValues({});
      await FeedActionsSettings.load();
    });
    await _openDetail(tester);

    final repost = _inCapsule(find.byKey(const ValueKey('action-repost')));
    await tester.tap(repost);
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);

    await tester.tap(find.descendant(
        of: find.byType(AppBar), matching: find.byIcon(Icons.close)));
    await tester.pumpAndSettle();

    expect(find.text('误点了转发或评论？可开启“长按才触发转评赞”'), findsOneWidget);
    await tester.tap(find.text('开启'));
    await tester.pumpAndSettle();
    expect(find.text('已开启'), findsOneWidget);
    expect(FeedActionsSettings.longPressActions.value, isTrue);
  });
}
