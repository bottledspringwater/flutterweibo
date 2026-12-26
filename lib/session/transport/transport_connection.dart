/// The shared HTTP connection state behind `WeiboTransport`: client lifecycle,
/// session-generation guards, request open/close deadlines, and body reads.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../performance/fast_patterns.dart';
import '../native_http_client.dart';
import '../web_session.dart';
import '../weibo_site.dart';
import 'session_coordinator.dart';

/// Deadline for opening, sending and reading one Weibo request.
const transportRequestTimeout = Duration(seconds: 20);
const _idleTimeout = Duration(seconds: 6);

Duration transportPhotoUploadTimeout(int bytes,
    {Duration minimum = transportRequestTimeout}) {
  final scaled = Duration(seconds: 25 + bytes ~/ (384 * 1024));
  const maximum = Duration(seconds: 90);
  final capped = scaled > maximum ? maximum : scaled;
  return minimum > capped ? minimum : capped;
}

final _mobileOriginUri = Uri.parse(WeiboSite.mobile.origin);
final _desktopOriginUri = Uri.parse(WeiboSite.desktop.origin);

Uri siteOriginUri(WeiboSite site) =>
    site == WeiboSite.desktop ? _desktopOriginUri : _mobileOriginUri;

/// The page a browser would be on when it issues this XHR.
Uri transportDefaultReferer(Uri uri, WeiboSite site) {
  if (site != WeiboSite.desktop ||
      uri.host != WeiboSite.desktop.host ||
      !uri.path.startsWith('/ajax/')) {
    return siteOriginUri(site);
  }
  final path = uri.path;
  if (path.startsWith('/ajax/profile/')) {
    final uid = uri.queryParameters['uid'];
    if (isPositiveNumericId(uid)) {
      return Uri.https('weibo.com', '/u/$uid');
    }
  } else if (path.startsWith('/ajax/message/')) {
    return Uri.https('weibo.com', '/at/weibo');
  }
  return _desktopOriginUri;
}

void applyBrowserHeaders(
        HttpHeaders headers, String userAgent, Uri target, Uri referer,
        {bool navigation = false}) =>
    WeiboSite.applyBrowserFetchHeaders(headers,
        userAgent: userAgent,
        target: target,
        referer: referer,
        isNavigation: navigation);

HttpClient _createHttpClient() {
  final client = NativeWeiboHttpClient.createDefault()
    ..connectionTimeout = transportRequestTimeout;
  try {
    client.idleTimeout = _idleTimeout;
  } on NoSuchMethodError {
    // Test HttpClient mocks may omit idleTimeout.
  } on UnimplementedError {
    // Fake HttpClient mocks may leave idleTimeout unimplemented.
  }
  return client;
}

class TransportConnection {
  /// Creates the HTTP client eagerly so it binds to the caller's zone and
  /// `HttpOverrides`, exactly as a field initializer would.
  TransportConnection(this.session, {this.diagnostics});

  static final _coordinators = Expando<SessionTransportCoordinator>();

  final WebSession session;
  final DiagnosticLog? diagnostics;
  int? lastStatusCode;

  SessionTransportCoordinator get coordinator {
    final previous = _coordinators[session], gate = session.requests;
    if (previous != null && previous.scheduler == gate) return previous;
    return _coordinators[session] = SessionTransportCoordinator(gate);
  }

  void invalidateDirectory() => coordinator.invalidateDirectory();
  bool get isRateLimited => coordinator.isRateLimited;

  HttpClient _client = _createHttpClient();
  HttpClient get client => _client;
  bool _closed = false;
  bool get closed => _closed;

  void checkOpen() {
    if (_closed) {
      throw const FeedException(Copy.unableToConnectToWeiboCheckYour,
          kind: FeedErrorKind.network);
    }
  }

  void recycleHttpClient() {
    final previous = _client;
    _client = _createHttpClient();
    previous.close(force: false);
  }

  void checkGeneration(int generation) {
    checkOpen();
    if (session.generation != generation) {
      throw const FeedException(Copy.yourLoginHasChangedTryAgain2);
    }
  }

  void checkRestored(int generation, {String? endpoint, String? source}) {
    checkGeneration(generation);
    if (session.restoreFailed) {
      throw FeedException(Copy.unableToReadYourSavedLoginTry,
          needsSession: true,
          kind: FeedErrorKind.sessionExpired,
          endpoint: endpoint,
          source: source);
    }
  }

  Future<HttpClientRequest> openRequest(
      Future<HttpClientRequest> opening, int generation) async {
    final request =
        await opening.timeout(transportRequestTimeout, onTimeout: () {
      // A connection can finish opening after its caller has stopped waiting.
      unawaited(opening.then<void>((lateRequest) => lateRequest.abort(),
          onError: (Object _, StackTrace __) {}));
      throw TimeoutException('Opening Weibo request', transportRequestTimeout);
    });
    if (_closed || session.generation != generation) request.abort();
    checkGeneration(generation);
    if (session.requests.isRateLimited) {
      request.abort();
      session.requests.check();
    }
    request.followRedirects = false;
    return request;
  }

  Future<HttpClientResponse> closeRequest(HttpClientRequest request,
      {Duration? timeout}) async {
    try {
      return await request.close().timeout(timeout ?? transportRequestTimeout);
    } catch (_) {
      request.abort();
      rethrow;
    }
  }

  void discardResponse(HttpClientResponse response) {
    unawaited(response
        .listen(null)
        .cancel()
        .then<void>((_) {}, onError: (Object _) {}));
  }

  Future<String?> readBody(HttpClientResponse response, {int? limit}) async {
    final stream = StreamIterator<List<int>>(response);
    List<int>? firstChunk;
    BytesBuilder? bytes;
    try {
      return await (() async {
        while (await stream.moveNext()) {
          final chunk = stream.current;
          if (firstChunk == null) {
            if (limit != null && chunk.length > limit) return null;
            firstChunk = chunk;
          } else if (bytes == null) {
            if (limit != null && chunk.length > limit - firstChunk!.length) {
              return null;
            }
            bytes = BytesBuilder(copy: false)
              ..add(firstChunk!)
              ..add(chunk);
          } else {
            if (limit != null && chunk.length > limit - bytes!.length) {
              return null;
            }
            bytes!.add(chunk);
          }
        }
        if (firstChunk == null) return '';
        return utf8.decode(
          bytes == null ? firstChunk! : bytes!.takeBytes(),
          allowMalformed: limit != null,
        );
      })()
          .timeout(transportRequestTimeout);
    } finally {
      // Cancellation starts immediately. Its cleanup must not hold the caller
      // past the response deadline or replace the original network error.
      unawaited(stream.cancel().then<void>((_) {}, onError: (Object _) {}));
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _client.close(force: true);
  }
}
