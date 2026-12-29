import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart' show Cookie;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../performance/fast_patterns.dart';
import '../feed/feed_data.dart';
import 'session_credential_vault.dart';
import 'web_session.dart';
import 'weibo_site.dart';

final _leadingDot = RegExp(r'^\.');

abstract interface class SavedAccountsStorage {
  Future<String?> read();
  Future<void> write(String value);
}

class SecureSavedAccountsStorage implements SavedAccountsStorage {
  const SecureSavedAccountsStorage();

  static const _key = 'weibo.accounts.v1';
  static const _storage = FlutterSecureStorage(
    aOptions:
        AndroidOptions(resetOnError: false, storageNamespace: 'weibo_accounts'),
    iOptions: IOSOptions(
        accountName: 'weibo_accounts',
        accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  @override
  Future<String?> read() => SessionCredentialVault.instance
      .read('accounts.v1', legacy: _storage, legacyKey: _key);

  @override
  Future<void> write(String value) => SessionCredentialVault.instance
      .write('accounts.v1', value, legacy: _storage, legacyKey: _key);
}

const ssoDomains = {
  'weibo.cn',
  'm.weibo.cn',
  'passport.weibo.cn',
  'visitor.passport.weibo.cn',
  'weibo.com',
  'passport.weibo.com',
  'api.weibo.com',
  'sina.com.cn',
  'login.sina.com.cn',
};

String? normalizedSsoDomain(Cookie cookie) =>
    cookie.domain?.toLowerCase().replaceFirst(_leadingDot, '');

List<Cookie> usableSsoCookies(Iterable<Cookie> cookies) {
  final now = DateTime.now().millisecondsSinceEpoch;
  return List.unmodifiable([
    for (final cookie in cookies)
      if (ssoDomains.contains(normalizedSsoDomain(cookie)) &&
          WebSession.hasCookieValue(cookie) &&
          (cookie.expiresDate == null || cookie.expiresDate! > now))
        Cookie.fromMap(cookie.toMap())!,
  ]);
}

class SavedAccount {
  SavedAccount({
    required this.uid,
    required this.screenName,
    required this.avatarUrl,
    required Iterable<Cookie> mobileCookies,
    required Iterable<Cookie> desktopCookies,
    Iterable<Cookie> ssoCookies = const [],
    required this.loginFingerprint,
    required this.updatedAt,
  })  : _ssoCookies = usableSsoCookies(ssoCookies),
        _mobileCookies = _copy(mobileCookies, WeiboSite.mobile),
        _desktopCookies = _copy(desktopCookies, WeiboSite.desktop) {
    if (!isPositiveNumericId(uid) ||
        WebSession.fingerprint(_mobileCookies) != loginFingerprint) {
      throw const FormatException('Invalid saved account');
    }
  }

  final String uid, screenName, loginFingerprint;
  final String? avatarUrl;
  final List<Cookie> _mobileCookies, _desktopCookies, _ssoCookies;
  List<Cookie> get ssoCookies => usableSsoCookies(_ssoCookies);
  final DateTime updatedAt;
  List<Cookie> get mobileCookies => _copy(_mobileCookies, WeiboSite.mobile);
  List<Cookie> get desktopCookies => _copy(_desktopCookies, WeiboSite.desktop);

  static List<Cookie> _copy(Iterable<Cookie> cookies, WeiboSite site) =>
      List.unmodifiable(cookies
          .where((c) => site.acceptsDomain(c.domain))
          .map((c) => Cookie.fromMap(c.toMap())!));

  factory SavedAccount.fromJson(Map<String, dynamic> json) {
    List<Cookie> cookies(String key) => (json[key] as List)
        .map((value) => Cookie.fromMap(asMap(value))!)
        .toList(growable: false);
    return SavedAccount(
      uid: json['uid'] as String,
      screenName: json['screenName'] as String,
      avatarUrl: json['avatarUrl'] as String?,
      mobileCookies: cookies('mobileCookies'),
      desktopCookies: cookies('desktopCookies'),
      ssoCookies: (json['ssoCookies'] as List? ?? const [])
          .map((value) => Cookie.fromMap(asMap(value))!),
      loginFingerprint: json['loginFingerprint'] as String,
      updatedAt: DateTime.parse(json['updatedAt'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'screenName': screenName,
        'avatarUrl': avatarUrl,
        'mobileCookies': _mobileCookies.map((c) => c.toMap()).toList(),
        'ssoCookies': ssoCookies.map((c) => c.toMap()).toList(),
        'desktopCookies': _desktopCookies.map((c) => c.toMap()).toList(),
        'loginFingerprint': loginFingerprint,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };
}

class SavedAccountsStore {
  SavedAccountsStore({this.storage = const SecureSavedAccountsStorage()});

  final SavedAccountsStorage storage;
  Future<void>? _pending;

  Future<T> _run<T>(Future<T> Function() action) {
    final result = _pending?.then((_) => action()) ?? Future<T>.sync(action);
    late final Future<void> tail;
    tail = result.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_pending, tail)) _pending = null;
    });
    _pending = tail;
    return result;
  }

  Future<List<SavedAccount>> _read() async {
    final value = await storage.read();
    if (value == null) return [];
    return [
      for (final row in jsonDecode(value) as List)
        SavedAccount.fromJson(asMap(row)),
    ];
  }

  Future<List<SavedAccount>> load() => _run(() async {
        final accounts = await _read();
        accounts.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        return List.unmodifiable(accounts);
      });

  Future<void> upsert(SavedAccount account, {bool Function()? isCurrent}) =>
      _run(() async {
        if (isCurrent?.call() == false) return;
        final accounts = await _read();
        if (isCurrent?.call() == false) return;
        for (final other in accounts) {
          if (other.uid != account.uid &&
              other.loginFingerprint == account.loginFingerprint) {
            throw const FormatException(
                'Credential already linked to another account');
          }
        }
        final previous =
            accounts.where((a) => a.uid == account.uid).firstOrNull;
        final current = account.screenName.isEmpty && previous != null
            ? SavedAccount(
                uid: account.uid,
                screenName: previous.screenName,
                avatarUrl: previous.avatarUrl,
                mobileCookies: account.mobileCookies,
                desktopCookies: account.desktopCookies,
                ssoCookies: account.ssoCookies,
                loginFingerprint: account.loginFingerprint,
                updatedAt: account.updatedAt,
              )
            : account;
        await _write([current, ...accounts.where((a) => a.uid != account.uid)]);
      });

  Future<void> remove(String uid) => _run(() async {
        final accounts = await _read();
        final remaining = accounts.where((a) => a.uid != uid).toList();
        if (accounts.length != remaining.length) await _write(remaining);
      });

  Future<void> _write(Iterable<SavedAccount> accounts) =>
      storage.write(jsonEncode(accounts.map((a) => a.toJson()).toList()));
}
