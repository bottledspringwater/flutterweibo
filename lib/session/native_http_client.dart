import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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
    this.requestTimeout = defaultRequestTimeout,
  })  : _channel = channel ?? defaultChannel,
        _fallbackFactory = fallback ?? HttpClient.new,
        connectionTimeout = connectionTimeout,
        idleTimeout = idleTimeout ?? const Duration(seconds: 15);

  static const defaultChannel = MethodChannel('weibo/native_http');
  static const defaultRequestTimeout = Duration(seconds: 120);

  /// Set when this isolate has no native bridge (for example a plugin-only
  /// background engine) so later requests skip the channel immediately.
  static bool _channelUnavailable = false;

  @visibleForTesting
  static bool? debugUseNative;

  @visibleForTesting
  static void debugReset() {
    _channelUnavailable = false;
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
            !_channelUnavailable &&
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

  final MethodChannel _channel;
  final HttpClient Function() _fallbackFactory;
  HttpClient? _fallbackClient;
  bool _closed = false;
  bool _forceClosed = false;
  final _activeRequests = <NativeHttpClientRequest>{};
  int _nextId = 0;
  static int _instanceSeed = 0;
  late final String _idPrefix =
      '${DateTime.now().microsecondsSinceEpoch}-${_instanceSeed++}';

  /// Upper bound enforced natively; callers normally time out sooner.
  Duration requestTimeout;

  @override
  Duration idleTimeout;
  @override
  Duration? connectionTimeout;
  @override
  int? maxConnectionsPerHost;
  @override
  bool autoUncompress = true;
  @override
  String? userAgent;

  HttpClient get _fallback {
    final client = _fallbackClient ??= _fallbackFactory();
    if (connectionTimeout != null) client.connectionTimeout = connectionTimeout;
    return client;
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    if (_closed) {
      throw StateError('Client is closed');
    }
    if (url.scheme != 'https' && url.scheme != 'http') {
      throw ArgumentError.value(url, 'url', 'Unsupported scheme');
    }
    if (_channelUnavailable) return _fallback.openUrl(method, url);
    final request = NativeHttpClientRequest._(
        this, method.toUpperCase(), url, '$_idPrefix-${_nextId++}');
    _activeRequests.add(request);
    unawaited(request._done.future.then((_) => _activeRequests.remove(request),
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
    _closed = true;
    if (force) {
      _forceClosed = true;
      for (final req in _activeRequests.toList()) {
        req.abort(const HttpException('Client closed forcefully'));
      }
    }
    _fallbackClient?.close(force: force);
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

/// Headers the platform stack owns; forwarding them would conflict.
const _engineOwnedHeaders = {
  'host',
  'content-length',
  'connection',
  'transfer-encoding',
  'accept-encoding',
  'keep-alive',
  'te',
  'upgrade',
};

class NativeHttpClientRequest implements HttpClientRequest {
  NativeHttpClientRequest._(this._client, this.method, this.uri, this._id);

  final NativeWeiboHttpClient _client;
  final String _id;
  @override
  final String method;
  @override
  final Uri uri;
  @override
  final NativeHttpHeaders headers = NativeHttpHeaders._();
  @override
  final List<Cookie> cookies = [];
  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  bool persistentConnection = true;
  @override
  bool bufferOutput = true;
  @override
  Encoding encoding = utf8;

  @override
  int get contentLength => headers.contentLength;
  @override
  set contentLength(int value) => headers.contentLength = value;

  final _body = BytesBuilder(copy: true);
  final _done = Completer<HttpClientResponse>();
  Future<void>? _pendingStream;
  StreamSubscription<List<int>>? _streamSub;
  Completer<void>? _streamCompleter;
  HttpClientRequest? _fallbackRequest;
  bool _listened = false;
  bool _closing = false;
  bool _aborted = false;
  bool _dispatched = false;
  Object? _abortError;

  @override
  Future<HttpClientResponse> get done {
    _listened = true;
    return _done.future;
  }

  @override
  HttpConnectionInfo? get connectionInfo => null;

  void _checkWritable() {
    if (_closing) throw StateError('StreamSink is closed');
  }

  @override
  void add(List<int> data) {
    _checkWritable();
    _body.add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {
    if (!_done.isCompleted) _done.completeError(error, stackTrace);
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) {
    _checkWritable();
    if (_aborted || _done.isCompleted || _client._forceClosed) {
      return Future.error(
          _abortError ?? const HttpException('Request has been aborted'));
    }
    final completer = Completer<void>();
    _streamCompleter = completer;
    late final StreamSubscription<List<int>> sub;
    sub = stream.listen(
      (chunk) {
        if (_aborted || _done.isCompleted || _client._forceClosed) {
          if (identical(_streamSub, sub)) _streamSub = null;
          if (identical(_streamCompleter, completer)) _streamCompleter = null;
          unawaited(sub.cancel().then<void>((_) {}, onError: (Object _) {}));
          if (!completer.isCompleted) completer.complete();
          return;
        }
        _body.add(chunk);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (identical(_streamSub, sub)) _streamSub = null;
        if (identical(_streamCompleter, completer)) _streamCompleter = null;
        if (!completer.isCompleted) completer.completeError(error, stackTrace);
      },
      onDone: () {
        if (identical(_streamSub, sub)) _streamSub = null;
        if (identical(_streamCompleter, completer)) _streamCompleter = null;
        if (!completer.isCompleted) completer.complete();
      },
      cancelOnError: true,
    );
    _streamSub = sub;
    _pendingStream = completer.future;
    return completer.future;
  }

  @override
  Future<void> flush() => _pendingStream ?? Future.value();

  @override
  void write(Object? object) {
    final text = '$object';
    if (text.isNotEmpty) add(encoding.encode(text));
  }

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) {
    write(objects.join(separator));
  }

  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));

  @override
  void writeln([Object? object = '']) {
    write(object);
    write('\n');
  }

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    if (_aborted || _done.isCompleted) return;
    _aborted = true;
    _abortError = exception ?? const HttpException('Request has been aborted');
    final sub = _streamSub;
    _streamSub = null;
    if (sub != null) {
      unawaited(sub.cancel().then<void>((_) {}, onError: (Object _) {}));
    }
    final streamCompleter = _streamCompleter;
    _streamCompleter = null;
    if (streamCompleter != null && !streamCompleter.isCompleted) {
      streamCompleter.complete();
    }
    _body.clear();
    final fallback = _fallbackRequest;
    _fallbackRequest = null;
    fallback?.abort(_abortError, stackTrace);
    if (_dispatched) {
      unawaited(_client._channel
          .invokeMethod<void>('abort', {'requestId': _id}).then<void>((_) {},
              onError: (Object _) {}));
    }
    if (!_listened) _done.future.ignore();
    _done.completeError(_abortError!, stackTrace);
  }

  @override
  Future<HttpClientResponse> close() {
    _listened = true;
    if (!_closing) {
      _closing = true;
      unawaited(_send());
    }
    return _done.future;
  }

  List<List<String>> _wireHeaders() {
    final wire = <List<String>>[];
    var hasUserAgent = false;
    final cookieParts = <String>[];
    headers.forEach((name, values) {
      if (_engineOwnedHeaders.contains(name)) return;
      if (name == HttpHeaders.cookieHeader) {
        cookieParts.addAll(values);
        return;
      }
      if (name == HttpHeaders.userAgentHeader) hasUserAgent = true;
      for (final value in values) {
        wire.add([headers._originalName(name), value]);
      }
    });
    for (final cookie in cookies) {
      cookieParts.add('${cookie.name}=${cookie.value}');
    }
    if (cookieParts.isNotEmpty) {
      wire.add(['Cookie', cookieParts.join('; ')]);
    }
    if (!hasUserAgent && _client.userAgent != null) {
      wire.add(['User-Agent', _client.userAgent!]);
    }
    return wire;
  }

  Future<void> _send() async {
    try {
      await _pendingStream;
      if (_client._forceClosed) {
        abort(const HttpException('Client closed forcefully'));
        return;
      }
      if (_aborted || _done.isCompleted) return;
      final body = _body.takeBytes();
      final timeout = _client.requestTimeout;
      final Map<Object?, Object?>? reply;
      try {
        _dispatched = true;
        reply = await _client._channel
            .invokeMapMethod<Object?, Object?>('request', <String, Object?>{
          'requestId': _id,
          'method': method,
          'url': uri.toString(),
          'headers': _wireHeaders(),
          'body': body.isEmpty ? null : body,
          'timeoutMs': timeout.inMilliseconds,
          'followRedirects': followRedirects,
          'maxRedirects': maxRedirects,
        });
      } on MissingPluginException {
        // This engine (e.g. a plugin-only background isolate) has no bridge.
        NativeWeiboHttpClient._channelUnavailable = true;
        if (_aborted || _done.isCompleted) return;
        _complete(await _viaFallback(body));
        return;
      } on PlatformException catch (error) {
        throw _mapPlatformError(error, timeout);
      }
      if (_aborted || _done.isCompleted) return;
      if (reply == null) {
        throw HttpException('Empty native response', uri: uri);
      }
      _complete(NativeHttpClientResponse._fromReply(reply, method, uri));
    } catch (error, stackTrace) {
      if (!_done.isCompleted) {
        _done.completeError(_aborted ? _abortError! : error, stackTrace);
      }
    }
  }

  void _complete(HttpClientResponse response) {
    if (_done.isCompleted) {
      unawaited(response
          .listen(null)
          .cancel()
          .then<void>((_) {}, onError: (Object _) {}));
      return;
    }
    _done.complete(response);
  }

  Future<HttpClientResponse> _viaFallback(Uint8List body) async {
    final request = await _client._fallback.openUrl(method, uri);
    if (_aborted || _done.isCompleted || _client._forceClosed) {
      request.abort(_abortError);
      throw _abortError ?? const HttpException('Request has been aborted');
    }
    _fallbackRequest = request;
    try {
      request.followRedirects = followRedirects;
      request.maxRedirects = maxRedirects;
      request.persistentConnection = persistentConnection;
      headers.forEach((name, values) {
        if (const {'host', 'content-length', 'transfer-encoding'}
            .contains(name)) {
          return;
        }
        for (final value in values) {
          request.headers.add(headers._originalName(name), value);
        }
      });
      request.cookies.addAll(cookies);
      if (body.isNotEmpty) {
        request.contentLength = body.length;
        request.add(body);
      }
      return await request.close();
    } finally {
      if (identical(_fallbackRequest, request)) _fallbackRequest = null;
    }
  }

  Object _mapPlatformError(PlatformException error, Duration timeout) {
    final message = error.message ?? error.code;
    switch (error.code) {
      case 'timeout':
        return TimeoutException(message, timeout);
      case 'tls':
        return HandshakeException(message);
      case 'network':
        return SocketException(message, address: null);
      case 'cancelled':
        return HttpException('Request has been aborted', uri: uri);
      default:
        return HttpException(message, uri: uri);
    }
  }
}

class NativeHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  NativeHttpClientResponse._(this.statusCode, this.reasonPhrase, this.headers,
      this._body, this._method, this.protocol);

  factory NativeHttpClientResponse._fromReply(
      Map<Object?, Object?> reply, String method, Uri uri) {
    final status = reply['statusCode'];
    if (status is! int) {
      throw HttpException('Malformed native response', uri: uri);
    }
    final headers = NativeHttpHeaders._();
    final rawHeaders = reply['headers'];
    void addHeader(Object? name, Object? value) {
      if (name is! String || value is! String || name.isEmpty) return;
      headers._addRaw(name, value);
    }

    if (rawHeaders is List) {
      for (final entry in rawHeaders) {
        if (entry is List && entry.length >= 2) addHeader(entry[0], entry[1]);
      }
    } else if (rawHeaders is Map) {
      rawHeaders.forEach((name, values) {
        if (values is List) {
          for (final value in values) {
            addHeader(name, value);
          }
        } else {
          addHeader(name, values);
        }
      });
    }
    headers._immutable = true;
    final body = reply['body'];
    final bytes = body is Uint8List
        ? body
        : body is List
            ? Uint8List.fromList(body.cast<int>())
            : Uint8List(0);
    return NativeHttpClientResponse._(
      status,
      reply['reasonPhrase'] as String? ?? '',
      headers,
      bytes,
      method,
      reply['protocol'] as String? ?? '',
    );
  }

  @override
  final int statusCode;
  @override
  final String reasonPhrase;
  @override
  final NativeHttpHeaders headers;

  /// ALPN protocol negotiated natively, for example `h2`, `h3`, `http/1.1`.
  final String protocol;
  final Uint8List _body;
  final String _method;

  @override
  int get contentLength => _body.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.decompressed;

  @override
  bool get persistentConnection => true;

  @override
  bool get isRedirect {
    if (_method == 'GET' || _method == 'HEAD') {
      return const {301, 302, 303, 307, 308}.contains(statusCode);
    }
    return statusCode == HttpStatus.seeOther;
  }

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  late final List<Cookie> cookies = [
    for (final value in headers[HttpHeaders.setCookieHeader] ?? const [])
      if (_parseCookie(value) case final cookie?) cookie,
  ];

  static Cookie? _parseCookie(String value) {
    try {
      return Cookie.fromSetCookieValue(value);
    } catch (_) {
      // One malformed Set-Cookie must not drop the rest or the response.
      return null;
    }
  }

  @override
  X509Certificate? get certificate => null;

  @override
  HttpConnectionInfo? get connectionInfo => null;

  @override
  Future<HttpClientResponse> redirect(
      [String? method, Uri? url, bool? followLoops]) {
    throw const RedirectException(
        'Native responses are not redirected manually', []);
  }

  @override
  Future<Socket> detachSocket() {
    throw UnsupportedError('Native responses have no socket');
  }

  @override
  StreamSubscription<List<int>> listen(void Function(List<int> event)? onData,
      {Function? onError, void Function()? onDone, bool? cancelOnError}) {
    final stream = _body.isEmpty
        ? const Stream<List<int>>.empty()
        : Stream<List<int>>.value(_body);
    return stream.listen(onData,
        onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  }
}

/// Minimal case-insensitive [HttpHeaders] used for native requests/responses.
class NativeHttpHeaders implements HttpHeaders {
  NativeHttpHeaders._();

  final _values = <String, List<String>>{};
  final _names = <String, String>{};
  bool _immutable = false;

  String _originalName(String lower) => _names[lower] ?? lower;

  void _checkMutable() {
    if (_immutable) throw HttpException('HTTP headers are not mutable');
  }

  void _addRaw(String name, String value) {
    final lower = name.toLowerCase();
    _names.putIfAbsent(lower, () => name);
    (_values[lower] ??= []).add(value);
  }

  String _string(Object value) {
    if (value is DateTime) return HttpDate.format(value);
    return '$value';
  }

  @override
  List<String>? operator [](String name) => _values[name.toLowerCase()];

  @override
  String? value(String name) {
    final values = _values[name.toLowerCase()];
    if (values == null || values.isEmpty) return null;
    if (values.length > 1) {
      throw HttpException('More than one value for header $name');
    }
    return values.single;
  }

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    _checkMutable();
    if (value is Iterable) {
      for (final item in value) {
        _addRaw(name, _string(item as Object));
      }
    } else {
      _addRaw(name, _string(value));
    }
  }

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _checkMutable();
    final lower = name.toLowerCase();
    _values.remove(lower);
    _names[lower] = name;
    add(name, value, preserveHeaderCase: preserveHeaderCase);
  }

  @override
  void remove(String name, Object value) {
    _checkMutable();
    final lower = name.toLowerCase();
    final values = _values[lower];
    if (values == null) return;
    values.remove(_string(value));
    if (values.isEmpty) {
      _values.remove(lower);
      _names.remove(lower);
    }
  }

  @override
  void removeAll(String name) {
    _checkMutable();
    final lower = name.toLowerCase();
    _values.remove(lower);
    _names.remove(lower);
  }

  @override
  void forEach(void Function(String name, List<String> values) action) {
    _values.forEach((name, values) => action(name, List.unmodifiable(values)));
  }

  @override
  void noFolding(String name) {}

  @override
  void clear() {
    _checkMutable();
    _values.clear();
    _names.clear();
  }

  @override
  bool get chunkedTransferEncoding =>
      value(HttpHeaders.transferEncodingHeader)?.toLowerCase() == 'chunked';
  @override
  set chunkedTransferEncoding(bool chunked) {
    if (chunked) {
      set(HttpHeaders.transferEncodingHeader, 'chunked');
    } else {
      removeAll(HttpHeaders.transferEncodingHeader);
    }
  }

  @override
  int get contentLength =>
      int.tryParse(value(HttpHeaders.contentLengthHeader) ?? '') ?? -1;
  @override
  set contentLength(int length) {
    if (length < 0) {
      removeAll(HttpHeaders.contentLengthHeader);
    } else {
      set(HttpHeaders.contentLengthHeader, '$length');
    }
  }

  @override
  ContentType? get contentType {
    final raw = value(HttpHeaders.contentTypeHeader);
    return raw == null ? null : ContentType.parse(raw);
  }

  @override
  set contentType(ContentType? type) {
    if (type == null) {
      removeAll(HttpHeaders.contentTypeHeader);
    } else {
      set(HttpHeaders.contentTypeHeader, type.toString());
    }
  }

  DateTime? _date(String name) {
    final raw = value(name);
    if (raw == null) return null;
    try {
      return HttpDate.parse(raw);
    } catch (_) {
      return null;
    }
  }

  void _setDate(String name, DateTime? date) {
    if (date == null) {
      removeAll(name);
    } else {
      set(name, HttpDate.format(date.toUtc()));
    }
  }

  @override
  DateTime? get date => _date(HttpHeaders.dateHeader);
  @override
  set date(DateTime? date) => _setDate(HttpHeaders.dateHeader, date);
  @override
  DateTime? get expires => _date(HttpHeaders.expiresHeader);
  @override
  set expires(DateTime? expires) =>
      _setDate(HttpHeaders.expiresHeader, expires);
  @override
  DateTime? get ifModifiedSince => _date(HttpHeaders.ifModifiedSinceHeader);
  @override
  set ifModifiedSince(DateTime? date) =>
      _setDate(HttpHeaders.ifModifiedSinceHeader, date);

  @override
  String? get host {
    final raw = value(HttpHeaders.hostHeader);
    if (raw == null) return null;
    final colon = raw.lastIndexOf(':');
    return colon > 0 && !raw.endsWith(']') ? raw.substring(0, colon) : raw;
  }

  @override
  set host(String? host) {
    if (host == null) {
      removeAll(HttpHeaders.hostHeader);
    } else {
      set(HttpHeaders.hostHeader, host);
    }
  }

  @override
  int? get port {
    final raw = value(HttpHeaders.hostHeader);
    if (raw == null) return null;
    final colon = raw.lastIndexOf(':');
    return colon > 0 ? int.tryParse(raw.substring(colon + 1)) : null;
  }

  @override
  set port(int? port) {}

  @override
  bool get persistentConnection =>
      value(HttpHeaders.connectionHeader)?.toLowerCase() != 'close';
  @override
  set persistentConnection(bool persistent) {
    if (persistent) {
      removeAll(HttpHeaders.connectionHeader);
    } else {
      set(HttpHeaders.connectionHeader, 'close');
    }
  }

  @override
  String toString() {
    final buffer = StringBuffer();
    _values.forEach((name, values) {
      for (final value in values) {
        buffer.writeln('${_originalName(name)}: $value');
      }
    });
    return buffer.toString();
  }
}
