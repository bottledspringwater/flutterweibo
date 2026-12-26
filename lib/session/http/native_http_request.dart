/// Buffered [HttpClientRequest] dispatched over the native channel, with a
/// `dart:io` fallback when this engine has no bridge.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'native_client_core.dart';
import 'native_http_headers.dart';
import 'native_http_response.dart';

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
  NativeHttpClientRequest._(this._core, this.method, this.uri, this._id);

  final NativeClientCore _core;
  final String _id;
  @override
  final String method;
  @override
  final Uri uri;
  @override
  final NativeHttpHeaders headers = createNativeHttpHeaders();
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

  BytesBuilder? _body;
  BytesBuilder _ensureBody() => _body ??= BytesBuilder(copy: true);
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
    _ensureBody().add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {
    if (!_done.isCompleted) _done.completeError(error, stackTrace);
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) {
    _checkWritable();
    if (_aborted || _done.isCompleted || _core.forceClosed) {
      return Future.error(
          _abortError ?? const HttpException('Request has been aborted'));
    }
    final completer = Completer<void>();
    _streamCompleter = completer;
    late final StreamSubscription<List<int>> sub;
    sub = stream.listen(
      (chunk) {
        if (_aborted || _done.isCompleted || _core.forceClosed) {
          if (identical(_streamSub, sub)) _streamSub = null;
          if (identical(_streamCompleter, completer)) _streamCompleter = null;
          unawaited(sub.cancel().then<void>((_) {}, onError: (Object _) {}));
          if (!completer.isCompleted) completer.complete();
          return;
        }
        _ensureBody().add(chunk);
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
    _body?.clear();
    final fallback = _fallbackRequest;
    _fallbackRequest = null;
    fallback?.abort(_abortError, stackTrace);
    if (_dispatched) {
      unawaited(_core.channel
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
    String? firstCookie;
    StringBuffer? cookieBuffer;
    void appendCookie(String part) {
      final first = firstCookie;
      if (first == null) {
        firstCookie = part;
      } else {
        (cookieBuffer ??= StringBuffer(first))
          ..write('; ')
          ..write(part);
      }
    }

    forEachNativeHeader(headers, (name, originalName, values) {
      if (_engineOwnedHeaders.contains(name)) return;
      if (name == HttpHeaders.cookieHeader) {
        for (final value in values) {
          appendCookie(value);
        }
        return;
      }
      if (name == HttpHeaders.userAgentHeader) hasUserAgent = true;
      for (final value in values) {
        wire.add([originalName, value]);
      }
    });
    for (final cookie in cookies) {
      appendCookie('${cookie.name}=${cookie.value}');
    }
    if (cookieBuffer != null) {
      wire.add(['Cookie', cookieBuffer.toString()]);
    } else if (firstCookie case final single?) {
      wire.add(['Cookie', single]);
    }
    if (!hasUserAgent && _core.userAgent != null) {
      wire.add(['User-Agent', _core.userAgent!]);
    }
    return wire;
  }

  Future<void> _send() async {
    try {
      await _pendingStream;
      if (_core.forceClosed) {
        abort(const HttpException('Client closed forcefully'));
        return;
      }
      if (_aborted || _done.isCompleted) return;
      final body = _body?.takeBytes();
      final timeout = _core.requestTimeout;
      final Map<Object?, Object?>? reply;
      try {
        _dispatched = true;
        reply = await _core.channel
            .invokeMapMethod<Object?, Object?>('request', <String, Object?>{
          'requestId': _id,
          'method': method,
          'url': uri.toString(),
          'headers': _wireHeaders(),
          'body': body == null || body.isEmpty ? null : body,
          'timeoutMs': timeout.inMilliseconds,
          'followRedirects': followRedirects,
          'maxRedirects': maxRedirects,
        });
      } on MissingPluginException {
        // This engine (e.g. a plugin-only background isolate) has no bridge.
        _dispatched = false;
        NativeClientCore.channelUnavailable = true;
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
      _complete(nativeResponseFromReply(reply, method, uri));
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

  Future<HttpClientResponse> _viaFallback(Uint8List? body) async {
    final request = await _core.fallback.openUrl(method, uri);
    if (_aborted || _done.isCompleted || _core.forceClosed) {
      request.abort(_abortError);
      throw _abortError ?? const HttpException('Request has been aborted');
    }
    _fallbackRequest = request;
    try {
      request.followRedirects = followRedirects;
      request.maxRedirects = maxRedirects;
      request.persistentConnection = persistentConnection;
      var hasUserAgent = false;
      forEachNativeHeader(headers, (name, originalName, values) {
        if (const {'host', 'content-length', 'transfer-encoding'}
            .contains(name)) {
          return;
        }
        if (name == HttpHeaders.userAgentHeader) hasUserAgent = true;
        for (final value in values) {
          request.headers.add(originalName, value);
        }
      });
      if (!hasUserAgent && _core.userAgent != null) {
        request.headers.set(HttpHeaders.userAgentHeader, _core.userAgent!);
      }
      if (cookies.isNotEmpty) request.cookies.addAll(cookies);
      if (body != null && body.isNotEmpty) {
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

/// Creates a request bound to [core]; used by `NativeWeiboHttpClient`.
NativeHttpClientRequest createNativeHttpRequest(
        NativeClientCore core, String method, Uri uri, String id) =>
    NativeHttpClientRequest._(core, method, uri, id);

/// Settles when [request] completes or fails, without marking it listened.
Future<HttpClientResponse> nativeRequestCompletion(
        NativeHttpClientRequest request) =>
    request._done.future;
