import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/keyword_filters.dart';
import 'package:flutterweibo/profile/weibo_official_filters.dart';
import 'package:flutterweibo/search/search_history_store.dart';

class _Official extends WeiboOfficialFilters {
  _Official(DateTime Function() clock)
      : super(
            owner: () => null,
            hasDesktopCredential: () => false,
            getJson: (_) async => throw StateError('Unexpected network'),
            now: clock);

  @override
  OfficialFilterSnapshot? snapshot;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late KeywordFilters filters;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    filters = KeywordFilters();
  });
  tearDown(() => filters.dispose());

  const original = WeiboPost(
      id: '1',
      author: 'Alice',
      authorUid: '11',
      text: 'QUOTED\nword',
      images: [PostImage(thumbnailUrl: 'a', fullUrl: 'a')]);
  const quote =
      WeiboPost(id: '2', author: 'Bob', authorUid: '22', text: 'outer', retweet: original);

  test('literal rules fold case and whitespace but retain display spelling', () async {
    await filters.add(' \t\u3000');
    expect(filters.matchText(''), isNull);
    await filters.add('  ÄB.*[x]\t\n中文  ');
    final revision = filters.revision;
    await filters.add('äb.*[X] 中文');
    expect(filters.revision, revision);
    expect(filters.matchText('äb123x 中文'), isNull);
    expect(filters.matchText('xx äb.*[X]\u3000中文!'),
        (reason: FilterReason.keyword, value: 'ÄB.*[x] 中文'));
  });

  test('body precedes quote and listeners see each published edit', () async {
    await filters.add('Quoted Word');
    final seen = <String?>[];
    filters.addListener(() => seen.add(filters.match(quote)?.value));
    await Future.wait([filters.add('Outer'), filters.rename('Outer', 'outside')]);
    await filters.rename('outside', 'QUOTED word');
    await filters.remove('Quoted Word');
    expect(seen, ['Outer', 'Quoted Word', null]);
    expect(filters.hides(quote), isFalse);
    await filters.rename('outside', 'OUTER');
    expect(filters.match(quote)?.value, 'OUTER');
  });

  test('accounts use exact UID, preserve case and outrank keywords', () async {
    await filters.add('outer');
    await filters.muteAccount('11', '  aLiCe\n A ');
    expect(filters.match(quote), (reason: FilterReason.account, value: 'aLiCe A'));
    expect(filters.matchAccount(null), isNull);
    expect(filters.matchAccount('011'), isNull);
    expect(filters.match(const WeiboPost(id: '3', author: 'ALICE A', text: '')), isNull);
    await filters.muteAccount('22', 'Bob');
    expect(filters.match(quote)?.value, 'Bob');
    await filters.unmuteAccount('22');
    await filters.muteAccount('11', 'ALICE');
    expect(filters.match(quote)?.value, 'ALICE');
    await filters.unmuteAccount('11');
    expect(filters.match(quote)?.reason, FilterReason.keyword);
    for (final uid in ['', '0', '01', 'a', '１２']) {
      await expectLater(filters.muteAccount(uid, 'x'), throwsFormatException);
    }
  });

  test('type order is independent of insertion and includes quoted media', () async {
    await filters.setType(ContentFilterType.textOnly, true);
    expect(filters.match(quote), isNull);
    expect(filters.match(const WeiboPost(id: '3', author: '', text: ''))?.value, 'textOnly');
    await filters.setType(ContentFilterType.images, true);
    expect(filters.match(quote)?.value, 'images');
    await filters.setType(ContentFilterType.reposts, true);
    expect(filters.match(quote)?.value, 'reposts');
    await filters.setType(ContentFilterType.reposts, false);
    expect(filters.match(quote)?.value, 'images');
  });

  test('bulk restore and reload support repeated late hits and misses', () async {
    await filters.restoreLocalRules(
        words: [for (var i = 0; i < 256; i++) 'Rule-$i!', 'Quoted  Word'],
        accounts: {'33': ' Test '},
        types: {},
        showPlaceholder: false);
    expect(filters.match(quote)?.value, 'Quoted Word');
    final restored = KeywordFilters();
    addTearDown(restored.dispose);
    await restored.initialize();
    expect(restored.matchAccount('33')?.value, 'Test');
    final revision = restored.revision;
    var hits = 0;
    for (var i = 0; i < 1000; i++) {
      if (restored.hides(quote)) hits++;
      if (restored.matchText('rule-256!') != null) hits++;
    }
    expect(hits, 1000);
    expect(restored.revision, revision);
    expect(restored.matchText('RULE-255!')?.value, 'Rule-255!');
  });

  test('direct notifier assignment still tracks mutable lists', () async {
    await filters.add('outer');
    final words = ['Quoted Word'];
    filters.value = words;
    expect(filters.match(quote)?.value, 'Quoted Word');
    words[0] = 'none';
    expect(filters.match(quote), isNull);
  });

  test('official snapshot changes and expiry invalidate matches', () async {
    var now = DateTime.utc(2026);
    final end = now.add(const Duration(days: 1));
    final service = _Official(() => now);
    addTearDown(() {
      filters.bindOfficial(null);
      service.dispose();
    });
    OfficialFilterSnapshot snapshot(String text) => OfficialFilterSnapshot(
        words: [OfficialBlockedWord(text: text, inFeed: true, interaction: false, expiresAt: end)],
        posts: {},
        assistants: [],
        moreAssistants: false,
        partialPosts: false);
    await filters.add('unrelated');
    service.snapshot = snapshot('Quoted  Word');
    filters.bindOfficial(service);
    expect(filters.match(quote)?.reason, FilterReason.officialKeyword);
    expect(filters.match(quote, includeOfficial: false), isNull);
    service.snapshot = snapshot('Outer');
    expect(filters.match(quote)?.value, 'Outer');
    now = end;
    expect(filters.match(quote), isNull);
  });

  test('history trims, deduplicates, bounds and serializes per UID', () async {
    final history = SearchHistoryStore();
    addTearDown(history.dispose);
    await Future.wait([
      for (var i = 0; i <= SearchHistoryStore.maxItems; i++) history.record('11', ' q$i '),
      history.record('11', 'q2'),
      history.record(null, 'guest'),
    ]);
    expect(await history.read('11'), [
      'q2',
      for (var i = SearchHistoryStore.maxItems; i > 0; i--)
        if (i != 2) 'q$i'
    ]);
    await history.remove('11', 'q2');
    expect(await history.read('11'), isNot(contains('q2')));
    expect(await history.read(null), ['guest']);
  });
}
