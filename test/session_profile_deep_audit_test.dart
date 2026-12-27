import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show HeadlessInAppWebView, InAppWebViewController;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/identity/identity_display_settings.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/profile/follow_groups.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/notifications/notification_runtime.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/profile/profile_reading.dart';
import 'package:flutterweibo/profile/profile_section_controller.dart';
import 'package:flutterweibo/profile/profile_sections.dart';
import 'package:flutterweibo/profile/subscription_feed.dart';
import 'package:flutterweibo/profile/subscription_store.dart';
import 'package:flutterweibo/profile/subscriptions_api.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/session/content_web_page.dart';
import 'package:flutterweibo/session/guest_cookie_bootstrap.dart';
import 'package:flutterweibo/session/login_sessions.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/profile/profile_cache.dart';
import 'package:flutterweibo/profile/weibo_official_settings.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/session/login_completion.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

import 'notification_runtime_test.dart' show TestDelivery, TestScheduler;
import 'web_session_test.dart' show MemoryCookieStore;

void main() {
  test('API read cancels if the session changes during restore', () async {
    final session = _ChangingSession();
    addTearDown(session.dispose);
    final client = _RecordingClient();
    final transport = io.HttpOverrides.runZoned(
      () => WeiboTransport(session),
      createHttpClient: (_) => client,
    );
    addTearDown(transport.close);
    final read = transport.getJson(Uri.https('m.weibo.cn', '/api/config'));
    final failed = expectLater(
        read,
        throwsA(isA<FeedException>().having((e) => e.displayMessage, 'message',
            Copy.yourLoginHasChangedTryAgain2)));
    await session.clear();
    session.resumeRestore.complete();
    await failed;
    expect(client.opens, 0);
  });

  test('handoff fences both generations before waiting for guest cleanup',
      () async {
    final mobileJar = MemoryCookieStore(), desktopJar = MemoryCookieStore();
    final mobile = WebSession(store: mobileJar);
    final desktop = WebSession(store: desktopJar, site: WeiboSite.desktop);
    addTearDown(mobile.dispose);
    addTearDown(desktop.dispose);
    final preparation = Completer<void>();
    final oldMobile = mobile.generation, oldDesktop = desktop.generation;
    var opened = false;
    final replacing = LoginSessions([mobile, desktop]).replace(() async {
      opened = true;
      expect(mobileJar.cookies, isEmpty);
      expect(desktopJar.cookies, isEmpty);
    }, beforeClear: preparation.future);
    expect(mobile.generation, greaterThan(oldMobile));
    expect(desktop.generation, greaterThan(oldDesktop));
    await Future<void>.delayed(Duration.zero);
    expect(mobileJar.cookies, isNotEmpty);
    expect(desktopJar.cookies, isNotEmpty);
    expect(opened, isFalse);
    preparation.complete();
    await replacing;
    expect(opened, isTrue);
  });

  test('late guest view creation is disposed without navigating', () async {
    final session = WebSession(store: MemoryCookieStore()..cookies.clear());
    addTearDown(session.dispose);
    final web = _DelayedGuestView();
    final guest = GuestCookieBootstrap(session, create: () => web);
    final failed = expectLater(guest.prepare(), throwsA(isA<FeedException>()));
    await guest.stop();
    await failed;
    expect(web.disposed.isCompleted, isFalse);
    web.start.complete();
    await web.disposed.future;
    expect(web.controllerReads, 0);
  });

  testWidgets(
      'a stalled guest view disposal blocks login handoff and can retry',
      (tester) async {
    final session = WebSession(store: MemoryCookieStore()..cookies.clear());
    addTearDown(session.dispose);
    final web = _RunningGuestView();
    final guest = GuestCookieBootstrap(session, create: () => web);
    Object? visitError, stopError;
    unawaited(guest.prepare().then<void>((_) {}, onError: (Object error) {
      visitError = error;
    }));
    await tester.pump();
    expect(web.disposals, 1);
    unawaited(guest.stop().then<void>((_) {}, onError: (Object error) {
      stopError = error;
    }));
    await tester.pump(const Duration(seconds: 6));
    expect(visitError, isA<FeedException>());
    expect(stopError, isA<FeedException>());
    await guest.stop();
    expect(web.disposals, 2);
    web.stalled.complete();
    await tester.pump();
  });

  test('API requests never follow redirects or adopt their cookies', () async {
    final jar = MemoryCookieStore();
    final session = WebSession(store: jar);
    addTearDown(session.dispose);
    final requests = <_Request>[];
    var status = 301;
    final client = _RecordingClient((_) {
      final request = _Request(() async => _Response(
          status: status,
          headers: {io.HttpHeaders.locationHeader: 'https://outside.invalid/'},
          cookies: [io.Cookie('SUB', 'redirect-fixture')]));
      requests.add(request);
      return request;
    });
    final transport = _transport(session, client);
    for (final code in [301, 302, 303, 307, 308]) {
      status = code;
      await expectLater(
          transport.getJson(Uri.https('m.weibo.cn', '/api/config')),
          throwsA(isA<FeedException>()
              .having((error) => error.needsSession, 'needsSession', true)));
      await expectLater(
          transport.postForm(
              Uri.https('m.weibo.cn', '/api/likes/update'), {'id': '1'}),
          throwsA(isA<FeedException>()
              .having((error) => error.needsSession, 'needsSession', true)));
    }
    expect(client.opens, 10);
    expect(jar.writes, isEmpty);
    expect(requests.every((request) => !request.followRedirects), isTrue);
  });

  test('article transitions forward only the headers allowed for each host',
      () async {
    const article = '/ttarticle/p/show?id=1000000001';
    final session =
        WebSession(store: MemoryCookieStore(), site: WeiboSite.desktop);
    addTearDown(session.dispose);
    final requests = <_Request>[];
    final client = _RecordingClient((uri) {
      final request = _Request(() async => uri.host == 'weibo.com'
          ? _Response(status: 308, headers: {
              io.HttpHeaders.locationHeader:
                  'https://card.weibo.com/article/m/show/id/1000000001',
            })
          : _Response(status: 302, headers: {
              io.HttpHeaders.locationHeader: 'https://outside.invalid/',
            }));
      requests.add(request);
      return request;
    });
    expect(
        await _transport(session, client)
            .getArticleHtml(Uri.parse('https://weibo.com$article')),
        isNull);
    expect(client.locations.map((uri) => uri.host),
        ['weibo.com', 'card.weibo.com']);
    expect(
        requests.first.headers.value(io.HttpHeaders.cookieHeader), isNotNull);
    for (final name in [
      io.HttpHeaders.cookieHeader,
      'X-XSRF-TOKEN',
      'Referer'
    ]) {
      expect(requests.last.headers.value(name), isNull);
    }
  });

  test('desktop article requests work with an empty cookie store', () async {
    final session = WebSession(
        store: MemoryCookieStore()..cookies.clear(), site: WeiboSite.desktop);
    addTearDown(session.dispose);
    const body = '<div class="WB_editor_iframe_new">Public article</div>';
    final request = _Request(() async => _articleResponse(body, 'text/html'));
    final client = _RecordingClient((_) => request);
    final result = await _transport(session, client).getArticleHtml(
        Uri.parse('https://card.weibo.com/article/m/show/id/1000000001'));
    expect(result, body);
    expect(client.locations.single.toString(),
        'https://weibo.com/ttarticle/p/show?id=1000000001');
    expect(request.headers.value(io.HttpHeaders.cookieHeader), isNull);
    expect(request.headers.value(io.HttpHeaders.userAgentHeader),
        WeiboSite.desktopUserAgent);
  });

  test('empty desktop editor and unreadable signed-in detail retry anonymously',
      () async {
    const id = '2309405375039041568889';
    final url = Uri.https('weibo.com', '/ttarticle/p/show', {'id': id});
    final ajax = Uri.https('weibo.com', '/ttarticle/x/m/aj/detail', {'id': id});
    final session =
        WebSession(store: MemoryCookieStore(), site: WeiboSite.desktop);
    addTearDown(session.dispose);
    const shell = '<style>.WB_editor_iframe_new{}</style>'
        '<div class="authorinfo"><span class="time">12-11 20:37</span></div>'
        '<div class="WB_editor_iframe_new"></div>';
    const empty = '{"code":100000,"data":{"is_pay":0,'
        '"content":"<p>&nbsp;&#8203;<br></p>"}}';
    const detail = '{"code":100000,"data":{"content":"<p>Full text</p>"}}';
    final responses = [
      _articleResponse(shell, 'text/html'),
      _articleResponse(empty, 'application/json'),
      _articleResponse(detail, 'application/json'),
    ];
    final requests = <_Request>[];
    final client = _RecordingClient((_) {
      final response = responses[requests.length];
      final request = _Request(() async => response);
      requests.add(request);
      return request;
    });
    expect(await _transport(session, client).getArticleHtml(url), detail);
    expect(client.locations, [url, ajax, ajax]);
    expect(requests[0].headers.value(io.HttpHeaders.cookieHeader), isNotNull);
    expect(requests[1].headers.value(io.HttpHeaders.cookieHeader), isNotNull);
    expect(requests[2].headers.value(io.HttpHeaders.cookieHeader), isNull);
  });

  for (final useCard in [false, true]) {
    test('article detail retries anonymously (card fallback: $useCard)', () async {
      final session =
          WebSession(store: MemoryCookieStore(), site: WeiboSite.desktop);
      addTearDown(session.dispose);
      const detail = '{"code":"100000","data":{"content":"<p>Full body</p>"}}';
      final requests = <_Request>[];
      final client = _RecordingClient((_) {
        final index = requests.length;
        final request = _Request(() async {
          if (index == 0) {
            return useCard
                ? _Response(status: 302, headers: {
                    io.HttpHeaders.locationHeader: 'https://passport.weibo.com/login',
                  })
                : _articleResponse('<html>App shell</html>', 'text/html');
          }
          final empty = index == 1 || (useCard && index == 2);
          return _articleResponse(
              empty ? '{"code":"100000","data":{"content":""}}' : detail,
              'application/json');
        });
        requests.add(request);
        return request;
      });
      final url = Uri.parse('https://weibo.com/ttarticle/p/show?id=1000000001');
      expect(await _transport(session, client).getArticleHtml(url), detail);
      const ajax = 'https://weibo.com/ttarticle/x/m/aj/detail?id=1000000001';
      expect(client.locations.map((uri) => uri.toString()), [
        url.toString(), ajax, ajax,
        if (useCard) 'https://card.weibo.com/article/m/aj/detail?id=1000000001',
      ]);
      for (var i = 1; i < requests.length; i++) {
        final headers = requests[i].headers;
        expect(headers.value(io.HttpHeaders.cookieHeader),
            i == 1 ? isNotNull : isNull);
        expect(headers.value(io.HttpHeaders.acceptHeader),
            i == 3 ? 'application/json' : 'application/json, text/plain, */*');
        expect(headers.value('X-XSRF-TOKEN'), isNull);
        expect(headers.value('X-Requested-With'), 'XMLHttpRequest');
        expect(headers.value(io.HttpHeaders.refererHeader), i == 3
            ? 'https://card.weibo.com/article/m/show/id/1000000001'
            : 'https://weibo.com/ttarticle/x/m/show');
        expect(requests[i].followRedirects, isFalse);
      }
    });
  }

  test('a locked detail response without content ends the fallback sequence',
      () async {
    final session =
        WebSession(store: MemoryCookieStore(), site: WeiboSite.desktop);
    addTearDown(session.dispose);
    const detail = '{"code":100000,"data":{"is_svip":1,"is_svip_pay":0}}';
    final client = _RecordingClient((uri) => _Request(() async =>
        uri.path.endsWith('/detail')
            ? _articleResponse(detail, 'application/json')
            : _Response(status: 404)));
    final url = Uri.parse('https://weibo.com/ttarticle/p/show?id=1000000001');
    expect(await _transport(session, client).getArticleHtml(url), detail);
    expect(client.opens, 2);
  });

  test('article detail rate limit stops requests and preserves paywall HTML',
      () async {
    final session =
        WebSession(store: MemoryCookieStore(), site: WeiboSite.desktop);
    addTearDown(session.dispose);
    const shell = '<div class="paywall">Subscribers only</div>'
        '<div class="WB_editor_iframe_new">Preview</div>';
    final client = _RecordingClient((uri) => _Request(() async =>
        uri.path.endsWith('/detail')
            ? _Response(status: 429)
            : _articleResponse(shell, 'text/html')));
    final transport = _transport(session, client);
    expect(await transport.getArticleHtml(
        Uri.parse('https://weibo.com/ttarticle/p/show?id=1000000001')), shell);
    expect(client.opens, 2);
    expect(transport.isRateLimited, isTrue);
  });

  test('vplus_payread HTML falls back to authenticated detail JSON and http redirects normalize to https',
      () async {
    final session =
        WebSession(store: MemoryCookieStore(), site: WeiboSite.desktop);
    addTearDown(session.dispose);
    const vplusHtml = '<div class="WB_editor_iframe_new">Preview</div>'
        '<div id="vplus_payread" action-data=\'{"pay_status":0}\'></div>';
    const unlockedDetail =
        '{"code":"100000","data":{"is_vclub":1,"pay_status":0,"pay_info":{"member":true},"content":"<p>Unlocked body</p>"}}';
    final client = _RecordingClient((uri) => _Request(() async {
          if (uri.path.endsWith('/detail')) {
            return _articleResponse(unlockedDetail, 'application/json');
          }
          if (uri.path.contains('geoshow')) {
            return _Response(status: 302, headers: {
              io.HttpHeaders.locationHeader:
                  'http://weibo.com/ttarticle/p/show?id=1000000001',
            });
          }
          return _articleResponse(vplusHtml, 'text/html');
        }));
    final result = await _transport(session, client).getArticleHtml(
      Uri.parse('http://weibo.com/ttarticle/x/m/geoshow/id/1000000001'),
    );
    expect(result, unlockedDetail);
    expect(client.locations[0].toString(),
        'https://weibo.com/ttarticle/x/m/geoshow/id/1000000001');
    expect(client.locations[1].toString(),
        'https://weibo.com/ttarticle/p/show?id=1000000001');
  });

  test('content navigation accepts only approved HTTPS origins', () {
    for (final host in [
      'photo.weibo.com',
      'lottery.media.weibo.com',
      'event.weibo.com',
      'shop.sc.weibo.com',
      'shop.e.weibo.com',
      'media.weibo.cn',
      'zhibo.weibo.com'
    ]) {
      expect(isWeiboContentUri(Uri.https(host, '/')), isTrue);
      for (final url in [
        'http://$host/',
        'https://$host:8443/',
        'https://u@$host/',
        'https://$host.invalid/'
      ]) {
        expect(isWeiboContentUri(Uri.parse(url)), isFalse, reason: url);
      }
    }
    expect(isWeiboContentUri(Uri.https('weibo.com', '/p/1')), isTrue);
    expect(isWeiboContentUri(Uri.https('card.weibo.com', '/article/m/show')),
        isTrue);
    for (final url in [
      'http://weibo.com/p/1',
      'https://weibo.com:8443/p/1',
      'https://outside.invalid/',
      'https://user@weibo.com/',
    ]) {
      expect(isWeiboContentUri(Uri.parse(url)), isFalse, reason: url);
    }
  });

  testWidgets('a replaced content session listener closes the old route',
      (tester) async {
    final original = _ObservedNotifier(), replacement = _ObservedNotifier();
    final useReplacement = ValueNotifier(false);
    addTearDown(original.dispose);
    addTearDown(replacement.dispose);
    addTearDown(useReplacement.dispose);
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
      return Scaffold(
          body: TextButton(
        onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => ValueListenableBuilder<bool>(
            valueListenable: useReplacement,
            builder: (_, replaced, __) => ContentWebPage(
              target: Uri.https('outside.invalid'),
              openedGeneration: 0,
              sessionGeneration: () => replacement.value,
              sessionChanges: replaced ? replacement : original,
            ),
          ),
        )),
        child: const Text('Open content'),
      ));
    })));
    await tester.tap(find.text('Open content'));
    await tester.pumpAndSettle();
    expect(find.byType(ContentWebPage), findsOneWidget);
    useReplacement.value = true;
    await tester.pump();
    expect(original.observed, isFalse);
    replacement.value++;
    await tester.pumpAndSettle();
    expect(find.text('Open content'), findsOneWidget);
    expect(replacement.observed, isFalse);
  });

  testWidgets('API body timeout cancels the response subscription',
      (tester) async {
    final session = WebSession(store: MemoryCookieStore());
    addTearDown(session.dispose);
    var cancelled = false;
    final stream = StreamController<List<int>>(onCancel: () {
      cancelled = true;
    });
    final request = _Request(() async => _Response(body: stream.stream));
    final transport = _transport(session, _RecordingClient((_) => request));
    Object? error;
    unawaited(transport
        .getJson(Uri.https('m.weibo.cn', '/api/config'))
        .then<void>((_) {}, onError: (Object e) => error = e));
    await tester.pump();
    expect(stream.hasListener, isTrue);
    await tester.pump(const Duration(seconds: 21));
    expect(
        error,
        isA<FeedException>().having((e) => e.displayMessage, 'message',
            Copy.requestTimedOutCheckYourConnectionAnd));
    expect(cancelled, isTrue);
    unawaited(stream.close());
    await tester.pump();
  });

  testWidgets('HTTP timeout aborts both late openings and stalled closes',
      (tester) async {
    final session = WebSession(store: MemoryCookieStore());
    addTearDown(session.dispose);
    final opened = Completer<io.HttpClientRequest>();
    final closed = Completer<io.HttpClientResponse>();
    final request = _Request(() => closed.future);
    final transport =
        _transport(session, _RecordingClient((_) => opened.future));
    final uri = Uri.https('m.weibo.cn', '/api/config');
    Object? openError;
    unawaited(transport
        .getJson(uri)
        .then<void>((_) {}, onError: (Object e) => openError = e));
    await tester.pump();
    await tester.pump(const Duration(seconds: 21));
    expect(openError, isA<FeedException>());
    final late = _Request(() async => _Response());
    opened.complete(late);
    await tester.pump();
    expect(late.aborted, isTrue);

    final closing = _transport(session, _RecordingClient((_) => request));
    Object? closeError;
    unawaited(closing
        .getJson(uri)
        .then<void>((_) {}, onError: (Object e) => closeError = e));
    await tester.pump();
    expect(request.closed, isTrue);
    await tester.pump(const Duration(seconds: 21));
    expect(closeError, isA<FeedException>());
    expect(request.aborted, isTrue);
  });

  test('API read completing after a generation change publishes no response',
      () async {
    final session = WebSession(store: MemoryCookieStore());
    addTearDown(session.dispose);
    final closing = Completer<void>();
    final response = Completer<io.HttpClientResponse>();
    final request = _Request(() {
      closing.complete();
      return response.future;
    });
    final client = _RecordingClient((_) => request);
    final failed = expectLater(
        _transport(session, client)
            .getJson(Uri.https('m.weibo.cn', '/api/config')),
        throwsA(isA<FeedException>().having((e) => e.displayMessage, 'message',
            Copy.yourLoginHasChangedTryAgain2)));
    await closing.future;
    await session.clear();
    response.complete(_Response(body: Stream.value([123, 125])));
    await failed;
  });

  test('cookies from native API writes are blocked during a web flow',
      () async {
    final store = MemoryCookieStore();
    final session = WebSession(store: store);
    addTearDown(session.dispose);
    await session.beginWebFlow();
    await session.acceptResponseCookies(
        [io.Cookie('SUB', 'fixture')], session.generation);
    expect(store.writes, isEmpty);
    session.endWebFlow();
  });

  test('failed native deletion cannot restore the old credential', () async {
    final store = _FailingClear();
    final session = WebSession(store: store);
    addTearDown(session.dispose);
    expect(await session.restore(), isTrue);
    await expectLater(session.clear(), throwsA(isA<FeedException>()));
    expect(await session.restore(), isFalse);
    expect(session.canOpenContent, isFalse);
    expect(() => session.snapshot, throwsA(isA<FeedException>()));
    store.fail = false;
    await session.clear();
    expect(await session.restore(), isFalse);
    expect(session.canOpenContent, isTrue);
  });

  test('web handoff publishes the final generation immediately', () async {
    final session = WebSession(store: MemoryCookieStore());
    addTearDown(session.dispose);
    var generation = session.generation;
    session.addListener(() => generation = session.generation);
    await session.beginWebFlow();
    session.endWebFlow();
    expect(generation, session.generation);
  });

  test('login verification completing on a covered route cannot save',
      () async {
    final verification = Completer<bool>();
    var active = true;
    var saves = 0;
    final login = LoginCompletion(
      verify: () => verification.future,
      save: () async {
        saves++;
        return true;
      },
      onCompleted: () {},
      canComplete: () => active,
    );
    addTearDown(login.dispose);
    final check = login.check();
    active = false;
    verification.complete(true);
    await check;
    expect(saves, 0);
    expect(login.status, LoginCompletionStatus.waiting);
  });

  test('an old profile cache cannot write after leaving and returning to a UID',
      () async {
    final dir = await io.Directory.systemTemp.createTemp('profile-generation-');
    final store = ReadingStore(directory: () async => dir)..owner.value = '1';
    addTearDown(() async {
      store.dispose();
      await dir.delete(recursive: true);
    });
    final old = ProfileCache(store, '1', '2');
    store.owner.value = '3';
    store.owner.value = '1';
    await old.saveProfile(const UserProfile(
        uid: '2', name: 'Stale profile', description: '', containerId: null));
    expect(await ProfileCache(store, '1', '2').loadProfile(), isNull);
  });

  testWidgets('an old profile is hidden even after returning to the same UID',
      (tester) async {
    final store = ReadingStore()..owner.value = '1';
    addTearDown(store.dispose);
    final response = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: ReadingScope(
        store: store,
        child: ProfilePage(
            uid: '2',
            initialName: 'Old route title',
            getJson: (_) => response.future),
      ),
    ));
    await tester.pump();
    expect(find.text('Old route title'), findsWidgets);
    store.owner.value = '3';
    store.owner.value = '1';
    response.complete({
      'ok': 1,
      'data': {
        'userInfo': {'idstr': '2', 'screen_name': 'Old route title'}
      },
    });
    await tester.pump();
    expect(find.text('Old route title'), findsNothing);
  });

  test('profile sections stop on a non-adjacent cursor repeat', () async {
    const a = FeedCursor({'cursor': 'a', 'page': '1'});
    const b = FeedCursor({'cursor': 'b', 'page': '2'});
    var calls = 0;
    final section = ProfileSectionController(load: (_) async {
      return ProfileSectionPage(
        posts: [WeiboPost(id: '${++calls}', author: 'Fixture', text: 'Post')],
        next: calls == 2 ? b : a,
      );
    });
    addTearDown(section.dispose);
    await section.refresh();
    await section.more();
    expect(section.hasMore, isTrue);
    await section.more();
    expect(section.data.posts, hasLength(3));
    expect(section.hasMore, isFalse);
  });

  test('failed reading option edits restore the last saved choices', () async {
    final store = _FailingReadingStore()..owner.value = '1';
    addTearDown(store.dispose);
    final reading = ProfileReading(store, '1', '2');
    addTearDown(reading.dispose);
    await reading.load();
    final hide =
        expectLater(reading.setOptions(display: false), throwsStateError);
    final stop =
        expectLater(reading.setOptions(record: false), throwsStateError);
    await Future.wait([hide, stop]);
    expect(reading.show, isTrue);
    expect(reading.recording, isTrue);
  });

  test('a duplicate subscription refresh starts no extra HTTP work', () async {
    final response = Completer<FeedPage>();
    var calls = 0;
    final feed = SubscriptionFeedController(
      loadUser: (_, __) {
        calls++;
        return response.future;
      },
      loadSpecial: (_) async => const FeedPage(posts: []),
    );
    addTearDown(feed.dispose);
    feed.configure(['1'], includeSpecial: false);
    final first = feed.refresh();
    final second = feed.refresh();
    expect(calls, 1);
    response.complete(const FeedPage(posts: []));
    await Future.wait([first, second]);
  });

  test('queued subscription identity ignores a retired session', () async {
    final writing = Completer<void>(), unblock = Completer<void>();
    var writes = 0;
    final store = SubscriptionStore(
      uid: '1',
      read: (_) async => null,
      write: (_, __) async {
        if (++writes == 2) {
          writing.complete();
          await unblock.future;
        }
      },
    );
    addTearDown(store.dispose);
    await store.setSubscribed((
      id: '2',
      name: 'Fixture',
      avatar: null,
      special: null,
      identity: const UserIdentity(),
    ), true);
    final choice = store.setIncludeSpecial(false);
    await writing.future;
    var isCurrent = true;
    final old = store.updateIdentities(
      {
        '2':
            const UserIdentity(verification: Verification.personal, known: true)
      },
      isCurrent: () => isCurrent,
    );
    isCurrent = false;
    unblock.complete();
    await Future.wait([choice, old]);
    expect(writes, 2);
    expect(store.users.single.identity.verification, isNull);
  });

  test('following snapshots are discarded if desktop verification changes',
      () async {
    var checks = 0;
    final api = SubscriptionsApi(
      uid: '1',
      post: (_, __) => throw StateError('Unexpected write'),
      getJson: (uri) async => uri.path == '/ajax/statuses/config'
          ? {'ok': 1, 'data': ++checks == 1 ? '1' : '2'}
          : {
              'ok': 1,
              'data': {
                'follows': {'users': []}
              }
            },
    );
    await expectLater(
        api.following(1, null),
        throwsA(isA<FeedException>()
            .having((e) => e.needsSession, 'needsSession', true)));
  });

  test('official settings clear invalidates an active refresh', () async {
    final loading = Completer<void>();
    final response = Completer<void>();
    final cache = <String, String>{};
    final settings = WeiboOfficialSettings(
      owner: () => ('11', 1, 1),
      hasDesktopCredential: () => true,
      getJson: (uri) async {
        if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '11'};
        if (uri.path == '/ajax/setting/getPrivacy') {
          if (!loading.isCompleted) loading.complete();
          await response.future;
          return {
            'ok': 1,
            'data': {
              'privacy': {'status_visible': 0}
            },
            'config': [],
          };
        }
        if (uri.path == '/ajax/setting/getBasicInfo') {
          return {
            'ok': 1,
            'data': {'screen_name': 'Fixture profile'}
          };
        }
        return {'ok': 1, 'nickname': 1};
      },
      readCache: (uid) async => cache[uid],
      writeCache: (uid, value) async => cache[uid] = value,
      deleteCache: (uid) async => cache.remove(uid),
    );
    addTearDown(settings.dispose);
    final refresh = settings.refresh();
    await loading.future;
    await settings.clearCache('11');
    response.complete();
    await refresh;
    expect(cache, isEmpty);
    expect(settings.summary, isNull);

    await settings.refresh();
    expect(settings.summary?.values['nickname'], 'Fixture profile');
    expect(cache, contains('11'));
  });

  test('official settings deletion failures reach logout', () async {
    final settings = WeiboOfficialSettings(
      owner: () => null,
      hasDesktopCredential: () => false,
      getJson: (_) async => {},
      deleteCache: (_) async => throw StateError('storage'),
    );
    addTearDown(settings.dispose);
    await expectLater(settings.clearCache('11'), throwsStateError);
  });

  test('official filter reads use only the desktop credential allowlist', () {
    for (final path in [
      '/ajax/setting/getFilteredWords',
      '/ajax/setting/getFilteredStatus',
      '/ajax/setting/getFilteredAssistant',
    ]) {
      final uri = Uri.https('weibo.com', path);
      expect(isWeiboApiUri(uri, site: WeiboSite.desktop), isTrue);
      expect(isWeiboApiUri(uri), isFalse);
    }
  });

  test('group members are discarded when desktop identity fails postflight',
      () async {
    var identityReads = 0;
    final groups = FollowGroups(
      owner: () => ('11', 1, 1),
      hasDesktopCredential: () => true,
      getJson: (uri) async => switch (uri.path) {
        '/ajax/statuses/config' => {
            'ok': 1,
            'data': ++identityReads == 1 ? '11' : '22',
          },
        '/ajax/profile/getGroupMembers' => {
            'ok': 1,
            'data': {'users': []},
          },
        _ => throw StateError('Unexpected endpoint'),
      },
    );
    addTearDown(groups.dispose);
    const group = FollowGroup(
        HomeBoard(
            'desktop-group:123', 'Fixture', HomeSource.desktopGroup, '123'),
        isDefault: false);
    await expectLater(groups.members(('11', 1, 1), group, 1, listId: '123'),
        throwsA(isA<FollowGroupsSessionUnavailable>()));
  });

  test('consuming a notification cannot publish after runtime disposal',
      () async {
    final store = _NotificationStore();
    final runtime = NotificationRuntime(
        store: store, delivery: TestDelivery(), scheduler: TestScheduler());
    runtime
        .queueTap(const NotificationTap('fixture', NotificationKind.comments));
    final taking = runtime.takeTap(verifiedUid: '1', verifiedFingerprint: 'fp');
    await store.taking.future;
    await runtime.dispose();
    store.tapResult.complete(true);
    expect(await taking, isNull);
  });

  testWidgets('disposing during notification reconcile leaves no heartbeat',
      (tester) async {
    final store = _NotificationStore();
    final scheduler = TestScheduler();
    final runtime = NotificationRuntime(
        store: store, delivery: TestDelivery(), scheduler: scheduler);
    final reconciling = runtime.reconcile();
    await tester.pump();
    expect(store.marks, 1);
    await runtime.dispose();
    store.foregroundSaved.complete();
    await reconciling;
    await tester.pump(const Duration(seconds: 31));
    expect(store.marks, 1);
    expect(scheduler.states, isEmpty);
  });

  test('an edit from a preference listener persists in notification order',
      () async {
    final writes = <String>[];
    final settings = IdentityDisplaySettings(write: (value) async {
      writes.add(value);
    });
    addTearDown(settings.dispose);
    Future<void>? followup;
    settings.addListener(() {
      if (!settings.showMembership) followup = settings.setShowMembership(true);
    });
    await settings.setShowMembership(false);
    await followup;
    expect(settings.showMembership, isTrue);
    expect(writes, ['false', 'true']);
  });

  test('a failed edit during startup restores the stored membership choice',
      () async {
    final saved = Completer<String?>();
    final settings = IdentityDisplaySettings(
      read: () => saved.future,
      write: (_) async => throw StateError('storage'),
    );
    addTearDown(settings.dispose);
    final restoring = settings.restore();
    final failed =
        expectLater(settings.setShowMembership(true), throwsStateError);
    saved.complete('false');
    await restoring;
    await failed;
    expect(settings.showMembership, isFalse);
  });
}

