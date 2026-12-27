import 'dart:async';

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/feed/floating_video_overlay.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/video/video_floating_handoff.dart';
import 'package:flutterweibo/feed/video/video_gesture_layer.dart';
import 'package:flutterweibo/feed/video/video_orientation.dart';
import 'package:flutterweibo/feed/video/video_playback_core.dart';
import 'package:flutterweibo/feed/video/video_playback_system_sync.dart';
import 'package:flutterweibo/feed/video/video_quality_and_subtitles.dart';
import 'package:flutterweibo/feed/video/video_stream_loading.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/ui/app_ui.dart';

/// Coordinates one viewer session, including transitions to and from floating playback.
class VideoPlaybackController extends VideoPlaybackCore
    with
        VideoOrientation,
        VideoGestureLayer,
        VideoStreamLoading,
        VideoQualityAndSubtitles,
        VideoPlaybackSystemSync,
        VideoFloatingHandoff {
  VideoPlaybackController(super.readConfig, super.readContext);

  bool _attached = false;
  bool _started = false;
  static const controlsAutoHideDelay = Duration(seconds: 5);
  bool _wasInPip = false;
  @override
  bool isSpeedSheetOpen = false;
  Timer? _controlsHideTimer;
  int _lastChromeInteraction = 0;
  bool _lastChromeVisible = true;
  bool _attachedStandaloneChrome = false;
  StreamSubscription<MediaRemoteCommand>? _remoteSub;

  bool get _controlsEligibleForAutoHide {
    final value = playerController?.value;
    final accessible =
        mounted && (MediaQuery.maybeAccessibleNavigationOf(context) ?? false);
    return mounted &&
        !accessible &&
        canPlay &&
        foreground &&
        isRouteCurrent &&
        isRouteTicking &&
        !webFallbackOpen &&
        !handedOffToFloating &&
        !isSpeedSheetOpen &&
        !trackMenuOpen &&
        !isGestureActive &&
        viewerChrome.showsControls &&
        !viewerChrome.hasActiveControlPointers &&
        playbackError == null &&
        value != null &&
        value.isInitialized &&
        !value.hasError &&
        value.isPlaying &&
        !value.isBuffering;
  }

  @override
  void cancelControlsAutoHide() {
    _controlsHideTimer?.cancel();
    _controlsHideTimer = null;
  }

  @override
  void syncControlsAutoHide({bool reset = false}) {
    if (!_controlsEligibleForAutoHide) {
      cancelControlsAutoHide();
      return;
    }
    if (!reset && _controlsHideTimer != null) return;
    cancelControlsAutoHide();
    _controlsHideTimer = Timer(controlsAutoHideDelay, () {
      _controlsHideTimer = null;
      if (_controlsEligibleForAutoHide) {
        viewerChrome.hideControls();
      }
    });
  }

  void _mediaOwnerChanged() {
    if (!ownsMedia) invalidateMedia();
  }

  @override
  void invalidateMedia() {
    if (mediaInvalidated || !mounted) return;
    mediaInvalidated = true;
    stop();
    notifyListeners();
  }

  void _chromeChanged() {
    final interacted =
        viewerChrome.interactionRevision != _lastChromeInteraction;
    _lastChromeInteraction = viewerChrome.interactionRevision;
    final visible = viewerChrome.showsControls;
    final becameVisible = visible && !_lastChromeVisible;
    _lastChromeVisible = visible;
    syncOrientationSensor();
    if (viewerChrome.closing) {
      cancelControlsAutoHide();
      teardownFullscreenAndSensor();
    }
    if (!viewerChrome.closing) {
      if (viewerChrome.isMultitouchSequence) {
        endBoost();
        finishLevelDrag();
      }
      syncControlsAutoHide(reset: interacted || becameVisible);
      return;
    }
    playbackAttempt++;
    if (!handedOffToFloating) {
      if (tryHandoffOnPageExit()) {
        notifyListeners();
      } else {
        _pausePlayer();
        syncKeepScreenOn(force: false);
      }
    }
  }

  void _onRemoteCommand(MediaRemoteCommand command) =>
      handleVideoRemoteCommand(this, command);

  void _onSettingsChanged() {
    if (!mounted || handedOffToFloating) return;
    if (!gesturesEnabled) {
      endBoost();
      finishLevelDrag();
    }
    if (playerController case final player? when player.value.isInitialized) {
      unawaited(applyVideoChange(
          () => player.setLooping(VideoPlaybackSettings.loopVideo.value)));
    }
    syncAutoPip();
    syncNowPlaying(force: true);
    notifyListeners();
  }

  void _pausePlayer() {
    final player = playerController;
    if (player != null && !handedOffToFloating) {
      unawaited(applyVideoChange(player.pause));
    }
  }

  void _onPipChanged() {
    if (!mounted || handedOffToFloating) return;
    final inPip = MediaSystemControl.isInPictureInPicture.value;
    if (_wasInPip &&
        !inPip &&
        !foreground &&
        isVideoAutoPipEnabled() &&
        playerController?.value.isPlaying == true) {
      _pausePlayer();
    }
    _wasInPip = inPip;
    if (inPip) teardownFullscreenAndSensor();
    syncOrientationSensor();
    syncKeepScreenOn();
    if (mounted) notifyListeners();
  }

  void _pauseForCoveredRoute() {
    endBoost();
    finishLevelDrag();
    final player = playerController;
    if (player != null && player.value.isPlaying) {
      unawaited(applyVideoChange(() => player.pause()));
    }
    syncKeepScreenOn(force: false);
    if (!handedOffToFloating && !FloatingVideoManager.instance.isActive) {
      unawaited(MediaSystemControl.setAutoPip(
        enabled: false,
        owner: keepScreenOnOwner,
      ));
      unawaited(MediaSystemControl.clearNowPlaying(owner: keepScreenOnOwner));
    }
  }

  Future<void> openWebFallback(BuildContext ctx) async {
    final callback = widget.onOpenWebFallback;
    if (callback == null) return;
    webFallbackOpen = true;
    syncOrientationSensor();
    _pauseForCoveredRoute();
    try {
      await callback(ctx);
    } finally {
      webFallbackOpen = false;
      if (mounted) {
        syncOrientationSensor();
        syncKeepScreenOn();
      }
    }
  }

  void attach() {
    if (_attached || !mounted) return;
    _attached = true;
    _wasInPip = MediaSystemControl.isInPictureInPicture.value;
    _lastChromeInteraction = viewerChrome.interactionRevision;
    _lastChromeVisible = viewerChrome.showsControls;
    if (widget.galleryChrome == null) {
      _attachedStandaloneChrome = true;
    }
    MediaSystemControl.ensureInitialized();
    WidgetsBinding.instance.addObserver(this);
    viewerChrome.addListener(_chromeChanged);
    observeOrientation();
    _remoteSub = MediaSystemControl.remoteCommands.listen(_onRemoteCommand);
    MediaSystemControl.isInPictureInPicture.addListener(_onPipChanged);
    VideoPlaybackSettings.loopVideo.addListener(_onSettingsChanged);
    VideoPlaybackSettings.gesturesEnabled.addListener(_onSettingsChanged);
    VideoPlaybackSettings.backgroundExitBehavior
        .addListener(_onSettingsChanged);
    VideoPlaybackSettings.pageExitBehavior.addListener(_onSettingsChanged);
    unawaited(syncHardwareLevels());
  }

  void didChangeDependencies() {
    cachedStrings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    final mediaStore = ReadingScope.of(context);
    final routeTicking = TickerMode.valuesOf(context).enabled;
    final routeCurrent = ModalRoute.isCurrentOf(context) != false;
    final wasTicking = isRouteTicking;
    final wasCurrent = isRouteCurrent;
    isRouteTicking = routeTicking;
    isRouteCurrent = routeCurrent;
    updateWindowOrientation();
    syncOrientationSensor();
    if (_started) {
      if (mediaStore != boundStore) {
        invalidateMedia();
        return;
      }
      if (wasTicking && !routeTicking) {
        _pauseForCoveredRoute();
      } else if (wasTicking != routeTicking || wasCurrent != routeCurrent) {
        syncKeepScreenOn();
      }
      syncControlsAutoHide();
      return;
    }
    _started = true;
    if (widget.galleryChrome == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.isCurrentOf(context) != false) {
          unawaited(AppHaptics.tap(context));
        }
      });
    }
    boundStore = mediaStore;
    mediaOwner = boundStore?.owner.value;
    mediaGeneration = boundStore?.generation;
    boundStore?.owner.addListener(_mediaOwnerChanged);
    boundStore?.cacheRevision.addListener(_mediaOwnerChanged);

    if (widget.initialSession case final adopted?) {
      adoptSession(adopted);
    } else {
      syncInitialTrackState();
      startNewPlayback();
    }
  }

  void didUpdateWidget(VideoPlaybackConfig oldWidget) {
    if ((!widget.active && oldWidget.active) ||
        oldWidget.galleryChrome != widget.galleryChrome) {
      teardownFullscreenAndSensor(
          chrome: oldWidget.galleryChrome ?? standaloneChrome);
    }
    syncOrientationSensor();
    if (oldWidget.galleryChrome != widget.galleryChrome) {
      (oldWidget.galleryChrome ?? standaloneChrome)
          .removeListener(_chromeChanged);
      if (widget.galleryChrome == null) {
        _attachedStandaloneChrome = true;
      }
      viewerChrome.addListener(_chromeChanged);
    }
    final changed = oldWidget.video != widget.video && widget.video != resolved;
    if (changed) {
      resetCandidates();
      syncInitialTrackState();
      if (widget.initialSession == null) {
        muted =
            VideoPlaybackSettings.initialMutedFor(isLive: currentVideo.isLive);
      }
    }
    if (oldWidget.active && !widget.active) {
      stop();
    } else if ((!oldWidget.active && widget.active) || changed) {
      startNewPlayback();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted || handedOffToFloating) return;
    foreground = state == AppLifecycleState.resumed;
    syncOrientationSensor();
    if (foreground) {
      unawaited(MediaSystemControl.resyncKeepScreenOn());
    }
    syncKeepScreenOn();
    if (!foreground) {
      endBoost();
      finishLevelDrag();
      final keepPlaying = isVideoBackgroundAudioAllowed(muted: muted) ||
          isVideoAutoPipEnabled() ||
          MediaSystemControl.isInPictureInPicture.value;
      if (!keepPlaying) {
        _pausePlayer();
      }
    }
    syncControlsAutoHide();
  }

  @override
  Future<void> toggle({bool allowBackground = false}) async {
    final controller = playerController;
    final attempt = playbackAttempt;
    bool current() =>
        isCurrentAttempt(attempt) &&
        !handedOffToFloating &&
        playerController == controller;
    if (controller == null || !current()) return;
    try {
      if (controller.value.isPlaying) {
        await controller.pause();
      } else {
        if (!isLive &&
            controller.value.position >= controller.value.duration &&
            controller.value.duration > Duration.zero) {
          await controller.seekTo(Duration.zero);
        }
        final backgroundAllowed =
            allowBackground || isVideoBackgroundAudioAllowed(muted: muted);
        if (current() && (foreground || backgroundAllowed)) {
          if (muted) {
            await MediaSystemControl.setAudioMixWithOthers(true);
          } else {
            await syncVideoAudioMix(false, () => current() && !muted);
          }
          if (current() && (foreground || backgroundAllowed)) {
            await controller.play();
            if (!current()) return;
            playbackStartedAt ??= clock.now();
            clearedQuickMuteStreak = false;
          }
        }
      }
      if (!current()) return;
      syncAutoPip();
      syncNowPlaying(force: true);
    } catch (_) {
      if (current()) {
        update(() => playbackError = Copy.unableToPlayThisVideoTryAgain);
        if (!handedOffToFloating && !FloatingVideoManager.instance.isActive) {
          unawaited(MediaSystemControl.setAutoPip(
            enabled: false,
            owner: keepScreenOnOwner,
          ));
          unawaited(
              MediaSystemControl.clearNowPlaying(owner: keepScreenOnOwner));
        }
      }
    }
    if (!current()) return;
    syncKeepScreenOn();
    syncControlsAutoHide(reset: true);
  }

  @override
  void dispose() {
    cancelControlsAutoHide();
    stopObservingOrientation();
    teardownFullscreenAndSensor();
    syncKeepScreenOn(force: false);
    checkUnmutedWatchStreak();
    unawaited(_remoteSub?.cancel().catchError((Object _) {}));
    _remoteSub = null;
    MediaSystemControl.isInPictureInPicture.removeListener(_onPipChanged);
    VideoPlaybackSettings.loopVideo.removeListener(_onSettingsChanged);
    VideoPlaybackSettings.gesturesEnabled.removeListener(_onSettingsChanged);
    VideoPlaybackSettings.backgroundExitBehavior
        .removeListener(_onSettingsChanged);
    VideoPlaybackSettings.pageExitBehavior.removeListener(_onSettingsChanged);
    boundStore?.owner.removeListener(_mediaOwnerChanged);
    boundStore?.cacheRevision.removeListener(_mediaOwnerChanged);
    WidgetsBinding.instance.removeObserver(this);
    viewerChrome.removeListener(_chromeChanged);
    restoreBrightness();
    stop();
    idleValue.dispose();
    if (_attachedStandaloneChrome || widget.galleryChrome == null) {
      standaloneChrome.dispose();
    }
    super.dispose();
  }
}
