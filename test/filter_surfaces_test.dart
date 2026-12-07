import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/keyword_filters.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';

Widget app(KeywordFilters filters, Widget child) => KeywordFilterScope(
    filters: filters,
    child: MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: child));
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test(
      'type filters include quoted media without treating a repost as text only',
      () async {
    const photo = PostImage(
        thumbnailUrl: 'https://example.org/a.jpg',
        fullUrl: 'https://example.org/a.jpg');
    const original =
        WeiboPost(id: '1', author: 'Alice', text: 'hello', images: [photo]);
    const repost =
        WeiboPost(id: '2', author: 'Bob', text: 'repost', retweet: original);
    final filters = KeywordFilters();
    addTearDown(filters.dispose);
    await filters.setType(ContentFilterType.textOnly, true);
    expect(filters.hides(original), false);
    expect(filters.hides(repost), false);
    expect(filters.hides(const WeiboPost(id: '3', author: 'Bob', text: 'text')),
        true);
    await filters.setType(ContentFilterType.images, true);
    expect(filters.hides(original), true);
    expect(filters.hides(repost), true);
    await filters.setType(ContentFilterType.images, false);
    await filters.setType(ContentFilterType.reposts, true);
    expect(filters.hides(original), false);
    expect(filters.hides(repost), true);
  });
  testWidgets(
      'post cards fold quoted muted accounts and can reveal without changing rules',
      (tester) async {
    final filters = KeywordFilters();
    addTearDown(filters.dispose);
    await filters.muteAccount('12', 'Alice');
    await tester.pumpWidget(app(
        filters,
        const Scaffold(
            body: PostCard(
                post: WeiboPost(
                    id: '2',
                    author: 'Bob',
                    text: 'repost',
                    retweet: WeiboPost(
                        id: '1',
                        author: 'Alice',
                        authorUid: '12',
                        text: 'secret'))))));
    await tester.pumpAndSettle();
    expect(find.text('Bob'), findsNothing);
    await tester.tap(find.text('View once'));
    await tester.pumpAndSettle();
    expect(find.text('Bob'), findsOneWidget);
    expect(find.text('secret'), findsOneWidget);
    expect(filters.accounts, {'12': 'Alice'});
  });
  testWidgets(
      'notifications filter the whole row and keep its original data for reveal',
      (tester) async {
    final filters = KeywordFilters();
    addTearDown(filters.dispose);
    await filters.muteAccount('5', 'Alice');
    var requests = 0;
    await tester.pumpWidget(app(
        filters,
        MessagesPage(
            kind: MessageKind.comments,
            onLogin: () async {},
            sessionGeneration: () => 0,
            api: MessagesApi(
                getDesktopJson: (_) async => throw StateError('unused'),
                getJson: (_) async {
                  requests++;
                  return {
                    'ok': 1,
                    'data': {
                      'maxPage': 1,
                      'data': [
                        {
                          'id': 1,
                          'text': 'secret notification',
                          'user': {'id': 5, 'screen_name': 'Alice'}
                        }
                      ]
                    }
                  };
                }))));
    await tester.pumpAndSettle();
    expect(find.text('Alice'), findsNothing);
    expect(find.text('secret notification'), findsNothing);
    final before = requests;
    await tester.tap(find.text('View once'));
    await tester.pumpAndSettle();
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('secret notification'), findsOneWidget);
    expect(requests, before);
  });
  testWidgets('comment rows apply UID filters after parsing the server result',
      (tester) async {
    final filters = KeywordFilters();
    addTearDown(filters.dispose);
    await filters.muteAccount('5', 'Alice');
    final api = PostDetailApi(getJson: (uri) async {
      if (uri.path == '/statuses/show')
        return {
          'ok': 1,
          'data': {
            'idstr': '123',
            'text': 'post body',
            'user': {'id': 9, 'screen_name': 'Bob'}
          }
        };
      return {
        'ok': 1,
        'data': {
          'data': [
            {
              'id': 1,
              'text': 'secret reply',
              'user': {'id': 5, 'screen_name': 'Alice'}
            }
          ],
          'max': 1
        }
      };
    });
    await tester.pumpWidget(app(
        filters,
        PostDetailPage(
            initial:
                const WeiboPost(id: '123', author: 'Bob', text: 'post body'),
            api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Alice'), findsNothing);
    expect(find.text('secret reply'), findsNothing);
    await tester.tap(find.text('View once'));
    await tester.pumpAndSettle();
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('secret reply'), findsOneWidget);
  });
}
