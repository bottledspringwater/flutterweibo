import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/app/feed_probe_state.dart' show draftStorage;
import 'package:flutterweibo/session/account_session.dart';
import 'package:flutterweibo/session/cookie_backup.dart';
import 'package:flutterweibo/session/saved_accounts_store.dart';
import 'package:flutterweibo/session/session_credential_vault.dart';
import 'package:flutterweibo/session/sso_session_renewer.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';

const _uid = '1234567890';
const _identityKey = 'identity.message_cache_owner';
const _legacyIdentityKey = 'message_cache_owner';
final _future =
    DateTime.now().add(const Duration(days: 30)).millisecondsSinceEpoch;

Cookie _cookie(String name, String value, String domain) =>
    Cookie(name: name, value: value, domain: domain, path: '/');

/// Native WebView jar double: starts empty like a cold WKHTTPCookieStore.
class _ColdNativeStore extends SessionCookieStore {
  _ColdNativeStore([List<Cookie>? initial]) : cookies = [...?initial];
  List<Cookie> cookies;
  final restored = <String>[];

  @override
  Future<List<Cookie>> read(InAppWebViewController? controller) async =>
      List.of(cookies);
  @override
  Future<String> userAgent() async => 'test-user-agent';
  @override
  Future<void> write(io.Cookie cookie) async {
    cookies.removeWhere((c) => c.name == cookie.name);
    cookies.add(_cookie(cookie.name, cookie.value, cookie.domain ?? ''));
  }

  @override
  Future<void> restoreCookie(Cookie cookie) async {
    restored.add(cookie.name);
    cookies = [...cookies.where((c) => c.name != cookie.name), cookie];
  }

  @override
  Future<bool> clear() async {
    cookies = [];
    return true;
  }
}

/// Native store whose second read loses SUB, like a flaky cold WebKit jar.
class _FlakyNativeStore extends _ColdNativeStore {
  _FlakyNativeStore(super.initial);
  int reads = 0;
  @override
  Future<List<Cookie>> read(InAppWebViewController? controller) async =>
      ++reads == 1
          ? List.of(cookies)
          : cookies.where((c) => c.name != 'SUB').toList();
}

class _MemoryBackup implements CookieBackup {
  _MemoryBackup(this.saved);
  List<Cookie> saved;
  @override
  Future<List<Cookie>> read() async => List.of(saved);
  @override
  Future<void> write(List<Cookie> cookies) async => saved = List.of(cookies);
  @override
  Future<void> clear() async => saved = [];
}

class _FakeCookiePort implements CookiePort {
  _FakeCookiePort([this.jar = const {}]);
  final Map<String, List<Cookie>> jar;
  final set = <String>[];
  @override
  Future<List<Cookie>> getAll(String origin) async => jar[origin] ?? const [];
  @override
  Future<void> setCookie(String origin, Cookie cookie) async =>
      set.add(cookie.name);
}

