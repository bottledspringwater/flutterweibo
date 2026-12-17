import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutterweibo/feed/media_save_button.dart';
import 'package:flutterweibo/feed/saved_image_tracker.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/sharing/media_share_menu.dart';
import 'package:flutterweibo/sharing/share_menu.dart';

const _url = 'https://attachment.api.weibo.com/2/mss/msget?fid=fixture';
const _png = [137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13];

void main() {
  const gallery = MethodChannel('weibo/media_save');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  late Directory directory;
  late ReadingStore store;
  late List<List<int>> saved, shared;
  late List<String> fetched;
  Completer<void>? downloadGate;
  late ValueNotifier<String> resource;

  Future<void> mount(WidgetTester tester) async {
    SavedImageTracker.instance.resetForTest();
    directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('private-media-export-')))!;
    resource = ValueNotifier(_url);
    fetched = [];
    saved = [];
    shared = [];
    store = ReadingStore(
        directory: () async => directory,
        attachmentFetch: (uri, owner) async {
          fetched.add(owner);
          await downloadGate?.future;
          return MediaResponse(
              bytes: Stream.value(_png),
              contentType: 'image/png',
              length: _png.length);
        })
      ..owner.value = '1';
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(paths, (_) async => directory.path);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(gallery,
        (call) async {
      expect(call.method, 'save');
      final args = call.arguments as Map;
      expect(args['mime'], 'image/png');
      expect(args['path'], endsWith('.png'));
      saved.add(await File(args['path'] as String).readAsBytes());
      return null;
    });
    addTearDown(() async {
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(paths, null);
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(gallery, null);
      resource.dispose();
      store.dispose();
      await directory.delete(recursive: true);
    });
    await tester.pumpWidget(ReadingScope(
        store: store,
        child: ShareScope(
            systemShare: (params) async {
              expect(params.files!.single.mimeType, 'image/png');
              shared.add(await File(params.files!.single.path).readAsBytes());
              return const ShareResult('', ShareResultStatus.dismissed);
            },
            child: MaterialApp(
                locale: const Locale('en'),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: [
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates
                ],
                home: Scaffold(
                    body: ValueListenableBuilder<String>(
                        valueListenable: resource,
                        builder: (_, url, __) => Row(children: [
                              MediaSaveButton(url: url),
                              MediaShareMenu(url: url)
                            ])))))));
    await tester.pumpAndSettle();
  }

  Future<void> drain(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
  }

  Future<void> share(WidgetTester tester) async {
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share image'));
    await tester.pump();
  }

  testWidgets(
      'private gallery save and file share reuse authenticated owner cache',
      (tester) async {
    await mount(tester);
    await tester.tap(find.byIcon(Icons.save_outlined));
    await drain(
        tester,
        () =>
            saved.isNotEmpty &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty);
    expect(saved, [_png]);
    await share(tester);
    await drain(tester, () => shared.isNotEmpty);
    expect(shared, [_png]);
    expect(fetched, ['1']);
    expect(
        await tester.runAsync(() => store.media.cached('1', _url)), isNotNull);
  });

  testWidgets('media share shows cancel progress and stops native sharing',
      (tester) async {
    downloadGate = Completer<void>();
    await mount(tester);
    await share(tester);
    await drain(tester, () => fetched.isNotEmpty);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byTooltip('More options'), findsOneWidget);
    downloadGate!.complete();
    var completed = false;
    store.media
        .obtain('1', _url, attachment: true)
        .then((_) => completed = true);
    await drain(tester, () => completed);
    expect(completed, isTrue);
    expect(shared, isEmpty);
  });

  for (final exit in ['dispose', 'image change']) {
    for (final action in ['save', 'share']) {
      testWidgets('$action stops before native export after $exit',
          (tester) async {
        downloadGate = Completer<void>();
        await mount(tester);
        if (action == 'save') {
          await tester.tap(find.byIcon(Icons.save_outlined));
        } else {
          await share(tester);
        }
        await drain(tester, () => fetched.isNotEmpty);
        expect(fetched, ['1']);
        if (exit == 'dispose') {
          await tester.pumpWidget(const SizedBox());
        } else {
          resource.value =
              'https://attachment.api.weibo.com/2/mss/msget?fid=other';
          await tester.pump();
        }
        downloadGate!.complete();
        var completed = false;
        // Join the shared download while letting Flutter process its timers.
        store.media
            .obtain('1', _url, attachment: true)
            .then((_) => completed = true);
        await drain(
            tester,
            () =>
                completed &&
                find.byType(CircularProgressIndicator).evaluate().isEmpty);
        expect(completed, isTrue);
        expect(saved, isEmpty);
        expect(shared, isEmpty);
        downloadGate = null;
      });
    }
  }

  for (final action in ['save', 'share']) {
    testWidgets('$action stops before native export after A to B to A switch',
        (tester) async {
      downloadGate = Completer<void>();
      await mount(tester);
      if (action == 'save') {
        await tester.tap(find.byIcon(Icons.save_outlined));
      } else {
        await share(tester);
      }
      await drain(tester, () => fetched.isNotEmpty);
      expect(fetched, ['1']);
      store.owner.value = '2';
      store.owner.value = '1';
      downloadGate!.complete();
      await drain(tester,
          () => find.byType(CircularProgressIndicator).evaluate().isEmpty);
      expect(saved, isEmpty);
      expect(shared, isEmpty);
      downloadGate = null;
    });
  }
}
