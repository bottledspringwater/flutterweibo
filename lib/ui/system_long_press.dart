import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier, visibleForTesting;
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/services.dart' show MethodChannel;

/// Queries and holds the host platform's default long-press timeout.
abstract final class SystemLongPressTimeout {
  static const _channel = MethodChannel('weibo/device_info');
  static final _duration = ValueNotifier<Duration>(kLongPressTimeout);

  static ValueListenable<Duration> get duration => _duration;
  static Duration get current => _duration.value;

  static Future<Duration> load() async {
    try {
      final ms = await _channel.invokeMethod<int>('longPressTimeoutMs');
      if (ms != null && ms > 0) {
        final clamped = ms.clamp(100, 5000);
        _duration.value = Duration(milliseconds: clamped);
      }
    } catch (_) {
      // Keep the current duration (defaulting to kLongPressTimeout) when unavailable.
    }
    return _duration.value;
  }

  @visibleForTesting
  static void resetForTest({Duration duration = kLongPressTimeout}) {
    _duration.value = duration;
  }
}
