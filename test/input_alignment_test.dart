import 'package:flutterweibo/ui/app_ui.dart' show AppSearchField;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/sub_comment_sheet.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/profile/subscription_store.dart';
import 'package:flutterweibo/profile/subscriptions_page.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:flutterweibo/ui/app_theme_data.dart';
import 'package:material_ui/material_ui.dart';

Future<Map<String, dynamic>> _emptyJson(Uri uri) async => {};

class _EmptyReadingStore extends ReadingStore {
  @override
  Future<List<WeiboPost>> history(String uid) async => [];
}

Widget _app(Widget home, double scale) => MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: buildAppTheme(Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: home,
    );

Finder _editable(Finder field) =>
    find.descendant(of: field, matching: find.byType(EditableText));

Rect _expectCentered(WidgetTester tester, Finder field, Finder shell,
    {double tolerance = 1}) {
  final bounds = tester.getRect(shell);
  final editable = _editable(field);
  final text = tester.getRect(editable);
  final renderEditable =
      tester.state<EditableTextState>(editable).renderEditable;
  expect(tester.widget<TextField>(field).textAlignVertical,
      TextAlignVertical.center);
  expect(text.center.dy, closeTo(bounds.center.dy, tolerance));
  expect(text.top, greaterThanOrEqualTo(bounds.top));
  expect(text.bottom, lessThanOrEqualTo(bounds.bottom));
  expect(text.height,
      greaterThanOrEqualTo(renderEditable.preferredLineHeight - 0.5));
  return bounds;
}

