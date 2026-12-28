import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/chat/chat_inbox_views.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/messages/unread_counts.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/navigation/shell/adaptive_shell_rail.dart';
import 'package:flutterweibo/ui/responsive_reading_layout.dart';
import 'package:material_ui/material_ui.dart';

void _setViewport(WidgetTester tester, double width, double height,
    {double bottomPadding = 0}) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = Size(width, height);
  tester.view.padding = FakeViewPadding(bottom: bottomPadding);
  tester.view.viewPadding = FakeViewPadding(bottom: bottomPadding);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.view.resetPadding();
    tester.view.resetViewPadding();
  });
}

FeedController _makeFeedController() {
  final posts = [
    for (var i = 1; i <= 5; i++)
      WeiboPost(id: '$i', author: '作者$i', authorUid: '10$i', text: '正文内容 $i'),
  ];
  return FeedController(load: (_) async => FeedPage(posts: posts));
}

PostDetailApi _makeDetailApi() => PostDetailApi(
      getJson: (uri) async {
        if (uri.path == '/statuses/show') {
          return {
            'ok': 1,
            'data': {
              'idstr': '1',
              'text': '详情正文 1',
              'user': {'idstr': '101', 'screen_name': '作者1'},
            },
          };
        }
        if (uri.path.contains('hotflow') || uri.path.contains('comments/show')) {
          return {'ok': 1, 'data': {'data': []}};
        }
        return {'ok': 1, 'data': []};
      },
    );

ChatApi _makeChatApi() => ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (uri) async {
        if (uri.path == '/api/chat/list') {
          return {
            'ok': 1,
            'data': {
              'msgs': [
                {'idstr': '501', 'sender_id': '100', 'text': '你好，平板布局'},
              ],
            },
          };
        }
        return {
          'ok': 1,
          'data': [
            {
              'scheme': '/message/chat?uid=100',
              'title': '好友甲',
              'text': '最近怎么样',
            },
            {
              'scheme': '/message/chat?uid=101',
              'title': '好友乙',
              'text': '晚点聊',
            },
          ],
        };
      },
    );

