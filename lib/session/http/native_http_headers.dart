/// Case-insensitive [HttpHeaders] shared by native requests and responses.
library;

import 'dart:collection';
import 'dart:io';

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
    if (value is String) return value;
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
    final values = <String>[];
    if (value is Iterable) {
      for (final item in value) {
        values.add(_string(item as Object));
      }
      if (values.isEmpty) {
        _values.remove(lower);
        _names.remove(lower);
        return;
      }
    } else {
      values.add(_string(value));
    }
    _names[lower] = name;
    _values[lower] = values;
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
    _values.forEach(
        (name, values) => action(name, UnmodifiableListView(values)));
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
    if (raw == null || raw.endsWith(']')) return null;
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
      final original = _originalName(name);
      for (final value in values) {
        buffer
          ..write(original)
          ..write(': ')
          ..writeln(value);
      }
    });
    return buffer.toString();
  }
}

// Library-internal access for the native request/response implementations.
// The public facade exports only [NativeHttpHeaders] itself.

NativeHttpHeaders createNativeHttpHeaders() => NativeHttpHeaders._();

/// Iterates headers with their original wire casing without copying value lists.
void forEachNativeHeader(
  NativeHttpHeaders headers,
  void Function(String lower, String originalName, List<String> values) action,
) {
  headers._values.forEach(
      (lower, values) => action(lower, headers._originalName(lower), values));
}

/// The header name as first written, for wire forwarding.
String nativeHeaderOriginalName(NativeHttpHeaders headers, String lower) =>
    headers._originalName(lower);

/// Appends without the mutability check, for decoding native replies.
void addRawNativeHeader(NativeHttpHeaders headers, String name, String value) =>
    headers._addRaw(name, value);

void freezeNativeHttpHeaders(NativeHttpHeaders headers) =>
    headers._immutable = true;
