import 'dart:convert';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' show Cookie;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'session_credential_vault.dart';
import 'weibo_site.dart';

abstract class CookieBackup {
  Future<List<Cookie>> read();
  Future<void> write(List<Cookie> cookies);
  Future<void> clear();
}

// Values stay in the encrypted credential vault, mirrored to secure storage,
// never in logs or preferences.
class SecureCookieBackup implements CookieBackup {
  SecureCookieBackup(this.site, {this.keyPrefix = 'weibo.cookies.v1'});
  final String keyPrefix;
  final WeiboSite site;
  static const _storage = FlutterSecureStorage(
      aOptions: AndroidOptions(resetOnError: false),
      iOptions: IOSOptions(
          accessibility: KeychainAccessibility.first_unlock_this_device));
  String get _key => '$keyPrefix.${site.host}';
  String get _vaultKey => keyPrefix == 'weibo.cookies.v1'
      ? 'cookies.${site.host}'
      : 'cookies.$keyPrefix.${site.host}';
  @override
  Future<List<Cookie>> read() async {
    final value = await SessionCredentialVault.instance
        .read(_vaultKey, legacy: _storage, legacyKey: _key);
    if (value == null) return [];
    final list = jsonDecode(value);
    if (list is! List) throw const FormatException('Invalid session backup');
    return list
        .map((v) => Cookie.fromMap(Map<String, dynamic>.from(v as Map))!)
        .toList();
  }

  @override
  Future<void> write(List<Cookie> cookies) => SessionCredentialVault.instance
      .write(_vaultKey, jsonEncode(cookies.map((c) => c.toMap()).toList()),
          legacy: _storage, legacyKey: _key);
  @override
  Future<void> clear() => SessionCredentialVault.instance
      .delete(_vaultKey, legacy: _storage, legacyKey: _key);
}
