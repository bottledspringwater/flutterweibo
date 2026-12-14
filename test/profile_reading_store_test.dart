import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/profile/profile_reading.dart';
import 'package:flutterweibo/profile/profile_section_controller.dart';
import 'package:flutterweibo/profile/profile_sections.dart';
import 'package:flutterweibo/reading/reading_position.dart';
import 'package:flutterweibo/reading/reading_store.dart';

ProfileReadingEntry entry(String scope, String id) => ProfileReadingEntry(
    scope: scope,
    section: 'weibo',
    originalOnly: scope == 'original',
    position: ReadingPosition(id: 'post:$id', leading: -24, pixels: 1250),
    page: ProfileSectionPage(
        posts: [WeiboPost(id: id, author: 'A', text: 'Saved $id')],
        next: const FeedCursor({'since_id': 'older'})));

void main() {
  late Directory dir;
  late ReadingStore store;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('profile-reading-store-');
    store = ReadingStore(directory: () async => dir)..owner.value = '1';
  });
  tearDown(() async {
    await store.loadSharedSnapshot('1', 'barrier');
    store.dispose();
    await dir.delete(recursive: true);
  });
  test(
      'hiding the entry still records; disabling recording preserves the old position across restart',
      () async {
    final state = ProfileReading(store, '1', '2');
    await state.load();
    await state.setOptions(display: false);
    await state.remember(entry('all', '5'));
    await state.setOptions(record: false);
    await state.remember(entry('all', '6'));
    state.dispose();
    final reopened = ProfileReading(store, '1', '2');
    await reopened.load();
    expect(reopened.show, false);
    expect(reopened.recording, false);
    expect(reopened.latest?.position.id, 'post:5');
    expect(reopened.latest?.page.next?.parameters, {'since_id': 'older'});
    reopened.dispose();
  });
  test(
      'profile and filter snapshots stay separate and never cross account scope',
      () async {
    final state = ProfileReading(store, '1', '2');
    await state.load();
    await state.remember(entry('all', '5'));
    await state.remember(entry('original', '8'));
    final reopened = ProfileReading(store, '1', '2');
    await reopened.load();
    expect(reopened.entries['all']?.position.id, 'post:5');
    expect(reopened.latest?.originalOnly, true);
    final otherProfile = ProfileReading(store, '1', '3');
    await otherProfile.load();
    expect(otherProfile.entries, isEmpty);
    store.owner.value = '4';
    final otherAccount = ProfileReading(store, '4', '2');
    await otherAccount.load();
    expect(otherAccount.entries, isEmpty);
    for (final s in [state, reopened, otherProfile, otherAccount]) {
      s.dispose();
    }
  });
  test(
      'cache clearing retains explicit record/show choices but removes resumable content',
      () async {
    final state = ProfileReading(store, '1', '2');
    await state.load();
    await state.setOptions(record: false, display: false);
    await store.clearAll();
    final reopened = ProfileReading(store, '1', '2');
    await reopened.load();
    expect(reopened.recording, false);
    expect(reopened.show, false);
    expect(reopened.entries, isEmpty);
    state.dispose();
    reopened.dispose();
  });
  test(
      'an old account generation cannot save a position after switching away and back',
      () async {
    final state = ProfileReading(store, '1', '2');
    await state.load();
    store.owner.value = '3';
    store.owner.value = '1';
    await state.remember(entry('all', '5'));
    await state.setOptions(record: false);
    final reopened = ProfileReading(store, '1', '2');
    await reopened.load();
    expect(reopened.recording, true);
    expect(reopened.entries, isEmpty);
    state.dispose();
    reopened.dispose();
  });
  test('queued disk writes recheck generation after waiting for native storage',
      () async {
    final directory = Completer<Directory>();
    final delayed = ReadingStore(directory: () => directory.future)
      ..owner.value = '1';
    final generation = delayed.generation;
    final write = delayed.saveSharedSnapshot(
        '1', 'profile:2:reading-options', {'record': false, 'show': false},
        protect: true, expectedGeneration: generation);
    await Future<void>.delayed(Duration.zero);
    delayed.owner.value = '3';
    delayed.owner.value = '1';
    directory.complete(dir);
    await write;
    final reopened = ProfileReading(delayed, '1', '2');
    await reopened.load();
    expect(reopened.recording, true);
    reopened.dispose();
    delayed.dispose();
  });
  test('self profile does not record reading history', () async {
    final state = ProfileReading(store, '1', '1');
    await state.load();
    await state.remember(entry('all', '5'));
    expect(state.isCurrent, false);
    expect(state.entries, isEmpty);
    state.dispose();
  });
  test(
      'resuming a profile window keeps fresh post state and cancels an older refresh',
      () async {
    final late = Completer<FeedPage>();
    var calls = 0;
    final controller = FeedController(load: (_) async {
      if (calls++ == 0)
        return const FeedPage(
            posts: [WeiboPost(id: '5', author: 'A', text: 'Updated')]);
      return late.future;
    });
    await controller.refresh();
    final pending = controller.refresh();
    controller.resumeReadingPage(const FeedPage(posts: [
      WeiboPost(id: '5', author: 'A', text: 'Old'),
      WeiboPost(id: '4', author: 'A', text: 'Saved')
    ], next: FeedCursor({'since_id': 'older'})));
    late.complete(const FeedPage(
        posts: [WeiboPost(id: '99', author: 'A', text: 'Late')]));
    await pending;
    expect(controller.posts.map((p) => p.id), ['5', '4']);
    expect(controller.posts.first.text, 'Updated');
    expect(controller.nextCursor?.parameters, {'since_id': 'older'});
    expect(controller.loading, false);
    controller.dispose();
  });
  test('resuming a section also invalidates late page results', () async {
    final late = Completer<ProfileSectionPage>();
    final controller = ProfileSectionController(load: (_) => late.future);
    final pending = controller.refresh();
    controller.resumeReadingPage(const ProfileSectionPage(
        posts: [WeiboPost(id: '4', author: 'A', text: 'Saved')]));
    late.complete(const ProfileSectionPage(
        posts: [WeiboPost(id: '99', author: 'A', text: 'Late')]));
    await pending;
    expect(controller.data.posts.single.id, '4');
    expect(controller.loading, false);
    controller.dispose();
  });
}
