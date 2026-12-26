import 'dart:async';

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/media_viewer_surface.dart';
import 'package:flutterweibo/feed/video/video_gesture_overlays.dart';
import 'package:flutterweibo/feed/video/video_playback_core.dart';
import 'package:flutterweibo/ui/app_ui.dart';

mixin VideoGestureLayer on VideoPlaybackCore {
  void restoreBrightness() {
    if (_brightnessAdjusted) {
      _brightnessAdjusted = false;
      unawaited(MediaSystemControl.restoreScreenBrightness());
    }
  }

  static const _boostHoldDuration = Duration(milliseconds: 320);
  static const _doubleTapWindow = Duration(milliseconds: 220);
  static const _multiTapSeekWindow = Duration(milliseconds: 650);
  static const _boostLockDistance = 56.0;
  static const _boostLockReleaseDistance = 36.0;
  static const _boostLockedHudDuration = Duration(milliseconds: 1400);
  double _brightness = 0.5;
  double _volume = 0.5;
  double _preLockSpeed = 1.0;
  bool _brightnessAdjusted = false;
  bool _boosting = false;
  bool _boostLockArmed = false;
  bool _boostLocked = false;
  bool _boostLockedHud = false;
  bool _controlsWereVisibleBeforeBoost = false;
  bool _resumePauseAfterBoost = false;
  int _boostSessionId = 0;
  VideoGestureEdge? _dragEdge, _levelHud, _seekHud, _pendingTapEdge;
  bool _hasPendingTap = false;
  bool _seekStreakActive = false;
  int _seekAccumulatedSeconds = 0;
  Duration? _seekTargetPosition;
  bool _seekInFlight = false;
  Duration? _queuedSeekTarget;
  VideoPlayerController? _queuedSeekPlayer;
  double _dragLevel = 0.5;
  int _seekGeneration = 0, _levelGeneration = 0;
  Timer? _hudTimer;
  Timer? _pendingTapTimer;
  Timer? _boostLockedHudTimer;
  @override
  bool get isGestureActive => _boosting || _dragEdge != null;
  bool get isBoostLocked => _boostLocked;
  bool get _canLockBoost => _boosting && baseSpeed != 2.0;

  VideoGestureEdge? _edge(double x, double width) {
    if (x < width * .32) return VideoGestureEdge.left;
    if (x >= width * .68) return VideoGestureEdge.right;
    return null;
  }

  @override
  void clearGestureState() {
    _hudTimer?.cancel();
    _hudTimer = null;
    _pendingTapTimer?.cancel();
    _pendingTapTimer = null;
    _hasPendingTap = false;
    _pendingTapEdge = null;
    _boostLockedHudTimer?.cancel();
    _boostLockedHudTimer = null;
    _seekGeneration++;
    _seekInFlight = false;
    _boostSessionId++;
    _boosting = false;
    _boostLockArmed = false;
    _boostLocked = false;
    _boostLockedHud = false;
    _controlsWereVisibleBeforeBoost = false;
    _resumePauseAfterBoost = false;
    _seekStreakActive = false;
    _seekAccumulatedSeconds = 0;
    _seekTargetPosition = null;
    _queuedSeekTarget = null;
    _queuedSeekPlayer = null;
    _dragEdge = _levelHud = _seekHud = null;
  }

  void _hideHudAfter(Duration delay) {
    _hudTimer?.cancel();
    _hudTimer = Timer(delay, () {
      _hudTimer = null;
      if (!mounted) return;
      update(() {
        _levelHud = null;
        _seekHud = null;
        _seekStreakActive = false;
        _seekAccumulatedSeconds = 0;
        _seekTargetPosition = null;
      });
    });
  }

  void _cancelPendingTap() {
    _pendingTapTimer?.cancel();
    _pendingTapTimer = null;
    _hasPendingTap = false;
    _pendingTapEdge = null;
  }

  void _resetSeekStreak() {
    _seekStreakActive = false;
    _seekAccumulatedSeconds = 0;
    _seekTargetPosition = null;
    _seekHud = null;
  }

  Future<void> syncHardwareLevels() async {
    final generation = ++_levelGeneration;
    final results = await Future.wait([
      MediaSystemControl.getScreenBrightness(),
      MediaSystemControl.getSystemVolume(),
    ]);
    if (!mounted || generation != _levelGeneration) return;
    if (results[0] case final b? when _dragEdge != VideoGestureEdge.left) {
      _brightness = b;
    }
    if (results[1] case final v? when _dragEdge != VideoGestureEdge.right) {
      _volume = v;
    }
  }

  void _boostSpeed() {
    if (!gesturesEnabled || isLive) return;
    final player = playerController;
    if (player == null || !canPlay || viewerChrome.isMultitouchSequence) return;
    _cancelPendingTap();
    _boostLockedHudTimer?.cancel();
    _boostLockedHudTimer = null;
    final sessionId = ++_boostSessionId;
    final wasPaused = !player.value.isPlaying;
    final controlsWereVisible = viewerChrome.controlsVisible;
    update(() {
      _boosting = true;
      _boostLockArmed = false;
      _boostLockedHud = false;
      _resumePauseAfterBoost = wasPaused;
      _controlsWereVisibleBeforeBoost = controlsWereVisible;
      _resetSeekStreak();
    });
    if (controlsWereVisible) {
      viewerChrome.hideControls();
    }
    unawaited(AppHaptics.medium(context));
    unawaited(applyVideoChange(() => player.setPlaybackSpeed(2)));
    if (wasPaused) {
      unawaited(() async {
        await toggle();
        if (mounted &&
            _boostSessionId != sessionId &&
            !_boosting &&
            !_boostLocked &&
            playerController == player &&
            player.value.isPlaying) {
          await applyVideoChange(() => player.pause());
          if (mounted && playerController == player && !handedOffToFloating) {
            syncKeepScreenOn();
            syncNowPlaying(force: true);
          }
        }
      }());
    }
    syncControlsAutoHide();
  }

  void _updateBoostLock(LongPressMoveUpdateDetails details) {
    if (!_canLockBoost ||
        !gesturesEnabled ||
        viewerChrome.isMultitouchSequence) {
      return;
    }
    final upward = -details.offsetFromOrigin.dy;
    final horizontal = details.offsetFromOrigin.dx.abs();
    if (!_boostLockArmed &&
        upward >= _boostLockDistance &&
        upward >= horizontal * .75) {
      update(() => _boostLockArmed = true);
      unawaited(AppHaptics.selection(context));
    } else if (_boostLockArmed &&
        (upward < _boostLockReleaseDistance || upward < horizontal * .5)) {
      update(() => _boostLockArmed = false);
    }
  }

  void endBoost({bool allowLock = false}) {
    if (!_boosting) return;
    final restoreControls = _controlsWereVisibleBeforeBoost;
    _controlsWereVisibleBeforeBoost = false;
    if (allowLock && _boostLockArmed && baseSpeed != 2.0) {
      _boostLockedHudTimer?.cancel();
      _resumePauseAfterBoost = false;
      update(() {
        _preLockSpeed = baseSpeed;
        _boosting = false;
        _boostLockArmed = false;
        baseSpeed = 2.0;
        _boostLocked = true;
        _boostLockedHud = true;
      });
      unawaited(AppHaptics.light(context));
      if (restoreControls) {
        viewerChrome.showControls();
      }
      syncNowPlaying(force: true);
      _boostLockedHudTimer = Timer(_boostLockedHudDuration, () {
        _boostLockedHudTimer = null;
        if (mounted) update(() => _boostLockedHud = false);
      });
      syncControlsAutoHide(reset: true);
      return;
    }
    _boostSessionId++;
    final shouldPause = _resumePauseAfterBoost;
    _resumePauseAfterBoost = false;
    update(() {
      _boosting = false;
      _boostLockArmed = false;
    });
    if (playerController case final player?) {
      unawaited(applyVideoChange(() => player.setPlaybackSpeed(baseSpeed)));
      if (shouldPause) {
        unawaited(applyVideoChange(() => player.pause()).then((_) {
          if (mounted && playerController == player && !handedOffToFloating) {
            syncKeepScreenOn();
            syncAutoPip();
            syncNowPlaying(force: true);
          }
        }));
      }
    }
    if (restoreControls || shouldPause) {
      viewerChrome.showControls();
    }
    syncControlsAutoHide(reset: true);
  }

  Future<void> restorePreLockSpeed() async {
    if (!mounted || !_boostLocked) return;
    final generation = _boostSessionId;
    final targetSpeed = _preLockSpeed == 2.0 ? 1.0 : _preLockSpeed;
    _boostLockedHudTimer?.cancel();
    _boostLockedHudTimer = null;
    update(() {
      baseSpeed = targetSpeed;
      _boostLocked = false;
      _boostLockedHud = false;
    });
    unawaited(AppHaptics.selection(context));
    if (playerController case final player? when !_boosting) {
      await applyVideoChange(() => player.setPlaybackSpeed(baseSpeed));
    }
    if (mounted && generation == _boostSessionId && !handedOffToFloating) {
      syncNowPlaying(force: true);
      syncControlsAutoHide(reset: true);
    }
  }

  void _dispatchSeek(VideoPlayerController player, Duration target) {
    if (_seekInFlight) {
      _queuedSeekTarget = target;
      _queuedSeekPlayer = player;
      return;
    }
    final generation = _seekGeneration;
    _seekInFlight = true;
    unawaited(() async {
      try {
        await applyVideoChange(() => player.seekTo(target));
        while (mounted &&
            generation == _seekGeneration &&
            _queuedSeekTarget != null) {
          final nextTarget = _queuedSeekTarget!;
          final nextPlayer = _queuedSeekPlayer;
          _queuedSeekTarget = null;
          _queuedSeekPlayer = null;
          if (nextPlayer == null || nextPlayer != playerController) break;
          await applyVideoChange(() => nextPlayer.seekTo(nextTarget));
        }
      } finally {
        if (generation == _seekGeneration) {
          _seekInFlight = false;
          _queuedSeekTarget = null;
          _queuedSeekPlayer = null;
        }
      }
    }());
  }

  void _triggerSeekStep(
    VideoGestureEdge edge, {
    required bool isStreakContinuation,
  }) {
    final player = playerController;
    if (player == null || !canPlay || viewerChrome.isMultitouchSequence) return;
    final value = player.value;
    final delta = Duration(seconds: edge == VideoGestureEdge.left ? -10 : 10);
    final basePosition = _seekTargetPosition ?? value.position;
    final micros = (basePosition + delta)
        .inMicroseconds
        .clamp(0, value.duration.inMicroseconds);
    final target = Duration(microseconds: micros);
    final nextSeconds =
        isStreakContinuation ? _seekAccumulatedSeconds + 10 : 10;
    update(() {
      _seekStreakActive = true;
      _seekHud = edge;
      _seekAccumulatedSeconds = nextSeconds;
      _seekTargetPosition = target;
      _levelHud = null;
    });
    _hideHudAfter(_multiTapSeekWindow);
    syncControlsAutoHide(reset: true);
    unawaited(
      isStreakContinuation
          ? AppHaptics.selection(context)
          : AppHaptics.light(context),
    );
    _dispatchSeek(player, target);
  }

  void _handleSurfaceTapUp(TapUpDetails details, double width) {
    if (_boosting || _dragEdge != null || viewerChrome.isMultitouchSequence) {
      _cancelPendingTap();
      return;
    }
    final edge = _edge(details.localPosition.dx, width);
    if (_seekStreakActive) {
      if (edge != null && edge == _seekHud && !isLive && gesturesEnabled) {
        _cancelPendingTap();
        _triggerSeekStep(edge, isStreakContinuation: true);
        return;
      }
      _hudTimer?.cancel();
      _hudTimer = null;
      update(_resetSeekStreak);
    }
    if (_hasPendingTap) {
      final matchesSameZone = _pendingTapEdge == edge;
      _cancelPendingTap();
      if (matchesSameZone) {
        if (edge == null || isLive) {
          unawaited(AppHaptics.selection(context));
          unawaited(toggle());
          return;
        }
        if (gesturesEnabled) {
          _triggerSeekStep(edge, isStreakContinuation: false);
          return;
        }
      }
    }
    _pendingTapEdge = edge;
    _hasPendingTap = true;
    _pendingTapTimer?.cancel();
    _pendingTapTimer = Timer(_doubleTapWindow, () {
      _pendingTapTimer = null;
      _hasPendingTap = false;
      _pendingTapEdge = null;
      if (mounted &&
          canPlay &&
          isRouteTicking &&
          !handedOffToFloating &&
          !webFallbackOpen) {
        viewerChrome.toggleControls();
      }
    });
  }

  void _startLevelDrag(VideoGestureEdge? edge) {
    _cancelPendingTap();
    if (!gesturesEnabled) {
      _dragEdge = null;
      return;
    }
    final generation = ++_levelGeneration;
    _dragEdge = edge;
    if (edge == null) return;
    syncControlsAutoHide();
    final isLeft = edge == VideoGestureEdge.left;
    _dragLevel = isLeft ? _brightness : _volume;
    // Refresh from real hardware so the first drag aligns with actual OS level.
    final readLevel = isLeft
        ? MediaSystemControl.getScreenBrightness
        : MediaSystemControl.getSystemVolume;
    unawaited(readLevel().then((live) {
      if (!mounted ||
          generation != _levelGeneration ||
          live == null ||
          _dragEdge != edge ||
          _levelHud != null) {
        return;
      }
      if (isLeft) {
        _brightness = live;
      } else {
        _volume = live;
      }
      _dragLevel = live;
    }));
  }

  void _changeLevel(double delta, double height) {
    if (!gesturesEnabled) return;
    final edge = _dragEdge;
    final player = playerController;
    if (player == null ||
        edge == null ||
        !canPlay ||
        viewerChrome.isMultitouchSequence) return;
    final left = edge == VideoGestureEdge.left;
    _dragLevel =
        (_dragLevel - delta / (height * .65)).clamp(left ? .01 : 0.0, 1.0);
    _hudTimer?.cancel();
    _hudTimer = null;
    update(() {
      _levelHud = edge;
      _seekHud = null;
      if (left) {
        _brightness = _dragLevel;
        _brightnessAdjusted = true;
      } else {
        _volume = _dragLevel;
        if (muted && _volume > 0) {
          muted = false;
          unawaited(applyMute(player, false));
        }
      }
    });
    if (left) {
      unawaited(MediaSystemControl.setScreenBrightness(_brightness));
    } else {
      unawaited(MediaSystemControl.setSystemVolume(_volume));
    }
  }

  void finishLevelDrag() {
    if (_dragEdge == null) return;
    _dragEdge = null;
    syncControlsAutoHide(reset: true);
    if (_levelHud != null) _hideHudAfter(const Duration(milliseconds: 600));
  }

  Widget gestureSurface(VideoPlayerValue value,
          {required Widget canvas, required WidgetBuilder centerPlayButton}) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth, height = constraints.maxHeight;
          final gesturesOn = gesturesEnabled;
          return Stack(fit: StackFit.expand, children: [
            MediaViewerGestureRegion(
              controller: viewerChrome,
              canDismiss: (start, size) =>
                  !gesturesOn ||
                  (!_boosting && _edge(start.dx, size.width) == null),
              child: AppLongPressDetector(
                behavior: HitTestBehavior.opaque,
                duration: _boostHoldDuration,
                onLongPressStart: gesturesOn ? (_) => _boostSpeed() : null,
                onLongPressMoveUpdate: gesturesOn ? _updateBoostLock : null,
                onLongPressEnd:
                    gesturesOn ? (_) => endBoost(allowLock: true) : null,
                onLongPressCancel: gesturesOn ? () => endBoost() : null,
                child: Stack(fit: StackFit.expand, children: [
                  GestureDetector(
                    key: const ValueKey('video-gesture-surface'),
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (details) => _handleSurfaceTapUp(details, width),
                    dragStartBehavior: DragStartBehavior.down,
                    onVerticalDragStart: gesturesOn
                        ? (event) => _startLevelDrag(
                            _edge(event.localPosition.dx, width))
                        : null,
                    onVerticalDragUpdate: gesturesOn
                        ? (event) =>
                            _changeLevel(event.primaryDelta ?? 0, height)
                        : null,
                    onVerticalDragEnd:
                        gesturesOn ? (_) => finishLevelDrag() : null,
                    onVerticalDragCancel: gesturesOn ? finishLevelDrag : null,
                    child: canvas,
                  ),
                  if (!value.isPlaying && !value.isBuffering && !boosting)
                    Center(
                      child: MediaViewerControlRegion(
                        controller: viewerChrome,
                        child: centerPlayButton(context),
                      ),
                    ),
                  IgnorePointer(
                    child: VideoGestureHud(
                      boosting: _boosting,
                      canLockBoost: _canLockBoost,
                      boostLockArmed: _boostLockArmed,
                      seekHud: _seekHud,
                      seekAccumulatedSeconds: _seekAccumulatedSeconds,
                      levelHud: _levelHud,
                      brightness: _brightness,
                      volume: _volume,
                      strings: strings,
                    ),
                  ),
                ]),
              ),
            ),
            VideoBoostOverlay(
              viewerChrome: viewerChrome,
              boostLocked: _boostLocked,
              boostLockedHud: _boostLockedHud,
              boosting: _boosting,
              preLockSpeed: _preLockSpeed,
              strings: strings,
              speedLabel: speedLabel,
              onRestoreSpeed: restorePreLockSpeed,
            ),
          ]);
        },
      );

  void clearBoostFeedback() {
    _boostLockedHudTimer?.cancel();
    _boostLockedHudTimer = null;
    _boostLocked = false;
    _boostLockedHud = false;
  }

  bool get boosting => _boosting;
}
