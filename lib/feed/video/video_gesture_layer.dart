import 'dart:async';

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../ui/app_ui.dart';
import '../media_system_control.dart';
import '../media_viewer_surface.dart';

import 'video_playback_core.dart';

enum _VideoEdge { left, right }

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
  _VideoEdge? _dragEdge, _levelHud, _seekHud, _pendingTapEdge;
  bool _hasPendingTap = false;
  bool _seekStreakActive = false;
  int _seekAccumulatedSeconds = 0;
  Duration? _seekTargetPosition;
  bool _seekInFlight = false;
  Duration? _queuedSeekTarget;
  VideoPlayerController? _queuedSeekPlayer;
  double _dragLevel = 0.5;
  Timer? _hudTimer;
  Timer? _pendingTapTimer;
  Timer? _boostLockedHudTimer;
  @override
  bool get isGestureActive => _boosting || _dragEdge != null;
  bool get isBoostLocked => _boostLocked;
  bool get _canLockBoost => _boosting && baseSpeed != 2.0;
  _VideoEdge? _edge(double x, double width) {
    if (x < width * .32) return _VideoEdge.left;
    if (x >= width * .68) return _VideoEdge.right;
    return null;
  }

  @override
  void clearGestureState() {
    _hudTimer?.cancel();
    _pendingTapTimer?.cancel();
    _pendingTapTimer = null;
    _hasPendingTap = false;
    _pendingTapEdge = null;
    _boostLockedHudTimer?.cancel();
    _boostLockedHudTimer = null;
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
    final results = await Future.wait([
      MediaSystemControl.getScreenBrightness(),
      MediaSystemControl.getSystemVolume(),
    ]);
    if (!mounted) return;
    if (results[0] case final b? when _dragEdge != _VideoEdge.left) {
      _brightness = b;
    }
    if (results[1] case final v? when _dragEdge != _VideoEdge.right) {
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
          if (mounted) {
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
          if (mounted) {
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
    if (!_boostLocked) return;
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
    if (mounted) {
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
    _seekInFlight = true;
    unawaited(() async {
      try {
        await applyVideoChange(() => player.seekTo(target));
        while (mounted && _queuedSeekTarget != null) {
          final nextTarget = _queuedSeekTarget!;
          final nextPlayer = _queuedSeekPlayer;
          _queuedSeekTarget = null;
          _queuedSeekPlayer = null;
          if (nextPlayer == null || nextPlayer != playerController) break;
          await applyVideoChange(() => nextPlayer.seekTo(nextTarget));
        }
      } finally {
        _seekInFlight = false;
        _queuedSeekTarget = null;
        _queuedSeekPlayer = null;
      }
    }());
  }

  void _triggerSeekStep(
    _VideoEdge edge, {
    required bool isStreakContinuation,
  }) {
    final player = playerController;
    if (player == null || !canPlay || viewerChrome.isMultitouchSequence) return;
    final value = player.value;
    final delta = Duration(seconds: edge == _VideoEdge.left ? -10 : 10);
    final basePosition = _seekTargetPosition ?? value.position;
    final micros = (basePosition + delta)
        .inMicroseconds
        .clamp(0, value.duration.inMicroseconds);
    final target = Duration(microseconds: micros);
    final nextSeconds = isStreakContinuation ? _seekAccumulatedSeconds + 10 : 10;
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
      if (edge != null &&
          edge == _seekHud &&
          !isLive &&
          gesturesEnabled) {
        _cancelPendingTap();
        _triggerSeekStep(edge, isStreakContinuation: true);
        return;
      }
      _hudTimer?.cancel();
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
      if (mounted) {
        viewerChrome.toggleControls();
      }
    });
  }

  void _startLevelDrag(_VideoEdge? edge) {
    _cancelPendingTap();
    if (!gesturesEnabled) {
      _dragEdge = null;
      return;
    }
    _dragEdge = edge;
    if (edge == null) return;
    syncControlsAutoHide();
    _dragLevel = edge == _VideoEdge.left ? _brightness : _volume;
    // Refresh from real hardware so the first drag aligns with actual OS level.
    if (edge == _VideoEdge.left) {
      unawaited(MediaSystemControl.getScreenBrightness().then((live) {
        if (mounted &&
            live != null &&
            _dragEdge == _VideoEdge.left &&
            _levelHud == null) {
          _brightness = live;
          _dragLevel = live;
        }
      }));
    } else {
      unawaited(MediaSystemControl.getSystemVolume().then((live) {
        if (mounted &&
            live != null &&
            _dragEdge == _VideoEdge.right &&
            _levelHud == null) {
          _volume = live;
          _dragLevel = live;
        }
      }));
    }
  }

  void _changeLevel(double delta, double height) {
    if (!gesturesEnabled) return;
    final edge = _dragEdge;
    final player = playerController;
    if (player == null ||
        edge == null ||
        !canPlay ||
        viewerChrome.isMultitouchSequence) return;
    final left = edge == _VideoEdge.left;
    _dragLevel =
        (_dragLevel - delta / (height * .65)).clamp(left ? .01 : 0.0, 1.0);
    _hudTimer?.cancel();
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
                        ? (event) =>
                            _startLevelDrag(_edge(event.localPosition.dx, width))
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
                  IgnorePointer(child: _gestureHud()),
                ]),
              ),
            ),
            _interactiveBoostOverlay(),
          ]);
        },
      );

  Widget _interactiveBoostOverlay() => ListenableBuilder(
        listenable: viewerChrome,
        builder: (context, _) {
          final showRestore = viewerChrome.showsControls &&
              _boostLocked &&
              !_boostLockedHud &&
              !_boosting;
          if (!(_boostLockedHud && !_boosting) && !showRestore) {
            return const SizedBox.shrink();
          }
          final top = MediaQuery.paddingOf(context).top + kToolbarHeight + 12;
          return Positioned(
            top: top,
            left: 12,
            right: 12,
            child: Center(
              child: MediaViewerControlRegion(
                controller: viewerChrome,
                child: _boostLockedHud
                    ? AppPressable(
                        key: const ValueKey('video-boost-locked-hud'),
                        borderRadius: BorderRadius.circular(24),
                        onPressed: () => unawaited(restorePreLockSpeed()),
                        child: _hudPill(Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.lock_rounded,
                                color: Colors.white, size: 16),
                            const SizedBox(width: 6),
                            Text(
                              strings.videoSpeedBoostLocked,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white),
                            ),
                          ],
                        )),
                      )
                    : AppPressable(
                        key: const ValueKey('video-boost-restore-pill'),
                        borderRadius: BorderRadius.circular(24),
                        onPressed: () => unawaited(restorePreLockSpeed()),
                        child: _hudPill(Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.replay_rounded,
                                color: Colors.white, size: 16),
                            const SizedBox(width: 6),
                            Text(
                              strings.videoSpeedRestore(
                                  speedLabel(_preLockSpeed == 2.0 ? 1.0 : _preLockSpeed)),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white),
                            ),
                          ],
                        )),
                      ),
              ),
            ),
          );
        },
      );

  Widget _boostLockHintPill() {
    final armed = _boostLockArmed;
    final disableAnimations = appReduceMotion(context);
    return AnimatedContainer(
      key: const ValueKey('video-boost-lock-hint'),
      duration:
          disableAnimations ? Duration.zero : const Duration(milliseconds: 140),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: armed
            ? Theme.of(context).colorScheme.primary
            : Colors.black.withValues(alpha: .56),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: armed ? Colors.transparent : Colors.white24,
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            armed ? Icons.lock_rounded : Icons.keyboard_arrow_up_rounded,
            color: armed ? Colors.white : Colors.white70,
            size: armed ? 15 : 16,
          ),
          const SizedBox(width: 4),
          Text(
            armed
                ? strings.videoSpeedBoostReleaseToLock
                : strings.videoSpeedBoostSlideUpToLock,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: armed ? Colors.white : Colors.white70,
              fontSize: 12,
              fontWeight: armed ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }

  Widget _gestureHud() => Stack(children: [
        if (_boosting)
          Positioned(
            top: MediaQuery.paddingOf(context).top + kToolbarHeight + 12,
            left: 12,
            right: 12,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  KeyedSubtree(
                    key: const ValueKey('video-boost-hud'),
                    child: _hudPill(Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.fast_forward_rounded,
                            color: Colors.white, size: 18),
                        const SizedBox(width: 6),
                        Text(
                          strings.videoSpeedBoost,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                    )),
                  ),
                  if (_canLockBoost) ...[
                    const SizedBox(height: 8),
                    _boostLockHintPill(),
                  ],
                ],
              ),
            ),
          ),
        if (_seekHud case final edge?)
          Align(
            alignment: Alignment(edge == _VideoEdge.left ? -.65 : .65, 0),
            child: KeyedSubtree(
              key: const ValueKey('video-seek-hud'),
              child: _hudPill(Row(
                mainAxisSize: MainAxisSize.min,
                children: edge == _VideoEdge.left
                    ? [
                        const Icon(Icons.fast_rewind_rounded,
                            color: Colors.white, size: 18),
                        const SizedBox(width: 6),
                        Text(
                          strings.videoSeekBackwardSeconds(
                              _seekAccumulatedSeconds),
                          style: const TextStyle(
                            color: Colors.white,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ]
                    : [
                        Text(
                          strings.videoSeekForwardSeconds(
                              _seekAccumulatedSeconds),
                          style: const TextStyle(
                            color: Colors.white,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(Icons.fast_forward_rounded,
                            color: Colors.white, size: 18),
                      ],
              )),
            ),
          ),
        if (_levelHud case final edge?)
          Align(
            alignment: Alignment(edge == _VideoEdge.left ? -.9 : .9, 0),
            child: _levelIndicator(edge),
          ),
      ]);

  Widget _hudPill(Widget child) => DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: .72),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: child,
        ),
      );

  Widget _levelIndicator(_VideoEdge edge) {
    final left = edge == _VideoEdge.left;
    final label = left ? strings.videoBrightness : strings.videoVolume;
    final level = left ? _brightness : _volume;
    return Semantics(
      label: label,
      value: '${(level * 100).round()}%',
      child: _hudPill(Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 6,
          height: 65,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: ColoredBox(
              color: Colors.white30,
              child: FractionallySizedBox(
                heightFactor: level.clamp(0.0, 1.0),
                alignment: Alignment.bottomCenter,
                child: const ColoredBox(color: Colors.white),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Icon(
          left
              ? Icons.brightness_6_outlined
              : (level <= 0.01
                  ? Icons.volume_off_outlined
                  : Icons.volume_up_outlined),
          color: Colors.white,
          size: 20,
        ),
      ])),
    );
  }

  void clearBoostFeedback() {
    _boostLockedHudTimer?.cancel();
    _boostLockedHudTimer = null;
    _boostLocked = false;
    _boostLockedHud = false;
  }

  bool get boosting => _boosting;
}