Widget _buildShellApp({
  required FeedController feedController,
  PostDetailApi? detailApi,
  ChatApi? chatApi,
  UnreadCounts unread = const UnreadCounts(),
  ValueChanged<double>? onBottomInset,
}) =>
    wrapWithAppLiquidGlass(
      MaterialApp(
        restorationScopeId: 'tablet-test',
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: ClientShell(
          accountStatus: '已登录',
          authenticated: true,
          unread: unread,
          onLogin: () {},
          onSearch: (_, __) {},
          onProfile: () {},
          onClearSession: () async {},
          onFeedSelected: (_) {},
          notificationFeedBuilder: (_, kind, __, ___) =>
              Center(child: Text('notice-${kind.name}')),
          chatsBuilder: chatApi == null
              ? null
              : (_, scroll, leading) =>
                  ChatInbox(api: chatApi, scroll: scroll, leadingItems: leading),
          feedBuilder: (index, scroll) => Builder(
            builder: (feedContext) {
              final bottomInset =
                  ClientShell.homeFeedBottomInsetOf(feedContext);
              onBottomInset?.call(bottomInset);
              return FeedList(
                controller: feedController,
                scrollController: scroll,
                storageKey: 'tablet-feed-$index',
                hasSession: true,
                detailApi: detailApi,
                topContentInset: ClientShell.homeFeedTopInsetOf(feedContext),
                bottomOverlayClearance: bottomInset,
                onOpenSession: () {},
              );
            },
          ),
        ),
      ),
    );

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  for (final size in const [Size(390, 844), Size(800, 600)]) {
    testWidgets(
      '< 840 (${size.width.toInt()}x${size.height.toInt()}) keeps bottom nav, no rail, and full-width column',
      (tester) async {
        _setViewport(tester, size.width, size.height, bottomPadding: 16);
        final feedController = _makeFeedController();
        addTearDown(feedController.dispose);
        await feedController.refresh();
        double? bottomInset;

        await tester.pumpWidget(_buildShellApp(
          feedController: feedController,
          onBottomInset: (value) => bottomInset = value,
        ));
        await tester.pumpAndSettle();

        expect(find.byType(GlassBottomNavigation), findsOneWidget);
        expect(find.byType(AdaptiveShellRail), findsNothing);
        final navRect = tester.getRect(find.byType(GlassBottomNavigation));
        expect(bottomInset, closeTo(navRect.height, 0.1));
        expect(
            bottomInset, lessThan(16.0 + GlassBottomNavigation.overlayClearance));
        expect(tester.getSize(find.byType(PostCard).first).width, size.width);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    '900x700 shows AdaptiveShellRail, hides bottom nav, constrains FeedSlivers to 688px, and splits ChatInbox',
    (tester) async {
      _setViewport(tester, 900, 700, bottomPadding: 20);
      final feedController = _makeFeedController();
      addTearDown(feedController.dispose);
      await feedController.refresh();
      final chatApi = _makeChatApi();
      double? bottomInset;

      await tester.pumpWidget(_buildShellApp(
        feedController: feedController,
        chatApi: chatApi,
        unread: const UnreadCounts(direct: 1),
        onBottomInset: (value) => bottomInset = value,
      ));
      await tester.pumpAndSettle();

      expect(find.byType(AdaptiveShellRail), findsOneWidget);
      expect(find.byType(GlassBottomNavigation), findsNothing);
      expect(bottomInset, 20.0);
      expect(
        tester.getSize(find.byType(PostCard).first).width,
        kReadingColumnMaxWidth,
      );

      final strings = AppLocalizations.of(
        tester.element(find.byType(ClientShell)),
      )!;
      await tester.tap(find.text(strings.bottomNotifications));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(strings.chatTab));
      await tester.tap(find.text(strings.chatTab));
      await tester.pumpAndSettle();

      expect(find.byType(ChatInbox), findsOneWidget);
      expect(find.text(strings.tabletSelectChatPrompt), findsOneWidget);
      expect(find.byType(ChatThread), findsNothing);
      expect(tester.getSize(find.byType(ChatInboxBody)).width, 360.0);

      await tester.tap(find.text('好友甲'));
      await tester.pumpAndSettle();

      expect(find.text(strings.tabletSelectChatPrompt), findsNothing);
      expect(find.byType(ChatThread), findsOneWidget);
      expect(find.text('你好，平板布局'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byType(ChatThread)).dx,
        greaterThan(tester.getTopLeft(find.byType(ChatInboxBody)).dx),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '1180x820 opens PostDetailPage in MasterDetailPostWorkspace right pane and dismisses via close button',
    (tester) async {
      _setViewport(tester, 1180, 820);
      final feedController = _makeFeedController();
      addTearDown(feedController.dispose);
      await feedController.refresh();
      final detailApi = _makeDetailApi();

      await tester.pumpWidget(_buildShellApp(
        feedController: feedController,
        detailApi: detailApi,
      ));
      await tester.pumpAndSettle();

      final strings = AppLocalizations.of(
        tester.element(find.byType(ClientShell)),
      )!;
      expect(find.byType(PostDetailPage), findsNothing);
      expect(find.text(strings.tabletCloseDetailPane), findsNothing);
      expect(
        tester.getSize(find.byType(PostCard).first).width,
        kReadingColumnMaxWidth,
      );

      await tester.tap(find.text('正文内容 1'));
      await tester.pumpAndSettle();

      expect(find.byType(FeedList), findsOneWidget);
      expect(find.byType(PostDetailPage), findsOneWidget);
      expect(find.text(strings.tabletCloseDetailPane), findsOneWidget);
      final paneWidth = tester
          .getSize(find.byKey(const ValueKey('master-detail-right-pane')))
          .width;
      final workspaceWidth = 1180.0 - AdaptiveShellRail.width - 1.0;
      expect(paneWidth, greaterThanOrEqualTo(380.0));
      expect(paneWidth, inInclusiveRange(workspaceWidth * 0.42, workspaceWidth * 0.48));
      expect(
        tester.getTopLeft(find.byType(PostDetailPage)).dx,
        greaterThan(tester.getTopLeft(find.byType(FeedList)).dx),
      );

      await tester.tap(find.text(strings.tabletCloseDetailPane));
      await tester.pumpAndSettle();

      expect(find.byType(PostDetailPage), findsNothing);
      expect(find.text(strings.tabletCloseDetailPane), findsNothing);
      expect(
        tester.getSize(find.byType(PostCard).first).width,
        kReadingColumnMaxWidth,
      );
      expect(responsiveReadingPadding(800.0), EdgeInsets.zero);
      expect(
        900.0 - responsiveReadingPadding(900.0).horizontal,
        kReadingColumnMaxWidth,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
