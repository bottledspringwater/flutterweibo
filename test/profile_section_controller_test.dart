import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/profile/profile_section_controller.dart';
import 'package:flutterweibo/profile/profile_sections.dart';

void main() {
  test('section paging retains data on failure and retries the same cursor',
      () async {
    var fail = true;
    final cursors = <String?>[];
    final state = ProfileSectionController(load: (cursor) async {
      final value = cursor?.parameters['cursor'];
      cursors.add(value);
      if (value == null)
        return const ProfileSectionPage(
            posts: [WeiboPost(id: '1', author: 'a', text: 'first')],
            next: FeedCursor({'cursor': 'two'}));
      if (fail) throw const FeedException('offline');
      return const ProfileSectionPage(
          posts: [WeiboPost(id: '2', author: 'a', text: 'second')],
          next: FeedCursor({'cursor': 'two'}));
    });
    addTearDown(state.dispose);
    await state.refresh();
    await state.more();
    expect(state.data.posts.single.id, '1');
    expect(state.error, isNotNull);
    fail = false;
    await state.retry();
    expect(cursors, [null, 'two', 'two']);
    expect(state.data.posts.map((p) => p.id), ['1', '2']);
    expect(state.hasMore, false);
  });
  test('empty pages with advancing cursors do not truncate older content',
      () async {
    var page = 0;
    final state = ProfileSectionController(load: (_) async {
      page++;
      return ProfileSectionPage(
          next: page < 3
              ? FeedCursor({'page': '$page', 'since_id': 'cursor$page'})
              : null);
    });
    addTearDown(state.dispose);
    await state.refresh();
    await state.more();
    expect(state.hasMore, true);
    await state.more();
    expect(state.hasMore, false);
    expect(page, 3);
  });
  test('duplicate page-only results stop even if page number increments',
      () async {
    var page = 0;
    final state = ProfileSectionController(
        load: (_) async => ProfileSectionPage(
            posts: const [WeiboPost(id: '1', author: 'a', text: 'same')],
            next: FeedCursor({'page': '${++page}'})));
    addTearDown(state.dispose);
    await state.refresh();
    await state.more();
    expect(state.hasMore, false);
  });

  test('classifies unexpected section errors with diagnosticTag', () async {
    final state = ProfileSectionController(
      load: (_) async => throw const HttpException('Connection reset by peer'),
    );
    addTearDown(state.dispose);
    await state.refresh();
    expect(state.error, Copy.unableToConnectToWeiboCheckYour);
    expect(state.errorDiagnosticTag, 'network · HttpException');
  });
}
