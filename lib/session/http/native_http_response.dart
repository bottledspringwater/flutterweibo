/// Fully buffered [HttpClientResponse] decoded from a native channel reply.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'native_http_headers.dart';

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
    final headers = createNativeHttpHeaders();
    final rawHeaders = reply['headers'];
    void addHeader(Object? name, Object? value) {
      if (name is! String || value is! String || name.isEmpty) return;
      addRawNativeHeader(headers, name, value);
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
    freezeNativeHttpHeaders(headers);
    final body = reply['body'];
    final bytes = body is Uint8List
        ? body
        : body is List<int>
            ? Uint8List.fromList(body)
            : body is List
                ? Uint8List.fromList(body.cast<int>())
                : _emptyBody;
    return NativeHttpClientResponse._(
      status,
      reply['reasonPhrase'] as String? ?? '',
      headers,
      bytes,
      method,
      reply['protocol'] as String? ?? '',
    );
  }

  static final _emptyBody = Uint8List(0);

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
  late final List<Cookie> cookies = _parseCookies();

  List<Cookie> _parseCookies() {
    final raw = headers[HttpHeaders.setCookieHeader];
    if (raw == null || raw.isEmpty) return const [];
    final parsed = <Cookie>[];
    for (final value in raw) {
      final cookie = _parseCookie(value);
      if (cookie != null) parsed.add(cookie);
    }
    return parsed;
  }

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

/// Decodes a `request` reply from the `weibo/native_http` channel.
NativeHttpClientResponse nativeResponseFromReply(
        Map<Object?, Object?> reply, String method, Uri uri) =>
    NativeHttpClientResponse._fromReply(reply, method, uri);