class _ObservedNotifier extends ValueNotifier<int> {
  _ObservedNotifier() : super(0);

  bool get observed => hasListeners;
}

class _ChangingSession extends WebSession {
  _ChangingSession() : super(store: MemoryCookieStore());
  final resumeRestore = Completer<void>();

  @override
  Future<bool> restore({InAppWebViewController? controller}) async {
    await resumeRestore.future;
    return true;
  }

  @override
  SessionSnapshot get snapshot => SessionSnapshot(
      cookieHeader: 'SUB=fixture', userAgent: 'test', generation: generation);
}

WeiboTransport _transport(WebSession session, _RecordingClient client) {
  final transport = io.HttpOverrides.runZoned(() => WeiboTransport(session),
      createHttpClient: (_) => client);
  addTearDown(transport.close);
  return transport;
}

class _RecordingClient extends Fake implements io.HttpClient {
  _RecordingClient([this.openRequest]);
  final FutureOr<io.HttpClientRequest> Function(Uri)? openRequest;
  final locations = <Uri>[];
  int get opens => locations.length;

  @override
  set connectionTimeout(Duration? value) {}

  @override
  Future<io.HttpClientRequest> getUrl(Uri url) async {
    locations.add(url);
    return await (openRequest?.call(url) ??
        (throw StateError('Unexpected request')));
  }

