import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show ImageByteFormat, PictureRecorder;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/rendering.dart' show RenderEditable, RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/action_composer.dart'
    show ActionComposer, repostChainPrefix;
import 'package:flutterweibo/detail/comment_images.dart';
import 'package:flutterweibo/detail/original_post_draft.dart'
    show ComposerQuote, OriginalPostDraft;
import 'package:flutterweibo/detail/photo_upload_processor.dart'
    show NativePhotoCompressor;
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/sub_comment_sheet.dart';
import 'package:flutterweibo/emoji/emoji_catalog_store.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/emoji/safe_emoji_text.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/feed/floating_video_overlay.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/identity/user_name.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_composer.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/messages/notifications/notification_keepalive_bridge.dart';
import 'package:flutterweibo/messages/notifications/notification_runtime.dart';
import 'package:flutterweibo/messages/notifications/notification_settings_page.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/navigation/home_board_navigation.dart';
import 'package:flutterweibo/onboarding/welcome_page.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:flutterweibo/settings/photo_exif_settings.dart';
import 'package:flutterweibo/supertopics/supertopic_link.dart';
import 'package:flutterweibo/text/mention_links.dart';
import 'package:flutterweibo/ui/app_binary_controls.dart';
import 'package:flutterweibo/ui/app_refresh_indicator.dart';
import 'package:flutterweibo/ui/app_theme_data.dart';
import 'package:flutterweibo/ui/app_ui.dart' show AppSearchField, AppSwitchRow;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart' show VideoPlayerController;
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

const _locales = [Locale('zh'), Locale('en')];
const _scales = [0.85, 1.0, 2.0];
const _root = DetailEntry(id: '3', author: 'Alex', text: 'Root comment');

Finder _key(String value) => find.byKey(ValueKey(value));
Finder _editable(Finder field) =>
    find.descendant(of: field, matching: find.byType(EditableText));

Future<Map<String, dynamic>> _emptyJson(Uri _) async => const {};
Future<void> _noWrite() async => fail('Unexpected write');

