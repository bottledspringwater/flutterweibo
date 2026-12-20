import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/filtered_content.dart';
import 'package:flutterweibo/feed/keyword_filters.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/profile/weibo_official_filters.dart';
import 'package:flutterweibo/profile/weibo_official_settings.dart';

class Fixture {
  final cache = <String, String>{};
  final pages = <String?>[];
  final statusResponses = <String?, Map<String, dynamic>>{};
  OfficialSettingsOwner? owner = ('11', 1, 1);
  String desktopUid = '11';
  String? postflightUid;
  int identityReads = 0;
  bool offline = false;
  bool credential = true;
  bool emptyAssistant = false;
  bool repeatedCursor = false;
  bool unboundedPages = false;
  Completer<void>? pause;
  DateTime now = DateTime.utc(2026, 12, 1);
  late final service = WeiboOfficialFilters(
    owner: () => owner,
    hasDesktopCredential: () => credential,
    now: () => now,
    readCache: (uid) async => cache[uid],
    writeCache: (uid, data) async => cache[uid] = data,
    deleteCache: (uid) async => cache.remove(uid),
    getJson: (uri) async {
      if (offline) throw StateError('offline');
      final page = uri.queryParameters['page'];
      switch (uri.pathSegments.last) {
        case 'config':
          expect(uri.queryParameters, {'type': 'uid'});
          return {
            'ok': 1,
            'data': (++identityReads == 2 ? postflightUid : null) ?? desktopUid,
          };
        case 'getFilteredWords':
          await pause?.future;
          return {
            'ok': 1,
            'card_group': [
              {
                'title_sub': 'Fresh',
                'desc': '微博、互动',
                'created_at': '2026-11-25T00:00:00Z'
              },
              {
                'title_sub': 'Old',
                'status': 1,
                'created_at': '2026-11-01T00:00:00Z'
              },
              {'title_sub': 'Interaction', 'desc': '互动'},
              {'title_sub': 'Undated', 'desc': '微博'},
              {
                'title_sub': 'Renewed',
                'desc': '微博',
                'created_at': '2026-11-01T00:00:00Z',
                'expires_at': '2026-12-10T00:00:00Z'
              },
            ]
          };
        case 'getFilteredStatus':
          pages.add(page);
          return statusResponses[page] ??
              {
                'ok': 1,
                'card_group': [
                  {
                    'mid': unboundedPages
                        ? 123 + int.parse(page!)
                        : page == '1'
                            ? 123
                            : '124',
                    'title_sub': '<b>Author</b>',
                    'desc1': 'A &amp; B'
                  },
                ],
                'next_cursor': unboundedPages
                    ? page
                    : page == '1' || repeatedCursor
                        ? '42'
                        : '0',
              };
        case 'getFilteredAssistant':
          expect(page, '1');
          return {
            'ok': 1,
            'card_group': [
              if (!emptyAssistant) ...[
                {'title_sub': '<b>Assistant</b>'},
                {'unknown': 7}
              ],
            ]
          };
      }
      throw StateError('Unexpected request');
    },
  );
}

