import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/detail/sub_comment_sheet.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

void main() {
  testWidgets('cached feed shows top progress until a background refresh ends',
      (tester) async {
    const inset = 88.0;
    const posts = FeedPage(
        posts: [WeiboPost(id: '1', author: 'Author', text: 'Cached post')]);
    final response = Completer<FeedPage>();
    final feed = FeedController(load: (_) => response.future)
      ..restoreCachedPage(posts);
    addTearDown(feed.dispose);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: FeedList(
          controller: feed,
          storageKey: 'background-refresh',
          hasSession: true,
          onOpenSession: () {},
          topContentInset: inset,
        ),
      ),
    ));

    final bar = find.byKey(const ValueKey('feed-top-refresh-bar'));
    expect(bar, findsNothing);
    final refresh = feed.refresh();
    await tester.pump();
    expect(bar, findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(bar).minHeight, 2);
    expect(tester.getTopLeft(bar).dy,
        tester.getTopLeft(find.byType(FeedList)).dy + inset);
    response.complete(posts);
    await refresh;
    await tester.pumpAndSettle();
    expect(bar, findsNothing);
  });

  testWidgets('manual indicator stays visible while joining a feed refresh',
      (tester) async {
    const posts = FeedPage(
        posts: [WeiboPost(id: '1', author: 'Author', text: 'Cached post')]);
    final response = Completer<FeedPage>();
    var calls = 0;
    final feed = FeedController(load: (_) {
      calls++;
      return response.future;
    })
      ..restoreCachedPage(posts);
    addTearDown(feed.dispose);
    final indicatorController = AppRefreshController();
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: AppRefreshSlot(
          controller: indicatorController,
          child: FeedList(
            controller: feed,
            storageKey: 'joined-refresh',
            hasSession: true,
            onOpenSession: () {},
          ),
        ),
      ),
    ));

    final background = feed.refresh();
    final manual = indicatorController.trigger();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 500));
    final spinner = find.byType(RefreshProgressIndicator);
    expect(spinner, findsOneWidget);
    expect(tester.widget<RefreshProgressIndicator>(spinner).value, isNull);
    expect(indicatorController.isRefreshing, isTrue);
    expect(find.byKey(const ValueKey('feed-top-refresh-bar')), findsNothing);
    expect(calls, 1);

    response.complete(posts);
    await tester.pumpAndSettle();
    await Future.wait([background, manual]);
    expect(spinner, findsNothing);
    expect(calls, 1);
  });

  testWidgets('refresh indicator arms in one drag starting at offset 80',
      (tester) async {
    final scroll = ScrollController(initialScrollOffset: 80);
    addTearDown(scroll.dispose);
    final response = Completer<void>();
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android),
      home: Scaffold(
        body: AppRefreshIndicator(
          onRefresh: () {
            calls++;
            return response.future;
          },
          child: ListView(
            controller: scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            children: const [SizedBox(height: 2000)],
          ),
        ),
      ),
    ));

    expect(scroll.offset, 80);
    final gesture = await tester.startGesture(const Offset(400, 100));
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 100));
    await tester.pump();
    expect(scroll.offset, 0);
    await gesture.moveBy(const Offset(0, 200));
    await tester.pump();
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    expect(calls, 0);
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, 1);
    response.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('refresh indicator follows the drag below floating chrome',
      (tester) async {
    const chromeHeight = 88.0;
    final refresh = Completer<void>();
    var calls = 0;
    final posts = FeedPage(posts: [
      for (var i = 1; i <= 30; i++)
        WeiboPost(id: '$i', author: 'Author', text: 'Post $i'),
    ]);
    final feed = FeedController(load: (_) {
      calls++;
      return refresh.future.then((_) => posts);
    })
      ..restoreCachedPage(posts);
    addTearDown(feed.dispose);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: ThemeData(platform: TargetPlatform.android),
      home: Scaffold(
        body: Stack(children: [
          FeedList(
            controller: feed,
            storageKey: 'floating-feed',
            hasSession: true,
            onOpenSession: () {},
            topContentInset: chromeHeight,
          ),
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: chromeHeight,
            child: ColoredBox(color: Colors.black),
          ),
        ]),
      ),
    ));
    final gesture = await tester.startGesture(const Offset(400, 140));
    final indicator = find.byType(RefreshProgressIndicator);
    await gesture.moveBy(const Offset(0, 54));
    await tester.pump();
    final initialY = tester.getTopLeft(indicator).dy;
    final initialProgress =
        tester.widget<RefreshProgressIndicator>(indicator).value!;
    await gesture.moveBy(const Offset(0, 24));
    await tester.pump();
    expect(tester.getTopLeft(indicator).dy, greaterThan(initialY));
    expect(tester.widget<RefreshProgressIndicator>(indicator).value,
        greaterThan(initialProgress));
    expect(calls, 0);
    await gesture.moveBy(const Offset(0, 225));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(calls, 1);
    expect(tester.getTopLeft(indicator).dy, greaterThanOrEqualTo(chromeHeight));
    expect(tester.widget<RefreshProgressIndicator>(indicator).value, isNull);
    refresh.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('micro-scale and fade share progress without repainting content',
      (tester) async {
    var builds = 0;
    var paints = 0;
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: AppPressable(
          onPressed: () => taps++,
          child: Builder(
            builder: (_) {
              builds++;
              return CustomPaint(
                size: const Size(160, 120),
                painter: _PaintCounter(() => paints++),
              );
            },
          ),
        ),
      ),
    ));
    final pressable = find.byType(AppPressable);
    final scale =
        find.descendant(of: pressable, matching: find.byType(ScaleTransition));
    final fade =
        find.descendant(of: pressable, matching: find.byType(FadeTransition));
    final baseline = paints;
    final baselineBuilds = builds;
    final gesture = await tester.startGesture(tester.getCenter(pressable));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 45));
    final scaleValue = tester.widget<ScaleTransition>(scale).scale.value;
    final opacity = tester.widget<FadeTransition>(fade).opacity.value;
    expect(scaleValue, inExclusiveRange(.97, 1));
    expect((1 - scaleValue) / .03, closeTo((1 - opacity) / .15, .001));
    expect(paints, baseline);
    expect(builds, baselineBuilds);
    await gesture.up();
    expect(taps, 1);
    await tester.pumpAndSettle();
    expect(tester.widget<ScaleTransition>(scale).scale.value, 1);
    expect(paints, baseline);
    expect(builds, baselineBuilds);
  });

  for (final (source, theme) in [
    ('mobile', buildAppTheme(Brightness.light)),
    ('desktop', buildAppTheme(Brightness.dark)),
    ('nested mobile', buildAppTheme(Brightness.dark, pureBlack: true)),
  ]) {
    testWidgets('$source comment notification highlights the child on page two',
        (tester) async {
      final cursors = <String?>[];
      final target = _comment('200', 'Exact nested comment');
      await _openCommentNotification(
        tester,
        source: source,
        theme: theme,
        children: (uri) async {
          expect(uri.queryParameters['cid'], '300');
          final cursor = uri.queryParameters['max_id'];
          cursors.add(cursor);
          return cursor == '0'
              ? _childPage([
                  for (var i = 0; i < 22; i++)
                    _comment('${500 + i}', 'Earlier reply $i'),
                ], '11')
              : _childPage([target], '0');
        },
      );
      expect(find.byType(PostDetailPage), findsOneWidget);
      expect(find.byType(SubCommentSheet), findsOneWidget);
      // The original post is shown behind the sub-comment sheet.
      expect(find.text('Original post', skipOffstage: false), findsWidgets);
      expect(cursors, ['0', '11']);
      final reply = find.text('Exact nested comment').hitTestable();
      expect(reply, findsOneWidget);
      final row =
          find.ancestor(of: reply, matching: find.byType(AnimatedContainer));
      expect(
        (tester.widget<AnimatedContainer>(row.first).decoration
                as BoxDecoration)
            .color,
        isNot(Colors.transparent),
      );
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(reply, findsOneWidget);
      expect(
        (tester.widget<AnimatedContainer>(row.first).decoration
                as BoxDecoration)
            .color,
        Colors.transparent,
      );
    });
  }

  testWidgets('missing reply stops seeking after five short pages',
      (tester) async {
    var calls = 0;
    await _openCommentNotification(
      tester,
      children: (_) async => _childPage([], '${++calls}'),
    );
    await tester.pump(const Duration(seconds: 4));
    expect(calls, 5);
    expect(find.text('Root comment'), findsWidgets);
    expect(find.byType(SubCommentSheet), findsOneWidget);
    expect(find.byType(PostDetailPage), findsOneWidget);
  });

  testWidgets('manual scroll cancels seeking while a page is pending',
      (tester) async {
    final pending = Completer<Map<String, dynamic>>();
    var calls = 0;
    final earlier = [
      for (var i = 0; i < 25; i++) _comment('${500 + i}', 'Earlier reply $i'),
    ];
    await _openCommentNotification(
      tester,
      children: (_) {
        calls++;
        return calls == 1
            ? Future.value(_childPage(earlier, '11'))
            : pending.future;
      },
      settle: false,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, 2);
    await tester.drag(
        find.byType(CustomScrollView).last, const Offset(0, -100));
    pending
        .complete(_childPage([_comment('200', 'Exact nested comment')], '12'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Exact nested comment').hitTestable(), findsNothing);
    expect(find.byType(PostDetailPage), findsOneWidget);
  });

  testWidgets('reply seek terminates when the server cycles cursors',
      (tester) async {
    final cursors = <String?>[];
    await _openCommentNotification(
      tester,
      children: (uri) async {
        final cursor = uri.queryParameters['max_id'];
        cursors.add(cursor);
        return _childPage([], cursor == '11' ? '12' : '11');
      },
    );
    expect(cursors, ['0', '11', '12']);
    expect(find.text('Root comment'), findsWidgets);
    expect(find.byType(SubCommentSheet), findsOneWidget);
  });

  testWidgets('leaving the thread stops the locator after an in-flight page',
      (tester) async {
    final pending = Completer<Map<String, dynamic>>();
    final cursors = <String?>[];
    await _openCommentNotification(
      tester,
      children: (uri) {
        cursors.add(uri.queryParameters['max_id']);
        return pending.future;
      },
      settle: false,
    );
    expect(cursors, ['0']);
    await tester.pageBack();
    await tester.pumpAndSettle();
    pending.complete(_childPage([], '11'));
    await tester.pumpAndSettle();
    expect(cursors, ['0']);
    expect(find.text('Notification preview'), findsOneWidget);
  });
}

Map<String, dynamic> _comment(String id, String text) => {
      'idstr': id,
      'text': text,
      'user': {'idstr': '42', 'screen_name': 'Reader'},
    };

Map<String, dynamic> _childPage(List<Map<String, dynamic>> rows, String next) =>
    {'ok': 1, 'data': rows, 'max_id': next, 'max_id_type': 0};

Future<void> _openCommentNotification(
  WidgetTester tester, {
  String source = 'mobile',
  ThemeData? theme,
  required Future<Map<String, dynamic>> Function(Uri) children,
  bool settle = true,
}) async {
  const original = {'idstr': '100', 'text': 'Original post'};
  final root = _comment('300', 'Root comment');
  final row = {
    ..._comment('200', 'Notification preview'),
    'status': original,
    if (source == 'desktop') 'rootidstr': '300',
    'reply_comment': source == 'mobile'
        ? root
        : {
            ..._comment('400', 'Direct parent'),
            'rootid': source == 'nested mobile' ? 300 : 500,
          },
  };
  final api = MessagesApi(
    getDesktopJson: (uri) async {
      if (source != 'desktop') throw StateError('Mobile fixture');
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '42'};
      return {
        'ok': 1,
        'data': {
          'comments': [row]
        }
      };
    },
    getJson: (uri) async {
      switch (uri.path) {
        case '/message/cmt':
          if (source == 'desktop') throw StateError('Desktop fixture');
          return {
            'ok': 1,
            'data': [row]
          };
        case '/comments/hotFlowChild':
          return children(uri);
        case '/comments/hotflow':
          return {
            'ok': 1,
            'data': {
              'data': [root],
              'max_id': '0'
            }
          };
        case '/statuses/show':
          return {'ok': 1, 'data': original};
        default:
          throw StateError('Unexpected fixture request ${uri.path}');
      }
    },
  );
  await tester.pumpWidget(MaterialApp(
    theme: theme,
    home: MessagesPage(
      kind: MessageKind.comments,
      api: api,
      onLogin: () async {},
      sessionGeneration: () => 0,
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Notification preview'));
  await tester.pump();
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 350));
  }
}

class _PaintCounter extends CustomPainter {
  _PaintCounter(this.onPaint);
  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) {
    onPaint();
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.blue);
  }

  @override
  bool shouldRepaint(_PaintCounter oldDelegate) => false;
}
