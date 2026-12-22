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

  static const _boostLockDistance = 56.0;
  static const _boostLockReleaseDistance = 36.0;
  static const _boostLockedHudDuration = Duration(milliseconds: 1400);
  double _brightness = 0.5;
  double _volume = 0.5;
  bool _brightnessAdjusted = false;
  bool _boosting = false;
  bool _boostLockArmed = false;
  bool _boostLockedHud = false;
  _VideoEdge? _dragEdge, _levelHud, _seekHud;
  double _dragLevel = 0.5;
  Timer? _hudTimer;
  Timer? _boostLockedHudTimer;
  @override
  bool get isGestureActive => _boosting || _dragEdge != null;
  bool get _canLockBoost => _boosting && baseSpeed != 2.0;
  _VideoEdge? _edge(double x, double width) {
    if (x < width * .35) return _VideoEdge.left;
    if (x >= width * .65) return _VideoEdge.right;
    return null;
  }

  @override
  void clearGestureState() {
    _hudTimer?.cancel();
    _boostLockedHudTimer?.cancel();
    _boostLockedHudTimer = null;
    _boosting = false;
    _boostLockArmed = false;
    _boostLockedHud = false;
    _dragEdge = _levelHud = _seekHud = null;
  }

  void _hideHudAfter(Duration delay) {
    _hudTimer?.cancel();
    _hudTimer = Timer(delay, () {
      if (mounted) update(() => _levelHud = _seekHud = null);
    });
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
    _boostLockedHudTimer?.cancel();
    _boostLockedHudTimer = null;
    update(() {
      _boosting = true;
      _boostLockArmed = false;
      _boostLockedHud = false;
    });
    unawaited(AppHaptics.medium(context));
    unawaited(applyVideoChange(() => player.setPlaybackSpeed(2)));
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
    if (allowLock && _boostLockArmed && baseSpeed != 2.0) {
      _boostLockedHudTimer?.cancel();
      update(() {
        _boosting = false;
        _boostLockArmed = false;
        baseSpeed = 2.0;
        _boostLockedHud = true;
      });
      unawaited(AppHaptics.light(context));
      syncNowPlaying(force: true);
      _boostLockedHudTimer = Timer(_boostLockedHudDuration, () {
        if (mounted) update(() => _boostLockedHud = false);
      });
      syncControlsAutoHide(reset: true);
      return;
    }
    update(() {
      _boosting = false;
      _boostLockArmed = false;
    });
    if (playerController case final player?) {
      unawaited(applyVideoChange(() => player.setPlaybackSpeed(baseSpeed)));
    }
    syncControlsAutoHide(reset: true);
  }

  void _seek(_VideoEdge? edge) {
    if (edge == null || isLive) {
      unawaited(toggle());
      return;
    }
    if (!gesturesEnabled) return;
    final player = playerController;
    if (player == null || !canPlay || viewerChrome.isMultitouchSequence) return;
    final value = player.value;
    final delta = Duration(seconds: edge == _VideoEdge.left ? -10 : 10);
    final micros = (value.position + delta)
        .inMicroseconds
        .clamp(0, value.duration.inMicroseconds);
    update(() {
      _seekHud = edge;
      _levelHud = null;
    });
    _hideHudAfter(const Duration(milliseconds: 800));
    syncControlsAutoHide(reset: true);
    unawaited(AppHaptics.light(context));
    unawaited(
        applyVideoChange(() => player.seekTo(Duration(microseconds: micros))));
  }

  void _startLevelDrag(_VideoEdge? edge) {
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
                onLongPressStart: gesturesOn ? (_) => _boostSpeed() : null,
                onLongPressMoveUpdate: gesturesOn ? _updateBoostLock : null,
                onLongPressEnd:
                    gesturesOn ? (_) => endBoost(allowLock: true) : null,
                onLongPressCancel: gesturesOn ? () => endBoost() : null,
                child: GestureDetector(
                  key: const ValueKey('video-gesture-surface'),
                  behavior: HitTestBehavior.opaque,
                  onTap: viewerChrome.toggleControls,
                  onDoubleTapDown: gesturesOn
                      ? (event) => _seekStart = event.localPosition.dx
                      : null,
                  onDoubleTap:
                      gesturesOn ? () => _seek(_edge(_seekStart, width)) : null,
                  dragStartBehavior: DragStartBehavior.down,
                  onVerticalDragStart: gesturesOn
                      ? (event) =>
                          _startLevelDrag(_edge(event.localPosition.dx, width))
                      : null,
                  onVerticalDragUpdate: gesturesOn
                      ? (event) => _changeLevel(event.primaryDelta ?? 0, height)
                      : null,
                  onVerticalDragEnd:
                      gesturesOn ? (_) => finishLevelDrag() : null,
                  onVerticalDragCancel: gesturesOn ? finishLevelDrag : null,
                  child: Stack(fit: StackFit.expand, children: [
                    canvas,
                    IgnorePointer(child: _gestureHud()),
                  ]),
                ),
              ),
            ),
            if (!value.isPlaying && !value.isBuffering)
              Center(
                child: MediaViewerControlRegion(
                  controller: viewerChrome,
                  child: centerPlayButton(context),
                ),
              ),
          ]);
        },
      );

  double _seekStart = 0;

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
          )
        else if (_boostLockedHud)
          Positioned(
            top: MediaQuery.paddingOf(context).top + kToolbarHeight + 12,
            left: 12,
            right: 12,
            child: Center(
              child: KeyedSubtree(
                key: const ValueKey('video-boost-locked-hud'),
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
              ),
            ),
          ),
        if (_seekHud case final edge?)
          Align(
            alignment: Alignment(edge == _VideoEdge.left ? -.65 : .65, 0),
            child: _hudPill(Text(
              edge == _VideoEdge.left
                  ? strings.videoSeekBackward
                  : strings.videoSeekForward,
              style: const TextStyle(color: Colors.white),
            )),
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
    _boostLockedHud = false;
  }

  bool get boosting => _boosting;
}
