import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/live_photo_hint.dart';

void main() {
  test('hint is offered at most three times across viewer entries and restarts',
      () async {
    String? saved;
    LivePhotoHintStore store() => LivePhotoHintStore(
        read: () async => saved, write: (value) async => saved = value);
    final first = store();
    expect(await Future.wait(List.generate(5, (_) => first.claim())),
        [true, true, true, false, false]);
    expect(await store().claim(), false);
    expect(saved, '3');
  });
  test('off-screen images do not consume a hint', () async {
    final store =
        LivePhotoHintStore(read: () async => null, write: (_) async {});
    expect(await store.claim(isVisible: () => false), false);
    expect(await store.claim(), true);
    expect(await store.claim(), true);
    expect(await store.claim(), true);
    expect(await store.claim(), false);
  });
  test('storage failure cannot cause endless hints or block viewing', () async {
    final store = LivePhotoHintStore(
        read: () async => throw Exception('unavailable'),
        write: (_) async => throw Exception('unavailable'));
    expect(await Future.wait(List.generate(4, (_) => store.claim())),
        [true, true, true, false]);
  });
  test('closing a viewer during persistence does not consume an unseen hint',
      () async {
    final writing = Completer<void>();
    var visible = true, writes = 0;
    String? saved;
    final store = LivePhotoHintStore(
        read: () async => null,
        write: (value) async {
          writes++;
          if (writes == 1) await writing.future;
          saved = value;
        });
    final pending = store.claim(isVisible: () => visible);
    while (writes == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    visible = false;
    writing.complete();
    expect(await pending, false);
    expect(saved, '0');
    expect(await Future.wait(List.generate(4, (_) => store.claim())),
        [true, true, true, false]);
  });
}
