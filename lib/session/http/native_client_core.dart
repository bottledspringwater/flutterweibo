/// State a `NativeWeiboHttpClient` shares with the requests it opens: the
/// method channel, close flags, timeouts, and the lazy `dart:io` fallback.
library;

import 'dart:io';

import 'package:flutter/services.dart';

class NativeClientCore {
  NativeClientCore({
    required this.channel,
    required HttpClient Function() fallbackFactory,
    required this.requestTimeout,
    this.connectionTimeout,
  }) : _fallbackFactory = fallbackFactory;

  /// Set when this isolate has no native bridge (for example a plugin-only
  /// background engine) so later requests skip the channel immediately.
  static bool channelUnavailable = false;

  final MethodChannel channel;
  final HttpClient Function() _fallbackFactory;
  HttpClient? _fallbackClient;

  bool closed = false;
  bool forceClosed = false;

  /// Upper bound enforced natively; callers normally time out sooner.
  Duration requestTimeout;
  Duration? connectionTimeout;
  String? userAgent;

  /// The `dart:io` client used when the native bridge is missing, created on
  /// first use and kept in sync with [connectionTimeout].
  HttpClient get fallback {
    final client = _fallbackClient ??= _fallbackFactory();
    if (connectionTimeout != null) client.connectionTimeout = connectionTimeout;
    return client;
  }

  /// Closes the fallback client only if it was ever created.
  void closeFallback({required bool force}) =>
      _fallbackClient?.close(force: force);
}
