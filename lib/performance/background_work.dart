import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

const largeJsonThreshold = 16 * 1024;

void configurePlatformImageCache({ImageCache? imageCache}) {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  final cache = imageCache ?? PaintingBinding.instance.imageCache;
  cache.maximumSizeBytes = 80 << 20;
  cache.maximumSize = 400;
}

// Widget tests use a fake clock and can't pump work from another isolate.
bool get useBackgroundWork {
  var enabled = true;
  assert(() {
    try {
      enabled =
          !WidgetsBinding.instance.runtimeType.toString().contains('Test');
    } on FlutterError {
      enabled = false;
    }
    return true;
  }());
  return enabled;
}

FutureOr<R> decodeInBackground<T, R>(
  T input,
  R Function(T) decode, {
  required bool large,
}) =>
    large && useBackgroundWork
        ? Isolate.run(() => decode(input))
        : decode(input);

Timer? scheduleStartupTask(Duration delay, VoidCallback task,
    {bool allowSynchronousFallback = true}) {
  if (allowSynchronousFallback && !useBackgroundWork) {
    task();
    return null;
  }
  return Timer(delay, () {
    unawaited(SchedulerBinding.instance.scheduleTask(task, Priority.idle));
  });
}

/// A foreground cycle owns both delayed timers and any work already queued at idle.
class ForegroundResumeWork {
  final _timers = <Timer>[];
  int _cycle = 0;

  void start({
    required VoidCallback recheck,
    required VoidCallback unread,
    required VoidCallback notificationSettings,
    required VoidCallback discoverBoards,
  }) {
    cancel();
    final cycle = _cycle;
    for (final (milliseconds, work) in [
      (900, recheck),
      (1500, unread),
      (2100, notificationSettings),
      (2700, discoverBoards),
    ]) {
      _timers.add(scheduleStartupTask(Duration(milliseconds: milliseconds), () {
        if (cycle == _cycle) work();
      }, allowSynchronousFallback: false)!);
    }
  }

  void cancel() {
    _cycle++;
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
  }
}
