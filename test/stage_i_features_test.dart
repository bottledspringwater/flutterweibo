import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/drafts_box_page.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/media_viewer_surface.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/main.dart';
import 'package:flutterweibo/messages/notifications/notification_runtime.dart';
import 'package:flutterweibo/messages/notifications/notification_scheduler.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/messages/notifications/notification_unread_reader.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/session/account_session.dart';
import 'package:flutterweibo/session/account_switcher.dart';
import 'package:flutterweibo/session/cookie_backup.dart';
import 'package:flutterweibo/session/login_sessions.dart';
import 'package:flutterweibo/session/saved_accounts_store.dart';
import 'package:flutterweibo/session/session_page.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/ui/app_ui.dart';

import 'video_viewer_test.dart' show TestVideoPlatform;

const _pathProvider = MethodChannel('plugins.flutter.io/path_provider');
const _translation = MethodChannel('weibo/translation');
const _storage = FlutterSecureStorage();
const _post = WeiboPost(id: '123', author: 'Author', text: 'Primary body text');
const _video = PostVideo(
  title: 'Landscape',
  streamUrl: 'https://f.video.weibocdn.com/stage-i.mp4',
);

TestDefaultBinaryMessenger get _messenger =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

Widget _app(
  Widget home, {
  Locale locale = const Locale('en'),
  TextScaler? scaler,
  Brightness brightness = Brightness.light,
  bool amoled = false,
  bool disableAnimations = false,
  bool accessibleNavigation = false,
  TransitionBuilder? wrap,
  GlobalKey<NavigatorState>? navigatorKey,
  List<NavigatorObserver> observers = const [],
}) =>
    MaterialApp(
      locale: locale,
      navigatorKey: navigatorKey,
      navigatorObservers: observers,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      theme: buildAppTheme(brightness, pureBlack: amoled),
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: scaler,
            disableAnimations: disableAnimations,
            accessibleNavigation: accessibleNavigation,
          ),
          child: wrap?.call(context, child) ?? child!,
        );
      },
      home: home,
    );

Widget _launcher(WidgetBuilder build, {String label = 'Open'}) =>
    Scaffold(body: Builder(builder: (context) {
      return TextButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(
          builder: build,
        )),
        child: Text(label),
      );
    }));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String text) =>
    _tap(tester, find.text(text));

