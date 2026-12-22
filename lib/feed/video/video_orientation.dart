import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../ui/app_ui.dart';
import '../media_system_control.dart';
import '../media_viewer_surface.dart';

import 'video_playback_core.dart';

mixin VideoOrientation on VideoPlaybackCore {
  void observeOrientation() {
    _orientationSub = MediaSystemControl.physicalOrientationChanges
        .listen(_onPhysicalOrientationEvent);
  }

  void stopObservingOrientation() {
    _disposing = true;
    _orientationSub?.cancel();
  }

  PhysicalDeviceOrientation? _forcedLandscapeOrientation;
  bool _pinnedPortraitAfterExit = false;
  PhysicalDeviceOrientation? rotatePromptOrientation;
  PhysicalDeviceOrientation? _suppressedPromptOrientation;
  Timer? _rotateSettleTimer;
  Timer? _rotatePromptTimer;
  StreamSubscription<PhysicalOrientationEvent>? _orientationSub;
  bool _windowIsLandscape = false;
  bool _windowIsCompact = false;
  bool _sawCompactPortraitWindow = false;
  bool _autoImmersive = false;
  bool _chromeFullscreenOwned = false;
  bool _disposing = false;
  bool _windowSyncScheduled = false;

  bool get _autoEnteredCompactLandscape =>
      _forcedLandscapeOrientation == null &&
      !_pinnedPortraitAfterExit &&
      _windowIsCompact &&
      _windowIsLandscape &&
      _sawCompactPortraitWindow;

  bool get isEffectiveLandscape =>
      _forcedLandscapeOrientation != null || _autoEnteredCompactLandscape;

  bool get _locksChromeFullscreen => widget.galleryChrome != null
      ? _forcedLandscapeOrientation != null
      : isEffectiveLandscape;

  VideoFullscreenOrientation _fullscreenModeFor(
          PhysicalDeviceOrientation side) =>
      side == PhysicalDeviceOrientation.landscapeReverse
          ? VideoFullscreenOrientation.landscapeReverse
          : VideoFullscreenOrientation.landscape;

  void syncOrientationSensor() {
    final active = mounted &&
        widget.active &&
        ownsMedia &&
        foreground &&
        isRouteCurrent &&
        isRouteTicking &&
        !webFallbackOpen &&
        !handedOffToFloating &&
        !viewerChrome.closing &&
        !MediaSystemControl.isInPictureInPicture.value;
    unawaited(
        MediaSystemControl.setOrientationSensorFor(keepScreenOnOwner, active));
  }

  bool _promptEligible(PhysicalDeviceOrientation orientation) {
    final player = playerController;
    if (player == null ||
        !player.value.isInitialized ||
        player.value.hasError ||
        playbackError != null) {
      return false;
    }
    final aspect = player.value.aspectRatio;
    if (aspect > 0 && aspect < 1.0) return false;
    return !_windowIsLandscape &&
        !isEffectiveLandscape &&
        _suppressedPromptOrientation != orientation;
  }

  void _cancelRotateTimers() {
    _rotateSettleTimer?.cancel();
    _rotateSettleTimer = null;
    _rotatePromptTimer?.cancel();
    _rotatePromptTimer = null;
  }

  void _scheduleRotatePromptIfEligible(
    PhysicalDeviceOrientation orientation, {
    bool? systemRotationLocked,
  }) {
    if (!mounted || !widget.active || !_promptEligible(orientation)) return;
    if (rotatePromptOrientation == orientation) return;
    _rotateSettleTimer?.cancel();
    final delay =
        Duration(milliseconds: systemRotationLocked == true ? 80 : 320);
    _rotateSettleTimer = Timer(delay, () {
      _rotateSettleTimer = null;
      if (!mounted || !widget.active || !_promptEligible(orientation)) return;
      update(() => rotatePromptOrientation = orientation);
      _rotatePromptTimer?.cancel();
      _rotatePromptTimer = Timer(const Duration(milliseconds: 3500), () {
        _rotatePromptTimer = null;
        if (!mounted) return;
        update(() {
          _suppressedPromptOrientation = rotatePromptOrientation;
          rotatePromptOrientation = null;
        });
      });
    });
  }

  @override
  void evaluateCurrentSensorForPrompt() {
    final latest = MediaSystemControl.physicalOrientation.value;
    if (latest == null ||
        latest.orientation == PhysicalDeviceOrientation.portrait) {
      return;
    }
    _scheduleRotatePromptIfEligible(
      latest.orientation,
      systemRotationLocked: latest.systemRotationLocked,
    );
  }

  bool get _fullscreenActive =>
      widget.active &&
      ownsMedia &&
      !handedOffToFloating &&
      !viewerChrome.closing;

  void _onPhysicalOrientationEvent(PhysicalOrientationEvent event) {
    if (!mounted || !_fullscreenActive) return;
    final forced = _forcedLandscapeOrientation;
    if (forced != null &&
        event.orientation != PhysicalDeviceOrientation.portrait &&
        event.orientation != forced) {
      update(() => _forcedLandscapeOrientation = event.orientation);
      unawaited(MediaSystemControl.setVideoFullscreenOrientation(
        owner: keepScreenOnOwner,
        mode: _fullscreenModeFor(event.orientation),
        immersive: true,
      ));
    }
    if (_pinnedPortraitAfterExit &&
        event.orientation == PhysicalDeviceOrientation.portrait) {
      _pinnedPortraitAfterExit = false;
      unawaited(MediaSystemControl.setVideoFullscreenOrientation(
        owner: keepScreenOnOwner,
        mode: VideoFullscreenOrientation.systemDefault,
        immersive: false,
      ));
    }
    if (event.orientation == PhysicalDeviceOrientation.portrait) {
      _cancelRotateTimers();
      _suppressedPromptOrientation = null;
      if (rotatePromptOrientation != null) {
        update(() => rotatePromptOrientation = null);
      }
    } else {
      _scheduleRotatePromptIfEligible(
        event.orientation,
        systemRotationLocked: event.systemRotationLocked,
      );
    }
  }

  void updateWindowOrientation() {
    final size = MediaQuery.maybeSizeOf(context);
    final landscape = size != null && size.width > size.height;
    final compact =
        size != null && size.shortestSide > 0 && size.shortestSide < 600;
    if (compact && !landscape) _sawCompactPortraitWindow = true;
    if (landscape == _windowIsLandscape && compact == _windowIsCompact) return;
    _windowIsLandscape = landscape;
    _windowIsCompact = compact;
    if (_windowSyncScheduled) return;
    _windowSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _windowSyncScheduled = false;
      _syncLandscapeState();
    });
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) updateWindowOrientation();
    });
  }

  void _syncLandscapeState() {
    if (!mounted || !_fullscreenActive) return;
    final autoLandscape = _autoEnteredCompactLandscape;
    if (_windowIsLandscape) _cancelRotateTimers();
    if (autoLandscape) {
      if (_autoImmersive == false) {
        _autoImmersive = true;
        unawaited(MediaSystemControl.setVideoFullscreenOrientation(
          owner: keepScreenOnOwner,
          mode: VideoFullscreenOrientation.systemDefault,
          immersive: true,
        ));
      }
    } else if (_autoImmersive) {
      _autoImmersive = false;
      if (_forcedLandscapeOrientation == null) {
        unawaited(MediaSystemControl.setVideoFullscreenOrientation(
          owner: keepScreenOnOwner,
          mode: VideoFullscreenOrientation.systemDefault,
          immersive: false,
        ));
      }
    }
    update(() {
      if (_windowIsLandscape || autoLandscape) rotatePromptOrientation = null;
    });
    _applyChromeFullscreen(_locksChromeFullscreen);
  }

  void _applyChromeFullscreen(bool value) {
    if (value) {
      viewerChrome.onExitFullscreenRequested = _exitFullscreen;
      _chromeFullscreenOwned = true;
    } else {
      if (viewerChrome.onExitFullscreenRequested == _exitFullscreen) {
        viewerChrome.onExitFullscreenRequested = null;
      }
      if (!_chromeFullscreenOwned) return;
      _chromeFullscreenOwned = false;
    }
    viewerChrome.isLandscapeFullscreen = value;
  }

  void toggleFullscreen() {
    if (isEffectiveLandscape) {
      _exitFullscreen();
      return;
    }
    final latest = MediaSystemControl.physicalOrientation.value?.orientation;
    enterFullscreen(latest == PhysicalDeviceOrientation.landscapeReverse
        ? PhysicalDeviceOrientation.landscapeReverse
        : PhysicalDeviceOrientation.landscape);
  }

  void enterFullscreen(PhysicalDeviceOrientation side) {
    unawaited(AppHaptics.selection(context));
    _cancelRotateTimers();
    update(() {
      _forcedLandscapeOrientation = side;
      _pinnedPortraitAfterExit = false;
      rotatePromptOrientation = null;
      _suppressedPromptOrientation = null;
    });
    _applyChromeFullscreen(true);
    syncControlsAutoHide(reset: true);
    unawaited(MediaSystemControl.setVideoFullscreenOrientation(
      owner: keepScreenOnOwner,
      mode: _fullscreenModeFor(side),
      immersive: true,
    ));
  }

  void _exitFullscreen() {
    if (!mounted) return;
    unawaited(AppHaptics.selection(context));
    _cancelRotateTimers();
    final wasAutoCompactLandscape =
        _forcedLandscapeOrientation == null && _autoEnteredCompactLandscape;
    final latest = MediaSystemControl.physicalOrientation.value;
    final physicallySideways = latest != null &&
        latest.orientation != PhysicalDeviceOrientation.portrait;
    final pin = (physicallySideways && latest.systemRotationLocked != true) ||
        wasAutoCompactLandscape;
    _autoImmersive = false;
    update(() {
      _forcedLandscapeOrientation = null;
      _pinnedPortraitAfterExit = pin;
      rotatePromptOrientation = null;
      if (physicallySideways) _suppressedPromptOrientation = latest.orientation;
    });
    _applyChromeFullscreen(false);
    syncControlsAutoHide(reset: true);
    unawaited(MediaSystemControl.setVideoFullscreenOrientation(
      owner: keepScreenOnOwner,
      mode: pin
          ? VideoFullscreenOrientation.portrait
          : VideoFullscreenOrientation.systemDefault,
      immersive: false,
    ));
  }

  @override
  void teardownFullscreenAndSensor({MediaViewerController? chrome}) {
    _cancelRotateTimers();
    final target = chrome ?? viewerChrome;
    final hadNative = _forcedLandscapeOrientation != null ||
        _pinnedPortraitAfterExit ||
        _autoImmersive;
    _forcedLandscapeOrientation = null;
    _pinnedPortraitAfterExit = false;
    _autoImmersive = false;
    rotatePromptOrientation = null;
    _suppressedPromptOrientation = null;
    if (target.onExitFullscreenRequested == _exitFullscreen) {
      target.onExitFullscreenRequested = null;
    }
    if (_chromeFullscreenOwned) {
      _chromeFullscreenOwned = false;
      if (!_disposing) {
        target.isLandscapeFullscreen = false;
      } else if (widget.galleryChrome != null || chrome != null) {
        scheduleMicrotask(() {
          try {
            target.isLandscapeFullscreen = false;
          } catch (_) {}
        });
      }
    }
    if (hadNative) {
      unawaited(MediaSystemControl.setVideoFullscreenOrientation(
        owner: keepScreenOnOwner,
        mode: VideoFullscreenOrientation.systemDefault,
        immersive: false,
      ));
    }
    unawaited(
        MediaSystemControl.setOrientationSensorFor(keepScreenOnOwner, false));
  }
}