// A live test can have an active cursor or an indeterminate indicator.
Future<void> _frames(WidgetTester tester, [int count = 8]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Widget _app(Widget home,
        {Locale locale = const Locale('en'), double scale = 1}) =>
    MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      theme: buildAppTheme(Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: home,
    );

Widget _actions(Widget child,
        {Future<Map<String, dynamic>> Function(Uri) get = _emptyJson}) =>
    PostActions(
      api: PostActionsApi(
          getJson: get, postForm: (_, __) async => fail('Unexpected write')),
      child: child,
    );

Rect _centered(WidgetTester tester, Finder field, Finder shell,
    {double tolerance = 1}) {
  final bounds = tester.getRect(shell);
  final editable = _editable(field);
  final text = tester.getRect(editable);
  expect(tester.widget<TextField>(field).textAlignVertical,
      TextAlignVertical.center);
  expect(text.center.dy, closeTo(bounds.center.dy, tolerance));
  expect(text.top, greaterThanOrEqualTo(bounds.top));
  expect(text.bottom, lessThanOrEqualTo(bounds.bottom));
  expect(
      text.height,
      greaterThanOrEqualTo(tester
              .state<EditableTextState>(editable)
              .renderEditable
              .preferredLineHeight -
          .5));
  return bounds;
}

void _borderless(WidgetTester tester, Finder field) {
  final decoration = tester
      .widget<InputDecorator>(
        find.descendant(of: field, matching: find.byType(InputDecorator)),
      )
      .decoration;
  expect(decoration.border, InputBorder.none);
  expect(decoration.enabledBorder, InputBorder.none);
  expect(decoration.focusedBorder, InputBorder.none);
  expect(decoration.filled, isFalse);
}

void main({bool expectNoAutoStart = true}) {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const screenOwner = 'v126-device-debug-suite';
  setUpAll(() => MediaSystemControl.setKeepScreenOnFor(screenOwner, true));
  tearDownAll(() => MediaSystemControl.setKeepScreenOnFor(screenOwner, false));

  group('Input & search vertical alignment', () {
    for (final locale in _locales) {
      for (final scale in _scales) {
        group('${locale.languageCode} at ${scale}x', () {
          testWidgets('chat composer aligns and grows upward', (tester) async {
            final input = TextEditingController(text: '挺好看的');
            final emoji = EmojiCatalogStore();
            addTearDown(input.dispose);
            addTearDown(emoji.dispose);
            await tester.pumpWidget(_app(
              Scaffold(
                resizeToAvoidBottomInset: false,
                body: SafeArea(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: EmojiScope(
                      store: emoji,
                      child: ChatComposer(
                        controller: input,
                        enabled: true,
                        canSend: true,
                        onChanged: (_) {},
                        onPickPhoto: _noWrite,
                        onPickFile: _noWrite,
                        onRecordVoice: (_) => _noWrite(),
                        onSend: _noWrite,
                      ),
                    ),
                  ),
                ),
              ),
              locale: locale,
              scale: scale,
            ));
            final shell = _key('chat-input-shell');
            final field = find.byType(TextField);
            final actions = [
              _key('chat-attachment-menu'),
              _key('chat-send'),
            ];
            expect(find.widgetWithIcon(IconButton, Icons.mic_none_rounded),
                findsNothing);
            await tester.enterText(field, '挺好看的');
            await _frames(tester);
            expect(input.text, '挺好看的');
            // Four physical pixels on Pixel 5 are 1.507dp. Allow for
            // that rounding when applying the 1.5dp one-line target.
            final before = _centered(tester, field, shell,
                tolerance: scale < 2 ? 1.51 : 3.2);
            if (scale < 2) {
              expect(before.height, closeTo(44, .5));
            } else {
              // The single scaled line can exceed the shell's 44dp minimum.
              expect(before.height, greaterThanOrEqualTo(44));
            }
            for (final action in actions) {
              final bounds = tester.getRect(action);
              expect(bounds.height, closeTo(44, .5));
              expect(bounds.bottom, closeTo(before.bottom, .5));
              if (scale < 2) {
                expect(bounds.center.dy, closeTo(before.center.dy, .5));
              }
            }
            await tester.enterText(field, '一\n二\n三\n四');
            await _frames(tester);
            final after = tester.getRect(shell);
            expect(after.top, lessThan(before.top));
            expect(after.bottom, closeTo(before.bottom, 1));
            for (final action in actions) {
              expect(tester.getRect(action).bottom, closeTo(after.bottom, 1));
            }
            expect(tester.takeException(), isNull);
          });

          testWidgets('sub-comment reply keeps actions at the bottom',
              (tester) async {
            await tester
                .pumpWidget(_app(_replySheet(), locale: locale, scale: scale));
            await _frames(tester);
            final field = find.byType(TextField);
            final actions = [
              find.widgetWithIcon(
                  IconButton, Icons.add_photo_alternate_outlined),
              _key('sub-comment-send'),
            ];
            final before =
                _centered(tester, field, field, tolerance: scale < 2 ? 2 : 3.2);
            if (scale < 2) {
              expect(before.height, closeTo(44, .5));
            } else {
              expect(before.height, greaterThanOrEqualTo(44));
            }
            for (final action in actions) {
              final rect = tester.getRect(action);
              expect(rect.height, closeTo(44, .5));
              expect(rect.bottom, closeTo(before.bottom, .5));
              if (scale < 2)
                expect(rect.center.dy, closeTo(before.center.dy, .5));
            }
            await tester.enterText(field, '一\n二\n三');
            await _frames(tester);
            final after =
                _centered(tester, field, field, tolerance: scale < 2 ? 2 : 3.2);
            expect(after.top, lessThan(before.top));
            expect(after.bottom, closeTo(before.bottom, 1));
            for (final action in actions) {
              expect(tester.getRect(action).bottom, closeTo(after.bottom, 1));
            }
            expect(tester.takeException(), isNull);
          });

          testWidgets('Search banner has a filled capsule and centers text',
              (tester) async {
            await tester.pumpWidget(_app(
              SearchPage(
                api: SearchApi(getJson: _emptyJson),
                detailApi: PostDetailApi(getJson: _emptyJson),
                initialKind: SearchKind.following,
              ),
              locale: locale,
              scale: scale,
            ));
            await _frames(tester);
            final field = find.byType(TextField);
            final pill = find
                .ancestor(of: field, matching: find.byType(AppSearchField))
                .first;
            final decoration = tester.widget<TextField>(field).decoration!;
            const outline = OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(appCapsuleRadius)),
              borderSide: BorderSide.none,
            );
            expect(decoration.border, outline);
            expect(decoration.enabledBorder, outline);
            expect(decoration.focusedBorder, outline);
            expect(decoration.filled, isTrue);
            final bounds = _centered(tester, field, pill,
                tolerance: 1.6 * scale.clamp(1, 2));
            final icon =
                find.descendant(of: pill, matching: find.byIcon(Icons.search));
            expect(tester.getCenter(icon).dy, closeTo(bounds.center.dy, 1));
            expect(tester.takeException(), isNull);
          });

          testWidgets('ChatThread AppBar search is borderless and centered',
              (tester) async {
            await tester.pumpWidget(_app(
              ChatThread(
                api: ChatApi(
                  uid: '1',
                  sendText: (_, __) => _noWrite(),
                  getJson: (_) async => {
                    'ok': 1,
                    'data': {'msgs': []},
                  },
                ),
                chat: (
                  id: '9',
                  group: true,
                  request: false,
                  title: 'Project',
                  preview: '',
                  unread: 0,
                  avatar: null,
                  ext: null,
                ),
              ),
              locale: locale,
              scale: scale,
            ));
            await _frames(tester);
            final strings =
                AppLocalizations.of(tester.element(find.byType(ChatThread)))!;
            await tester.tap(find.byTooltip(strings.chatThreadSearch));
            await _frames(tester);
            final bar = find.byType(AppBar);
            final field =
                find.descendant(of: bar, matching: find.byType(TextField));
            _borderless(tester, field);
            final toolbar = find.descendant(
                of: bar, matching: find.byType(NavigationToolbar));
            _centered(tester, field, toolbar,
                tolerance: 1.6 * scale.clamp(1, 2));
            expect(
                tester
                    .state<EditableTextState>(_editable(field))
                    .widget
                    .focusNode
                    .hasFocus,
                isTrue);
            expect(tester.takeException(), isNull);
          });
        });
      }

      testWidgets('${locale.languageCode} Reading History search fits 2.0x',
          (tester) async {
        final store = _FixtureReadingStore()..owner.value = '1';
        addTearDown(store.dispose);
        await tester.pumpWidget(_app(
          ReadingHistoryPage(
            store: store,
            uid: '1',
            api: PostDetailApi(getJson: _emptyJson),
            embedded: true,
          ),
          locale: locale,
          scale: 2,
        ));
        await _frames(tester);
        final field = find.byType(TextField);
        final pill = find
            .ancestor(of: field, matching: find.byType(AppSearchField))
            .first;
        final before = _centered(tester, field, pill, tolerance: 3.2);
        expect(before.height, greaterThan(36));
        await tester.enterText(field, '挺好看的');
        await _frames(tester);
        final after = _centered(tester, field, pill, tolerance: 3.2);
        final clear = find.widgetWithIcon(IconButton, Icons.close);
        expect(tester.getCenter(clear).dy, closeTo(after.center.dy, .5));
        expect(after.height, closeTo(before.height, .5));
        await tester.tap(clear);
        await _frames(tester);
        expect(tester.widget<TextField>(field).controller!.text, isEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Profile compact header & two-stage Me scroll', () {
    for (final locale in _locales) {
      testWidgets(
          '${locale.languageCode} compact profile shows the follows-you badge',
          (tester) async {
        await tester.pumpWidget(_actions(
          _app(ProfilePage(uid: '12', getJson: _profileJson), locale: locale),
          get: _profileJson,
        ));
        await _frames(tester, 12);
        final badge = _key('profile-follows-you');
        final banner = _key('profile-banner');
        expect(badge.hitTestable(), findsOneWidget);
        expect(tester.getSize(_key('profile-avatar')), const Size.square(70));
        final bannerRect = tester.getRect(banner);
        final badgeRect = tester.getRect(badge);
        expect(badgeRect.top, greaterThan(bannerRect.bottom));
        expect(badgeRect.right, lessThan(bannerRect.right));
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          '${locale.languageCode} Me expands only on a fresh pull; back selects Posts',
          (tester) async {
        final outer = ScrollController();
        addTearDown(outer.dispose);
        const listKey = ValueKey('fixture-likes');
        await tester.pumpWidget(_app(
            _actions(
                ProfilePage(
                  uid: '12',
                  getJson: _profileJson,
                  scrollController: outer,
                  selfTabs: [
                    const ProfileSelfTab(
                        id: ProfileSelfTab.posts, label: 'Posts'),
                    ProfileSelfTab(
                        id: 'comments',
                        label: 'Comments',
                        builder: (_, __) => ListView(children: const [
                              ListTile(title: Text('Comment fixture'))
                            ])),
                    ProfileSelfTab(
                        id: 'likes',
                        label: 'Likes',
                        builder: (_, __) => ListView.builder(
                              key: listKey,
                              itemCount: 60,
                              itemBuilder: (_, i) =>
                                  ListTile(title: Text('Liked post #$i')),
                            )),
                    const ProfileSelfTab(
                        id: ProfileSelfTab.album, label: 'Photos'),
                  ],
                ),
                get: _profileJson),
            locale: locale));
        await _frames(tester, 12);
        final back = _key('profile-pinned-back');
        final tabs = find.byType(HomeStyleTabs<String>);
        final strip = _key('profile-tabs');
        final name = find.text('Fixture Reader').hitTestable();
        final list = find.byKey(listKey);
        final expandedY = tester.getTopLeft(strip).dy;
        final topInset =
            MediaQuery.paddingOf(tester.element(find.byType(ProfilePage))).top;
        expect(name, findsOneWidget);
        expect(_key('profile-follows-you'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester
            .tap(find.descendant(of: tabs, matching: find.text('Likes')));
        await _frames(tester);

        Future<void> pin() async {
          await tester.drag(list, const Offset(0, -350));
          await _frames(tester, 12);
          expect(back.hitTestable(), findsOneWidget);
          expect(tester.getTopLeft(strip).dy, closeTo(topInset, 1));
          expect(name, findsNothing);
        }

        await pin();
        final inner = tester
            .state<ScrollableState>(find.descendant(
              of: list,
              matching: find.byType(Scrollable),
            ))
            .position;
        final pinnedOffset = outer.offset;
        expect(inner.pixels, greaterThan(inner.minScrollExtent));

        final first = await tester
            .startGesture(tester.getTopLeft(list) + const Offset(100, 24));
        await first.moveBy(const Offset(0, 40));
        await _frames(tester, 1);
        await first
            .moveBy(Offset(0, inner.pixels - inner.minScrollExtent + 80));
        await _frames(tester, 1);
        expect(outer.offset, closeTo(pinnedOffset, .5));
        await first.up();
        await _frames(tester, 12);
        expect(inner.pixels, closeTo(inner.minScrollExtent, .5));
        expect(outer.offset, closeTo(pinnedOffset, .5));
        expect(back.hitTestable(), findsOneWidget);

        await tester.drag(list, Offset(0, pinnedOffset + 80));
        await _frames(tester, 12);
        expect(outer.offset, closeTo(0, .5));
        expect(tester.getTopLeft(strip).dy, closeTo(expandedY, .5));
        expect(name, findsOneWidget);
        expect(back, findsNothing);
        expect(tester.widget<HomeStyleTabs<String>>(tabs).selected, 'likes');

        await pin();
        await tester.tap(back);
        await _frames(tester, 12);
        expect(outer.offset, closeTo(0, .5));
        expect(tester.getTopLeft(strip).dy, closeTo(expandedY, .5));
        expect(name, findsOneWidget);
        expect(back, findsNothing);
        expect(tester.widget<HomeStyleTabs<String>>(tabs).selected,
            ProfileSelfTab.posts);
        expect(find.text('Profile post #1'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  _feedTests();
  _emojiAndCommentTests();
  _notificationTests(expectNoAutoStart: expectNoAutoStart);
  _historicalRegressionTests(expectNoAutoStart: expectNoAutoStart);
}

class _FixtureReadingStore extends ReadingStore {
  @override
  Future<List<WeiboPost>> history(String uid) async => const [
        WeiboPost(id: '1', author: 'Alex', text: 'Reading history fixture'),
      ];
}

Widget _replySheet({
  DetailEntry root = _root,
  DetailEntries page = const DetailEntries([], hasMore: false),
}) =>
    Scaffold(
      resizeToAvoidBottomInset: false,
      body: _actions(SubCommentSheet(
        postId: '1',
        postAuthorUid: '2',
        rootEntry: root,
        getJson: _emptyJson,
        loadReplies: (_, __) async => page,
        onOpenFullComposerReply: (_) async => false,
      )),
    );

Future<Map<String, dynamic>> _profileJson(Uri uri) async {
  if (uri.path == '/api/config') {
    return {
      'ok': 1,
      'data': {'uid': '7', 'login': true, 'st': 'fixture'}
    };
  }
  if (uri.host == 'weibo.com') return {'ok': 0};
  if (uri.queryParameters.containsKey('containerid')) {
    return {
      'ok': 1,
      'data': {
        'statuses': [
          for (var i = 1; i <= 30; i++)
            {'idstr': '$i', 'text': 'Profile post #$i'},
        ],
      },
    };
  }
  return {
    'ok': 1,
    'data': {
      'userInfo': {
        'id': 12,
        'screen_name': 'Fixture Reader',
        'description': 'Fixture biography 简介',
        'follow_count': 37,
        'followers_count': 8,
        'following': false,
        'follow_me': true,
      },
      'tabsInfo': {
        'tabs': [
          {'tab_type': 'weibo', 'containerid': 'posts'}
        ],
      },
    },
  };
}

void _feedTests() {
  group('Home feed refresh animations', () {
    for (final mode in ['programmatic', 'join', 'anywhere']) {
      testWidgets('$mode refresh with cached posts', (tester) async {
        const inset = 32.0;
        final posts = FeedPage(posts: [
          for (var i = 1; i <= 30; i++)
            WeiboPost(id: '$i', author: 'Alex', text: 'Cached post #$i'),
        ]);
        final response = Completer<void>();
        final requests = <FeedCursor?>[];
        final feed = FeedController(load: (cursor) async {
          requests.add(cursor);
          await response.future;
          return posts;
        })
          ..restoreCachedPage(posts);
        final slot = AppRefreshController();
        final scroll =
            ScrollController(initialScrollOffset: mode == 'anywhere' ? 80 : 0);
        addTearDown(feed.dispose);
        addTearDown(scroll.dispose);

        final dragTrace = <String>[];
        await tester.pumpWidget(_app(Scaffold(
          body: NotificationListener<ScrollNotification>(
            onNotification: (event) {
              if (event is ScrollStartNotification ||
                  event is ScrollUpdateNotification ||
                  event is OverscrollNotification ||
                  event is ScrollEndNotification) {
                dragTrace.add('${event.runtimeType} @ ${event.metrics.pixels}');
              }
              return false;
            },
            child: AppRefreshSlot(
              controller: slot,
              child: FeedList(
                controller: feed,
                scrollController: scroll,
                storageKey: 'device-refresh-$mode',
                hasSession: true,
                onOpenSession: () => fail('Unexpected session request'),
                topContentInset: inset,
              ),
            ),
          ),
        )));
        await _frames(tester, 2);
        final list = find.byType(FeedList);
        final bar = _key('feed-top-refresh-bar');
        final spinner = find.byType(RefreshProgressIndicator);
        expect(find.byType(AppRefreshIndicator), findsOneWidget);
        expect(
            tester
                .widget<RefreshIndicator>(find
                    .byWidgetPredicate((widget) => widget is RefreshIndicator))
                .triggerMode,
            RefreshIndicatorTriggerMode.anywhere);
        expect(slot.hasIndicator, isTrue);
        expect(bar, findsNothing);
        expect(requests, isEmpty);
        final background = mode == 'anywhere' ? null : feed.refresh();
        try {
          if (background != null) {
            await _frames(tester, 2);
            expect(find.text('Cached post #1'), findsOneWidget);
            expect(bar, findsOneWidget);
            expect(tester.widget<LinearProgressIndicator>(bar).value, isNull);
            expect(tester.getSize(bar).height, closeTo(2, .01));
            expect(tester.getTopLeft(bar).dy,
                closeTo(tester.getTopLeft(list).dy + inset, .01));
          }
          if (mode != 'programmatic') {
            expect(scroll.offset, mode == 'anywhere' ? 80 : 0);
            final bounds = tester.getRect(list);
            final pull = await tester.startGesture(
                Offset(bounds.center.dx, bounds.top + inset + 32));
            await pull.moveBy(const Offset(0, 30));
            await _frames(tester, 1);
            // Land at the top with the same pointer still down, then keep
            // pulling beyond the edge to arm the anywhere indicator.
            await pull.moveBy(Offset(0, scroll.offset + 12));
            await _frames(tester, 1);
            expect(scroll.offset, closeTo(0, .5));
            await pull.moveBy(Offset(0, bounds.height * .24));
            await _frames(tester, 1);
            await pull.moveBy(Offset(0, bounds.height * .24));
            await _frames(tester, 1);
            await pull.up();
            // Wait longer than the snap and dismissal animations to catch
            // the indicator aborting immediately instead of joining.
            await _frames(tester, 14);
            expect(spinner, findsOneWidget, reason: dragTrace.join(' | '));
            expect(
                tester.widget<RefreshProgressIndicator>(spinner).value, isNull);
            expect(slot.isRefreshing, isTrue);
            expect(bar, findsNothing);
          }
          expect(feed.refreshing, isTrue);
          expect(requests, [null]);
        } finally {
          response.complete();
          await background;
          await _frames(tester, 12);
        }
        expect(feed.refreshing, isFalse);
        expect(feed.error, isNull);
        expect(slot.isRefreshing, isFalse);
        expect(bar, findsNothing);
        expect(spinner, findsNothing);
        expect(requests, [null]);
        expect(tester.takeException(), isNull);
      });
    }
  });
}

void _emojiAndCommentTests() {
  group('Emoji runs & inherited comment images', () {
    testWidgets('mixed text and bundled Weibo tokens use separate font runs',
        (tester) async {
      const date = '2026/27 12月17日 3:00';
      const emoji = ['🩵', '🩷', '🫚', '🐦‍🔥', '📅', '🆚'];
      const tokens = ['[微风]', '[可爱]'];
      final store = EmojiCatalogStore(
          supportDirectory: () async =>
              throw UnsupportedError('Bundled catalog only'));
      addTearDown(store.dispose);
      await tester.runAsync(store.initialize);
      expect(
          tokens.every((token) => store.catalog.entries[token]?.asset != null),
          isTrue);
      await tester.pumpWidget(_app(Scaffold(
        body: EmojiScope(
          store: store,
          child: EmojiText('中文 ${emoji.join(' ')} $date ${tokens.join(' ')}'),
        ),
      )));
      await _frames(tester);
      final rich = find.descendant(
          of: find.byType(EmojiText), matching: find.byType(RichText));
      final paragraph = tester.renderObject<RenderParagraph>(rich);
      final text = tester.widget<Text>(find.descendant(
          of: find.byType(EmojiText), matching: find.byType(Text)));
      final root = text.textSpan! as TextSpan;
      final spans = root.children!.whereType<TextSpan>().toList();
      const emojiFont = 'NotoColorEmojiNew';
      expect(
          spans
              .where((span) => span.style?.fontFamily == emojiFont)
              .map((span) => span.text),
          emoji);
      final ordinary = spans
          .where((span) => RegExp(r'[0-9 ]').hasMatch(span.text ?? ''))
          .toList();
      expect(ordinary.any((span) => span.text!.contains(date)), isTrue);
      expect(
          ordinary.every((span) =>
              (span.style?.fontFamily ?? root.style?.fontFamily) != emojiFont),
          isTrue);
      final plain = root.toPlainText();
      final start = plain.indexOf(date);
      expect(start, greaterThanOrEqualTo(0));
      expect(
          paragraph.getBoxesForSelection(TextSelection(
              baseOffset: start, extentOffset: start + date.length)),
          isNotEmpty);
      expect(root.children!.whereType<WidgetSpan>(), hasLength(tokens.length));
      for (final token in tokens) {
        expect(find.bySemanticsLabel(token), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Pixel 5 renders digits, hashes, spaces, and CJK cleanly across emoji isolation runs',
        (tester) async {
      double selectionWidth(
        List<TextBox> Function(TextSelection) boxesForSelection,
        int start,
        int length,
        String reason,
      ) {
        final boxes = boxesForSelection(
          TextSelection(baseOffset: start, extentOffset: start + length),
        );
        expect(boxes, isNotEmpty, reason: reason);
        return boxes.map((box) => box.right).reduce(math.max) -
            boxes.map((box) => box.left).reduce(math.min);
      }

      Future<double> measureBaseline(String sample, {TextStyle? style}) async {
        // Keep the space between visible glyphs so it is inside the line.
        final text = sample == ' ' ? '0 0' : sample;
        await tester.pumpWidget(_app(Scaffold(
          body: Text(text,
              style: (style ?? const TextStyle()).copyWith(
                fontFamily: 'Roboto',
                fontFamilyFallback: const [],
              )),
        )));
        final paragraph =
            tester.renderObject<RenderParagraph>(find.byType(RichText));
        final width = selectionWidth(paragraph.getBoxesForSelection,
            sample == ' ' ? 1 : 0, sample.length, 'Roboto "$sample"');
        expect(width, greaterThan(0), reason: 'Roboto "$sample"');
        return width;
      }

      final baselines = <String, double>{
        for (final token in ['2026/27', '2.0x', '#', '009'])
          token: await measureBaseline(token),
      };
      final spaceWidth = await measureBaseline(' ');
      final textTheme =
          Theme.of(tester.element(find.byType(RichText))).textTheme;
      final articleTitleWidth = await measureBaseline('2026/27',
          style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700));
      final articleSummaryWidth =
          await measureBaseline('2.0x', style: textTheme.bodySmall);
      final inputBaselines = <String, double>{
        for (final token in ['2026/27', '2.0x'])
          token: await measureBaseline(token, style: textTheme.bodyLarge),
      };

      final store = EmojiCatalogStore(
          supportDirectory: () async =>
              throw UnsupportedError('Bundled catalog only'));
      addTearDown(store.dispose);
      await tester.runAsync(store.initialize);
      final controller =
          EmojiSafeTextEditingController(text: '🗓 2026/27 ⚠ 2.0x');
      addTearDown(controller.dispose);

      const afcText = '📅 2026/27亚冠二级联赛\n🆚 上海申花的1/8决赛\n'
          '#亚冠联赛[超话]# http://t.cn/AXQAk009';
      const shortUrl = 'http://t.cn/AXQAk009';
      final linkStart = afcText.indexOf(shortUrl);
      final afc = EmojiText(
        afcText,
        superTopicLinks: const {'亚冠联赛': '100808'},
        webLinks: {'$linkStart:${linkStart + shortUrl.length}': shortUrl},
        onOpenWeb: (_) {},
      );
      const selectable = SafeEmojiSelectableText('🗓 2026/27 # 2.0x');
      const articleCard = PostArticleCard(
        article: PostArticle(title: '🗓 2026/27 标题', summary: '⚠ 2.0x 摘要'),
      );
      const userName = UserName(name: '⚠ 测试用户 009');
      final field = TextField(controller: controller);
      final emojiTexts = [
        afc,
        const EmojiText('🗓 2026/27 🎙 2.0x'),
        const EmojiText('⚠ 2.0x ❤ 2026/27 ▶ 009'),
      ];
      const safeTexts = [
        SafeEmojiText('❤\u200D🔥 2026/27 ⛓\u200D💥 2.0x'),
        SafeEmojiText('🩵 2026/27 🐦\u200D🔥 2.0x'),
        SafeEmojiText('1\uFE0F\u20E3 2026/27 📅\uFE0E 2.0x'),
      ];
      await tester.pumpWidget(_app(Scaffold(
        body: EmojiScope(
          store: store,
          child: SuperTopicLinkScope(
            onOpen: (_) {},
            child: SingleChildScrollView(
              child: Column(
                children: [
                  ...emojiTexts,
                  ...safeTexts,
                  selectable,
                  userName,
                  articleCard,
                  field,
                ],
              ),
            ),
          ),
        ),
      )));
      await _frames(tester, 4);

      RenderParagraph paragraphFor(Widget surface, String text) {
        return tester.renderObject<RenderParagraph>(find.descendant(
          of: find.byWidget(surface),
          matching: find.byWidgetPredicate(
            (widget) => widget is RichText && widget.text.toPlainText() == text,
          ),
        ));
      }

      void expectTokenWidths(
        String text,
        List<TextBox> Function(TextSelection) boxesForSelection,
        Map<String, double> expectedWidths,
      ) {
        for (final entry in expectedWidths.entries) {
          for (final match in entry.key.allMatches(text)) {
            final reason = '"${entry.key}" at ${match.start} in "$text"';
            expect(
              selectionWidth(
                  boxesForSelection, match.start, entry.key.length, reason),
              closeTo(entry.value, 1.5),
              reason: reason,
            );
          }
        }
      }

      for (final surface in emojiTexts) {
        expectTokenWidths(
            surface.text,
            paragraphFor(surface, surface.text).getBoxesForSelection,
            baselines);
      }
      for (final surface in safeTexts) {
        expectTokenWidths(
            surface.data,
            paragraphFor(surface, surface.data).getBoxesForSelection,
            baselines);
      }
      expectTokenWidths(
          userName.name,
          paragraphFor(userName, userName.name).getBoxesForSelection,
          baselines);
      final afcParagraph = paragraphFor(afc, afcText);
      const cjk = '亚冠二级联赛';
      expect(
          selectionWidth(afcParagraph.getBoxesForSelection,
              afcText.indexOf(cjk), cjk.length, cjk),
          greaterThan(40.0));

      RenderEditable editableFor(Widget surface) => tester
          .state<EditableTextState>(_editable(find.byWidget(surface)))
          .renderEditable;
      final selectableEditable = editableFor(selectable);
      expect(selectableEditable.text!.toPlainText(), selectable.data);
      expectTokenWidths(
          selectable.data,
          selectableEditable.getBoxesForSelection,
          {...baselines, ' ': spaceWidth});

      final title = articleCard.article.title;
      final summary = articleCard.article.summary!;
      expectTokenWidths(
          title,
          paragraphFor(articleCard, title).getBoxesForSelection,
          {'2026/27': articleTitleWidth});
      expectTokenWidths(
          summary,
          paragraphFor(articleCard, summary).getBoxesForSelection,
          {'2.0x': articleSummaryWidth});

      final input = editableFor(field);
      expect(input.text!.toPlainText(), controller.text);
      expectTokenWidths(
          controller.text, input.getBoxesForSelection, inputBaselines);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'snapshot and sheet strip inherited photos and preserve reply photos',
        (tester) async {
      const parentUrl = 'https://fixture.invalid/parent.jpg';
      const replyUrl = 'https://fixture.invalid/reply.jpg';
      const parentPhoto =
          PostImage(thumbnailUrl: parentUrl, fullUrl: parentUrl);
      const replyPhoto = PostImage(thumbnailUrl: replyUrl, fullUrl: replyUrl);
      const parent = DetailEntry(
          id: '3', author: 'Alex', text: 'Root comment', images: [parentPhoto]);
      const page = DetailEntries([
        DetailEntry(
            id: '4',
            author: 'Sam',
            text: 'Text-only reply',
            replyToId: '3',
            images: [parentPhoto]),
        DetailEntry(
            id: '5',
            author: 'Jo',
            text: 'Reply with a photo',
            replyToId: '3',
            images: [replyPhoto],
            hasOwnPhotoText: true),
      ], hasMore: false);
      final snapshot = SubCommentCacheSnapshot.empty(parent)
          .withPage(parent, page, requestedOrder: DetailOrder.hot);
      expect(snapshot.replies['4']!.images, isEmpty);
      expect(snapshot.replies['5']!.images, [replyPhoto]);

      final fixtures = _PhotoClient({parentUrl, replyUrl});
      final previous = debugNetworkImageHttpClientProvider;
      debugNetworkImageHttpClientProvider = () => fixtures;
      try {
        await tester.pumpWidget(_app(_replySheet(root: parent, page: page)));
        await _frames(tester, 12);
        expect(find.text('Text-only reply'), findsOneWidget);
        expect(find.text('Reply with a photo'), findsOneWidget);
        final photos = find.byType(CommentImages);
        final thumbnails = tester.widgetList<CommentImages>(photos);
        expect(thumbnails.map((widget) => widget.key),
            unorderedEquals(const [ValueKey('3'), ValueKey('5')]));
        expect(
            thumbnails
                .singleWhere((widget) => widget.key == const ValueKey('5'))
                .images,
            [replyPhoto]);
        expect(fixtures.requested, {parentUrl, replyUrl});
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugNetworkImageHttpClientProvider = previous;
      }
    });
  });
}

// NetworkImage decodes a real PNG, with all data served in memory.
class _PhotoClient implements HttpClient {
  _PhotoClient(this.urls);
  final Set<String> urls;
  final requested = <String>{};

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    final key = url.toString();
    requested.add(key);
    expect(urls, contains(key));
    return _PhotoRequest();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PhotoRequest implements HttpClientRequest {
  @override
  Future<HttpClientResponse> close() async => _PhotoResponse();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PhotoResponse extends Stream<List<int>> implements HttpClientResponse {
  static final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNwWPD/PwAF4gLfHLMKeAAAAABJRU5ErkJggg==',
  );

  @override
  int get statusCode => HttpStatus.ok;

  @override
  int get contentLength => _png.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream<List<int>>.value(_png).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NotificationDelivery implements NotificationDelivery {
  @override
  Future<bool> granted() async => true;
  @override
  Future<bool> requestPermission() async =>
      fail('Unexpected permission prompt');
  @override
  Future<void> cancel(int id) async => _noWrite();
  @override
  Future<void> show(NotificationNotice notice) async => _noWrite();
  @override
  Future<bool> sendTestNotification() async => fail('Unexpected notification');
}

Future<KeepAliveStatus> _waitForService(NotificationKeepAliveBridge bridge,
    {required bool running}) async {
  const timeout = Duration(seconds: 4);
  final elapsed = Stopwatch()..start();
  while (elapsed.elapsed < timeout) {
    final status = await bridge.getStatus().timeout(timeout - elapsed.elapsed);
    if (status.running == running) return status;
    final remaining = timeout - elapsed.elapsed;
    if (remaining <= Duration.zero) break;
    const interval = Duration(milliseconds: 100);
    await Future<void>.delayed(remaining < interval ? remaining : interval);
  }
  throw TimeoutException(
      'NotificationKeepAliveService running != $running', timeout);
}

void _notificationTests({required bool expectNoAutoStart}) {
  group('Android keep-alive & notification diagnostics', () {
    testWidgets(
        'native service starts, reports running in diagnostics, and stops',
        (tester) async {
      expect(Platform.isAndroid, isTrue, reason: 'Run on an Android device');
      final bridge = NotificationKeepAliveBridge.instance;
      final runtime = NotificationRuntime(
        store: NotificationStore(path: ':memory:'),
        delivery: _NotificationDelivery(),
        keepAlive: bridge,
      );
      try {
        final before = (await tester.runAsync(bridge.getStatus))!;
        if (expectNoAutoStart) expect(before.hasAutoStart, isFalse);
        await tester.runAsync(() async {
          await runtime.settings.refresh();
          expect(
              await bridge.sync(
                enabled: true,
                active: true,
                title: 'Debug Test',
                subtitle: 'Keep-alive check',
                appInForeground: true,
              ),
              isTrue,
              reason: 'Android denied the foreground service start');
          final status = await _waitForService(bridge, running: true);
          if (expectNoAutoStart) expect(status.hasAutoStart, isFalse);
        });

        await tester.pumpWidget(_app(NotificationSettingsPage(
          settings: runtime.settings,
          keepAliveBridge: bridge,
        )));
        final list = find.byType(ListView);
        final keepAlive = find.text('Background keep-alive');
        final quiet = find.text('Quiet hours (01:00-08:00)');
        final autoStart = find.text('Auto-start management');
        await tester.scrollUntilVisible(quiet, 160);
        await _frames(tester);
        for (final label in [keepAlive, quiet]) {
          expect(find.ancestor(of: label, matching: find.byType(AppSwitchRow)),
              findsOneWidget);
        }
        if (!before.hasAutoStart) expect(autoStart, findsNothing);
        expect(tester.takeException(), isNull);

        final latest = find.text('Latest background check');
        await tester.scrollUntilVisible(latest, -100,
            scrollable:
                find.descendant(of: list, matching: find.byType(Scrollable)));
        await _frames(tester, 2);
        await tester.tap(latest.hitTestable());
        await _frames(tester, 12);
        expect(find.text('Background check diagnostics').hitTestable(),
            findsOneWidget);
        expect(find.text('Running').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        try {
          await tester.runAsync(() async {
            await bridge.stop();
            await _waitForService(bridge, running: false);
          });
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(runtime.dispose);
        }
      }
    });
  });
}

class _DeviceRecordingVideoPlatform extends VideoPlayerPlatform {
  final sources = <DataSource>[];
  final streams = <int, StreamController<VideoEvent>>{};
  final speeds = <double>[];
  final disposed = <int>[];

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    sources.add(options.dataSource);
    final id = sources.length;
    final stream = streams[id] = StreamController<VideoEvent>();
    stream.add(VideoEvent(
      eventType: VideoEventType.initialized,
      size: const Size(640, 360),
      duration: const Duration(seconds: 90),
    ));
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => streams[playerId]!.stream;

  @override
  Future<void> dispose(int playerId) async {
    disposed.add(playerId);
    await streams.remove(playerId)?.close();
  }

  @override
  Future<void> play(int playerId) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<void> seekTo(int playerId, Duration position) async {}

  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {
    speeds.add(speed);
  }

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Future<void> setPreventsDisplaySleepDuringVideoPlayback(
      int playerId, bool preventsDisplaySleepDuringVideoPlayback) async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

void _historicalRegressionTests({required bool expectNoAutoStart}) {
  group('Historical regressions & v1.26+ features', () {
    testWidgets(
        'video 2.0x long-press, slide-up lock, disarm, cancel, and vector HUD (H01)',
        (tester) async {
      final previousPlatform = VideoPlayerPlatform.instance;
      final platform = _DeviceRecordingVideoPlatform();
      VideoPlayerPlatform.instance = platform;
      VideoPlaybackSettings.resetForTest();
      FloatingVideoManager.instance.close();
      const video = PostVideo(
        title: 'Device Test',
        streamUrl: 'https://fixture.invalid/video.mp4',
      );
      try {
        await tester.pumpWidget(_app(const VideoViewer(video: video)));
        await _frames(tester, 8);
        final surface = _key('video-gesture-surface');
        expect(surface, findsOneWidget);

        // Long-press activates 2.0x speed and shows Slide up hint (no Unicode emoji).
        final press = await tester.startGesture(tester.getCenter(surface));
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('Playing at 2.0x'), findsOneWidget);
        expect(find.text('Slide up to lock 2.0x'), findsOneWidget);
        expect(find.byIcon(Icons.fast_forward_rounded), findsOneWidget);
        expect(find.textContaining('\u23E9', findRichText: true), findsNothing);
        expect(platform.speeds.last, 2.0);

        // Slide upward arms lock.
        await press.moveBy(const Offset(0, -70));
        await tester.pump();
        expect(find.text('Release to lock 2.0x'), findsOneWidget);
        expect(find.byIcon(Icons.lock_rounded), findsOneWidget);

        // Releasing while armed locks 2.0x and displays transient Locked HUD.
        await press.up();
        await tester.pump();
        expect(platform.speeds.last, 2.0);
        expect(find.text('Locked at 2.0x'), findsOneWidget);
        expect(_key('video-boost-locked-hud'), findsOneWidget);
        expect(find.text('2.0x'), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 1450));
        expect(find.text('Locked at 2.0x'), findsNothing);
        expect(platform.speeds.last, 2.0);

        // Switch base speed to 1.25x, then verify disarming restores 1.25x.
        await tester.tap(find.text('2.0x'));
        await _frames(tester, 8);
        await tester.tap(find.text('1.25x'));
        await _frames(tester, 8);
        expect(platform.speeds.last, 1.25);

        final disarm = await tester.startGesture(tester.getCenter(surface));
        await tester.pump(const Duration(milliseconds: 600));
        await disarm.moveBy(const Offset(0, -70));
        await tester.pump();
        await disarm.moveBy(const Offset(0, 50));
        await tester.pump();
        await disarm.up();
        await tester.pump();
        expect(platform.speeds.last, 1.25);
        expect(find.text('Locked at 2.0x'), findsNothing);

        // Cancelling while armed restores 1.25x.
        final cancelled = await tester.startGesture(tester.getCenter(surface));
        await tester.pump(const Duration(milliseconds: 600));
        await cancelled.moveBy(const Offset(0, -70));
        await tester.pump();
        await cancelled.cancel();
        await tester.pump();
        expect(platform.speeds.last, 1.25);
        expect(find.text('Locked at 2.0x'), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await _frames(tester, 4);
        FloatingVideoManager.instance.close();
        VideoPlaybackSettings.resetForTest();
        VideoPlayerPlatform.instance = previousPlatform;
      }
    });

    testWidgets(
        'native Android FLAG_KEEP_SCREEN_ON toggle is idempotent and releases cleanly (H02)',
        (tester) async {
      expect(Platform.isAndroid, isTrue);
      await tester.runAsync(() async {
        try {
          await MediaSystemControl.setKeepScreenOnFor('hist-test-a', true);
          await MediaSystemControl.setKeepScreenOnFor('hist-test-b', true);
        } finally {
          await MediaSystemControl.setKeepScreenOnFor('hist-test-a', false);
          await MediaSystemControl.setKeepScreenOnFor('hist-test-b', false);
        }
      });
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'opening a fullscreen video automatically closes an active floating audio pill (H03)',
        (tester) async {
      final previousPlatform = VideoPlayerPlatform.instance;
      final platform = _DeviceRecordingVideoPlatform();
      VideoPlayerPlatform.instance = platform;
      VideoPlaybackSettings.resetForTest();
      FloatingVideoManager.instance.close();
      final navKey = GlobalKey<NavigatorState>();
      const audioVideo = PostVideo(
        title: 'Audio Session',
        streamUrl: 'https://fixture.invalid/audio.mp4',
      );
      const nextVideo = PostVideo(
        title: 'Fullscreen Next',
        streamUrl: 'https://fixture.invalid/next.mp4',
      );
      try {
        await tester.pumpWidget(MaterialApp(
          navigatorKey: navKey,
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          theme: buildAppTheme(Brightness.light),
          builder: (context, child) =>
              FloatingVideoHost(navigatorKey: navKey, child: child!),
          home: const Scaffold(),
        ));
        final controller = VideoPlayerController.networkUrl(
          Uri.parse(audioVideo.streamUrl!),
        );
        await tester.runAsync(() async {
          await controller.initialize();
          await controller.play();
        });
        FloatingVideoManager.instance.minimize(FloatingVideoSession(
          video: audioVideo,
          controller: controller,
          audioOnly: true,
        ));
        await _frames(tester, 6);
        expect(_key('floating-audio-pill'), findsOneWidget);

        unawaited(navKey.currentState!.push<void>(MaterialPageRoute(
          builder: (_) => const VideoViewer(video: nextVideo),
        )));
        await _frames(tester, 4);
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await _frames(tester, 8);

        expect(FloatingVideoManager.instance.session, isNull);
        expect(_key('floating-audio-pill'), findsNothing);
        expect(platform.disposed, contains(1));
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await _frames(tester, 4);
        FloatingVideoManager.instance.close();
        VideoPlaybackSettings.resetForTest();
        VideoPlayerPlatform.instance = previousPlatform;
      }
    });

    testWidgets(
        'ultra-tall long image auto-zoom locks horizontal pan at fit-width and locks PageView when zoomed deeper (H09)',
        (tester) async {
      const urlTall = 'https://fixture.invalid/tall-100x1800.png';
      const urlSquare = 'https://fixture.invalid/square-100x100.png';
      final previous = debugNetworkImageHttpClientProvider;
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();

      final tallRec = PictureRecorder();
      Canvas(tallRec).drawRect(
        const Rect.fromLTWH(0, 0, 100, 1800),
        Paint()..color = Colors.white,
      );
      final tallPic = tallRec.endRecording();
      final tallImage = tallPic.toImageSync(100, 1800);
      tallPic.dispose();

      final squareRec = PictureRecorder();
      Canvas(squareRec).drawRect(
        const Rect.fromLTWH(0, 0, 100, 100),
        Paint()..color = Colors.blue,
      );
      final squarePic = squareRec.endRecording();
      final squareImage = squarePic.toImageSync(100, 100);
      squarePic.dispose();

      PaintingBinding.instance.imageCache.putIfAbsent(
        const NetworkImage(urlTall),
        () => OneFrameImageStreamCompleter(
          SynchronousFuture(ImageInfo(image: tallImage.clone())),
        ),
      );
      PaintingBinding.instance.imageCache.putIfAbsent(
        const NetworkImage(urlSquare),
        () => OneFrameImageStreamCompleter(
          SynchronousFuture(ImageInfo(image: squareImage.clone())),
        ),
      );
      debugNetworkImageHttpClientProvider =
          () => _PhotoClient({urlTall, urlSquare});
      try {
        await tester.pumpWidget(_app(const ImageViewer(
          images: [
            PostImage(
                thumbnailUrl: urlTall,
                fullUrl: urlTall,
                width: 100,
                height: 1800),
            PostImage(
                thumbnailUrl: urlSquare,
                fullUrl: urlSquare,
                width: 100,
                height: 100),
          ],
          initialIndex: 0,
        )));
        await _frames(tester, 8);

        expect(find.byIcon(Icons.refresh), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('1 / 2'), findsOneWidget);
        final canvasFinder = find.byType(InteractiveViewer).first;
        final currentViewer = tester.widget<InteractiveViewer>(canvasFinder);
        final transform = currentViewer.transformationController!;
        final initialScale = transform.value.getMaxScaleOnAxis();
        expect(currentViewer.panAxis, PanAxis.vertical);
        expect(initialScale, greaterThan(1.5));

        final tx0 = transform.value.getTranslation().x;
        await tester.dragFrom(
            tester.getCenter(canvasFinder), const Offset(80, -160));
        await _frames(tester, 6);
        expect(transform.value.getTranslation().x, closeTo(tx0, 0.5));
        expect(transform.value.getTranslation().y, lessThan(-20));

        // Zoom deeper beyond fit-width -> switches panAxis to free and locks PageView.
        final deepScale = initialScale * 1.5;
        transform.value = Matrix4.identity()
          ..translateByDouble(-400.0, 0.0, 0.0, 1.0)
          ..scaleByDouble(deepScale, deepScale, 1.0, 1.0);
        await _frames(tester, 4);
        expect(tester.widget<InteractiveViewer>(canvasFinder).panAxis,
            PanAxis.free);
        final pageView = tester.widget<PageView>(find.byType(PageView));
        expect(pageView.physics, isA<NeverScrollableScrollPhysics>());
        await tester.drag(find.byType(PageView), const Offset(-200, 0));
        await _frames(tester, 6);
        expect(find.text('1 / 2'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await _frames(tester, 2);
        debugNetworkImageHttpClientProvider = previous;
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        tallImage.dispose();
        squareImage.dispose();
      }
    });

    testWidgets(
        'strict EXIF stripping removes GPS/camera secrets while preserving valid JPEG orientation (H10)',
        (tester) async {
      final tiffHeader = <int>[
        0x4D, 0x4D, 0x00, 0x2A, // Big-endian TIFF
        0x00, 0x00, 0x00, 0x08, // IFD0 offset
        0x00, 0x01, // 1 entry
        0x01, 0x12, // Orientation tag
        0x00, 0x03, // SHORT
        0x00, 0x00, 0x00, 0x01, // count = 1
        0x00, 0x06, 0x00, 0x00, // value = 6
        0x00, 0x00, 0x00, 0x00, // next IFD = 0
        ...ascii.encode('GPS_CAMERA_SECRET'),
      ];
      final app1Payload = [...ascii.encode('Exif\x00\x00'), ...tiffHeader];
      final app1Len = app1Payload.length + 2;
      final jpeg = Uint8List.fromList([
        0xFF, 0xD8, // SOI
        0xFF, 0xE1, (app1Len >> 8) & 0xFF, app1Len & 0xFF, ...app1Payload,
        0xFF, 0xDA, 0x00, 0x04, 0x01, 0x02, // minimal SOS
        1, 2, 3, 4,
        0xFF, 0xD9, // EOI
      ]);

      final stripped = stripImageExifStrict(jpeg);
      expect(stripped.first, 0xFF);
      expect(stripped[1], 0xD8);
      expect(stripped[stripped.length - 2], 0xFF);
      expect(stripped.last, 0xD9);
      expect(latin1.decode(stripped), isNot(contains('GPS_CAMERA_SECRET')));
      expect(stripped.sublist(2, 4), [0xFF, 0xE1]);
      expect(
        () => stripImageExifStrict(Uint8List.fromList([1, 2, 3, 4])),
        throwsFormatException,
      );
    });

    testWidgets(
        'repost chain prefix, single-pipeline supertopic highlight, and DM mention safety (H08, H19)',
        (tester) async {
      const original = WeiboPost(id: '10', author: '原作者', text: '正文');
      const retweet =
          WeiboPost(id: '11', author: '作者B', text: '附言', retweet: original);
      expect(repostChainPrefix(original), isEmpty);
      expect(repostChainPrefix(retweet), '//@作者B:附言');

      final store = EmojiCatalogStore(
        supportDirectory: () async =>
            throw UnsupportedError('Bundled catalog only'),
      );
      addTearDown(store.dispose);
      await tester.runAsync(store.initialize);

      const postLine = '#亚冠联赛[超话]# @用户A 🗓 2026/27';
      final atStart = postLine.indexOf('@用户A');
      final atEnd = atStart + '@用户A'.length;
      const dmLine = '@好友B 请看 https://weibo.com ⚠ 2.0x';
      final openedTopics = <String>[];
      final openedMentions = <MentionTarget>[];

      await tester.pumpWidget(_app(Scaffold(
        body: EmojiScope(
          store: store,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SuperTopicLinkScope(
                onOpen: openedTopics.add,
                child: MentionLinkScope(
                  onOpen: openedMentions.add,
                  child: EmojiText(
                    postLine,
                    superTopicLinks: const {'亚冠联赛': 'st1'},
                    mentions: {'$atStart:$atEnd': '@用户A\n10001'},
                  ),
                ),
              ),
              const EmojiText(
                dmLine,
                reading: false,
                highlightReferences: true,
              ),
            ],
          ),
        ),
      )));
      await _frames(tester, 4);

      final postRich = find.byWidgetPredicate(
        (widget) => widget is RichText && widget.text.toPlainText() == postLine,
      );
      final postParagraph = tester.renderObject<RenderParagraph>(postRich);
      Future<void> tapRange(String label) {
        final start = postLine.indexOf(label);
        final boxes = postParagraph.getBoxesForSelection(TextSelection(
          baseOffset: start,
          extentOffset: start + label.length,
        ));
        return tester
            .tapAt(postParagraph.localToGlobal(boxes.first.toRect().center));
      }

      await tapRange('#亚冠联赛[超话]#');
      await tester.pump();
      await tapRange('@用户A');
      await tester.pump();
      expect(openedTopics, ['st1']);
      expect(openedMentions, hasLength(1));
      expect(openedMentions.single.uid, '10001');

      final postSpans = <TextSpan>[];
      postParagraph.text.visitChildren((span) {
        if (span is TextSpan && span.text?.isNotEmpty == true) {
          postSpans.add(span);
        }
        return true;
      });
      final dateSpan =
          postSpans.singleWhere((span) => span.text!.contains('2026/27'));
      expect(dateSpan.style?.fontFamily, isNot(appEmojiFontFamily));
      expect(dateSpan.style?.fontFamilyFallback, isEmpty);

      final dmRich = find.byWidgetPredicate(
        (widget) => widget is RichText && widget.text.toPlainText() == dmLine,
      );
      final dmParagraph = tester.renderObject<RenderParagraph>(dmRich);
      final dmSpans = <TextSpan>[];
      dmParagraph.text.visitChildren((span) {
        if (span is TextSpan && span.text?.isNotEmpty == true) {
          dmSpans.add(span);
        }
        return true;
      });
      final mentionSpan = dmSpans.singleWhere((span) => span.text == '@好友B');
      expect(mentionSpan.style?.color, isNotNull);
      final speedSpan =
          dmSpans.singleWhere((span) => span.text!.contains('2.0x'));
      expect(speedSpan.style?.fontFamilyFallback, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'onboarding gating, Pixel AOSP capability detection, and Scheme A/C binary controls (H07, H16)',
        (tester) async {
      expect(Platform.isAndroid, isTrue);
      final status = (await tester
          .runAsync(NotificationKeepAliveBridge.instance.getStatus))!;
      if (expectNoAutoStart) expect(status.hasAutoStart, isFalse);

      await tester.pumpWidget(_app(WelcomePage(
        isLoggedIn: () => false,
        onLogin: () async {},
        checkNotificationPermission: () async => false,
        requestNotificationPermission: () async => false,
        hasAutoStartSettings: () async => status.hasAutoStart,
      )));
      await _frames(tester, 8);
      final welcomeContext = tester.element(find.byType(WelcomePage));
      final strings = AppLocalizations.of(welcomeContext)!;
      if (!status.hasAutoStart) {
        expect(find.text(strings.welcomeAutoStartTitle), findsNothing);
      }
      expect(find.text(strings.welcomeLoginDone), findsNothing);
      expect(find.text(strings.welcomeLoginAction), findsOneWidget);

      var cycleVal = 0;
      var choiceVal = 1;
      await tester.pumpWidget(_app(Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => Row(
            children: [
              AppCycleToggle<int>(
                value: cycleVal,
                options: const [(0, 'By hot'), (1, 'By time')],
                onChanged: (value) => setState(() => cycleVal = value),
              ),
              AppChoiceMenuButton<int>(
                value: choiceVal,
                options: const [
                  AppChoiceOption(value: 1, label: 'Choice 1'),
                  AppChoiceOption(value: 2, label: 'Choice 2'),
                ],
                onChanged: (value) => setState(() => choiceVal = value),
              ),
            ],
          ),
        ),
      )));
      await _frames(tester, 4);
      await tester.tap(find.text('By hot'));
      await _frames(tester, 6);
      expect(cycleVal, 1);
      expect(find.text('By time'), findsOneWidget);

      await tester.tap(find.text('Choice 1'));
      await _frames(tester, 6);
      await tester.tap(find.text('Choice 2').last);
      await _frames(tester, 6);
      expect(choiceVal, 2);
      expect(find.text('Choice 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'repost card pins above toolbar, original-photo toggle works, and Android native compressor scales cleanly (H21)',
        (tester) async {
      // 1. Repost quote card is pinned at the bottom directly above the toolbar.
      await tester.pumpWidget(_app(ActionComposer(
        title: Copy.repost,
        interaction: true,
        quoteBelow: true,
        allowEmpty: true,
        quote: const ComposerQuote(
          author: 'Alice',
          text: 'Bottom pinned body',
        ),
        send: (_) async {},
      )));
      await _frames(tester, 6);
      final quoteRect = tester.getRect(_key('composer-quote'));
      final toolbarDivider = find.byType(Divider).last;
      expect(
        (tester.getTopLeft(toolbarDivider).dy - quoteRect.bottom).abs(),
        lessThanOrEqualTo(2.0),
      );
      expect(
        quoteRect.top,
        greaterThan(tester.getBottomLeft(find.byType(TextField)).dy + 40),
      );

      // 2. Native Android PhotoCompressor (ImageDecoder) & Original toggle pill.
      final tempDir = await Directory.systemTemp.createTemp('weibo-h21-photo-');
      final recorder = PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 3200, 1600),
        Paint()..color = const Color(0xFF2D6A4F),
      );
      final pic = recorder.endRecording();
      final uiImg = await tester.runAsync(() => pic.toImage(3200, 1600));
      pic.dispose();
      final pngData = await tester
          .runAsync(() => uiImg!.toByteData(format: ImageByteFormat.png));
      uiImg?.dispose();
      final pngFile = File('${tempDir.path}/sample_3200x1600.png');
      await tester
          .runAsync(() => pngFile.writeAsBytes(pngData!.buffer.asUint8List()));

      try {
        final compressed = await tester.runAsync(
            () => NativePhotoCompressor.compressVisualLossless(pngFile));
        expect(compressed, isNotNull,
            reason: NativePhotoCompressor.lastDebugError);
        expect(compressed!.format, 'jpg');
        expect(compressed.width, 2560);
        expect(compressed.height, 1280);
        expect(compressed.bytes.length, greaterThan(100));
        expect(compressed.bytes.length, lessThan(4718592));
        expect(compressed.bytes[0], 0xFF);
        expect(compressed.bytes[1], 0xD8);
        expect(compressed.bytes[2], 0xFF);

        OriginalPostDraft? submitted;
        await tester.pumpWidget(const SizedBox.shrink());
        await _frames(tester, 2);
        await tester.pumpWidget(_app(ActionComposer(
          key: const ValueKey('h21-original-composer'),
          title: Copy.newPost,
          original: OriginalPostDraft(photos: [pngFile]),
          sendOriginal: (draft) async {
            submitted = draft;
          },
        )));
        await _frames(tester, 8);
        final toggle = _key('composer-original-photo-toggle');
        expect(toggle, findsOneWidget);
        expect(
          find.descendant(
              of: toggle, matching: find.byIcon(Icons.radio_button_unchecked)),
          findsOneWidget,
        );
        await tester.tap(toggle);
        await _frames(tester, 4);
        expect(
          find.descendant(
              of: toggle, matching: find.byIcon(Icons.check_circle)),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('composer-send')));
        await _frames(tester, 8);
        expect(submitted?.originalPhotos, isTrue);
        expect(submitted?.photos, hasLength(1));
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await _frames(tester, 2);
        await tester.runAsync(() => tempDir.delete(recursive: true));
      }
    });
  });
}
