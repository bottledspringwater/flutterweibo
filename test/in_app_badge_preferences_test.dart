import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/chat/chat_badge_display_scope.dart';
import 'package:flutterweibo/messages/chat/chat_inbox_views.dart';
import 'package:flutterweibo/messages/notifications/notification_settings.dart';
import 'package:flutterweibo/messages/notifications/notification_settings_page.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/messages/unread_counts.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/ui/app_ui.dart';

const _defaults = NotificationPreferences(epoch: 'a', idBase: 1);

class _Delivery implements NotificationDelivery {
  int requests = 0;
  @override
  Future<bool> granted() async => false;
  @override
  Future<bool> requestPermission() async {
    requests++;
    return false;
  }

  @override
  Future<void> cancel(int id) async {}
  @override
  Future<void> show(NotificationNotice notice) async {}
  @override
  Future<bool> sendTestNotification() async => false;
}

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: home,
    );

void main() {
  test('legacy preferences default to badges and gray counts', () {
    final prefs = NotificationPreferences.fromJson({'epoch': 'a', 'base': 1});
    expect(prefs.toJson()['inAppBadges'], true);
    expect(prefs.toJson()['mutedChatBadge'], 'mutedGray');
    final changed = _defaults.copy(
        inAppBadges: false, mutedChatBadge: MutedChatBadgeStyle.hidden);
    final saved = NotificationPreferences.fromJson(changed.toJson());
    expect(saved.inAppBadges, isFalse);
    expect(saved.mutedChatBadge, MutedChatBadgeStyle.hidden);
    expect(saved.hasActiveCategories, isFalse);
    expect(saved.chatKinds, isEmpty);
    expect(saved.copy(enabled: true).chatKinds,
        {NotificationKind.direct, NotificationKind.groups});
    expect(_defaults.chatKinds,
        {NotificationKind.direct, NotificationKind.groups});
    expect(_defaults.copy(kinds: {NotificationKind.likes}).chatKinds, isEmpty);
    expect(_defaults.copy(kinds: {}).hasAnyInAppBadge, isFalse);
  });

  test('filter keeps raw inbox metadata and masks incomplete mentions', () {
    const raw = UnreadCounts(
        comments: 1,
        likes: 2,
        mentions: 3,
        mentionPosts: 1,
        mentionComments: 2,
        completeMentions: false,
        followers: 4,
        direct: 5,
        groups: 6,
        inboxFetched: true,
        rawDirect: 9,
        rawGroups: 10,
        mutedSignature: 'm');
    expect(raw.filterForInApp(null), same(raw));
    final hidden =
        raw.filterForInApp(_defaults.copy(inAppBadges: false, enabled: true));
    expect(hidden.notificationCounters.values, everyElement(0));
    expect(hidden.completeMentions, isTrue);
    expect((hidden.mentionPosts, hidden.mentionComments), (0, 0));
    expect((
      hidden.inboxFetched,
      hidden.rawDirect,
      hidden.rawGroups,
      hidden.mutedSignature
    ), (
      true,
      9,
      10,
      'm'
    ));
    expect(hidden.chatPreviews, same(raw.chatPreviews));
    expect(raw.filterForInApp(_defaults).completeMentions, isFalse);
    expect(raw.likes, 2);
  });

  testWidgets('categories and quiet row choices work without OS permission',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 1450));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('badge-settings-');
      final store = NotificationStore(path: '${dir.path}/state.db');
      final delivery = _Delivery();
      final settings = NotificationSettings(store: store, delivery: delivery);
      try {
        await settings.refresh();
        await tester
            .pumpWidget(_app(NotificationSettingsPage(settings: settings)));
        await tester.pumpAndSettle();
        AppSwitchRow row(String label) => tester
            .widget<AppSwitchRow>(find.widgetWithText(AppSwitchRow, label));
        Future<void> save(String label, bool Function() done) async {
          await tester.tap(find.text(label).last);
          await tester.pumpAndSettle();
          for (var i = 0; i < 100 && !done(); i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await tester.pump();
          }
          await tester.pumpAndSettle();
          expect(done(), isTrue);
        }

        expect(row('接收系统通知').value, isFalse);
        expect(row('应用内红点提示').value, isTrue);
        const labels = ['评论', '赞', '@我的', '新粉丝', '私信', '群聊'];
        for (final label in labels) {
          expect(row(label).onChanged, isNotNull);
          await save(label, () => !row(label).value);
        }
        expect((await store.read()).kinds, isEmpty);
        await save('群聊', () => row('群聊').value);
        final epoch = (await store.read()).epoch;
        await save('应用内红点提示', () => !row('应用内红点提示').value);
        for (final label in labels) {
          expect(row(label).onChanged, isNull);
        }
        for (final (label, style) in [
          ('隐藏行内角标', MutedChatBadgeStyle.hidden),
          ('弱化灰色数字', MutedChatBadgeStyle.mutedGray)
        ]) {
          await tester.tap(find.text('免打扰与关闭提醒的会话角标'));
          await tester.pumpAndSettle();
          expect(find.byIcon(Icons.check_rounded), findsOneWidget);
          await save(
              label, () => settings.preferences!.mutedChatBadge == style);
          expect((await store.read()).mutedChatBadge, style);
        }
        expect((await store.read()).epoch, epoch);
        expect((await store.read()).inAppBadges, isFalse);
        expect(delivery.requests, 0);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        settings.dispose();
        await store.close();
        await dir.delete(recursive: true);
      }
    });
  });

  testWidgets('shell filters Likes, group, direct and follower badges live',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    Future<void> render(UnreadCounts raw, NotificationPreferences prefs) async {
      await tester.pumpWidget(_app(ClientShell(
        feedBuilder: (_, scroll) => ListView(controller: scroll),
        onFeedSelected: (_) {},
        accountStatus: '已登录',
        authenticated: true,
        boards: homeBoards,
        onLogin: () {},
        onSearch: (_, __) {},
        onProfile: () {},
        onPeople: () {},
        onClearSession: () async {},
        chatsBuilder: (_, __, ___) => const SizedBox.shrink(),
        notificationFeedBuilder: (_, __, ___, ____) => const SizedBox.shrink(),
        unread: raw.filterForInApp(prefs),
      )));
      await tester.pumpAndSettle();
    }

    final bar = find.byType(GlassBottomNavigation);
    bool dot(int i) =>
        (tester.widget<GlassBottomNavigation>(bar).destinations[i].icon
                as AppUnreadBadge)
            .isLabelVisible;
    bool tab(String name) => tester
        .widget<Badge>(find
            .ancestor(of: find.text(name), matching: find.byType(Badge))
            .first)
        .isLabelVisible;
    Future<void> open(String name) async {
      await tester.tapAt(tester.getCenter(
          find.descendant(of: bar, matching: find.bySemanticsLabel(name))));
      await tester.pumpAndSettle();
    }

    const likes = UnreadCounts(likes: 4);
    await render(likes, _defaults);
    await open('消息');
    expect(dot(3), isTrue);
    expect(tab('赞'), isTrue);
    final directOnly = _defaults.copy(kinds: {NotificationKind.direct});
    await render(likes, directOnly);
    expect(dot(3), isFalse);
    expect(tab('赞'), isFalse);
    await render(const UnreadCounts(groups: 8), directOnly);
    expect(tab('私信'), isFalse);
    expect(dot(3), isFalse);
    const chats = UnreadCounts(groups: 8, direct: 2, followers: 7);
    await render(chats, directOnly);
    expect(chats.filterForInApp(directOnly).direct, 2);
    expect(tab('私信'), isTrue);
    expect(dot(3), isTrue);
    expect(dot(4), isFalse);
    final off = _defaults.copy(inAppBadges: false);
    await render(chats, off);
    expect(tab('私信'), isFalse);
    expect(dot(3), isFalse);
    await render(chats, _defaults);
    await open('我的');
    expect(dot(4), isTrue);
    expect(find.text('7'), findsOneWidget);
    for (final prefs in [directOnly, off]) {
      await render(chats, prefs);
      expect(dot(4), isFalse);
      expect(find.text('7'), findsNothing);
    }
  });

  testWidgets('row badges distinguish muted and disabled categories',
      (tester) async {
    Future<void> render(
        {bool muted = false,
        bool group = false,
        ChatBadgeDisplayConfig? config,
        int unread = 3}) async {
      Widget tile = ChatInboxConversationTile(
        chat: (
          id: '1',
          group: group,
          request: false,
          title: 'Chat',
          preview: 'Preview',
          unread: unread,
          avatar: null,
          ext: null
        ),
        pinned: false,
        muted: muted,
        showProfileTap: false,
        getJson: (_) async => {},
        onTap: () {},
      );
      if (config != null)
        tile = ChatBadgeDisplayScope(config: config, child: tile);
      await tester.pumpWidget(_app(Scaffold(body: tile)));
    }

    await render();
    expect(find.byKey(const ValueKey('chat-unread-active-1')), findsOneWidget);
    await render(unread: 0);
    expect(find.byType(Badge), findsNothing);
    for (final (muted, group) in [
      (true, false),
      (false, false),
      (false, true)
    ]) {
      for (final style in MutedChatBadgeStyle.values) {
        await render(
            muted: muted,
            group: group,
            config: ChatBadgeDisplayConfig(
                showDirectBadge: muted || group,
                showGroupBadge: !group,
                mutedStyle: style));
        if (style == MutedChatBadgeStyle.hidden) {
          expect(find.byType(Badge), findsNothing);
        } else {
          final finder = find.byKey(const ValueKey('chat-unread-muted-1'));
          final badge = tester.widget<Badge>(finder);
          final colors = Theme.of(tester.element(finder)).colorScheme;
          expect(badge.backgroundColor, colors.surfaceContainerHighest);
          expect(badge.textColor, colors.onSurfaceVariant);
          expect(find.text('3'), findsOneWidget);
        }
      }
    }
  });
}
