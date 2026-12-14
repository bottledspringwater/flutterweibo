import 'dart:convert';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' show Cookie;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'weibo_site.dart';

abstract class CookieBackup {
  Future<List<Cookie>> read();
  Future<void> write(List<Cookie> cookies);
  Future<void> clear();
}

// Values remain in platform secure storage, never in logs or preferences.
class SecureCookieBackup implements CookieBackup {
  SecureCookieBackup(this.site, {this.keyPrefix = 'weibo.cookies.v1'});
  final String keyPrefix;
  final WeiboSite site;
  static const _storage = FlutterSecureStorage(
      aOptions: AndroidOptions(resetOnError: false),
      iOptions: IOSOptions(
          accessibility: KeychainAccessibility.first_unlock_this_device));
  String get _key => '$keyPrefix.${site.host}';
  @override
  Future<List<Cookie>> read() async {
    final value = await _storage.read(key: _key);
    if (value == null) return [];
    final list = jsonDecode(value);
    if (list is! List) throw const FormatException('Invalid session backup');
    return list
        .map((v) => Cookie.fromMap(Map<String, dynamic>.from(v as Map))!)
        .toList();
  }

  @override
  Future<void> write(List<Cookie> cookies) => _storage.write(
      key: _key, value: jsonEncode(cookies.map((c) => c.toMap()).toList()));
  @override
  Future<void> clear() => _storage.delete(key: _key);
}
