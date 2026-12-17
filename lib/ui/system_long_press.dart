import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, visibleForTesting;
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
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

/// Recognizes holds without adding a press animation or platform feedback.
class AppLongPressDetector extends StatelessWidget {
  const AppLongPressDetector({
    super.key,
    required this.child,
    this.behavior,
    this.onTap,
    this.onLongPress,
    this.onLongPressStart,
    this.onLongPressMoveUpdate,
    this.onLongPressEnd,
    this.onLongPressCancel,
    this.duration,
  });

  final Widget child;
  final HitTestBehavior? behavior;
  final VoidCallback? onTap, onLongPress, onLongPressCancel;
  final GestureLongPressStartCallback? onLongPressStart;
  final GestureLongPressMoveUpdateCallback? onLongPressMoveUpdate;
  final GestureLongPressEndCallback? onLongPressEnd;
  final Duration? duration;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Duration>(
        valueListenable: SystemLongPressTimeout.duration,
        child: child,
        builder: (context, timeout, child) {
          final effective = duration ?? timeout;
          return RawGestureDetector(
            key: ValueKey(effective),
            behavior: behavior,
            gestures: {
              if (onTap != null)
                TapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                        TapGestureRecognizer.new, (r) => r.onTap = onTap),
              if (onLongPress != null || onLongPressStart != null)
                LongPressGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                            LongPressGestureRecognizer>(
                        () => LongPressGestureRecognizer(duration: effective),
                        (r) {
                  r
                    ..onLongPress = onLongPress
                    ..onLongPressStart = onLongPressStart
                    ..onLongPressMoveUpdate = onLongPressMoveUpdate
                    ..onLongPressEnd = onLongPressEnd
                    ..onLongPressCancel = onLongPressCancel;
                }),
            },
            child: child,
          );
        },
      );
}
