import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';

void main() {
  Future<void> mount(WidgetTester tester,
      {required Future<Map<String, dynamic>> Function(Uri, Map<String, String>)
          send,
      bool? liked = false,
      bool? initialLiked,
      Future<void>? initialDetailReady,
      bool? Function()? latestLiked,
      bool canRepost = true,
      bool Function()? failRefresh}) async {
    var reads = 0;
    final api = PostDetailApi(getJson: (uri) async {
      if (uri.path == '/statuses/show') {
        final isInitialRead = reads++ == 0;
        if (isInitialRead && initialDetailReady != null)
          await initialDetailReady;
        if (!isInitialRead && (failRefresh?.call() ?? false)) {
          throw const FeedException('刷新失败');
        }
        return {
          'ok': 1,
          'data': {
            'idstr': '123',
            'text': '正文',
            if ((latestLiked?.call() ?? liked) != null)
              'attitudes_status': (latestLiked?.call() ?? liked)! ? 1 : 0,
            'can_repost': canRepost
          }
        };
      }
      return {
        'ok': 1,
        'data': {'data': [], 'max': 0}
      };
    });
    await tester.pumpWidget(PostActions(
        api: PostActionsApi(
            getJson: (_) async => {
                  'ok': 1,
                  'data': {'st': 'test-token', 'login': true}
                },
            postForm: send),
        child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: const [Locale('zh'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: PostDetailPage(
                initial: WeiboPost(
                    id: '123', author: '作者', text: '正文', liked: initialLiked),
                api: api))));
    if (initialDetailReady == null) await tester.pumpAndSettle();
  }

  testWidgets('overflow menu adds and removes a favorite after confirmation',
      (tester) async {
    final paths = <String>[];
    await mount(tester, send: (uri, form) async {
      paths.add(uri.path);
      expect(form['id'], '123');
      expect(form['st'], 'test-token');
      return {'ok': 1};
    });
    Future<void> choose(String item) async {
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    await choose('收藏');
    expect(find.text('已收藏'), findsOneWidget);
    await choose('取消收藏');
    expect(paths, ['/api/statuses/createfav', '/api/statuses/destroyfav']);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('收藏'), findsOneWidget);
  });

  testWidgets('comment failure keeps draft and explicit retry sends once',
      (tester) async {
    var calls = 0;
    await mount(tester, send: (_, form) async {
      calls++;
      if (calls == 1) return {'ok': 0, 'msg': '发送失败'};
      return {'ok': 1};
    });
    await tester.tap(find.byKey(const Key('action-comment')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '保留这段评论');
    await tester.pump();
    expect(calls, 0);
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pumpAndSettle();
    expect(find.text('保留这段评论'), findsOneWidget);
    expect(find.textContaining('发送失败'), findsWidgets);
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets(
      'like remains successful when refresh fails and blocks duplicate taps',
      (tester) async {
    final response = Completer<Map<String, dynamic>>();
    var calls = 0;
    await mount(tester,
        failRefresh: () => true,
        send: (_, __) {
          calls++;
          return response.future;
        });
    await tester.tap(find.byKey(const Key('action-like')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('action-like')));
    expect(calls, 1);
    response.complete({'ok': 1});
    await tester.pumpAndSettle();
    expect(find.byTooltip('已赞'), findsOneWidget);
  });

  testWidgets(
      'repost without a note sends once and blocks dismissal while pending',
      (tester) async {
    final response = Completer<Map<String, dynamic>>();
    var calls = 0;
    await mount(tester, send: (uri, form) {
      expect(uri.path, '/api/statuses/repost');
      expect(form['content'], '转发微博');
      calls++;
      return response.future;
    });
    await tester.tap(find.byKey(const Key('action-repost')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(calls, 1);
    expect(find.byType(TextField), findsOneWidget);
    response.complete({'ok': 1});
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets(
      'manual refresh accepts server like state after successful action',
      (tester) async {
    await mount(tester,
        latestLiked: () => false, send: (_, __) async => {'ok': 1});
    await tester.tap(find.byKey(const Key('action-like')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('已赞'), findsOneWidget);
    await tester
        .widget<RefreshIndicator>(find.bySubtype<RefreshIndicator>())
        .onRefresh();
    await tester.pumpAndSettle();
    expect(find.byTooltip('赞'), findsOneWidget);
  });

  testWidgets('comment success refresh supersedes a slow initial list',
      (tester) async {
    final initialList = Completer<Map<String, dynamic>>();
    var listReads = 0;
    Map<String, dynamic> rows(String text) => {
          'ok': 1,
          'data': {
            'data': [
              {
                'id': '5',
                'text': text,
                'user': {'screen_name': '读者'}
              }
            ],
            'max': 1
          }
        };
    final api = PostDetailApi(getJson: (uri) async {
      if (uri.path == '/statuses/show')
        return {
          'ok': 1,
          'data': {'idstr': '123', 'text': '正文'}
        };
      if (listReads++ == 0) return initialList.future;
      return rows('最新评论');
    });
    await tester.pumpWidget(PostActions(
        api: PostActionsApi(
            getJson: (_) async => {
                  'ok': 1,
                  'data': {'login': true, 'st': 'token'}
                },
            postForm: (_, __) async => {'ok': 1}),
        child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: const [Locale('zh'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: PostDetailPage(
                initial: const WeiboPost(id: '123', author: '作者', text: '正文'),
                api: api))));
    await tester.pump();
    await tester.tap(find.byKey(const Key('action-comment')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byType(TextField), '最新评论');
    await tester.pump();
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(listReads, 2);
    expect(find.text('最新评论'), findsOneWidget);
    initialList.complete(rows('过期评论'));
    await tester.pumpAndSettle();
    expect(find.text('过期评论'), findsNothing);
    expect(find.text('最新评论'), findsOneWidget);
  });

  testWidgets('can unlike before detail loads and retains the result',
      (tester) async {
    final initialDetail = Completer<void>();
    final writes = <String>[];
    await mount(
      tester,
      liked: true,
      initialLiked: true,
      initialDetailReady: initialDetail.future,
      send: (uri, _) async {
        writes.add(uri.path);
        return {'ok': 1};
      },
    );

    expect(find.byTooltip('已赞'), findsOneWidget);
    await tester.tap(find.byKey(const Key('action-like')));
    await tester.pump();
    expect(writes, ['/api/attitudes/destroy']);
    expect(find.byTooltip('赞'), findsOneWidget);

    initialDetail.complete();
    await tester.pumpAndSettle();
    expect(find.byTooltip('赞'), findsOneWidget);
  });

  testWidgets('forbidden repost is disabled', (tester) async {
    var writes = 0;
    await mount(tester, canRepost: false, send: (_, __) async {
      writes++;
      return {'ok': 1};
    });

    final explanation = find.text('此微博不允许转发');
    expect(explanation, findsOneWidget);
    expect(find.ancestor(of: explanation, matching: find.byType(Chip)),
        findsNothing);

    final button = find.byKey(const Key('action-repost'));
    final semantics = tester.widget<Semantics>(find.ancestor(
      of: button,
      matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.button == true),
    ));
    expect(semantics.properties.enabled, isFalse);
    expect(semantics.properties.onTap, isNull);
    expect(semantics.properties.onLongPress, isNull);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(writes, 0);
  });
}