  @override
  Future<io.HttpClientRequest> postUrl(Uri url) => getUrl(url);

  @override
  void close({bool force = false}) {}
}

class _Headers extends Fake implements io.HttpHeaders {
  _Headers([this.values = const {}]);
  Map<String, String> values;

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name.toLowerCase()] = value.toString();
  }

  @override
  String? value(String name) => values[name.toLowerCase()];

  @override
  io.ContentType? get contentType {
    final type = value(io.HttpHeaders.contentTypeHeader);
    return type == null ? null : io.ContentType.parse(type);
  }
}

_Response _articleResponse(String body, String mime) => _Response(
    headers: {io.HttpHeaders.contentTypeHeader: mime},
    body: Stream.value(utf8.encode(body)));

class _Request extends Fake implements io.HttpClientRequest {
  _Request(this.response);
  final Future<io.HttpClientResponse> Function() response;
  @override
  final headers = _Headers({});

  bool aborted = false, closed = false;
  @override
  bool followRedirects = true;

  @override
  void abort([Object? exception, StackTrace? stackTrace]) => aborted = true;

  @override
  Future<io.HttpClientResponse> close() {
    closed = true;
    return response();
  }

  @override
  void write(Object? object) {}
}

class _Response extends Stream<List<int>> implements io.HttpClientResponse {
  _Response({
    int status = 200,
    Map<String, String> headers = const {},
    this.cookies = const [],
    this.body = const Stream.empty(),
  })  : statusCode = status,
        headers = _Headers(headers);

