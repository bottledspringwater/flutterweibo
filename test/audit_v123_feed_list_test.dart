import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/feed/account_library_api.dart';
import 'package:flutterweibo/feed/account_library_page.dart';
import 'package:flutterweibo/feed/favorite_tag_picker.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/feed/grouped_repost_card.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/feed/keyword_filters.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/session/app_mutation_bus.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    );

Map<String, dynamic> _favorites(String id, String text) => {
      'ok': 1,
      'total_page': 1,
      'data': {
        'status': [
          {'idstr': id, 'text_raw': text},
        ],
      },
    };

class _PendingTimelineStore extends ReadingStore {
  final disk = Completer<Map<String, dynamic>>();
  final writes = <Map<String, dynamic>>[];
  var reads = 0;

  @override
  Future<Map<String, dynamic>> loadTimeline(String uid, String key) {
    reads++;
    return disk.future;
  }

  @override
  Future<void> saveTimeline(
      String uid, String key, Map<String, dynamic> snapshot) async {
    writes.add(snapshot);
  }
}

void main() {
  setUp(() {
    AppMutationBus.instance.resetForTest();
    FlutterSecureStorage.setMockInitialValues({});
  });

  for (final tag in ['0', '-1']) {
    testWidgets('favorites scope $tag does not invalidate its own fetch',
        (tester) async {
      final store = ReadingStore()..owner.value = '42';
      addTearDown(store.dispose);
      final fetches = <String>[];
      Future<Map<String, dynamic>> get(Uri uri) async {
        if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '42'};
        if (uri.path == '/ajax/favorites/tags') {
          return {'ok': 1, 'tags': [], 'total_number': 0};
        }
        final tid = uri.queryParameters['tid'] ?? '0';
        fetches.add(tid);
        return tid == '0'
            ? _favorites('101', '全部内容')
            : _favorites('102', '未加标签内容');
      }

      final api = AccountLibraryApi(getJson: get);
      final detail = PostDetailApi(getJson: get);
      Future<void> mount(bool visible) async {
        await tester.pumpWidget(ReadingScope(
          store: store,
          child: _app(Scaffold(
            body: TickerMode(
              enabled: visible,
              child: AccountLibraryPage(
                uid: '42',
                api: api,
                detailApi: detail,
                embeddedTab: AccountLibraryTab.favorites,
                revisitRefreshInterval: const Duration(hours: 1),
                onLogin: () {},
              ),
            ),
          )),
        ));
        await tester.pumpAndSettle();
      }

      await mount(true);
      if (tag == '-1') {
        await tester
            .tap(find.byKey(const ValueKey('account-library-tag-filter')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('favorite-tag--1')));
        await tester.pumpAndSettle();
      }
      expect(
          store.favorites.value[tag == '0' ? '101' : '102']?.favorited, isTrue);
      await mount(false);
      await mount(true);
      expect(fetches.where((tid) => tid == tag), hasLength(1));

      await mount(false);
      store.recordFavorite('42', '103', true);
      await mount(true);
      expect(fetches.where((tid) => tid == tag), hasLength(2));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('library controllers survive the account replacement frame',
      (tester) async {
    var uid = '42';
    final oldCatalog = Completer<Map<String, dynamic>>();
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': uid};
      if (uri.path == '/ajax/favorites/tags') return oldCatalog.future;
      return _favorites(uid, '账号 $uid');
    }

    final api = AccountLibraryApi(getJson: get);
    final detail = PostDetailApi(getJson: get);
    Widget host({VoidCallback? duringBuild}) => _app(Scaffold(
          body: Column(
            children: [
              Expanded(
                child: AccountLibraryPage(
                  uid: uid,
                  api: api,
                  detailApi: detail,
                  embeddedTab: AccountLibraryTab.favorites,
                  onLogin: () {},
                ),
              ),
              Builder(builder: (_) {
                duringBuild?.call();
                return const SizedBox.shrink();
              }),
            ],
          ),
        ));

    await tester.pumpWidget(host());
    await tester.pumpAndSettle();
    final list = tester.widget<FeedList>(find.byType(FeedList));
    await tester.tap(find.byKey(const ValueKey('account-library-tag-filter')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final tags = tester
        .widget<FavoriteTagPicker>(find.byType(FavoriteTagPicker))
        .controller;
    final oldControllers = [list.controller, list.scrollController!, tags];
    void listener() {}
    var checkedDuringBuild = false;
    uid = '43';
    await tester.pumpWidget(host(duringBuild: () {
      if (checkedDuringBuild) return;
      for (final controller in oldControllers) {
        controller.addListener(listener);
        controller.removeListener(listener);
      }
      checkedDuringBuild = true;
    }));
    expect(tester.takeException(), isNull);
    expect(checkedDuringBuild, isTrue);
    for (final controller in oldControllers) {
      expect(
          () => controller.addListener(listener), throwsA(isA<FlutterError>()));
    }
    oldCatalog.complete({
      'ok': 1,
      'tags': [
        {'id': 5, 'tag': '旧账号标签'}
      ],
      'total_number': 1,
    });
    await tester.pumpAndSettle();
    expect(find.byType(FavoriteTagPicker), findsNothing);
    expect(find.text('账号 43'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'not interested submits after the feed rebuilds with its sheet open',
      (tester) async {
    final target = WeiboPost.fromJson({
      'idstr': '99001',
      'text_raw': '反馈目标微博',
      'user': {'id': '100', 'screen_name': '关注博主'},
      'mblog_menus_new': [
        {
          'type': 'mblog_menus_no_interst',
          'name': '对此条不感兴趣',
          'actionlog': {'act_code': 4778, 'mid': '99001'},
        },
      ],
    });
    final controller = FeedController(
      load: (_) async => FeedPage(posts: [
        target,
        const WeiboPost(id: '99002', author: '其他博主', text: '其他微博'),
      ]),
    );
    addTearDown(controller.dispose);
    await controller.refresh();
    final writes = <Uri>[];
    final api = PostActionsApi(
      getJson: (_) async => const {},
      postForm: (_, __) async => const {'ok': 1},
      desktopPostJson: (uri, _) async {
        writes.add(uri);
        return const {'ok': 1};
      },
    );
    await tester.pumpWidget(_app(PostActions(
      api: api,
      child: Scaffold(
        body: FeedList(
          controller: controller,
          storageKey: 'following',
          hasSession: true,
          onOpenSession: () {},
        ),
      ),
    )));
    await tester.pumpAndSettle();

    final card = find.byWidgetPredicate(
      (widget) => widget is PostCard && widget.post.id == target.id,
      skipOffstage: false,
    );
    final initialCallback = tester.widget<PostCard>(card).onNotInterested;
    expect(initialCallback, isNotNull);
    await tester.longPress(find.text(target.text));
    await tester.pumpAndSettle();
    expect(find.text('不感兴趣'), findsOneWidget);
    controller.removePost('99002');
    await tester.pumpAndSettle();
    expect(tester.widget<PostCard>(card).onNotInterested,
        isNot(same(initialCallback)));

    await tester.tap(find.text('不感兴趣'));
    await tester.pumpAndSettle();
    expect(writes.map((uri) => uri.path), ['/ajax/feed/throwbatch']);
    expect(controller.posts, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('grouped reposts respect content and reposter filters',
      (tester) async {
    final filters = KeywordFilters();
    addTearDown(filters.dispose);
    const original = WeiboPost(id: '10', author: '原作者', text: '原帖内容');
    const reposts = [
      WeiboPost(
          id: '11',
          author: '甲',
          authorUid: '11',
          text: '甲的转发',
          retweet: original),
      WeiboPost(
          id: '12',
          author: '乙',
          authorUid: '12',
          text: '乙的转发',
          retweet: original),
    ];
    await filters.setShowPlaceholder(false);
    await tester.pumpWidget(_app(KeywordFilterScope(
      filters: filters,
      child: Scaffold(
        body: GroupedRepostCard(
          posts: reposts,
          buildPost: (post) => PostCard(post: post),
          readingKey: ValueKey<String>.new,
        ),
      ),
    )));
    final strings = lookupAppLocalizations(const Locale('zh'));
    final originalCard = find.byWidgetPredicate(
      (widget) => widget is PostCard && widget.post.id == original.id,
    );
    final header = find.text(strings.groupedRepostCount(2));
    expect(header, findsOneWidget);
    expect(originalCard, findsOneWidget);

    await filters.setType(ContentFilterType.reposts, true);
    await tester.pumpAndSettle();
    final group = find.byType(GroupedRepostCard);
    expect(tester.getSize(group), Size.zero);
    expect(header, findsNothing);
    expect(originalCard, findsNothing);

    await filters.setShowPlaceholder(true);
    await tester.pumpAndSettle();
    expect(find.text(strings.filterViewOnce), findsOneWidget);
    expect(header, findsNothing);
    expect(originalCard, findsNothing);

    await filters.setType(ContentFilterType.reposts, false);
    await filters.setShowPlaceholder(false);
    await filters.muteAccount('11', '甲');
    await tester.pumpAndSettle();
    expect(find.text('甲'), findsNothing);
    expect(find.text('乙'), findsOneWidget);
    expect(find.text(strings.groupedRepostCount(1)), findsOneWidget);
    expect(originalCard, findsOneWidget);

    await filters.muteAccount('12', '乙');
    await tester.pumpAndSettle();
    expect(tester.getSize(group), Size.zero);
    expect(originalCard, findsNothing);

    await filters.setShowPlaceholder(true);
    await tester.pumpAndSettle();
    expect(find.text(strings.filterViewOnce), findsOneWidget);
    expect(header, findsNothing);
    expect(originalCard, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'grouped repost header aligns 13sp label and compact capsule symmetrically at 14px',
      (tester) async {
    const original = WeiboPost(id: '20', author: '原作者', text: '原帖正文');
    const reposts = [
      WeiboPost(id: '21', author: '甲', text: '甲的转发', retweet: original),
      WeiboPost(id: '22', author: '乙', text: '乙的转发', retweet: original),
    ];
    await tester.pumpWidget(_app(Scaffold(
      body: GroupedRepostCard(
        posts: reposts,
        buildPost: (post) => PostCard(post: post),
        readingKey: ValueKey<String>.new,
      ),
    )));
    await tester.pumpAndSettle();

    final strings = lookupAppLocalizations(const Locale('zh'));
    final header = find.text(strings.groupedRepostCount(2));
    final expandText = find.text(strings.groupedRepostExpand);
    final button = find.descendant(
      of: find.byType(GroupedRepostCard),
      matching: find.byType(TextButton),
    );
    expect(header, findsOneWidget);
    expect(expandText, findsOneWidget);
    expect(button, findsOneWidget);

    final headerRichText = tester.widget<RichText>(
      find.descendant(of: header, matching: find.byType(RichText)),
    );
    final buttonRichText = tester.widget<RichText>(
      find.descendant(of: expandText, matching: find.byType(RichText)),
    );
    expect(headerRichText.text.style?.fontSize, 13);
    expect(headerRichText.text.style?.fontWeight, FontWeight.w500);
    expect(buttonRichText.text.style?.fontSize, 13);
    expect(buttonRichText.text.style?.fontWeight, FontWeight.w500);

    final cardRect = tester.getRect(
      find.ancestor(of: header, matching: find.byType(Card)).first,
    );
    final headerRect = tester.getRect(header);
    final expandTextRect = tester.getRect(expandText);
    final expandMaterialRect = tester.getRect(
      find.descendant(of: button, matching: find.byType(Material)).first,
    );
    expect((headerRect.center.dy - expandTextRect.center.dy).abs(),
        lessThanOrEqualTo(1.0));
    expect((headerRect.center.dy - expandMaterialRect.center.dy).abs(),
        lessThanOrEqualTo(1.0));
    expect(headerRect.left - cardRect.left, closeTo(14.0, 0.5));
    expect(cardRect.right - expandMaterialRect.right, closeTo(14.0, 0.5));

    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.text(strings.groupedRepostCollapse), findsOneWidget);
    final collapseMaterialRect = tester.getRect(
      find.descendant(of: button, matching: find.byType(Material)).first,
    );
    expect(cardRect.right - collapseMaterialRect.right, closeTo(14.0, 0.5));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final networkFirst in [false, true]) {
    test('refresh wins over disk (network completes first: $networkFirst)',
        () async {
      final store = _PendingTimelineStore();
      addTearDown(store.dispose);
      final network = Completer<FeedPage>();
      final controller = FeedController(
        load: (_) => network.future,
        readingStore: store,
      );
      addTearDown(controller.dispose);
      const cached = WeiboPost(id: '1', author: '作者', text: '旧微博');
      const fresh = WeiboPost(id: '2', author: '作者', text: '新微博');
      final restoring = controller.restoreTimeline('42');
      final refreshing = controller.refresh();
      void finishNetwork() => network.complete(FeedPage(
            posts: [fresh],
            next: const FeedCursor({'since_id': 'network'}),
          ));
      if (networkFirst) {
        finishNetwork();
        await refreshing;
      }
      store.disk.complete({
        'posts': [postToSnapshot(cached)],
        'anchor': cached.id,
        'older': {'since_id': 'disk'},
      });
      await restoring;
      expect(controller.posts, networkFirst ? [fresh] : isEmpty);
      expect(controller.readingAnchor, isNull);
      if (!networkFirst) {
        finishNetwork();
        await refreshing;
      }

      expect(controller.posts, [fresh]);
      expect(controller.nextCursor?.parameters, {'since_id': 'network'});
      expect(controller.readingOwner, '42');
      expect(ReadingStore.decodePosts(store.writes.single['posts']).single.id,
          fresh.id);
      await controller.restoreTimeline('42');
      expect(store.reads, 1);
      expect(controller.posts, [fresh]);
    });
  }

  test('rate-limited super-topic does not request a fallback feed', () async {
    final paths = <String>[];
    const rateLimit =
        FeedException('Rate limited', rateLimited: true, httpStatus: 429);
    final api = HomeBoardsApi((uri) async {
      paths.add(uri.path);
      return switch (uri.path) {
        '/ajax/statuses/config' => {'ok': 1, 'data': '123'},
        '/ajax/feed/allGroups' => {
            'ok': 1,
            'groups': [
              {
                'title': '默认分组',
                'group': [
                  {'title': '超话社区', 'gid': '102123'}
                ],
              },
            ],
          },
        '/ajax/feed/groupstimeline' => throw rateLimit,
        _ => throw StateError('Unexpected request: ${uri.path}'),
      };
    });
    await expectLater(
      api.fetch(homeBoards[28]!, null, uid: '123'),
      throwsA(same(rateLimit)),
    );
    expect(paths, [
      '/ajax/statuses/config',
      '/ajax/feed/allGroups',
      '/ajax/feed/groupstimeline',
    ]);
  });
}
