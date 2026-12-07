import 'dart:async';
import 'dart:convert';
import 'dart:io';

class CoverImageClient implements HttpClient {
  final Set<String> failures = {};
  final gates = <String, Completer<void>>{};
  final requests = <Uri>[];
  final requestHeaders = <({Uri uri, Map<String, String> headers})>[];
  @override
  Future<HttpClientRequest> getUrl(Uri uri) async {
    requests.add(uri);
    final headers = <String, String>{};
    requestHeaders.add((uri: uri, headers: headers));
    return _Request(
      uri,
      failures.contains(uri.toString()),
      gates[uri.toString()],
      _Headers(headers),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Headers implements HttpHeaders {
  _Headers(this._values);
  final Map<String, String> _values;

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name.toLowerCase()] = '$value';
  }

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name.toLowerCase()] = '$value';
  }

  @override
  String? value(String name) => _values[name.toLowerCase()];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request implements HttpClientRequest {
  _Request(this.uri, this.fail, this.gate, this.headers);
  final Completer<void>? gate;
  final Uri uri;
  final bool fail;
  @override
  final HttpHeaders headers;
  @override
  Future<HttpClientResponse> close() async {
    await gate?.future;
    return _Response(uri.path.contains('black'), fail);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(bool black, this.fail)
      : bytes = base64Decode(black
            ? 'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAC0lEQVR4nGNgQAYAAA4AAamRc7EAAAAASUVORK5CYII='
            : 'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAADklEQVR4nGP4DwYMEAoAU7oL9ZisIGcAAAAASUVORK5CYII=');
  final List<int> bytes;
  final bool fail;
  @override
  int get statusCode => fail ? 404 : 200;
  @override
  int get contentLength => fail ? 0 : bytes.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream<List<int>>.value(fail ? [] : bytes).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
