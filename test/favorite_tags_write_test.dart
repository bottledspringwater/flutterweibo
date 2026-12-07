import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/feed/account_library_page.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/account_library_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';

void main() {
  test('writes use the official desktop form paths and fields', () async {
    final sent = <(Uri, Map<String, String>)>[];
    final api = AccountLibraryApi(
      getJson: (uri) async {
        expect(uri.path, '/ajax/statuses/config');
        expect(uri.queryParameters['loginUid'], '42');
        return {'ok': 1, 'data': 42};
      },
      postForm: (uri, fields, {beforeSend}) async {
        beforeSend?.call();
        sent.add((uri, fields));
        return {
          'ok': 1,
          'data': {
            'id': 8,
            'tags': fields['tags'] == null
                ? []
                : [
                    {'id': 8, 'tag': '资料'},
                    {'id': 9, 'tag': 'New'},
                  ],
          },
        };
      },
    );

    expect(await api.renameTag('42', '7', '资料'), '8');
    await api.deleteTag('42', '8');
    final tags =
        await api.updatePostTags('42', '3000000000000123', ['资料', 'New']);
    expect(tags.map((tag) => tag.name), ['资料', 'New']);
    await api.updatePostTags('42', '3000000000000123', []);
    expect(sent.map((request) => request.$1), [
      Uri.https('weibo.com', '/ajax/favorites/tags/update_batch'),
      Uri.https('weibo.com', '/ajax/favorites/tags/destroy_batch'),
      Uri.https('weibo.com', '/ajax/favorites/tags/update'),
      Uri.https('weibo.com', '/ajax/favorites/tags/update'),
    ]);
    expect(sent.map((request) => request.$2), [
      {'id': '7', 'tag': '资料'},
      {'id': '8'},
      {'id': '3000000000000123', 'tags': '资料,New'},
      {'id': '3000000000000123'},
    ]);
  });

  test('refuses unsafe writes and checks the generation at submission',
      () async {
    var generation = 1, submitted = 0;
    var uid = '21';
    var race = false;
    final api = AccountLibraryApi(
      generation: () => generation,
      getJson: (_) async => {'ok': 1, 'data': uid},
      postForm: (_, __, {beforeSend}) async {
        if (race) generation++;
        beforeSend?.call();
        submitted++;
        return {'ok': 0, 'msg': 'Server refused'};
      },
    );

    await expectLater(api.deleteTag('42', '5'), throwsA(isA<FeedException>()));
    uid = '42';
    await expectLater(api.deleteTag('42', '-1'), throwsA(isA<FeedException>()));
    await expectLater(
        api.updatePostTags('42', '51', ['a,b']), throwsA(isA<FeedException>()));
    await expectLater(api.updatePostTags('42', '51', ['A', 'B', 'C']),
        throwsA(isA<FeedException>()));
    expect(submitted, 0);
    race = true;
    await expectLater(api.deleteTag('42', '5'), throwsA(isA<FeedException>()));
    expect(submitted, 0);
    race = false;
    await expectLater(api.deleteTag('42', '5'), throwsA(isA<FeedException>()));
    expect(submitted, 1);
  });
  test('a successful response with incomplete assignments stays unconfirmed',
      () async {
    final api = AccountLibraryApi(
      getJson: (_) async => {'ok': 1, 'data': '42'},
      postForm: (_, __, {beforeSend}) async => {
        'ok': 1,
        'data': {
          'tags': [
            {'id': 7, 'tag': 'Old'},
            {'id': 8, 'tag': 'Old'},
          ],
        },
      },
    );
    await expectLater(
      api.updatePostTags('42', '51', ['Old', 'New']),
      throwsA(isA<FeedException>().having(
        (error) => error.displayMessage,
        'display message',
        Copy.unableToConfirmTheResultRefreshBefore,
      )),
    );
  });

  for (final (brightness, pureBlack) in [
    (Brightness.light, false),
    (Brightness.dark, false),
    (Brightness.dark, true),
  ]) {
    testWidgets('tag editor supports $brightness (pure black $pureBlack)',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await _mount(tester, _FavoriteServer(),
          theme: buildAppTheme(brightness, pureBlack: pureBlack),
          scale: 2,
          locale: const Locale('zh'));
      await _tap(tester, 'manage-favorite-tags');
      await _tap(tester, 'create-favorite-tag');
      await _tap(tester, 'favorite-tag-post-51');
      expect(find.text('新建标签'), findsWidgets);
      await tester.showKeyboard(find.byType(EditableText));
      tester.view.viewInsets = const FakeViewPadding(bottom: 265);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('manages tags and follows a replacement ID for the active filter',
      (tester) async {
    final server = _FavoriteServer();
    await _mount(tester, server);
    await _tap(tester, 'account-library-tag-filter');
    await _tap(tester, 'favorite-tag-7');
    expect(find.text('Old'), findsWidgets);

    await _tap(tester, 'manage-favorite-tags');
    await _tap(tester, 'manage-favorite-tag-7');
    await _tap(tester, 'rename-favorite-tag');
    await tester.enterText(find.byType(EditableText), 'New');
    await _tap(tester, 'save-favorite-tags');
    expect(server.writes.single.$1, 'update_batch');
    expect(server.writes.single.$2, {'id': '7', 'tag': 'New'});
    expect(server.filters, contains('9'));
    expect(find.text('New'), findsWidgets);

    await _tap(tester, 'manage-favorite-tag-9');
    await _tap(tester, 'delete-favorite-tag');
    expect(server.writes, hasLength(1));
    server.reject = true;
    await _tap(tester, 'confirm-delete-favorite-tag');
    expect(find.text('Couldn’t save tags. Try again.'), findsWidgets);
    expect(server.tags, contains('9'));
    server.reject = false;
    await _tap(tester, 'confirm-delete-favorite-tag');
    expect(server.tags, isEmpty);
    expect(server.posts['51'], isEmpty);
    expect(server.filters.last, isNull);
  });

  testWidgets('a failed assignment keeps both the editor and its draft',
      (tester) async {
    final server = _FavoriteServer();
    await _mount(tester, server);
    await _tap(tester, 'edit-favorite-tags-51');
    await _tap(tester, 'assign-favorite-tag-7');
    server.reject = true;
    await _tap(tester, 'save-favorite-tags');
    expect(server.posts['51'], ['7']);
    expect(find.text('Couldn’t save tags. Try again.'), findsWidgets);

    server.reject = false;
    await _tap(tester, 'save-favorite-tags');
    expect(server.writes.last.$2, {'id': '51'});
    expect(server.posts['51'], isEmpty);
    expect(find.byKey(const ValueKey('save-favorite-tags')), findsNothing);
  });

  testWidgets('creates through a selected bookmark and replaces its assignment',
      (tester) async {
    final server = _FavoriteServer();
    await _mount(tester, server);
    await _tap(tester, 'manage-favorite-tags');
    await _tap(tester, 'create-favorite-tag');
    await _tap(tester, 'favorite-tag-post-51');
    await tester.enterText(find.byType(EditableText), 'Bad,Tag');
    await _tap(tester, 'save-favorite-tags');
    expect(server.writes, isEmpty);
    await tester.enterText(find.byType(EditableText), 'Old');
    await _tap(tester, 'save-favorite-tags');
    expect(find.text('This tag already exists.'), findsWidgets);
    expect(server.writes, isEmpty);
    await tester.enterText(find.byType(EditableText), 'Created');
    await _tap(tester, 'save-favorite-tags');
    expect(server.writes.single.$1, 'update');
    expect(server.writes.single.$2, {'id': '51', 'tags': 'Old,Created'});
    expect(
        find.byKey(const ValueKey('manage-favorite-tag-10')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await _tap(tester, 'edit-favorite-tags-51');
    await _tap(tester, 'assign-favorite-tag-7');
    await _tap(tester, 'assign-favorite-tag-10');
    await _tap(tester, 'save-favorite-tags');
    expect(server.writes.last.$1, 'update');
    expect(server.writes.last.$2, {'id': '51'});
    expect(server.posts['51'], isEmpty);
  });
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

Future<void> _mount(WidgetTester tester, _FavoriteServer server,
    {ThemeData? theme,
    double scale = 1,
    Locale locale = const Locale('en')}) async {
  await tester.pumpWidget(MaterialApp(
    locale: locale,
    theme: theme,
    builder: (context, child) => MediaQuery(
      data:
          MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    localizationsDelegates: [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: AccountLibraryPage(
        uid: '42',
        api: AccountLibraryApi(getJson: server.get, postForm: server.post),
        detailApi: PostDetailApi(getJson: server.get),
        onLogin: () {},
        embeddedTab: AccountLibraryTab.favorites,
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

class _FavoriteServer {
  final tags = {'7': 'Old'};
  final posts = {
    '51': ['7']
  };
  final filters = <String?>[];
  final writes = <(String, Map<String, String>)>[];
  bool reject = false;

  Map<String, Object> _tag(String id) => {'id': id, 'tag': tags[id]!};

  Future<Map<String, dynamic>> get(Uri uri) async {
    if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '42'};
    if (uri.path == '/ajax/favorites/tags') {
      return {
        'ok': 1,
        'tags': tags.keys.map(_tag).toList(),
        'total_number': tags.length,
      };
    }
    expect(uri.path, '/ajax/favorites/all_fav');
    final filter = uri.queryParameters['tid'];
    filters.add(filter);
    return {
      'ok': 1,
      'total_page': 1,
      'data': {
        'status': [
          for (final post in posts.entries)
            if (filter == null ||
                (filter == '-1'
                    ? post.value.isEmpty
                    : post.value.contains(filter)))
              {
                'idstr': post.key,
                'text_raw': 'Bookmark ' + post.key,
                'tags': post.value.map(_tag).toList(),
              },
        ],
      },
    };
  }

  Future<Map<String, dynamic>> post(Uri uri, Map<String, String> fields,
      {void Function()? beforeSend}) async {
    beforeSend?.call();
    final operation = uri.pathSegments.last;
    final id = fields['id']!;
    writes.add((operation, fields));
    if (reject) return {'ok': 0};
    switch (operation) {
      case 'update_batch':
        tags.remove(id);
        tags['9'] = fields['tag']!;
        for (final ids in posts.values) {
          if (ids.remove(id)) ids.add('9');
        }
        return {
          'ok': 1,
          'data': {'id': '9'}
        };
      case 'destroy_batch':
        tags.remove(id);
        for (final ids in posts.values) {
          ids.remove(id);
        }
        return {'ok': 1};
      case 'update':
        posts[id] = [
          for (final name in fields['tags']?.split(',') ?? <String>[])
            tags.entries
                    .where((entry) => entry.value == name)
                    .firstOrNull
                    ?.key ??
                '10',
        ];
        if (posts[id]!.contains('10')) tags['10'] = 'Created';
        return {
          'ok': 1,
          'data': {'tags': posts[id]!.map(_tag).toList()}
        };
      default:
        fail('Unexpected operation $operation');
    }
  }
}