WeiboPost post(String text, {String id = '9', WeiboPost? retweet}) =>
    WeiboPost(id: id, author: 'Author', text: text, retweet: retweet);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('official scope and expiry are independent of permanent local words',
      () async {
    final fixture = Fixture();
    addTearDown(fixture.service.dispose);
    final filters = KeywordFilters()..bindOfficial(fixture.service);
    addTearDown(filters.dispose);
    await fixture.service.refresh();
    final words = fixture.service.snapshot!.words;
    expect(words.first.expiresAt, DateTime.utc(2026, 12, 25));
    expect(words.first.interaction, isTrue);
    expect(filters.match(post('FRESH'))?.reason, FilterReason.officialKeyword);
    for (final word in ['Old', 'Interaction', 'Undated']) {
      expect(filters.match(post(word)), isNull);
    }
    expect(words.last.expiresAt, DateTime.utc(2026, 12, 10));
    expect(
        filters.match(post('Renewed'))?.reason, FilterReason.officialKeyword);
    expect(filters.match(post('Fresh'), includeOfficial: false), isNull);
    expect(filters.matchText('Fresh'), isNull);
    await filters.add('Fresh');
    fixture.now = DateTime.utc(2026, 12, 25);
    expect(filters.match(post('Fresh'))?.reason, FilterReason.keyword);
    await filters.remove('Fresh');
    expect(filters.match(post('Fresh')), isNull);
  });

  testWidgets('paged IDs match originals and reposts, with reveal and hide',
      (tester) async {
    final fixture = Fixture();
    final filters = KeywordFilters()..bindOfficial(fixture.service);
    addTearDown(fixture.service.dispose);
    addTearDown(filters.dispose);
    await fixture.service.refresh();
    expect(fixture.pages, ['1', '2']);
    expect(fixture.service.snapshot!.posts['123']!.summary, 'A & B');
    expect(
        filters.match(post('', id: '123'))?.reason, FilterReason.officialPost);
    final repost = post('', retweet: post('', id: '124'));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: KeywordFilterScope(
          filters: filters,
          child: Scaffold(
            body: FilteredContent(
                identity: 'repost',
                match: (filters) => filters.match(repost),
                child: const Text('Repost body')),
          )),
    ));
    final reveal =
        find.text(lookupAppLocalizations(const Locale('en')).filterViewOnce);
    expect(reveal, findsOneWidget);
    await tester.tap(reveal);
    await tester.pump();
    expect(find.text('Repost body'), findsOneWidget);
    await filters.setShowPlaceholder(false);
    await tester.pump();
    expect(find.text('Repost body'), findsNothing);
    expect(reveal, findsNothing);
    await fixture.service.clearCache('11');
  });

  test('post pagination stops at a repeated cursor and a bounded page count',
      () async {
    final fixture = Fixture()..repeatedCursor = true;
    final service = fixture.service;
    addTearDown(service.dispose);
    await service.refresh();
    expect(fixture.pages, ['1', '2']);
    expect(service.snapshot!.partialPosts, isTrue);
    fixture
      ..pages.clear()
      ..unboundedPages = true;
    await service.refresh();
    expect(fixture.pages.length, 5);
    expect(fixture.pages.last, '5');
    expect(service.snapshot!.posts.length, 5);
    expect(service.snapshot!.partialPosts, isTrue);
  });

  test(
      'syncAccount reuses fresh persisted cache within 72 hours without hitting network',
      () async {
    final first = Fixture();
    addTearDown(first.service.dispose);
    await first.service.syncAccount();
    expect(first.pages, ['1', '2']);
    expect(first.identityReads, 2);

    final second = Fixture()
      ..now = first.now.add(const Duration(hours: 71))
      ..offline = true
      ..cache['11'] = first.cache['11']!;
    addTearDown(second.service.dispose);
    await second.service.syncAccount();
    expect(second.identityReads, 0);
    expect(second.service.failed, isFalse);
    expect(second.service.snapshot!.posts.keys, ['123', '124']);
    second.now = first.now.add(const Duration(hours: 72));
    second.offline = false;
    await second.service.syncAccount();
    expect(second.pages, ['1', '2']);
  });

  testWidgets('a visible official keyword placeholder lifts at expiry',
      (tester) async {
    final fixture = Fixture()..now = DateTime.utc(2026, 12, 24, 23, 59, 59);
    final filters = KeywordFilters()..bindOfficial(fixture.service);
    addTearDown(fixture.service.dispose);
    addTearDown(filters.dispose);
    await fixture.service.refresh();
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: KeywordFilterScope(
          filters: filters,
          child: Scaffold(
            body: FilteredContent(
              identity: 'official-keyword',
              match: (filters) => filters.match(post('Fresh')),
              child: const Text('Visible body'),
            ),
          )),
    ));
    expect(find.text('Visible body'), findsNothing);
    fixture.now = DateTime.utc(2026, 12, 25);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Visible body'), findsOneWidget);
  });

  test('a confirmed edit invalidates persisted rules before offline refresh',
      () async {
    final fixture = Fixture();
    addTearDown(fixture.service.dispose);
    await fixture.service.syncAccount();
    fixture.offline = true;
    await fixture.service.refresh(supersede: true);
    expect(fixture.service.snapshot, isNull);
    expect(fixture.cache, isEmpty);
  });

  test('assistant empty and unknown entries stay safe', () async {
    final fixture = Fixture();
    addTearDown(fixture.service.dispose);
    await fixture.service.refresh();
    expect(fixture.service.snapshot!.assistants, ['Assistant', null]);
    fixture.emptyAssistant = true;
    await fixture.service.refresh();
    expect(fixture.service.snapshot!.assistants, isEmpty);
  });

  test('late desktop credentials retry without an account generation change',
      () async {
    final fixture = Fixture()..credential = false;
    final service = fixture.service;
    addTearDown(service.dispose);
    await service.syncAccount();
    expect(fixture.identityReads, 0);
    fixture.credential = true;
    await service.syncAccount();
    expect(fixture.identityReads, 2);
    expect(service.snapshot!.posts.keys, ['123', '124']);
  });

  test('ambiguous post responses preserve the confirmed directory', () async {
    final fixture = Fixture();
    final service = fixture.service;
    addTearDown(service.dispose);
    await service.refresh();
    final saved = fixture.cache['11'];
    fixture.statusResponses['1'] = {
      'ok': 1,
      'card_group': [
        {'mblogid': 'UnknownShape'}
      ],
      'next_cursor': {'unexpected': true},
    };
    await service.refresh();
    expect(service.failed, isTrue);
    expect(service.snapshot!.posts.keys, ['123', '124']);
    expect(fixture.cache['11'], saved);
  });

  test('desktop UID mismatch prevents reading or publishing', () async {
    final fixture = Fixture()..desktopUid = '12';
    addTearDown(fixture.service.dispose);
    await fixture.service.refresh();
    expect(fixture.pages, isEmpty);
    expect(fixture.service.failed, isTrue);
    fixture
      ..desktopUid = '11'
      ..postflightUid = '12'
      ..identityReads = 0;
    await fixture.service.refresh();
    expect(fixture.pages, ['1', '2']);
    expect(fixture.service.snapshot, isNull);
    expect(fixture.cache, isEmpty);
  });

  test(
      'account and generation isolate cached and in-flight rules; logout deletes',
      () async {
    final fixture = Fixture();
    final service = fixture.service;
    addTearDown(service.dispose);
    await service.refresh();
    fixture.pause = Completer<void>();
    final pending = service.refresh();
    await Future<void>.delayed(Duration.zero);
    fixture.owner = ('12', 2, 2);
    service.accountChanged();
    expect(service.snapshot, isNull);
    fixture.pause!.complete();
    await pending;
    fixture.offline = true;
    await service.refresh();
    expect(service.snapshot, isNull);
    fixture.owner = ('11', 3, 3);
    await service.refresh();
    expect(service.snapshot!.posts.keys, ['123', '124']);
    fixture.owner = null;
    service.accountChanged();
    await service.clearCache('11');
    expect(fixture.cache, isEmpty);
    expect(service.snapshot, isNull);
  });

  testWidgets(
      'settings separate permanent and official rules and retry offline',
      (tester) async {
    final fixture = Fixture()..offline = true;
    await fixture.service.refresh();
    final filters = KeywordFilters()..bindOfficial(fixture.service);
    addTearDown(fixture.service.dispose);
    addTearDown(filters.dispose);
    await filters.add('Local phrase');
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: KeywordFiltersPage(filters: filters),
    ));
    await tester.pumpAndSettle();
    final strings = lookupAppLocalizations(const Locale('en'));
    expect(find.text(strings.localFilterRules), findsOneWidget);
    expect(find.text('Local phrase'), findsOneWidget);
    expect(find.text(strings.officialFilterRules), findsOneWidget);
    expect(find.text(strings.officialSettingsUnavailable), findsOneWidget);
    fixture.offline = false;
    await tester.tap(find.text(strings.refresh));
    await tester.pumpAndSettle();
    expect(fixture.pages, ['1', '2']);
    expect(find.text(strings.officialBlockedPosts(2)), findsOneWidget);
    final local = find.text('Local phrase');
    await tester.tap(local);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Edited phrase');
    await tester.tap(find.text(strings.saveChanges));
    await tester.pumpAndSettle();
    expect(filters.value, ['Edited phrase']);
    fixture.offline = true;
    await tester.tap(find.text(strings.refresh));
    await tester.pumpAndSettle();
    expect(find.text(strings.officialFiltersCached), findsOneWidget);
    final posts = find.text(strings.officialBlockedPosts(2));
    await tester.scrollUntilVisible(posts.hitTestable(), 120);
    await tester.tap(posts);
    await tester.pumpAndSettle();
    expect(find.text('A & B'), findsNWidgets(2));
    await fixture.service.clearCache('11');
  });
}