  @override
  final int statusCode;
  @override
  final io.HttpHeaders headers;
  @override
  final List<io.Cookie> cookies;
  final Stream<List<int>> body;

  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      body.listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DelayedGuestView extends Fake implements HeadlessInAppWebView {
  final start = Completer<void>(), disposed = Completer<void>();
  var controllerReads = 0;

  @override
  Future<void> run() => start.future;

  @override
  InAppWebViewController? get webViewController {
    controllerReads++;
    return null;
  }

  @override
  Future<void> dispose() async => disposed.complete();
}

class _RunningGuestView extends Fake implements HeadlessInAppWebView {
  final stalled = Completer<void>();
  var disposals = 0;

  @override
  Future<void> run() async {}

  @override
  InAppWebViewController? get webViewController => null;

  @override
  Future<void> dispose() async {
    if (++disposals == 1) await stalled.future;
  }
}

class _NotificationStore extends NotificationStore {
  final taking = Completer<void>(), foregroundSaved = Completer<void>();
  final tapResult = Completer<bool>();
  var marks = 0;

  @override
  Future<List<int>> pendingCancellations() async => [];

  @override
  Future<NotificationPreferences> read() async => const NotificationPreferences(
      epoch: 'fixture',
      idBase: 10,
      enabled: true,
      identity: NotificationIdentity(
          uid: '1', fingerprint: 'fp', userAgent: 'fixture'));

  @override
  Future<void> foreground(bool active) {
    marks++;
    return foregroundSaved.future;
  }

  @override
  Future<bool> takeTap(NotificationTap tap) {
    taking.complete();
    return tapResult.future;
  }

  @override
  Future<void> close() async {}
}

class _FailingReadingStore extends ReadingStore {
  @override
  Future<Map<String, dynamic>> loadSharedSnapshot(
          String uid, String key) async =>
      {};

  @override
  Future<void> saveSharedSnapshot(
          String uid, String key, Map<String, dynamic> value,
          {String category = 'reading',
          bool protect = false,
          bool authoritative = false,
          int? expectedGeneration}) async =>
      throw StateError('storage');
}

class _FailingClear extends MemoryCookieStore {
  bool fail = true;

  @override
  Future<bool> clear() async => fail ? false : super.clear();
}