void main() {
  late io.Directory dir;
  final vault = SessionCredentialVault.instance;
  const keychain = FlutterSecureStorage();

  final mobileCookies = [
    Cookie(
        name: 'SUB',
        value: 'auth-sub-value-mobile',
        domain: '.weibo.cn',
        path: '/',
        expiresDate: _future),
    _cookie('SUBP', 'auth-subp-value-mobile', '.weibo.cn'),
    _cookie('SSOLoginState', '1700000000', '.weibo.cn'),
  ];
  final desktopCookies = [
    _cookie('SUB', 'auth-sub-value-desktop', '.weibo.com'),
    _cookie('SUBP', 'auth-subp-value-desktop', '.weibo.com'),
  ];
  final ssoCookies = [
    _cookie('SUB', 'auth-sub-value-sso', '.sina.com.cn'),
    _cookie('ALF', 'auth-alf-value-sso', '.sina.com.cn'),
  ];

  void wipeKeychain() => FlutterSecureStorage.setMockInitialValues({});

  setUp(() async {
    dir = await io.Directory.systemTemp.createTemp('vault_test_');
    wipeKeychain();
    vault.configureForTest(directory: () async => dir, keyStorage: keychain);
    await vault.preload();
  });

  tearDown(() async {
    vault.resetForTest();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> populateAllStores() async {
    await SecureCookieBackup(WeiboSite.mobile).write(mobileCookies);
    await SecureCookieBackup(WeiboSite.desktop).write(desktopCookies);
    await SavedAccountsStore().upsert(SavedAccount(
      uid: _uid,
      screenName: 'tester',
      avatarUrl: null,
      mobileCookies: mobileCookies,
      desktopCookies: desktopCookies,
      ssoCookies: ssoCookies,
      loginFingerprint: WebSession.fingerprint(mobileCookies)!,
      updatedAt: DateTime.utc(2026),
    ));
    await SsoCookieVault(
            port: _FakeCookiePort({'https://login.sina.com.cn/': ssoCookies}))
        .captureFromNative();
    await vault.write(
        _identityKey, '$_uid:${WebSession.fingerprint(mobileCookies)}',
        legacy: draftStorage, legacyKey: _legacyIdentityKey);
  }

  test('re-signed install recovers every credential store from the vault',
      () async {
    await populateAllStores();
    // Keychain mirror still holds legacy copies before the update.
    expect(await keychain.read(key: 'weibo.cookies.v1.m.weibo.cn'), isNotNull);
    expect(await keychain.read(key: 'weibo.accounts.v1'), isNotNull);

    // Sideload re-sign: new Team ID hides every Keychain item; new process.
    wipeKeychain();
    vault.simulateRelaunchForTest();
    await vault.preload();

    final mobile = await SecureCookieBackup(WeiboSite.mobile).read();
    expect(mobile.map((c) => '${c.name}=${c.value}'),
        mobileCookies.map((c) => '${c.name}=${c.value}'));
    final desktop = await SecureCookieBackup(WeiboSite.desktop).read();
    expect(desktop.map((c) => c.value), desktopCookies.map((c) => c.value));
    final accounts = await SavedAccountsStore().load();
    expect(accounts.single.uid, _uid);
    expect(accounts.single.ssoCookies.map((c) => c.value),
        ssoCookies.map((c) => c.value));
    final sso = await SsoCookieVault(port: _FakeCookiePort()).readStored();
    expect(sso.map((c) => c.value).toSet(),
        ssoCookies.map((c) => c.value).toSet());
    expect(
        await vault.read(_identityKey,
            legacy: draftStorage, legacyKey: _legacyIdentityKey),
        '$_uid:${WebSession.fingerprint(mobileCookies)}');
    // The master key is re-seeded into the new Keychain access group.
    expect(await keychain.read(key: 'weibo.vault.master_key.v1'), isNotNull);

    // Cold WebKit jar is empty: restore re-seeds it from the vault.
    final native = _ColdNativeStore();
    final session =
        WebSession(store: native, backup: SecureCookieBackup(WeiboSite.mobile));
    addTearDown(session.dispose);
    final account = AccountSession(
      session: session,
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': true, 'uid': _uid}
      },
    );
    addTearDown(account.dispose);
    await account.restore();
    expect(account.status, AccountStatus.authenticated);
    expect(account.uid, _uid);
    expect(native.restored, containsAll(['SUB', 'SUBP', 'SSOLoginState']));
    expect(
        session.snapshot.cookieHeader, contains('SUB=auth-sub-value-mobile'));
    expect(session.loginFingerprint, WebSession.fingerprint(mobileCookies));

    // SSO cookies are re-seeded into the empty native jar as well.
    final port = _FakeCookiePort();
    await SsoCookieVault(port: port).restoreToNative();
    expect(port.set, containsAll(['SUB', 'ALF']));
  });

  test('vault key file alone or Keychain key alone decrypts the vault',
      () async {
    await SecureCookieBackup(WeiboSite.mobile).write(mobileCookies);
    // Fresh restore of the data container without the key file.
    await io.File('${dir.path}/.session_vault_key_v1').delete();
    vault.simulateRelaunchForTest();
    expect((await SecureCookieBackup(WeiboSite.mobile).read()).length, 3);
    expect(io.File('${dir.path}/.session_vault_key_v1').existsSync(), isTrue);
  });

  test('cold start replaces visitor SUB and SUBP with the vault pair',
      () async {
    final backup = _MemoryBackup([
      ...mobileCookies,
      Cookie(
          name: 'ALF',
          value: 'auth-alf',
          domain: '.weibo.cn',
          path: '/',
          expiresDate: _future),
    ]);
    final native = _ColdNativeStore([
      _cookie('SUB', 'visitor-sub', '.weibo.cn'),
      _cookie('SUBP', 'visitor-subp', '.weibo.cn'),
    ]);
    final session = WebSession(store: native, backup: backup);
    addTearDown(session.dispose);
    expect(await session.restore(), isTrue);
    final header = session.snapshot.cookieHeader;
    expect(header, contains('SUB=auth-sub-value-mobile'));
    expect(header, contains('SUBP=auth-subp-value-mobile'));
    expect(header, isNot(contains('visitor')));
    final jar = {for (final c in native.cookies) c.name: c.value};
    expect(jar['SUB'], 'auth-sub-value-mobile');
    expect(jar['SUBP'], 'auth-subp-value-mobile');
    expect(WebSession.fingerprint(backup.saved),
        WebSession.fingerprint(mobileCookies));
  });

  test('passive restore never wipes a vault SUB the native jar lost', () async {
    final backup = _MemoryBackup(List.of(mobileCookies));
    final native = _FlakyNativeStore(List.of(mobileCookies));
    final session = WebSession(store: native, backup: backup);
    addTearDown(session.dispose);
    expect(await session.restore(), isTrue);
    expect(WebSession.fingerprint(backup.saved),
        WebSession.fingerprint(mobileCookies));
    expect(session.loginFingerprint, WebSession.fingerprint(mobileCookies));
  });

  test('vault is encrypted, authenticated and tombstones cleared cookies',
      () async {
    final backup = SecureCookieBackup(WeiboSite.mobile);
    await backup.write(mobileCookies);
    final file = io.File('${dir.path}/session_vault_v1.bin');
    final bytes = await file.readAsBytes();
    expect(utf8.decode(bytes.sublist(0, 3)), 'SV1');
    final raw = latin1.decode(bytes);
    for (final cookie in mobileCookies) {
      expect(raw.contains('${cookie.value}'), isFalse);
    }
    expect(raw.contains('weibo.cn'), isFalse);
    expect(await vault.verifyRawBlob(file), isTrue);

    final tampered = io.File('${dir.path}/tampered.bin');
    await tampered.writeAsBytes([...bytes]..[bytes.length ~/ 2] ^= 0x01);
    expect(await vault.verifyRawBlob(tampered), isFalse);
    await tampered.writeAsBytes(bytes.sublist(0, 40));
    expect(await vault.verifyRawBlob(tampered), isFalse);

    // A tampered vault on disk is rejected without crashing; reads fall back
    // to the Keychain mirror instead of returning corrupted plaintext.
    await file.writeAsBytes([...bytes]..[bytes.length - 1] ^= 0xff);
    vault.simulateRelaunchForTest();
    expect((await backup.read()).map((c) => c.value),
        mobileCookies.map((c) => c.value));

    // clear() tombstones the entry so a stale Keychain copy cannot return.
    await backup.write(mobileCookies);
    await backup.clear();
    await keychain.write(
        key: 'weibo.cookies.v1.m.weibo.cn',
        value: jsonEncode(mobileCookies.map((c) => c.toMap()).toList()));
    vault.simulateRelaunchForTest();
    expect(await backup.read(), isEmpty);
  });

  test('without a vault directory calls pass straight to secure storage',
      () async {
    vault.resetForTest();
    await SecureCookieBackup(WeiboSite.mobile).write(mobileCookies);
    expect(await keychain.read(key: 'weibo.cookies.v1.m.weibo.cn'), isNotNull);
    expect(io.File('${dir.path}/session_vault_v1.bin').existsSync(), isFalse);
    wipeKeychain();
    expect(await SecureCookieBackup(WeiboSite.mobile).read(), isEmpty);
  });
}
