import 'dart:async';

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../reading/reading_history.dart';
import '../../ui/app_ui.dart';
import '../floating_video_overlay.dart';
import '../media_system_control.dart';
import '../video_playback_settings.dart';
import '../weibo_live_api.dart' show localizeWeiboMediaTitle;

import 'video_playback_core.dart';
import 'video_orientation.dart';
import 'video_gesture_layer.dart';
import 'video_stream_loading.dart';
import 'video_quality_and_subtitles.dart';

/// Coordinates one viewer session, including transitions to and from floating playback.
class VideoPlaybackController extends VideoPlaybackCore
    with
        VideoOrientation,
        VideoGestureLayer,
        VideoStreamLoading,
        VideoQualityAndSubtitles {
  VideoPlaybackController(super.readConfig, super.readContext);

  bool _started = false;
  static const controlsAutoHideDelay = Duration(seconds: 5);
  static const _speeds = [.75, 1.0, 1.25, 1.5, 2.0];
  bool _wasInPip = false;
  bool _speedSheetOpen = false;
  Timer? _controlsHideTimer;
  int _lastChromeInteraction = 0;
  bool _lastChromeVisible = true;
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
        !_speedSheetOpen &&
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

  bool get _effectiveBackgroundAudio =>
      !muted &&
      VideoPlaybackSettings.backgroundExitBehavior.value ==
          VideoExitBehavior.audioOnly;
  bool get _effectiveAutoPip =>
      VideoPlaybackSettings.backgroundExitBehavior.value ==
      VideoExitBehavior.floatingWindow;

  Future<void> chooseSpeed() async {
    final player = playerController;
    if (player == null || !canPlay || _speedSheetOpen || isLive) return;
    _speedSheetOpen = true;
    syncControlsAutoHide();
    try {
      final selected = await showAppActionSheet<double>(
        context,
        title: strings.videoPlaybackSpeed,
        selectionFeedback: true,
        actions: [
          for (final rate in _speeds)
            AppSheetAction(
                value: rate,
                label: speedLabel(rate),
                selected: rate == baseSpeed),
        ],
      );
      if (!mounted ||
          !canPlay ||
          player != playerController ||
          selected == null ||
          selected == baseSpeed) return;
      update(() {
        baseSpeed = selected;
        clearBoostFeedback();
      });
      if (!boosting) {
        await applyVideoChange(() => player.setPlaybackSpeed(selected));
      }
      syncNowPlaying(force: true);
    } finally {
      _speedSheetOpen = false;
      if (mounted) syncControlsAutoHide(reset: true);
    }
  }

  @override
  void checkUnmutedWatchStreak() {
    if (isLive || clearedQuickMuteStreak || muted) return;
    final startedAt = playbackStartedAt;
    if (startedAt == null) return;
    if (clock.now().difference(startedAt) > const Duration(seconds: 3)) {
      clearedQuickMuteStreak = true;
      VideoPlaybackSettings.resetQuickMuteStreak();
    }
  }

  Future<void> toggleMute() async {
    final player = playerController;
    if (player == null || !canPlay) return;
    update(() => muted = !muted);
    unawaited(AppHaptics.selection(context));
    await applyMute(player, muted);
    syncControlsAutoHide(reset: true);
  }

  @override
  Future<void> applyMute(VideoPlayerController player, bool muted) async {
    bool current() =>
        mounted && canPlay && playerController == player && this.muted == muted;
    if (muted) {
      await applyVideoChange(() => player.setVolume(0.0));
      if (!current()) return;
    }
    await syncVideoAudioMix(muted, current);
    if (!current()) return;
    if (muted) {
      unawaited(MediaSystemControl.clearNowPlaying(owner: keepScreenOnOwner));
      if (_effectiveAutoPip) {
        syncAutoPip();
      }
      if (!isLive) {
        final startedAt = playbackStartedAt;
        if (startedAt != null &&
            clock.now().difference(startedAt) <= const Duration(seconds: 3)) {
          if (VideoPlaybackSettings.recordQuickVideoMute() && mounted) {
            showAppToast(
              context,
              strings.videoMuteHabitPrompt,
              actionLabel: strings.composeGuardEnable,
              persist: false,
              onAction: () {
                unawaited(VideoPlaybackSettings.setMuteVideo(true));
                if (mounted) {
                  showAppToast(
                    context,
                    strings.settingsEnabled,
                    tone: AppToastTone.success,
                  );
                }
              },
            );
          }
        } else {
          VideoPlaybackSettings.resetQuickMuteStreak();
        }
      }
    } else {
      await applyVideoChange(() => player.setVolume(1.0));
      if (!current()) return;
      if (!isLive) VideoPlaybackSettings.resetQuickMuteStreak();
      syncNowPlaying(force: true);
    }
  }

  Future<void> toggleLoop() async {
    if (isLive) return;
    final next = !VideoPlaybackSettings.loopVideo.value;
    unawaited(AppHaptics.selection(context));
    await VideoPlaybackSettings.setLoopVideo(next);
    if (playerController case final player?) {
      await applyVideoChange(() => player.setLooping(next));
    }
    if (mounted) {
      showAppToast(
        context,
        next ? strings.videoLoopEnabledToast : strings.videoLoopDisabledToast,
      );
      syncControlsAutoHide(reset: true);
    }
  }

  bool _tryHandoffOnPageExit() {
    final behavior = VideoPlaybackSettings.pageExitBehavior.value;
    if (behavior == VideoExitBehavior.off ||
        !widget.active ||
        !ownsMedia ||
        !FloatingVideoManager.instance.hasHost) {
      return false;
    }
    final player = playerController;
    if (player == null ||
        !player.value.isInitialized ||
        player.value.hasError ||
        !player.value.isPlaying) {
      return false;
    }
    final audioOnly = behavior == VideoExitBehavior.audioOnly;
    if (audioOnly && muted) {
      return false;
    }
    teardownFullscreenAndSensor();
    endBoost();
    finishLevelDrag();
    player.removeListener(onControllerTick);
    final lease = localLease;
    playerController = null;
    localLease = null;
    handedOffToFloating = true;
    restoreBrightness();
    FloatingVideoManager.instance.updateLocalizations(cachedStrings);
    FloatingVideoManager.instance.minimize(
      FloatingVideoSession(
        video: currentVideo,
        controller: player,
        localLease: lease,
        localSource: widget.localSource,
        onSaveLocal: widget.onSaveLocal,
        refresh: widget.refresh,
        onOpenWebFallback: widget.onOpenWebFallback,
        speed: baseSpeed,
        muted: muted,
        audioOnly: audioOnly,
        mediaOwner: mediaOwner,
        mediaGeneration: mediaGeneration,
        qualityId: selectedQualityId,
        subtitleMode: subtitleMode,
        candidateIndex: activeCandidateIndex,
        runtimeRecoveries: runtimeRecoveries,
        lastPosition: lastPosition,
      ),
    );
    syncKeepScreenOn();
    return true;
  }

  void _mediaOwnerChanged() {
    if (!ownsMedia) _invalidateMedia();
  }

  void _invalidateMedia() {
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
      if (_tryHandoffOnPageExit()) {
        notifyListeners();
      } else {
        playerController?.pause();
        syncKeepScreenOn(force: false);
      }
    }
  }

  @override
  void syncKeepScreenOn({bool? force}) {
    final player = playerController;
    final value = player?.value;
    final inPip = MediaSystemControl.isInPictureInPicture.value;
    final visible = isRouteTicking &&
        !webFallbackOpen &&
        (isRouteCurrent || inPip) &&
        (foreground || inPip);
    final enabled = force ??
        (mounted &&
            canPlay &&
            visible &&
            playbackError == null &&
            !handedOffToFloating &&
            value != null &&
            value.isInitialized &&
            !value.hasError &&
            value.isPlaying);
    unawaited(
        MediaSystemControl.setKeepScreenOnFor(keepScreenOnOwner, enabled));
  }

  @override
  void syncAutoPip() {
    final player = playerController;
    if (player == null ||
        !player.value.isInitialized ||
        player.value.hasError ||
        !canPlay ||
        !isRouteTicking ||
        webFallbackOpen) {
      return;
    }
    final size = player.value.size;
    unawaited(MediaSystemControl.setAutoPip(
      enabled: _effectiveAutoPip,
      aspectWidth: size.width > 0 ? size.width.round() : 16,
      aspectHeight: size.height > 0 ? size.height.round() : 9,
      isLive: isLive,
      isPlaying: player.value.isPlaying,
      owner: keepScreenOnOwner,
    ));
  }

  @override
  void syncNowPlaying({bool force = false}) {
    final player = playerController;
    if (player == null ||
        !player.value.isInitialized ||
        player.value.hasError ||
        !canPlay ||
        !isRouteTicking ||
        webFallbackOpen ||
        handedOffToFloating ||
        muted) {
      return;
    }
    final value = player.value;
    lastNowPlayingSync = DateTime.now();
    lastSyncedPlaying = value.isPlaying;
    final localizedTitle =
        localizeWeiboMediaTitle(currentVideo.title, cachedStrings);
    unawaited(MediaSystemControl.updateNowPlaying(
      title: localizedTitle.isNotEmpty ? localizedTitle : 'FlutterWeibo',
      isPlaying: value.isPlaying,
      position: value.position,
      duration: value.duration,
      speed: isLive ? 1.0 : baseSpeed,
      backgroundAllowed: _effectiveBackgroundAudio,
      isLive: isLive,
      owner: keepScreenOnOwner,
    ));
  }

  void _onRemoteCommand(MediaRemoteCommand command) {
    final player = playerController;
    if (player == null ||
        !canPlay ||
        !isRouteTicking ||
        webFallbackOpen ||
        handedOffToFloating) {
      return;
    }
    switch (command.action) {
      case MediaRemoteAction.play:
        if (!player.value.isPlaying) {
          unawaited(toggle(allowBackground: true));
        }
      case MediaRemoteAction.pause:
        unawaited(applyVideoChange(() => player.pause()));
      case MediaRemoteAction.togglePlayPause:
        unawaited(toggle(allowBackground: true));
      case MediaRemoteAction.seekForward:
        if (isLive) return;
        final v = player.value;
        final target = (v.position + const Duration(seconds: 10))
            .inMicroseconds
            .clamp(0, v.duration.inMicroseconds);
        unawaited(applyVideoChange(
            () => player.seekTo(Duration(microseconds: target))));
      case MediaRemoteAction.seekBackward:
        if (isLive) return;
        final v = player.value;
        final target = (v.position - const Duration(seconds: 10))
            .inMicroseconds
            .clamp(0, v.duration.inMicroseconds);
        unawaited(applyVideoChange(
            () => player.seekTo(Duration(microseconds: target))));
      case MediaRemoteAction.stop:
        unawaited(applyVideoChange(() => player.pause()));
        unawaited(MediaSystemControl.setAutoPip(
          enabled: false,
          owner: keepScreenOnOwner,
        ));
        unawaited(MediaSystemControl.clearNowPlaying(owner: keepScreenOnOwner));
      case MediaRemoteAction.pipRestored:
        if (pausedForNativePip) {
          pausedForNativePip = false;
          if (!isLive) {
            if (command.positionMs case final ms? when ms >= 0) {
              unawaited(applyVideoChange(
                  () => player.seekTo(Duration(milliseconds: ms))));
            }
          }
          if (command.isPlaying == true) {
            unawaited(applyVideoChange(() => player.play()));
          }
        }
    }
  }

  void _onSettingsChanged() {
    if (!mounted) return;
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

  void _onPipChanged() {
    final inPip = MediaSystemControl.isInPictureInPicture.value;
    if (_wasInPip &&
        !inPip &&
        !foreground &&
        _effectiveAutoPip &&
        playerController?.value.isPlaying == true) {
      unawaited(playerController!.pause());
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
    _lastChromeInteraction = viewerChrome.interactionRevision;
    _lastChromeVisible = viewerChrome.showsControls;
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
        _invalidateMedia();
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
      _adoptSession(adopted);
    } else {
      startNewPlayback();
    }
  }

  void _adoptSession(FloatingVideoSession session) {
    if (!ownsMedia ||
        session.mediaOwner != mediaOwner ||
        session.mediaGeneration != mediaGeneration) {
      pauseForDisposal(session.controller);
      disposeVideo(session.controller, session.localLease);
      _invalidateMedia();
      return;
    }
    resolved = session.video;
    syncInitialTrackState();
    playerController = session.controller;
    localLease = session.localLease;
    baseSpeed = session.speed;
    muted = session.muted;
    unawaited(MediaSystemControl.setAudioMixWithOthers(muted));
    activeCandidateIndex = session.candidateIndex;
    runtimeRecoveries = session.runtimeRecoveries;
    lastPosition = session.lastPosition;
    clearedQuickMuteStreak = false;
    playbackStartedAt = session.controller.value.isPlaying ? clock.now() : null;
    session.controller.addListener(onControllerTick);
    syncKeepScreenOn();
    syncAutoPip();
    syncNowPlaying(force: true);
    viewerChrome.showControls();
    syncControlsAutoHide(reset: true);
    notifyListeners();
    evaluateCurrentSensorForPrompt();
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
    foreground = state == AppLifecycleState.resumed;
    syncOrientationSensor();
    if (foreground) {
      unawaited(MediaSystemControl.resyncKeepScreenOn());
    }
    syncKeepScreenOn();
    if (!foreground) {
      endBoost();
      finishLevelDrag();
      final keepPlaying = _effectiveBackgroundAudio ||
          _effectiveAutoPip ||
          MediaSystemControl.isInPictureInPicture.value;
      if (!keepPlaying) {
        playerController?.pause();
      }
    }
    syncControlsAutoHide();
  }

  @override
  Future<void> toggle({bool allowBackground = false}) async {
    final controller = playerController;
    final attempt = playbackAttempt;
    if (controller == null || !isCurrentAttempt(attempt)) return;
    try {
      if (controller.value.isPlaying) {
        await controller.pause();
      } else {
        if (!isLive &&
            controller.value.position >= controller.value.duration &&
            controller.value.duration > Duration.zero) {
          await controller.seekTo(Duration.zero);
        }
        if (isCurrentAttempt(attempt) &&
            (foreground || allowBackground || _effectiveBackgroundAudio)) {
          if (muted) {
            await MediaSystemControl.setAudioMixWithOthers(true);
          } else {
            await syncVideoAudioMix(
                false, () => isCurrentAttempt(attempt) && !muted);
          }
          if (isCurrentAttempt(attempt) &&
              (foreground || allowBackground || _effectiveBackgroundAudio)) {
            await controller.play();
            playbackStartedAt ??= clock.now();
            clearedQuickMuteStreak = false;
          }
        }
      }
      syncAutoPip();
      syncNowPlaying(force: true);
    } catch (_) {
      if (isCurrentAttempt(attempt)) {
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
    _remoteSub?.cancel();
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
    if (widget.galleryChrome == null) standaloneChrome.dispose();
    super.dispose();
  }
}