List<String> _recordHaptics() {
  final calls = <String>[];
  _messenger.setMockMethodCallHandler(SystemChannels.platform, (method) async {
    if (method.method == 'HapticFeedback.vibrate') {
      calls.add(method.arguments as String);
    }
    return null;
  });
  addTearDown(
      () => _messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return calls;
}

Future<void> _pulse([BuildContext? context]) async {
  await AppHaptics.tap(context);
  await AppHaptics.selection(context);
  await AppHaptics.light(context);
  await AppHaptics.medium(context);
  await AppHaptics.heavy(context);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await AppHaptics.load();
    temp = await Directory.systemTemp.createTemp('weibo-stage-i-');
    _messenger.setMockMethodCallHandler(_pathProvider, (_) async => temp.path);
  });
  tearDown(() async {
    _messenger.setMockMethodCallHandler(_pathProvider, null);
    _messenger.setMockMethodCallHandler(_translation, null);
    await temp.delete(recursive: true);
  });

  group('U11+ haptics', () {
    test(
        'legacy values migrate and each persisted mode gates the specified tiers',
        () async {
      final calls = _recordHaptics();
      const tiers = [
        'HapticFeedbackType.selectionClick',
        'HapticFeedbackType.lightImpact',
        'HapticFeedbackType.mediumImpact',
        'HapticFeedbackType.heavyImpact',
      ];
      const key = 'weibo.appearance.haptics';
      expect(AppHaptics.mode.value, AppHapticMode.tiered);
      await _storage.write(key: key, value: 'false');
      await AppHaptics.load();
      expect(AppHaptics.enabled.value, isFalse);
      await _pulse();
      expect(calls, isEmpty);
      await _storage.write(key: key, value: 'true');
      await AppHaptics.load();
      expect(AppHaptics.enabled.value, isTrue);
      expect(AppHaptics.mode.value, AppHapticMode.tiered);

      for (final mode in AppHapticMode.values) {
        await AppHaptics.setMode(mode);
        await AppHaptics.load();
        expect(AppHaptics.mode.value, mode);
        calls.clear();
        await _pulse();
        expect(
            calls,
            switch (mode) {
              AppHapticMode.tiered => tiers,
              AppHapticMode.all => [tiers.first, ...tiers],
              AppHapticMode.minimal => tiers.skip(2),
              AppHapticMode.off => isEmpty,
            });
      }

      await AppHaptics.setMode(AppHapticMode.all);
      await AppHaptics.setEnabled(true);
      expect(AppHaptics.mode.value, AppHapticMode.tiered);
      await AppHaptics.setEnabled(false);
      expect(AppHaptics.mode.value, AppHapticMode.off);
    });

    for (final reducedMotion in [true, false]) {
      testWidgets(
          'haptics still fire with accessibility settings (motion=$reducedMotion)',
          (tester) async {
        final calls = _recordHaptics();
        await AppHaptics.setMode(AppHapticMode.all);
        late BuildContext context;
        await tester.pumpWidget(_app(
          Builder(builder: (context_) {
            context = context_;
            return const SizedBox();
          }),
          disableAnimations: reducedMotion,
          accessibleNavigation: !reducedMotion,
        ));
        await _pulse(context);
        expect(calls, [
          'HapticFeedbackType.selectionClick',
          'HapticFeedbackType.selectionClick',
          'HapticFeedbackType.lightImpact',
          'HapticFeedbackType.mediumImpact',
          'HapticFeedbackType.heavyImpact',
        ]);
      });
    }

    testWidgets('settings selector shows the active mode at 2x on AMOLED',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_app(
        ClientShell(
          authenticated: true,
          accountStatus: 'Connected',
          onClearSession: () async {},
          feedBuilder: (_, __) => const SizedBox.shrink(),
          onFeedSelected: (_) {},
          onLogin: () {},
          onProfile: () {},
          onSearch: (_, __) {},
        ),
        scaler: const TextScaler.linear(2),
        brightness: Brightness.dark,
        amoled: true,
        disableAnimations: true,
      ));
      await _tap(tester, find.byTooltip('Me'));
      await _tap(tester, find.byTooltip('Settings'));
      final setting = find.widgetWithText(AppRow, 'Haptic feedback');
      await tester.enterText(
          find.widgetWithText(TextField, 'Search settings'), 'haptic');
      await tester.pumpAndSettle();
      await tester.ensureVisible(setting);
      await tester.pumpAndSettle();
      expect(find.text('Standard'), findsOneWidget);
      await _tap(tester, setting);
      for (final label in [
        'Standard',
        'Strong (all taps)',
        'Minimal (alerts only)',
        'Off',
      ]) {
        expect(find.text(label), findsWidgets);
      }
      await _tapText(tester, 'Minimal (alerts only)');
      expect(AppHaptics.mode.value, AppHapticMode.minimal);
      expect(find.text('Minimal (alerts only)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'normal detail opens are quiet unless enhanced mode is selected',
        (tester) async {
      final calls = _recordHaptics();
      await tester.pumpWidget(_app(_launcher(
        (_) => PostDetailPage(initial: _post, api: _detailApi()),
      )));
      await _tapText(tester, 'Open');
      expect(calls, isEmpty);
      await _tap(tester, find.byKey(StandardComponentType.backButton.key));
      await AppHaptics.setMode(AppHapticMode.all);
      await _tapText(tester, 'Open');
      expect(calls, ['HapticFeedbackType.selectionClick']);
      await _tapText(tester, 'View 1 reply');
      expect(calls, everyElement('HapticFeedbackType.selectionClick'));
      expect(calls, hasLength(2));
    });
  });

  group('F06 drafts', () {
    test('migrates both legacy formats and keeps photos and targets per owner',
        () async {
      final raw = File('${temp.path}/picked.png');
      await raw.writeAsBytes([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
      final legacy = OriginalPostDraftStore(_storage, '10');
      final staged = await legacy.savePhoto(XFile(raw.path));
      await legacy.save(OriginalPostDraft(
          text: 'Legacy post',
          visibility: PostVisibility.friends,
          photos: [staged]));
      await _storage.write(key: 'weibo.drafts.original.11', value: 'Text only');
      final box = DraftsBoxStore(_storage);
      addTearDown(box.dispose);
      final migrated = (await box.load('10')).single;
      expect(migrated.content.text, 'Legacy post');
      expect(migrated.content.visibility, PostVisibility.friends);
      expect(migrated.content.photos.single.path, staged.path);
      expect(await _storage.read(key: 'weibo.drafts.original.10.v2'), isNull);
      expect((await box.load('11')).single.content.text, 'Text only');

      const target = DraftTarget(
          postId: '123',
          commentId: '456',
          quote: ComposerQuote(
              author: 'Quoted author',
              text: 'Quoted text',
              uid: '24',
              image: 'https://example.invalid/quote.png'));
      final saved = await Future.wait([
        box.save('10',
            kind: DraftKind.comment,
            target: target,
            content: OriginalPostDraft(text: 'Reply text', photos: [raw])),
        box.save('10',
            kind: DraftKind.repost,
            target: target,
            content: const OriginalPostDraft(text: 'Repost text')),
        box.save(null,
            kind: DraftKind.post,
            content: const OriginalPostDraft(text: 'Guest draft')),
      ]);
      final reply = saved.first;
      expect(reply.content.photos.single.path, isNot(raw.path));
      expect(box.count('10'), 3);
      expect(box.count('11'), 1);
      expect(box.count(null), 1);

      final restored = DraftsBoxStore(_storage);
      addTearDown(restored.dispose);
      final entries = await restored.load('10');
      expect(entries.map((entry) => entry.kind),
          [DraftKind.repost, DraftKind.comment, DraftKind.post]);
      expect(entries[1].target?.postId, '123');
      expect(entries[1].target?.commentId, '456');
      expect(entries[1].target?.quote?.image, target.quote?.image);
      expect(entries[1].updatedAt.toUtc(), reply.updatedAt.toUtc());
      await restored.save('10',
          id: reply.id,
          kind: DraftKind.comment,
          target: target,
          content: const OriginalPostDraft(text: 'Updated reply'));
      expect(await reply.content.photos.single.exists(), isFalse);
      expect(await staged.exists(), isTrue);
      expect(await raw.exists(), isTrue);

      await restored.clear('10');
      final reopened = DraftsBoxStore(_storage);
      addTearDown(reopened.dispose);
      expect(await reopened.load('10'), isEmpty);
      expect(await staged.exists(), isFalse);
      expect((await reopened.load('11')).single.content.text, 'Text only');
      expect((await reopened.load(null)).single.content.text, 'Guest draft');
    });

    testWidgets('keep, discard and save have distinct composer outcomes',
        (tester) async {
      final box = DraftsBoxStore(_storage);
      addTearDown(box.dispose);
      await tester.pumpWidget(_app(_launcher((_) => ActionComposer(
            title: Copy.newPost,
            original: const OriginalPostDraft(),
            draftOwner: '10',
            draftsBox: box,
            sendOriginal: (_) async {},
          ))));
      await _tapText(tester, 'Open');
      final input = find.byType(TextField);
      await tester.enterText(input, 'Still editing');
      await _tap(tester, find.byTooltip('Close'));
      await _tapText(tester, 'Keep editing');
      expect(find.widgetWithText(TextField, 'Still editing'), findsOneWidget);
      expect(box.count('10'), 0);
      await _tap(tester, find.byTooltip('Close'));
      await _tapText(tester, "Don't save");
      expect(find.byType(ActionComposer), findsNothing);
      expect(box.count('10'), 0);

      await _tapText(tester, 'Open');
      await tester.enterText(input, 'Keep this for later');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _tapText(tester, 'Save draft');
      expect(find.byType(ActionComposer), findsNothing);
      expect(box.cached('10').single.content.text, 'Keep this for later');
      expect(box.cached(null), isEmpty);
    });

    testWidgets(
        'original picks an existing draft and retains it on send failure',
        (tester) async {
      final box = DraftsBoxStore(_storage);
      addTearDown(box.dispose);
      await box.save('10',
          kind: DraftKind.post,
          content: const OriginalPostDraft(
              text: 'Saved original', visibility: PostVisibility.followers));
      var rejected = true;
      final requests = <OriginalPostDraft>[];
      await tester.pumpWidget(_app(_launcher((_) => ActionComposer(
            title: Copy.newPost,
            original: const OriginalPostDraft(),
            draftOwner: '10',
            draftsBox: box,
            sendOriginal: (draft) async {
              requests.add(draft);
              if (rejected) throw const FeedException('The send was rejected.');
            },
          ))));
      await _tapText(tester, 'Open');
      await _tap(tester, find.byTooltip('Drafts'));
      await _tapText(tester, 'Saved original');
      expect(find.widgetWithText(TextField, 'Saved original'), findsOneWidget);
      expect(find.text('Followers'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('composer-send')));
      expect(find.text('The send was rejected.'), findsOneWidget);
      expect(box.count('10'), 1);
      rejected = false;
      await _tap(tester, find.byKey(const Key('composer-send')));
      expect(box.count('10'), 0);
      expect(requests.map((draft) => draft.visibility),
          everyElement(PostVisibility.followers));
      expect(find.byType(ActionComposer), findsNothing);
    });

    testWidgets('comment and repost drafts record the correct quote and target',
        (tester) async {
      final box = DraftsBoxStore(_storage);
      addTearDown(box.dispose);
      final actions = PostActionsApi(
          getJson: (_) async => {}, postForm: (_, __) async => {});
      final owner = ValueNotifier<String?>('10');
      addTearDown(owner.dispose);
      const target = DraftTarget(
          postId: '123',
          commentId: '456',
          quote: ComposerQuote(author: 'Quoted author', text: 'Quoted words'));
      await tester.pumpWidget(_app(
        Scaffold(body: Builder(builder: (context) {
          return Column(children: [
            for (final repost in [false, true])
              TextButton(
                onPressed: () => openInteractionComposer(
                  context,
                  actions: actions,
                  title: repost ? Copy.repost : Copy.comment,
                  target: target,
                  quoteBelow: repost,
                  send: (_, __) async {},
                ),
                child: Text(repost ? 'Open repost' : 'Open comment'),
              )
          ]);
        })),
        wrap: (_, child) => DraftsBoxScope(
          store: box,
          owner: () => owner.value,
          sessionChanges: owner,
          child: child!,
        ),
      ));
      for (final (label, kind) in [
        ('comment', DraftKind.comment),
        ('repost', DraftKind.repost)
      ]) {
        await _tapText(tester, 'Open $label');
        expect(find.text('Quoted words'), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'Draft $label');
        await _tap(tester, find.byTooltip('Close'));
        await _tapText(tester, 'Save draft');
        final draft = box.cached('10').first;
        expect(draft.kind, kind);
        expect(draft.target?.postId, '123');
        expect(draft.target?.commentId, '456');
        expect(draft.target?.quote?.author, 'Quoted author');
      }
      expect(box.count('10'), 2);
      expect(box.count('11'), 0);
      await _tapText(tester, 'Open comment');
      await tester.enterText(find.byType(TextField), 'Stale session content');
      owner.value = '11';
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await _tap(tester, find.byTooltip('Close'));
      expect(box.count('10'), 2);
      expect(box.count('11'), 0);
    });

    testWidgets('draft cards remain readable at 1.8x and clear is confirmed',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final box = DraftsBoxStore(_storage,
          now: () => DateTime.now().subtract(const Duration(minutes: 3)));
      addTearDown(box.dispose);
      final first = await box.save('10',
          kind: DraftKind.post,
          content: const OriginalPostDraft(text: 'Older draft'));
      final last = await tester.runAsync(() async {
        final photo = File('${temp.path}/photo.png');
        await photo.writeAsBytes(base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAADklEQVR4nGP4DwYMEAoAU7oL9ZisIGcAAAAASUVORK5CYII='));
        return box.save('10',
            kind: DraftKind.comment,
            content: OriginalPostDraft(text: 'Comment draft', photos: [photo]),
            target: const DraftTarget(
                postId: '45',
                quote: ComposerQuote(author: 'Author', text: 'Quoted words')));
      });
      final resumes = <DraftEntry>[];
      var written = false;
      await tester.pumpWidget(_app(
          DraftsBoxPage(
            store: box,
            owner: '10',
            onResume: resumes.add,
            onWrite: () => written = true,
          ),
          scaler: const TextScaler.linear(1.8),
          brightness: Brightness.dark));
      await tester.pumpAndSettle();
      expect(find.text('Author · Quoted words'), findsOneWidget);
      expect(find.text('3 minutes ago'), findsNWidgets(2));
      expect(find.text('1 photo'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      await _tapText(tester, 'Comment draft');
      expect(resumes.single.id, last!.id);
      await _tap(tester, find.byTooltip('Delete draft').first);
      await _tap(tester, find.widgetWithText(FilledButton, 'Delete draft'));
      final clear = find.widgetWithText(TextButton, 'Clear');
      await _tick(
          tester, () => tester.widget<TextButton>(clear).onPressed != null,
          allowIo: true);
      expect(box.cached('10').single.id, first.id);
      await _tapText(tester, 'Clear');
      expect(
          find.text(
              'All drafts and their photos for this account will be deleted.'),
          findsOneWidget);
      await _tapText(tester, 'Cancel');
      expect(box.count('10'), 1);
      await _tapText(tester, 'Clear');
      await _tap(
          tester,
          find.descendant(
              of: find.byType(Dialog), matching: find.text('Clear')));
      expect(box.count('10'), 0);
      await _tapText(tester, 'Write a post');
      expect(written, isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  group('F07 accounts', () {
    test(
        'secure snapshot index serializes saves, refreshes identity and removes one UID',
        () async {
      final memory = _SavedStorage();
      final store = SavedAccountsStore(storage: memory);
      final first = _saved('10', withDesktop: true);
      final second = _saved('20');
      await Future.wait([store.upsert(first), store.upsert(second)]);
      final restored = SavedAccountsStore(storage: memory);
      final accounts = await restored.load();
      expect(accounts.map((account) => account.uid), ['20', '10']);
      final account = accounts.last;
      expect(account.screenName, 'Profile 10');
      expect(account.avatarUrl, 'https://example.invalid/10.png');
      expect(account.mobileCookies.single.path, '/');
      expect(account.desktopCookies.single.value, 'desktop-10');
      expect(account.loginFingerprint, first.loginFingerprint);
      expect(account.updatedAt, first.updatedAt);
      await restored
          .upsert(_saved('10', name: 'Edited nickname', withDesktop: true));
      await restored.upsert(_saved('20', name: 'Stale'),
          isCurrent: () => false);
      expect((await restored.load()).last.screenName, 'Edited nickname');
      expect((await restored.load()).first.screenName, 'Profile 20');
      await expectLater(restored.upsert(_saved('99', credentialUid: '10')),
          throwsFormatException);
      await restored.remove('10');
      expect((await restored.load()).single.uid, '20');
    });

    test(
        'paired handoff blocks old generations, validates UID and rolls back partial installs',
        () async {
      final mobileCookies = _CookieJar('mobile-10');
      final desktopCookies = _CookieJar('desktop-10');
      final mobile = WebSession(store: mobileCookies);
      final desktop =
          WebSession(site: WeiboSite.desktop, store: desktopCookies);
      final pair = LoginSessions([mobile, desktop]);
      addTearDown(mobile.dispose);
      addTearDown(desktop.dispose);
      await Future.wait([mobile.restore(), desktop.restore()]);
      final oldMobile = mobile.generation;
      final oldDesktop = desktop.generation;
      final second = _saved('20', withDesktop: true);
      final preparation = Completer<void>();
      final switching = pair.activate(
          [second.mobileCookies, second.desktopCookies],
          beforeClear: preparation.future);
      expect(mobile.generation, greaterThan(oldMobile));
      expect(desktop.generation, greaterThan(oldDesktop));
      expect(() => mobile.snapshot, throwsA(isA<FeedException>()));
      expect(() => desktop.snapshot, throwsA(isA<FeedException>()));
      preparation.complete();
      await switching;
      await Future.wait([mobile.restore(), desktop.restore()]);
      await mobile
          .acceptResponseCookies([Cookie('SUB', 'late-mobile-10')], oldMobile);
      await desktop.acceptResponseCookies(
          [Cookie('SUB', 'late-desktop-10')], oldDesktop);
      expect(mobile.snapshot.cookieHeader, 'SUB=mobile-20');
      expect(desktop.snapshot.cookieHeader, 'SUB=desktop-20');

      final identity = AccountSession(
          session: mobile,
          getJson: (_) async => {
                'ok': 1,
                'data': {'uid': '20', 'login': true}
              });
      addTearDown(identity.dispose);
      await identity.restore(expectedUid: '99');
      expect(identity.verifiedUid, isNull);
      expect(identity.isLoggedIn, isFalse);
      await identity.restore(expectedUid: '20');
      expect(identity.verifiedUid, '20');

      desktopCookies.failWrites = true;
      await expectLater(
          pair.activate([second.mobileCookies, second.desktopCookies]),
          throwsStateError);
      expect(mobileCookies.values, isEmpty);
      expect(desktopCookies.values, isEmpty);
      expect(mobile.hasCookies, isFalse);
      expect(desktop.hasCookies, isFalse);
    });

    test(
        'owner-scoped logout clears protected snapshots and media for only that UID',
        () async {
      ffi.sqfliteFfiInit();
      final previous = sqflite.databaseFactory;
      sqflite.databaseFactory = ffi.databaseFactoryFfi;
      addTearDown(() => sqflite.databaseFactory = previous);
      final reading = ReadingStore(directory: () async => temp);
      addTearDown(reading.close);
      final media = <String, File>{};
      for (final uid in ['10', '20']) {
        reading.owner.value = uid;
        await reading.saveSharedSnapshot(uid, 'message:inbox', {'marker': uid},
            category: 'messages', protect: true);
        final photo = File('${temp.path}/reading-v1/$uid/media/sample.img');
        await photo.parent.create(recursive: true);
        await photo.writeAsString(uid);
        media[uid] = photo;
      }
      reading.owner.value = null;
      await reading.clearAccount('10');
      reading.owner.value = '10';
      expect(await reading.loadSharedSnapshot('10', 'message:inbox'), isEmpty);
      expect(await media['10']!.exists(), isFalse);
      reading.owner.value = '20';
      expect(await reading.loadSharedSnapshot('20', 'message:inbox'),
          {'marker': '20'});
      expect(await media['20']!.readAsString(), '20');
    });

    testWidgets('switcher shows selection at 2x in Chinese and can choose Add',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 690));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      AccountSwitcherChoice? picked;
      await tester.pumpWidget(_app(
        Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                      onPressed: () async {
                        picked = await showAccountSwitcher(context,
                            accounts: [
                              _saved('10', avatar: false),
                              _saved('20', avatar: false)
                            ],
                            activeUid: '10');
                      },
                      child: const Text('Open'),
                    ))),
        locale: const Locale('zh'),
        scaler: const TextScaler.linear(2),
        brightness: Brightness.dark,
        amoled: true,
        accessibleNavigation: true,
      ));
      await _tapText(tester, 'Open');
      expect(find.text('切换账号'), findsOneWidget);
      expect(find.text('当前'), findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget);
      await _tapText(tester, 'Profile 20');
      expect(picked?.account?.uid, '20');
      await _tapText(tester, 'Open');
      await _tapText(tester, '添加账号');
      expect(picked, isNotNull);
      expect(picked?.account, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'app switches active cookies, feed, drafts and unread owner, then logs out only that account',
        (tester) async {
      final mobileCookies = _CookieJar('mobile-10');
      final desktopCookies = _CookieJar('desktop-10');
      final mobile = WebSession(store: mobileCookies);
      final desktop =
          WebSession(site: WeiboSite.desktop, store: desktopCookies);
      final reading = _ReadingOwners();
      final box = DraftsBoxStore(_storage);
      final saved = SavedAccountsStore(storage: _SavedStorage());
      final backend = _AccountBackend();
      final nav = GlobalKey<NavigatorState>();
      addTearDown(mobile.dispose);
      addTearDown(desktop.dispose);
      addTearDown(reading.dispose);
      addTearDown(box.dispose);
      await saved.upsert(_saved('20', avatar: false, withDesktop: true));
      await saved.upsert(_saved('30', avatar: false, credentialUid: '99'));
      for (final uid in ['10', '20']) {
        await box.save(uid,
            kind: DraftKind.post,
            content: OriginalPostDraft(text: 'Draft for $uid'));
      }

      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(_app(
          FeedProbePage(
              session: mobile,
              desktopSession: desktop,
              reading: reading,
              draftsBox: box,
              savedAccounts: saved),
          wrap: (_, child) => PostActions(
            api: PostActionsApi(
              getJson: (_) async => {},
              postForm: (_, __) async => {},
            ),
            child: child!,
          ),
          navigatorKey: nav,
        ));
        await _tick(tester, () => reading.owner.value == '10');
        await tester.pump(const Duration(seconds: 3));
        await _tick(tester, () => _shell(tester).unread.comments == 10);

        await _tap(tester, find.byTooltip('Me'));
        await _tap(tester, find.byTooltip('Settings'));
        expect(find.text('Switch account'), findsOneWidget);
        await _tapText(tester, 'Switch account');
        expect(find.text('Current'), findsOneWidget);
        await _tapText(tester, 'Profile 30');
        await _tick(
            tester,
            () =>
                _shell(tester, offstage: true).homeFeedOwner == '10' &&
                find
                    .text(
                        'Could not switch accounts. Try again or sign in again.')
                    .evaluate()
                    .isNotEmpty);
        expect(mobile.snapshot.cookieHeader, 'SUB=mobile-10');
        expect(desktop.snapshot.cookieHeader, 'SUB=desktop-10');
        expect(reading.owners, isNot(contains('99')));
        nav.currentState!.pop();
        await tester.pumpAndSettle();

        final generation = mobile.generation;
        await _tapText(tester, 'Switch account');
        await _tapText(tester, 'Profile 20');
        await _tick(tester, () => reading.owner.value == '20');
        expect(_shell(tester).homeFeedOwner, '20');
        expect(mobile.generation, greaterThan(generation));
        expect(mobile.snapshot.cookieHeader, 'SUB=mobile-20');
        expect(desktop.snapshot.cookieHeader, 'SUB=desktop-20');
        expect(_shell(tester).unread.comments, isNot(10));
        await tester.pump(const Duration(seconds: 3));
        await _tick(tester, () => _shell(tester).unread.comments == 20);
        expect(reading.timelineOwners, containsAll(['10', '20']));
        unawaited(_shell(tester).onNewPost!());
        await _tick(
            tester, () => find.byType(ActionComposer).evaluate().isNotEmpty,
            allowIo: true);
        final drafts = find.byTooltip('Drafts');
        final badge = find.descendant(of: drafts, matching: find.byType(Badge));
        expect(find.descendant(of: badge, matching: find.text('1')),
            findsOneWidget);
        await _tap(tester, drafts);
        expect(find.byType(DraftsBoxPage), findsOneWidget);
        expect(find.text('Draft for 20'), findsOneWidget);
        expect(find.text('Draft for 10'), findsNothing);
        await _tapText(tester, 'Draft for 20');
        expect(find.widgetWithText(TextField, 'Draft for 20'), findsOneWidget);
        await _tap(tester, find.byTooltip('Close'));

        var loggedOut = false;
        final logout =
            _shell(tester).onClearSession().then((_) => loggedOut = true);
        await _tick(tester, () => loggedOut, allowIo: true);
        await logout;
        await tester.pumpAndSettle();
        expect(reading.owner.value, isNull);
        expect(reading.cleared, ['20']);
        expect(mobile.hasCookies, isFalse);
        expect(desktop.hasCookies, isFalse);
        expect((await saved.load()).map((account) => account.uid).toSet(),
            {'10', '30'});
        expect(box.count('10'), 1);
        expect(box.count('20'), 1);
        await tester.pumpWidget(const SizedBox());
      }, createHttpClient: (_) => _Client(backend));
    });

    testWidgets(
        'additional login retains the saved account and rejects mismatched desktop cookies',
        (tester) async {
      final mobileCookies = _CookieJar('mobile-10');
      final desktopCookies = _CookieJar('desktop-10');
      final mobile = WebSession(store: mobileCookies);
      final desktop =
          WebSession(site: WeiboSite.desktop, store: desktopCookies);
      final saved = SavedAccountsStore(storage: _SavedStorage());
      final nav = GlobalKey<NavigatorState>();
      final previousWeb = web.InAppWebViewPlatform.instance;
      web.InAppWebViewPlatform.instance = _LoginWebPlatform();
      if (previousWeb != null) {
        addTearDown(() => web.InAppWebViewPlatform.instance = previousWeb);
      }
      addTearDown(mobile.dispose);
      addTearDown(desktop.dispose);
      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(_app(
          FeedProbePage(
              session: mobile, desktopSession: desktop, savedAccounts: saved),
          navigatorKey: nav,
        ));
        await _tick(tester, () => _shell(tester).authenticated);
        await _tap(tester, find.byTooltip('Me'));
        await _tapText(tester, 'Switch account');
        await tester.tap(find.text('Add account'));
        await _tick(
            tester, () => find.byType(SessionPage).evaluate().isNotEmpty);
        expect(mobileCookies.values, isEmpty);
        expect(desktopCookies.values, isEmpty);
        mobileCookies.setCredential('mobile-40');
        desktopCookies.setCredential('desktop-90');
        nav.currentState!.pop(true);
        await _tick(tester, () => _shell(tester).homeFeedOwner == '40');
        expect(mobile.snapshot.cookieHeader, 'SUB=mobile-40');
        expect(desktop.hasCookies, isFalse);
        final entries = await saved.load();
        expect(entries.first.uid, '40');
        expect(entries.first.desktopCookies, isEmpty);
        expect(entries.last.uid, '10');
        expect(entries.last.desktopCookies.single.value, 'desktop-10');
        await tester.pumpWidget(const SizedBox());
      }, createHttpClient: (_) => _Client(_AccountBackend()));
    });

    test(
        'startup applies Android ImageCache cap and 250ms post-frame delay while leaving iOS defaults',
        () {
      final cache = PaintingBinding.instance.imageCache;
      final prevBytes = cache.maximumSizeBytes;
      final prevCount = cache.maximumSize;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        cache.maximumSizeBytes = prevBytes;
        cache.maximumSize = prevCount;
      });

      expect(startupPostFrameDelay(TargetPlatform.android),
          const Duration(milliseconds: 250));
      expect(startupPostFrameDelay(TargetPlatform.iOS),
          const Duration(milliseconds: 420));

      cache.maximumSizeBytes = 123456;
      cache.maximumSize = 999;
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      configureStartupImageCache();
      expect(cache.maximumSizeBytes, 123456);
      expect(cache.maximumSize, 999);

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      configureStartupImageCache();
      expect(cache.maximumSizeBytes, 80 << 20);
      expect(cache.maximumSize, 400);
    });

    testWidgets(
        'desktop auth rejection invalidates cached desktop UID check for subsequent re-verification',
        (tester) async {
      final mobileCookies = _CookieJar('mobile-10');
      final desktopCookies = _CookieJar('desktop-10');
      final mobile = WebSession(store: mobileCookies);
      final desktop =
          WebSession(site: WeiboSite.desktop, store: desktopCookies);
      final saved = SavedAccountsStore(storage: _SavedStorage());
      final backend = _AccountBackend();
      addTearDown(mobile.dispose);
      addTearDown(desktop.dispose);

      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(_app(
          FeedProbePage(
              session: mobile, desktopSession: desktop, savedAccounts: saved),
        ));
        await _tick(tester, () => _shell(tester).authenticated);
        await _tick(
            tester,
            () => backend.requests
                .any((r) => r.$1.path == '/ajax/statuses/config'));
        final initialChecks = backend.requests
            .where((r) => r.$1.path == '/ajax/statuses/config')
            .length;
        // Cached _desktopAccountCheck reuses the verified result before rejection.
        Future<void> runMarkRead() async {
          var finished = false;
          unawaited(_shell(tester)
              .onMarkNotificationsRead!()
              .whenComplete(() => finished = true));
          await _tick(tester, () => finished, allowIo: true);
        }

        await runMarkRead();
        expect(
            backend.requests
                .where((r) => r.$1.path == '/ajax/statuses/config')
                .length,
            initialChecks);

        // Auth rejection (-100) via desktop transport invalidates both
        // WeiboTransport._identityCache and _desktopAccountCheck, so the next
        // verification with the same generation/fingerprint re-probes the server.
        backend.overrideResult = (uri, _) {
          if (uri.path == '/ajax/feed/unreadfriendstimeline') {
            return {'ok': -100};
          }
          return null;
        };
        _shell(tester).onFeedSelected(2);
        await tester.pump();
        await _tick(
            tester,
            () => backend.requests
                .any((r) => r.$1.path == '/ajax/feed/unreadfriendstimeline'));
        backend.overrideResult = null;
        await runMarkRead();
        expect(
            backend.requests
                .where((r) => r.$1.path == '/ajax/statuses/config')
                .length,
            greaterThan(initialChecks));
        await tester.pumpWidget(const SizedBox());
      }, createHttpClient: (_) => _Client(backend));
    });

    testWidgets(
        'desktop pairing keeps desktopCookies on transient errors and restores desktopSession after mismatch wipe',
        (tester) async {
      final mobileCookies = _CookieJar('mobile-10');
      final desktopCookies = _CookieJar('desktop-10');
      final mobile = WebSession(store: mobileCookies);
      final desktop =
          WebSession(site: WeiboSite.desktop, store: desktopCookies);
      final saved = SavedAccountsStore(storage: _SavedStorage());
      await saved.upsert(_saved('20', avatar: false, withDesktop: true));
      final backend = _AccountBackend()
        ..errorFor = (uri, cookies) {
          if (uri.path == '/ajax/statuses/config' &&
              (cookies?.contains('desktop-20') ?? false)) {
            return const SocketException('transient desktop failure');
          }
          return null;
        };
      final nav = GlobalKey<NavigatorState>();
      final previousWeb = web.InAppWebViewPlatform.instance;
      web.InAppWebViewPlatform.instance = _LoginWebPlatform();
      if (previousWeb != null) {
        addTearDown(() => web.InAppWebViewPlatform.instance = previousWeb);
      }
      addTearDown(mobile.dispose);
      addTearDown(desktop.dispose);

      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(_app(
          FeedProbePage(
              session: mobile, desktopSession: desktop, savedAccounts: saved),
          navigatorKey: nav,
        ));
        await _tick(tester, () => _shell(tester).authenticated);

        // Switching to saved account 20 while desktop verification fails
        // transiently keeps desktopCookies instead of wiping them.
        await _tap(tester, find.byTooltip('Me'));
        await _tap(tester, find.byTooltip('Settings'));
        await _tapText(tester, 'Switch account');
        await _tapText(tester, 'Profile 20');
        await _tick(
            tester, () => _shell(tester, offstage: true).homeFeedOwner == '20');
        expect(desktop.hasCookies, isTrue);
        expect(desktop.snapshot.cookieHeader, 'SUB=desktop-20');
        expect(
            (await saved.load())
                .firstWhere((a) => a.uid == '20')
                .desktopCookies
                .single
                .value,
            'desktop-20');

        // Confirmed mismatch in _openSession wipes desktopCookies AND restores
        // _desktopSession so it is no longer stuck in _needsRestore.
        await _tap(tester, find.widgetWithText(AppRow, 'Switch account'));
        await tester.tap(find.text('Add account'));
        await _tick(
            tester, () => find.byType(SessionPage).evaluate().isNotEmpty);
        mobileCookies.setCredential('mobile-40');
        desktopCookies.setCredential('desktop-90');
        nav.currentState!.pop(true);
        await _tick(
            tester, () => _shell(tester, offstage: true).homeFeedOwner == '40');
        expect(desktop.hasCookies, isFalse);
        expect(desktop.restoreFailed, isFalse);
        expect(desktop.status, '尚未保存会话，请先登录。');
        await tester.pumpWidget(const SizedBox());
      }, createHttpClient: (_) => _Client(backend));
    });

    testWidgets(
        'offline rollback in _recoverAccountHandoff preserves restored cookies and clears expired ones',
        (tester) async {
      final mobileCookies = _CookieJar('mobile-10');
      final desktopCookies = _CookieJar('desktop-10');
      final mobile = WebSession(store: mobileCookies);
      final desktop =
          WebSession(site: WeiboSite.desktop, store: desktopCookies);
      final saved = SavedAccountsStore(storage: _SavedStorage());
      await saved.upsert(_saved('20', avatar: false, withDesktop: true));
      var mobileConfigOffline = false;
      var mobileConfigExpired = false;
      final backend = _AccountBackend()
        ..errorFor = (uri, _) {
          if (uri.path == '/api/config' && mobileConfigOffline) {
            return const SocketException('offline');
          }
          return null;
        }
        ..overrideResult = (uri, _) {
          if (uri.path == '/api/config' && mobileConfigExpired) {
            return {
              'ok': 1,
              'data': {'login': false}
            };
          }
          return null;
        };
      final nav = GlobalKey<NavigatorState>();
      final previousWeb = web.InAppWebViewPlatform.instance;
      web.InAppWebViewPlatform.instance = _LoginWebPlatform();
      if (previousWeb != null) {
        addTearDown(() => web.InAppWebViewPlatform.instance = previousWeb);
      }
      addTearDown(mobile.dispose);
      addTearDown(desktop.dispose);

      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(_app(
          FeedProbePage(
              session: mobile, desktopSession: desktop, savedAccounts: saved),
          navigatorKey: nav,
        ));
        await _tick(tester, () => _shell(tester).authenticated);

        // 1) Cancelling _openSession while offline preserves outgoing cookies.
        await _tap(tester, find.byTooltip('Me'));
        await _tap(tester, find.byTooltip('Settings'));
        await _tapText(tester, 'Switch account');
        await tester.tap(find.text('Add account'));
        await _tick(
            tester, () => find.byType(SessionPage).evaluate().isNotEmpty);
        mobileConfigOffline = true;
        nav.currentState!.pop(false);
        await _tick(
            tester,
            () =>
                mobile.hasCookies &&
                desktop.hasCookies &&
                find.byType(SessionPage).evaluate().isEmpty &&
                _shell(tester, offstage: true).homeFeedOwner == '10',
            allowIo: true);
        expect(mobile.snapshot.cookieHeader, 'SUB=mobile-10');
        expect(desktop.snapshot.cookieHeader, 'SUB=desktop-10');

        // 2) Failed _switchAccount while offline also preserves outgoing cookies.
        await _tap(tester, find.widgetWithText(AppRow, 'Switch account'));
        await _tapText(tester, 'Profile 20');
        await _tick(
            tester,
            () => find
                .text('Could not switch accounts. Try again or sign in again.')
                .evaluate()
                .isNotEmpty,
            allowIo: true);
        expect(mobile.hasCookies, isTrue);
        expect(desktop.hasCookies, isTrue);
        expect(mobile.snapshot.cookieHeader, 'SUB=mobile-10');
        expect(desktop.snapshot.cookieHeader, 'SUB=desktop-10');
        nav.currentState!.pop();
        await tester.pumpAndSettle();

        // 3) Contrast: server-confirmed expired session during rollback clears cookies.
        mobileConfigOffline = false;
        await _tap(tester, find.widgetWithText(AppRow, 'Switch account'));
        await tester.tap(find.text('Add account'));
        await _tick(
            tester, () => find.byType(SessionPage).evaluate().isNotEmpty);
        mobileConfigExpired = true;
        nav.currentState!.pop(false);
        await _tick(
            tester,
            () =>
                !mobile.hasCookies &&
                !desktop.hasCookies &&
                find.byType(SessionPage).evaluate().isEmpty,
            allowIo: true);
        await tester.pumpWidget(const SizedBox());
      }, createHttpClient: (_) => _Client(backend));
    });

    testWidgets(
        'SUB rotation in acceptResponseCookies rebinds NotificationStore without breaking generation or background checks',
        (tester) async {
      await tester.runAsync(() async {
        final mobileCookies = _CookieJar('mobile-10');
        final desktopCookies = _CookieJar('desktop-10');
        final backup = _MemoryCookieBackup();
        final mobile = WebSession(store: mobileCookies, backup: backup);
        final desktop =
            WebSession(site: WeiboSite.desktop, store: desktopCookies);
        final notifStore =
            NotificationStore(path: '${temp.path}/notif-s1f06.db');
        await notifStore.read();
        final runtime = NotificationRuntime(
            store: notifStore,
            delivery: _NoopNotificationDelivery(),
            scheduler: _NoopNotificationScheduler());
        final backend = _AccountBackend();

        try {
          await HttpOverrides.runZoned(() async {
            await tester.pumpWidget(_app(
              FeedProbePage(
                session: mobile,
                desktopSession: desktop,
                notifications: runtime,
              ),
            ));
            for (var i = 0; i < 120; i++) {
              await Future<void>.delayed(const Duration(milliseconds: 10));
              await tester.pump();
              final shell = _shell(tester);
              if (shell.authenticated && mobile.loginFingerprint != null) {
                final fp = (await notifStore.read()).identity?.fingerprint;
                if (fp == mobile.loginFingerprint) break;
              }
            }
            expect(_shell(tester).authenticated, isTrue);
            final initialFp = mobile.loginFingerprint!;
            final initialGeneration = mobile.generation;
            expect((await notifStore.read()).identity?.fingerprint, initialFp);

            await mobile.acceptResponseCookies(
              [Cookie('SUB', 'mobile-10-rotated')],
              initialGeneration,
            );

            final rotatedFp = WebSession.fingerprint(
                [web.Cookie(name: 'SUB', value: 'mobile-10-rotated')]);
            String? boundFp;
            for (var i = 0; i < 120 && boundFp != rotatedFp; i++) {
              await Future<void>.delayed(const Duration(milliseconds: 10));
              await tester.pump();
              boundFp = (await notifStore.read()).identity?.fingerprint;
            }
            expect(mobile.generation, initialGeneration);
            expect(boundFp, rotatedFp);
            expect(_shell(tester).homeFeedOwner, '10');

            final reader = NotificationUnreadReader(
              backup: backup,
              request: (_, __) async => {
                'ok': 1,
                'data': {'uid': '10', 'cmt': 4}
              },
            );
            final identity = (await notifStore.read()).identity;
            final counts = await reader.read(identity!);
            expect(counts.comments, 4);
          }, createHttpClient: (_) => _Client(backend));
        } finally {
          await tester.pumpWidget(const SizedBox());
          await tester.pump();
          await runtime.dispose();
          mobile.dispose();
          desktop.dispose();
        }
      });
    });
  });

  group('F09 fullscreen video', () {
    late _GesturePlayer native;
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      final previous = VideoPlayerPlatform.instance;
      native = _GesturePlayer();
      VideoPlayerPlatform.instance = native;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              MediaSystemControl.channel, (_) async => null);
      addTearDown(() async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MediaSystemControl.channel, null);
        VideoPlayerPlatform.instance = previous;
        for (final stream in native.streams.values) {
          await stream.close();
        }
      });
    });

    Future<void> open(WidgetTester tester, {bool reducedMotion = false}) async {
      await tester.pumpWidget(_app(
        Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                      onPressed: () => Navigator.of(context).push(
                          MediaViewerRoute<void>(
                              builder: (_) =>
                                  const VideoViewer(video: _video))),
                      child: const Text('Open'),
                    ))),
        scaler: const TextScaler.linear(2),
        disableAnimations: reducedMotion,
      ));
      await _tapText(tester, 'Open');
      expect(find.byType(VideoPlayer), findsOneWidget);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
    }

    testWidgets(
        'speed sheet offers all selections and boost restores the base on release',
        (tester) async {
      final haptics = _recordHaptics();
      await open(tester);
      await _tapText(tester, '1.0x');
      final sheet = find.byType(BottomSheet);
      final choices = find.descendant(of: sheet, matching: find.byType(Text));
      expect(
          tester.widgetList<Text>(choices).map((text) => text.data),
          containsAll(
              ['Playback speed', '0.75x', '1.0x', '1.25x', '1.5x', '2.0x']));
      await _tapText(tester, '1.25x');
      expect(native.speeds.last, 1.25);
      expect(haptics, contains('HapticFeedbackType.selectionClick'));

      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final press = await tester.startGesture(tester.getCenter(surface));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Playing at 2.0x'), findsOneWidget);
      expect(find.byIcon(Icons.fast_forward_rounded), findsOneWidget);
      expect(native.speeds.last, 2);
      expect(haptics.last, 'HapticFeedbackType.mediumImpact');
      await press.up();
      await tester.pump();
      expect(find.text('Playing at 2.0x'), findsNothing);
      expect(find.byIcon(Icons.fast_forward_rounded), findsNothing);
      expect(native.speeds.last, 1.25);
      expect(find.text('1.25x'), findsOneWidget);

      final cancelled = await tester.startGesture(tester.getCenter(surface));
      await tester.pump(const Duration(milliseconds: 600));
      await cancelled.cancel();
      await tester.pump();
      expect(native.speeds.last, 1.25);
      expect(find.text('Playing at 2.0x'), findsNothing);
      expect(find.byIcon(Icons.fast_forward_rounded), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'double taps seek ten seconds, clamp at both ends, and center pauses',
        (tester) async {
      final haptics = _recordHaptics();
      await open(tester);
      final controller =
          tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller;
      final rect =
          tester.getRect(find.byKey(const ValueKey('video-gesture-surface')));
      final right = Offset(rect.left + rect.width * .82, rect.center.dy);
      final left = Offset(rect.left + rect.width * .18, rect.center.dy);

      await _doubleTap(tester, right);
      expect(native.seeks.last, const Duration(seconds: 10));
      expect(find.text('+10s'), findsOneWidget);
      expect(haptics.last, 'HapticFeedbackType.lightImpact');
      await tester.pump(const Duration(milliseconds: 850));
      expect(find.text('+10s'), findsNothing);
      await controller.seekTo(const Duration(seconds: 86));
      await _doubleTap(tester, right);
      expect(native.seeks.last, const Duration(seconds: 90));
      await controller.seekTo(const Duration(seconds: 4));
      await _doubleTap(tester, left);
      expect(native.seeks.last, Duration.zero);
      expect(find.text('-10s'), findsOneWidget);
      await _doubleTap(tester, rect.center);
      expect(controller.value.isPlaying, isFalse);
      await tester.pump(const Duration(milliseconds: 60));
    });

    testWidgets(
        'edge drags control system brightness and system volume without dismissing',
        (tester) async {
      final haptics = _recordHaptics();
      final mediaCalls = <MethodCall>[];
      const mediaChannel = MethodChannel('weibo/media_control');
      _messenger.setMockMethodCallHandler(mediaChannel, (call) async {
        mediaCalls.add(call);
        if (call.method == 'getScreenBrightness') return 0.8;
        if (call.method == 'getSystemVolume') return 0.6;
        if (call.method == 'setScreenBrightness' ||
            call.method == 'setSystemVolume') {
          return true;
        }
        return null;
      });
      addTearDown(
          () => _messenger.setMockMethodCallHandler(mediaChannel, null));

      await open(tester, reducedMotion: true);
      final rect =
          tester.getRect(find.byKey(const ValueKey('video-gesture-surface')));
      final scaffold =
          tester.widget<MediaViewerScaffold>(find.byType(MediaViewerScaffold));
      final left = Offset(rect.left + rect.width * .18, rect.top + 100);
      final right = Offset(rect.right - rect.width * .18, rect.top + 100);

      final dim = await tester.startGesture(left);
      await dim.moveBy(Offset(0, rect.height * .8));
      await tester.pump();
      expect(find.byIcon(Icons.brightness_6_outlined), findsOneWidget);
      expect(scaffold.controller.dragOffset, 0);
      final brightnessCalls = mediaCalls
          .where((c) => c.method == 'setScreenBrightness')
          .map((c) => c.arguments as double)
          .toList();
      expect(brightnessCalls, isNotEmpty);
      expect(brightnessCalls.last, closeTo(0.01, 0.05));
      await dim.up();
      await tester.pump(const Duration(milliseconds: 650));
      expect(find.byIcon(Icons.brightness_6_outlined), findsNothing);

      final quiet = await tester.startGesture(right);
      await quiet.moveBy(Offset(0, rect.height * .88));
      await tester.pump();
      expect(find.byIcon(Icons.volume_off_outlined), findsOneWidget);
      final volumeCallsAfterDown = mediaCalls
          .where((c) => c.method == 'setSystemVolume')
          .map((c) => c.arguments as double)
          .toList();
      expect(volumeCallsAfterDown, isNotEmpty);
      expect(volumeCallsAfterDown.last, 0);
      await quiet.up();
      final loud =
          await tester.startGesture(Offset(right.dx, rect.bottom - 100));
      await loud.moveBy(Offset(0, -rect.height * .88));
      await loud.up();
      await tester.pump();
      final volumeCallsAfterUp = mediaCalls
          .where((c) => c.method == 'setSystemVolume')
          .map((c) => c.arguments as double)
          .toList();
      expect(volumeCallsAfterUp.last, 1);
      expect(scaffold.controller.closing, isFalse);
      expect(haptics, isEmpty);
      await tester.pump(const Duration(milliseconds: 650));
    });
  });

  group('F11 selection and translation', () {
    testWidgets(
        'post, quote, comment and inline reply translate only the selected word',
        (tester) async {
      final requested = <String>[];
      _messenger.setMockMethodCallHandler(_translation, (call) async {
        expect(call.method, 'translate');
        requested.add(call.arguments as String);
        return true;
      });
      await tester
          .pumpWidget(_app(PostDetailPage(initial: _post, api: _detailApi())));
      await tester.pumpAndSettle();
      await _translateWord(tester, 'Primary body text', 'body');
      await _translateWord(tester, 'Quoted source text', 'source');
      await _translateWord(tester, 'Parent comment text', 'comment');
      final viewReplies = find.text('View 1 reply');
      await _reveal(tester, viewReplies);
      await _tap(tester, viewReplies);
      await _translateWord(tester, 'Inline reply text', 'reply');
      expect(requested, ['body', 'source', 'comment', 'reply']);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets(
        'post and comment action sheets send the complete text without posting access',
        (tester) async {
      final translated = <String>[];
      _messenger.setMockMethodCallHandler(_translation, (call) async {
        translated.add(call.arguments as String);
        return true;
      });
      await tester
          .pumpWidget(_app(PostDetailPage(initial: _post, api: _detailApi())));
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('More options'));
      await _tapText(tester, 'Translate');
      final parentComment = find.text('Parent comment text');
      await _reveal(tester, parentComment);
      await _tap(tester, parentComment);
      await _tapText(tester, 'Translate');
      expect(translated, ['Primary body text', 'Parent comment text']);
    });

    testWidgets(
        'thread selection opens a localized fallback with a working clipboard',
        (tester) async {
      final translations = <String>[];
      _messenger.setMockMethodCallHandler(_translation, (call) async {
        translations.add(call.arguments as String);
        throw PlatformException(code: 'unavailable');
      });
      final opened = <Uri>[];
      const launcher = MethodChannel('plugins.flutter.io/url_launcher');
      _messenger.setMockMethodCallHandler(launcher, (call) async {
        expect(call.method, 'launch');
        opened.add(Uri.parse((call.arguments as Map)['url'] as String));
        return true;
      });
      addTearDown(() => _messenger.setMockMethodCallHandler(launcher, null));
      String? copied;
      _messenger.setMockMethodCallHandler(SystemChannels.platform,
          (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(() =>
          _messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_app(
        PostDetailPage(
          initial: const WeiboPost(id: '123', author: 'Author', text: 'Body'),
          api: _detailApi(),
          focusParentCommentId: '456',
          focusCommentId: '789',
        ),
        locale: const Locale('zh'),
        brightness: Brightness.dark,
        amoled: true,
        scaler: const TextScaler.linear(2),
        disableAnimations: true,
      ));
      await tester.pumpAndSettle();
      await _translateWord(tester, 'Inline reply text', 'reply',
          translate: '翻译', copy: '复制', selectAll: '全选');
      expect(translations, ['reply']);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(
          find.byWidgetPredicate(
              (widget) => widget is SelectableText && widget.data == 'reply'),
          findsOneWidget);
      expect(find.text('所选文字会发送给 Google 翻译。'), findsOneWidget);
      expect(opened, isEmpty);
      await _tapText(tester, '用 Google 翻译');
      expect(opened.single.host, 'translate.google.com');
      expect(opened.single.queryParameters['text'], 'reply');
      expect(opened.single.queryParameters['tl'], 'zh-CN');
      await _tapText(tester, '复制文字');
      expect(copied, 'reply');
      expect(find.byType(BottomSheet), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}

Future<void> _tick(WidgetTester tester, bool Function() ready,
    {bool allowIo = false}) async {
  for (var i = 0; i < 100; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (ready()) return;
    if (allowIo) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
  }
  expect(ready(), isTrue);
}

ClientShell _shell(WidgetTester tester, {bool offstage = false}) => tester
    .widget<ClientShell>(find.byType(ClientShell, skipOffstage: !offstage));

Future<void> _doubleTap(WidgetTester tester, Offset position) async {
  await tester.tapAt(position);
  await tester.pump(const Duration(milliseconds: 70));
  await tester.tapAt(position);
  await tester.pump();
}

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) await tester.scrollUntilVisible(finder, 115);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> _translateWord(WidgetTester tester, String text, String word,
    {String translate = 'Translate',
    String copy = 'Copy',
    String selectAll = 'Select all'}) async {
  final body = find.text(text, findRichText: true);
  await _reveal(tester, body);
  final paragraph = tester.renderObject<RenderParagraph>(body);
  final start = text.indexOf(word);
  final box = paragraph
      .getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: start + word.length))
      .first;
  await tester.longPressAt(paragraph.localToGlobal(box.toRect().center));
  await tester.pumpAndSettle();
  expect(find.text(copy), findsWidgets);
  expect(find.text(selectAll), findsWidgets);
  await _tapText(tester, translate);
}

PostDetailApi _detailApi() => PostDetailApi(getJson: (uri) async {
      final comment = {
        'idstr': '456',
        'text': 'Parent comment text',
        'reply_count': 1,
        'user': {'idstr': '15', 'screen_name': 'Reader'}
      };
      final child = {
        'idstr': '789',
        'text': 'Inline reply text',
        'user': {'idstr': '20', 'screen_name': 'Reply author'}
      };
      return switch (uri.path) {
        '/statuses/show' => {
            'ok': 1,
            'data': {
              'idstr': '123',
              'text': 'Primary body text',
              'comments_count': 1,
              'user': {'idstr': '10', 'screen_name': 'Author'},
              'retweeted_status': {
                'idstr': '45',
                'text': 'Quoted source text',
                'user': {'idstr': '11', 'screen_name': 'Quoted author'},
              },
            }
          },
        '/comments/hotFlowChild' => {
            'ok': 1,
            'data': [child]
          },
        _ => {
            'ok': 1,
            'data': {
              'data': [comment],
              'max': 0
            }
          },
      };
    });

class _GesturePlayer extends TestVideoPlatform {
  final speeds = <double>[];
  final volumes = <double>[];
  final seeks = <Duration>[];
  Duration _position = Duration.zero;

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    seeks.add(position);
    _position = position;
  }

  @override
  Future<Duration> getPosition(int playerId) async => _position;

  @override
  Future<void> setVolume(int playerId, double volume) async =>
      volumes.add(volume);

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async =>
      speeds.add(speed);
}

SavedAccount _saved(String uid,
    {bool withDesktop = false,
    bool avatar = true,
    String? name,
    String? credentialUid}) {
  final mobile = [
    web.Cookie(name: 'SUB', value: 'mobile-${credentialUid ?? uid}', path: '/')
  ];
  return SavedAccount(
    uid: uid,
    screenName: name ?? 'Profile $uid',
    avatarUrl: avatar ? 'https://example.invalid/$uid.png' : null,
    mobileCookies: mobile,
    desktopCookies: [
      if (withDesktop) web.Cookie(name: 'SUB', value: 'desktop-$uid')
    ],
    loginFingerprint: WebSession.fingerprint(mobile)!,
    updatedAt: DateTime.utc(2026, 12, 3, 0, int.parse(uid)),
  );
}

class _SavedStorage implements SavedAccountsStorage {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async => this.value = value;
}

class _CookieJar extends SessionCookieStore {
  _CookieJar(String initial) {
    setCredential(initial);
  }

  final values = <String, web.Cookie>{};
  bool failWrites = false;

  void setCredential(String credential) {
    values['SUB'] = web.Cookie(name: 'SUB', value: credential);
  }

  @override
  Future<List<web.Cookie>> read(web.InAppWebViewController? controller) async =>
      values.values.toList();

  @override
  Future<String> userAgent() async => 'Stage I synthetic user agent';

  @override
  Future<void> write(Cookie cookie) async {
    if (failWrites) throw StateError('Cookie write rejected');
    values[cookie.name] = web.Cookie(
        name: cookie.name,
        value: cookie.value,
        domain: cookie.domain,
        path: cookie.path);
  }

  @override
  Future<bool> clear() async {
    values.clear();
    return true;
  }
}

class _ReadingOwners extends ReadingStore {
  _ReadingOwners() {
    owner.addListener(() => owners.add(owner.value));
  }
  final owners = <String?>[];
  final timelineOwners = <String>[];
  final cleared = <String>[];

  @override
  Future<Map<String, dynamic>> loadLatest(String uid) async {
    timelineOwners.add(uid);
    return {};
  }

  @override
  Future<void> saveLatest(String uid, Map<String, dynamic> snapshot) async {}

  @override
  Future<void> clearAccount(String uid) async => cleared.add(uid);
}

class _AccountBackend {
  final requests = <(Uri, String?)>[];
  Object? Function(Uri uri, String? cookies)? errorFor;
  Map<String, dynamic>? Function(Uri uri, String? cookies)? overrideResult;
  List<Cookie> Function(Uri uri, String? cookies)? responseCookiesFor;

  Map<String, dynamic> result(Uri uri, String? cookies) {
    requests.add((uri, cookies));
    final err = errorFor?.call(uri, cookies);
    if (err != null) throw err;
    final custom = overrideResult?.call(uri, cookies);
    if (custom != null) return custom;
    final uid = RegExp(r'SUB=(?:mobile|desktop)-(\d+)')
        .firstMatch(cookies ?? '')
        ?.group(1);
    return switch (uri.path) {
      '/api/config' => {
          'ok': 1,
          'data': {'login': uid != null, 'uid': uid}
        },
      '/ajax/statuses/config' => {'ok': 1, 'data': uid},
      '/api/remind/unread' => {
          'ok': 1,
          'data': {'uid': uid, 'cmt': int.tryParse(uid ?? '')}
        },
      '/api/container/getIndex' => {
          'ok': 1,
          'data': {
            'userInfo': {'id': uid, 'screen_name': 'Profile $uid'}
          }
        },
      _ => {'ok': 1, 'data': []},
    };
  }

  List<Cookie> cookiesFor(Uri uri, String? cookies) =>
      responseCookiesFor?.call(uri, cookies) ?? const [];
}

class _Client implements HttpClient {
  _Client(this.backend);
  final _AccountBackend backend;

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _Request(backend, url);

  @override
  Future<HttpClientRequest> postUrl(Uri url) async => _Request(backend, url);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request implements HttpClientRequest {
  _Request(this.backend, this.uri);
  final _AccountBackend backend;
  final Uri uri;

  @override
  bool followRedirects = false;

  @override
  final _Headers headers = _Headers();

  @override
  int contentLength = -1;

  @override
  void add(List<int> data) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) => stream.drain<void>();

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}

  @override
  Future<HttpClientResponse> close() async => _Response(
      backend.result(uri, headers.cookie),
      backend.cookiesFor(uri, headers.cookie));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Headers implements HttpHeaders {
  String? cookie;

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    if (name == HttpHeaders.cookieHeader) cookie = value as String;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.body, [this.cookies = const []]);
  final Map<String, dynamic> body;

  @override
  int get statusCode => 200;

  @override
  final List<Cookie> cookies;

  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(utf8.encode(jsonEncode(body))).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LoginWebPlatform extends web.InAppWebViewPlatform {
  @override
  web.PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    web.PlatformInAppWebViewWidgetCreationParams params,
  ) =>
      _LoginWebView(params);
}

class _LoginWebView extends web.PlatformInAppWebViewWidget {
  _LoginWebView(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox();

  @override
  T controllerFromPlatform<T>(web.PlatformInAppWebViewController controller) =>
      params.controllerFromPlatform!(controller) as T;

  @override
  void dispose() {}
}

class _MemoryCookieBackup implements CookieBackup {
  List<web.Cookie> cookies = [];
  @override
  Future<List<web.Cookie>> read() async => cookies;
  @override
  Future<void> write(List<web.Cookie> cookies) async =>
      this.cookies = List.of(cookies);
  @override
  Future<void> clear() async => cookies = [];
}

class _NoopNotificationDelivery implements NotificationDelivery {
  @override
  Future<bool> granted() async => true;
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<void> cancel(int id) async {}
  @override
  Future<bool> sendTestNotification() async => false;
  @override
  Future<void> show(NotificationNotice notice) async {}
}

class _NoopNotificationScheduler implements NotificationScheduler {
  @override
  Future<void> initialize() async {}
  @override
  Future<void> reconcile(NotificationPreferences prefs) async {}
}