void main() {
  const mobile =
      TargetPlatformVariant({TargetPlatform.iOS, TargetPlatform.android});
  for (final scale in [0.85, 1.0, 2.0]) {
    group('text scale $scale', () {
      testWidgets('sub-comment reply grows above its bottom-aligned actions',
          (tester) async {
        await tester.pumpWidget(_app(
          Scaffold(
            body: PostActions(
              api: PostActionsApi(
                getJson: _emptyJson,
                postForm: (_, __) async => fail('Unexpected post'),
              ),
              child: SubCommentSheet(
                postId: '1',
                postAuthorUid: '2',
                rootEntry: const DetailEntry(
                    id: '3', author: 'Alex', text: 'Root comment'),
                getJson: _emptyJson,
                loadReplies: (_, __) async =>
                    const DetailEntries([], hasMore: false),
                onOpenFullComposerReply: (_) async => false,
              ),
            ),
          ),
          scale,
        ));
        await tester.pumpAndSettle();
        final field = find.byType(TextField);
        final photo =
            find.widgetWithIcon(IconButton, Icons.add_photo_alternate_outlined);
        final send = find.byKey(const ValueKey('sub-comment-send'));
        // Material's dense outline offsets the empty line slightly when
        // the 44 px minimum is taller than its intrinsic height.
        final before = _expectCentered(tester, field, field, tolerance: 2);
        expect(before.height, greaterThanOrEqualTo(44));
        for (final action in [photo, send]) {
          expect(tester.getSize(action).height, closeTo(44, 0.5));
          expect(tester.getRect(action).bottom, closeTo(before.bottom, 0.5));
        }

        await tester.enterText(field, 'one\ntwo\nthree');
        await tester.pumpAndSettle();
        final after = _expectCentered(tester, field, field);
        expect(after.top, lessThan(before.top));
        expect(after.bottom, closeTo(before.bottom, 1));
        expect(tester.getRect(photo).bottom, closeTo(after.bottom, 0.5));
        expect(tester.getRect(send).bottom, closeTo(after.bottom, 0.5));
        expect(tester.takeException(), isNull);
      }, variant: mobile);

      testWidgets('search banner centers the editable line in its pill',
          (tester) async {
        await tester.pumpWidget(_app(
          SearchPage(
            api: SearchApi(getJson: _emptyJson),
            detailApi: PostDetailApi(getJson: _emptyJson),
            initialKind: SearchKind.following,
          ),
          scale,
        ));
        await tester.pumpAndSettle();
        final field = find.byType(TextField);
        final pill = find
            .ancestor(of: field, matching: find.byType(AppSearchField))
            .first;
        final bounds = _expectCentered(tester, field, pill);
        expect(
            tester
                .getCenter(find.descendant(
                    of: pill, matching: find.byIcon(Icons.search)))
                .dy,
            closeTo(bounds.center.dy, 1));
        expect(tester.takeException(), isNull);
      }, variant: mobile);

      testWidgets('reading history pill fits scaled text and its clear button',
          (tester) async {
        await tester.binding.setSurfaceSize(const Size(400, 750));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final store = _EmptyReadingStore()..owner.value = '1';
        addTearDown(store.dispose);
        await tester.pumpWidget(_app(
          ReadingHistoryPage(
            store: store,
            uid: '1',
            api: PostDetailApi(getJson: _emptyJson),
            embedded: true,
          ),
          scale,
        ));
        await tester.pumpAndSettle();
        final field = find.byType(TextField);
        final pill = find
            .ancestor(of: field, matching: find.byType(AppSearchField))
            .first;
        final before = _expectCentered(tester, field, pill);
        expect(before.height, greaterThanOrEqualTo(36));
        if (scale == 2) expect(before.height, greaterThan(36));

        await tester.enterText(field, 'query');
        await tester.pumpAndSettle();
        final after = _expectCentered(tester, field, pill);
        final clear = find.widgetWithIcon(IconButton, Icons.close);
        expect(tester.getSize(clear).height, closeTo(44, 0.5));
        expect(tester.getCenter(clear).dy, closeTo(after.center.dy, 0.5));
        expect(after.height, closeTo(before.height, 0.5));
        await tester.tap(clear);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(field).controller!.text, isEmpty);
        expect(tester.takeException(), isNull);
      }, variant: mobile);

      testWidgets('subscriptions search keeps the pill shape when focused',
          (tester) async {
        final store = SubscriptionStore(
          uid: '1',
          read: (_) async => null,
          write: (_, __) async {},
        );
        addTearDown(store.dispose);
        await tester.pumpWidget(_app(
          SubscriptionsPage(
            api: SubscriptionsApi(
              uid: '1',
              getJson: (uri) async => switch (uri.path) {
                '/ajax/statuses/config' => {'ok': 1, 'data': '1'},
                '/api/config/list' => {
                    'ok': 1,
                    'data': {
                      'groups': [
                        {'name': '特别关注', 'gid': '987654'}
                      ]
                    },
                  },
                '/feed/group' => {
                    'ok': 1,
                    'data': {'statuses': [], 'max_id': 0},
                  },
                _ => {
                    'ok': 1,
                    'data': {
                      'follows': {'users': [], 'next_cursor': 0}
                    },
                  },
              },
              post: (_, __) async => fail('Unexpected post'),
            ),
            store: store,
          ),
          scale,
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Manage subscriptions'));
        await tester.pumpAndSettle();
        final field = find.byType(TextField);
        final before = _expectCentered(tester, field, field);
        final decoration = tester
            .widget<InputDecorator>(
              find.descendant(of: field, matching: find.byType(InputDecorator)),
            )
            .decoration;
        const pill = OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(appCapsuleRadius)),
          borderSide: BorderSide.none,
        );
        expect(decoration.border, pill);
        expect(decoration.enabledBorder, pill);
        expect(decoration.focusedBorder, pill);

        await tester.tap(field);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
        final after = _expectCentered(tester, field, field);
        expect(after.height, closeTo(before.height, 0.5));
        expect(tester.takeException(), isNull);
      }, variant: mobile);

      testWidgets('thread toolbar search is borderless and centered',
          (tester) async {
        await tester.pumpWidget(_app(
          ChatThread(
            api: ChatApi(
              uid: '1',
              sendText: (_, __) async {},
              getJson: (_) async => {
                'ok': 1,
                'data': {'msgs': []}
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
          scale,
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Search chat history'));
        await tester.pumpAndSettle();
        final toolbar = find.byType(AppBar);
        final field =
            find.descendant(of: toolbar, matching: find.byType(TextField));
        final decorator = tester.widget<InputDecorator>(
          find.descendant(of: field, matching: find.byType(InputDecorator)),
        );
        expect(decorator.isFocused, isTrue);
        expect(decorator.decoration.border, InputBorder.none);
        expect(decorator.decoration.enabledBorder, InputBorder.none);
        expect(decorator.decoration.focusedBorder, InputBorder.none);
        expect(decorator.decoration.filled, isFalse);
        _expectCentered(tester, field, toolbar);
        expect(tester.takeException(), isNull);
      }, variant: mobile);
    });
  }
}
