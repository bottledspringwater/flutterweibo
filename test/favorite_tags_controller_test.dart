import 'package:flutterweibo/feed/feed_data.dart';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/account_library_api.dart';
import 'package:flutterweibo/feed/favorite_tags_controller.dart';

Map<String, dynamic> page(List<int> ids, int total) => {
      'ok': 1,
      'tags': [
        for (final id in ids) {'id': id, 'tag': '标签$id', 'count': 1}
      ],
      'total_number': total
    };
void main() {
  test('a bounded lookup stays unknown and resumes from the next page',
      () async {
    final reads = <int>[];
    final state = FavoriteTagsController(
        uid: '42',
        api: AccountLibraryApi(getJson: (uri) async {
          if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
          reads.add(int.parse(uri.queryParameters['page']!));
          return page([reads.last], 11);
        }));
    addTearDown(state.dispose);
    await expectLater(
        state.nameExists('missing'), throwsA(isA<FeedException>()));
    expect(state.complete, false);
    expect(await state.nameExists('missing'), false);
    expect(await state.nameExists('missing'), false);
    expect(reads, List.generate(11, (i) => i + 1));
  });
  test('lookups reuse partial and exhausted directories', () async {
    final reads = <String>[];
    final state = FavoriteTagsController(
        uid: '42',
        api: AccountLibraryApi(getJson: (uri) async {
          if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
          reads.add(uri.queryParameters['page']!);
          return page([int.parse(reads.last)], 2);
        }));
    addTearDown(state.dispose);
    await state.refresh();
    expect(await state.nameExists('标签1'), true);
    expect(reads, ['1']);
    expect(await state.nameExists('missing'), false);
    expect(await state.nameExists('标签2', exceptId: '2'), false);
    expect(reads, ['1', '2']);
  });
  test('directory appends pages and stops automatic retry on repeated results',
      () async {
    var duplicate = true;
    final state = FavoriteTagsController(
        uid: '42',
        api: AccountLibraryApi(getJson: (uri) async {
          if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
          return uri.queryParameters['page'] == '1'
              ? page([5], 3)
              : page(duplicate ? [5] : [6, 7], 3);
        }));
    addTearDown(state.dispose);
    await state.refresh();
    expect(state.tags.map((t) => t.id), ['5']);
    await state.loadMore();
    expect(state.error, isNotNull);
    expect(state.tags.map((t) => t.id), ['5']);
    duplicate = false;
    await state.retry();
    expect(state.error, isNull);
    expect(state.tags.map((t) => t.id), ['5', '6', '7']);
    expect(state.hasMore, false);
  });
  test(
      'refresh wins over an older page and a failed refresh retains the catalog',
      () async {
    final slow = Completer<Map<String, dynamic>>();
    var refreshes = 0, fail = false;
    final state = FavoriteTagsController(
        uid: '42',
        api: AccountLibraryApi(getJson: (uri) async {
          if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
          if (uri.queryParameters['page'] == '2') return slow.future;
          if (fail) throw StateError('offline');
          return ++refreshes == 1 ? page([5], 2) : page([8], 1);
        }));
    await state.refresh();
    final old = state.loadMore();
    await Future<void>.delayed(Duration.zero);
    await state.refresh();
    slow.complete(page([6], 2));
    await old;
    expect(state.tags.map((t) => t.id), ['8']);
    fail = true;
    await state.refresh();
    expect(state.tags.map((t) => t.id), ['8']);
    expect(state.error, isNotNull);
    state.dispose();
  });
  test('disposing a directory discards a late private result', () async {
    final slow = Completer<Map<String, dynamic>>();
    final state = FavoriteTagsController(
        uid: '42',
        api: AccountLibraryApi(
            getJson: (uri) async => uri.path == '/ajax/statuses/config'
                ? {'ok': 1, 'data': 42}
                : slow.future));
    final pending = state.refresh();
    await Future<void>.delayed(Duration.zero);
    state.dispose();
    slow.complete(page([5], 1));
    await pending;
    expect(state.tags, isEmpty);
  });
}
