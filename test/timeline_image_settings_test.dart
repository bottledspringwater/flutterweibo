import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/timeline_image_settings.dart';

void main() {
  testWidgets(
      'larger timeline images require permission for the active network',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const network = MethodChannel('dev.fluttercommunity.plus/connectivity');
    const events =
        MethodChannel('dev.fluttercommunity.plus/connectivity_status');
    var active = ['wifi'];
    messenger.setMockMethodCallHandler(network, (_) async => active);
    messenger.setMockMethodCallHandler(events, (_) async => null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(network, null);
      messenger.setMockMethodCallHandler(events, null);
    });

    const image = PostImage(
        thumbnailUrl: 'preview', viewerUrl: 'medium', fullUrl: 'original');
    final settings = TimelineImageSettings()..start();
    await tester.pump();
    expect(settings.imageUrl(image), 'preview');

    expect(settings.squareSingleImage, isFalse);
    await settings.setSquareSingleImage(true);
    await settings.setEnabled(TimelineImageNetwork.wifi, true);
    expect(settings.imageUrl(image), 'medium');

    active = ['mobile'];
    settings.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(settings.imageUrl(image), 'preview');
    await settings.setEnabled(TimelineImageNetwork.mobile, true);
    expect(settings.imageUrl(image), 'medium');
    settings.dispose();

    final restored = TimelineImageSettings()..start();
    await tester.pump();
    expect(restored.enabled(TimelineImageNetwork.wifi), isTrue);
    expect(restored.squareSingleImage, isTrue);
    expect(restored.imageUrl(image), 'medium');

    active = ['none'];
    restored.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(restored.imageUrl(image), 'preview');
    restored.dispose();
  });

  testWidgets('compact single timeline image matches a two-image cell',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final settings = TimelineImageSettings();
    addTearDown(settings.dispose);
    const image = PostImage(
        thumbnailUrl: 'https://example.invalid/preview.jpg',
        fullUrl: 'https://example.invalid/full.jpg',
        width: 600,
        height: 1200);
    const single = ValueKey('single');
    const pair = ValueKey('pair');
    await tester.pumpWidget(TimelineImageScope(
      settings: settings,
      child: const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: Column(children: [
              PostImages(key: single, images: [image], timelineImages: true),
              PostImages(
                  key: pair, images: [image, image], timelineImages: true),
            ]),
          ),
        ),
      ),
    ));
    const square = Size(148, 148);
    Finder tiles(Key key) =>
        find.descendant(of: find.byKey(key), matching: find.byType(ClipRRect));
    expect(tester.getSize(tiles(single)), const Size(300, 300));
    expect(tester.getSize(tiles(pair).first), square);
    await settings.setSquareSingleImage(true);
    await tester.pump();
    expect(tester.getSize(tiles(single)), square);
    expect(tester.getSize(tiles(pair).first), square);
  });
}
