/// [HttpClient] backed by the platform network stack (Cronet / URLSession).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'native_client_core.dart';
import 'native_http_request.dart';

/// [HttpClient] backed by the platform network stack (Cronet on Android,
/// URLSession on iOS) through `weibo/native_http`, so Weibo sees a browser
/// grade HTTP/2 + TLS client.
///
/// Cookies are never stored natively: the caller's explicit `Cookie` header is
/// sent as-is and every `Set-Cookie` comes back through
/// [HttpClientResponse.cookies], keeping `WebSession` the single authority.
class NativeWeiboHttpClient implements HttpClient {
  NativeWeiboHttpClient({
    MethodChannel? channel,
    HttpClient Function()? fallback,
    Duration? connectionTimeout,
    Duration? idleTimeout,
    Duration requestTimeout = defaultRequestTimeout,
  })  : _core = NativeClientCore(
          channel: channel ?? defaultChannel,
          fallbackFactory: fallback ?? HttpClient.new,
          requestTimeout: requestTimeout,
          connectionTimeout: connectionTimeout,
        ),
        idleTimeout = idleTimeout ?? const Duration(seconds: 15);

  static const defaultChannel = MethodChannel('weibo/native_http');
  static const defaultRequestTimeout = Duration(seconds: 120);

  @visibleForTesting
  static bool? debugUseNative;

  @visibleForTesting
  static void debugReset() {
    NativeClientCore.channelUnavailable = false;
    debugUseNative = null;
  }

  /// The app's default client. Tests, overrides, and desktop hosts keep the
  /// stock `dart:io` client so mocks behave exactly as before.
  static HttpClient createDefault({
    Duration? connectionTimeout,
    Duration? idleTimeout,
  }) {
    final useNative = debugUseNative ??
        (HttpOverrides.current == null &&
            !kIsWeb &&
            (Platform.isAndroid || Platform.isIOS) &&
            !NativeClientCore.channelUnavailable &&
            // Spawned isolates have no platform channel; use dart:io there.
            RootIsolateToken.instance != null);
    if (!useNative) {
      final client = HttpClient();
      if (connectionTimeout != null) {
        client.connectionTimeout = connectionTimeout;
      }
      if (idleTimeout != null) client.idleTimeout = idleTimeout;
      return client;
    }
    return NativeWeiboHttpClient(
        connectionTimeout: connectionTimeout, idleTimeout: idleTimeout);
  }

  final NativeClientCore _core;
  final _activeRequests = <NativeHttpClientRequest>{};
  int _nextId = 0;
  static int _instanceSeed = 0;
  late final String _idPrefix =
      '${DateTime.now().microsecondsSinceEpoch}-${_instanceSeed++}';

  /// Upper bound enforced natively; callers normally time out sooner.
  Duration get requestTimeout => _core.requestTimeout;
  set requestTimeout(Duration value) => _core.requestTimeout = value;

  @override
  Duration idleTimeout;
  @override
  Duration? get connectionTimeout => _core.connectionTimeout;
  @override
  set connectionTimeout(Duration? value) => _core.connectionTimeout = value;
  @override
  int? maxConnectionsPerHost;
  @override
  bool autoUncompress = true;
  @override
  String? get userAgent => _core.userAgent;
  @override
  set userAgent(String? value) => _core.userAgent = value;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    if (_core.closed) {
      throw StateError('Client is closed');
    }
    if (url.scheme != 'https' && url.scheme != 'http') {
      throw ArgumentError.value(url, 'url', 'Unsupported scheme');
    }
    if (NativeClientCore.channelUnavailable) {
      return _core.fallback.openUrl(method, url);
    }
    final request = createNativeHttpRequest(
        _core, method.toUpperCase(), url, '$_idPrefix-${_nextId++}');
    _activeRequests.add(request);
    unawaited(nativeRequestCompletion(request).then(
        (_) => _activeRequests.remove(request),
        onError: (_, __) => _activeRequests.remove(request)));
    return request;
  }

  @override
  Future<HttpClientRequest> open(
          String method, String host, int port, String path) =>
      openUrl(method, _uri(host, port, path));

  Uri _uri(String host, int port, String path) {
    final parsed = Uri.parse(path);
    return Uri(
        scheme: port == 443 ? 'https' : 'http',
        host: host,
        port: port,
        path: parsed.path,
        query: parsed.hasQuery ? parsed.query : null);
  }

  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      open('GET', host, port, path);
  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      open('POST', host, port, path);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);
  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      open('PUT', host, port, path);
  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);
  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      open('DELETE', host, port, path);
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('DELETE', url);
  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      open('PATCH', host, port, path);
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('PATCH', url);
  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      open('HEAD', host, port, path);
  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('HEAD', url);

  @override
  void close({bool force = false}) {
    _core.closed = true;
    if (force) {
      _core.forceClosed = true;
      if (_activeRequests.isNotEmpty) {
        for (final req in _activeRequests.toList()) {
          req.abort(const HttpException('Client closed forcefully'));
        }
      }
    }
    _core.closeFallback(force: force);
  }

  // Proxies, credentials and certificate overrides are owned by the platform
  // stack; these are accepted for interface compatibility only.
  @override
  set authenticate(
      Future<bool> Function(Uri url, String scheme, String? realm)? f) {}
  @override
  void addCredentials(
      Uri url, String realm, HttpClientCredentials credentials) {}
  @override
  set connectionFactory(
      Future<ConnectionTask<Socket>> Function(
              Uri url, String? proxyHost, int? proxyPort)?
          f) {}
  @override
  set findProxy(String Function(Uri url)? f) {}
  @override
  set authenticateProxy(
      Future<bool> Function(
              String host, int port, String scheme, String? realm)?
          f) {}
  @override
  void addProxyCredentials(
      String host, int port, String realm, HttpClientCredentials credentials) {}
  @override
  set badCertificateCallback(
      bool Function(X509Certificate cert, String host, int port)? callback) {}
  @override
  set keyLog(Function(String line)? callback) {}
}
