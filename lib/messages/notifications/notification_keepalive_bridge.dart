import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class KeepAliveStatus {
  const KeepAliveStatus({
    required this.running,
    required this.hasAutoStart,
    this.nextCheckAtMs,
    this.lastCheckAtMs,
    this.lastTrigger,
  });

  final bool running, hasAutoStart;
  final int? nextCheckAtMs, lastCheckAtMs;
  final String? lastTrigger;
}

class KeepAliveTickResult {
  const KeepAliveTickResult({
    this.notificationsSubmitted = 0,
    required this.nextDelayMs,
    required this.stopService,
    required this.cooldownUntilMs,
    required this.rateLimitedUntilMs,
  });

  final int notificationsSubmitted;
  final int nextDelayMs, cooldownUntilMs, rateLimitedUntilMs;
  final bool stopService;

  Map<String, Object> toMap() => {
        'notificationsSubmitted': notificationsSubmitted,
        'nextDelayMs': nextDelayMs,
        'stopService': stopService,
        'cooldownUntilMs': cooldownUntilMs,
        'rateLimitedUntilMs': rateLimitedUntilMs,
      };
}

class NotificationKeepAliveBridge {
  NotificationKeepAliveBridge({
    MethodChannel channel = const MethodChannel('weibo/notification_keepalive'),
  }) : _channel = channel;

  static final instance = NotificationKeepAliveBridge();
  final MethodChannel _channel;

  bool get supportsKeepAlive =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> sync({
    required bool enabled,
    required bool active,
    required String title,
    required String subtitle,
    required bool appInForeground,
  }) async {
    if (!supportsKeepAlive) return false;
    try {
      return await _channel.invokeMethod<bool>('sync', {
            // Native persists the eligibility to run the service on restart.
            'enabled': enabled && active,
            'active': active,
            'title': title,
            'subtitle': subtitle,
            'appInForeground': appInForeground,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> setAppForeground(bool active) async {
    if (!supportsKeepAlive) return;
    await _channel.invokeMethod<void>('setAppForeground', active);
  }

  Future<void> stop() async {
    if (!supportsKeepAlive) return;
    await _channel.invokeMethod<void>('stop');
  }

  Future<KeepAliveStatus> getStatus() async {
    const stopped = KeepAliveStatus(running: false, hasAutoStart: false);
    if (!supportsKeepAlive) return stopped;
    try {
      final status =
          await _channel.invokeMapMethod<String, Object?>('getStatus');
      if (status == null) return stopped;
      final nextCheck = status['nextCheckAtWallMs'] ?? status['nextCheckAtMs'];
      final lastCheck = status['lastCheckAtWallMs'] ?? status['lastCheckAtMs'];
      final trigger = status['lastTrigger'];
      return KeepAliveStatus(
          running: (status['isRunning'] ?? status['running']) == true,
          hasAutoStart:
              (status['hasAutoStartSettings'] ?? status['hasAutoStart']) ==
                  true,
          nextCheckAtMs: nextCheck is int ? nextCheck : null,
          lastCheckAtMs: lastCheck is int ? lastCheck : null,
          lastTrigger: trigger is String ? trigger : null);
    } on MissingPluginException {
      return stopped;
    }
  }

  Future<bool> openAutoStartSettings() async {
    if (!supportsKeepAlive) return false;
    try {
      final result =
          await _channel.invokeMethod<Object?>('openAutoStartSettings');
      return result == true || result == 'oem';
    } on MissingPluginException {
      return false;
    }
  }

  void setTickHandler(
      Future<KeepAliveTickResult> Function(String trigger)? handler) {
    if (!supportsKeepAlive) return;
    _channel.setMethodCallHandler(handler == null
        ? null
        : (call) async {
            if (call.method != 'onKeepAliveTick')
              throw MissingPluginException();
            final args = call.arguments;
            final trigger = args is Map ? args['trigger'] : args;
            return (await handler(trigger is String ? trigger : 'unknown'))
                .toMap();
          });
  }
}
