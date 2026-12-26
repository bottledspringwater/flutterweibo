import 'dart:async';

import 'package:clock/clock.dart';

import 'package:flutterweibo/feed/floating_video_overlay.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/video/video_gesture_layer.dart';
import 'package:flutterweibo/feed/video/video_orientation.dart';
import 'package:flutterweibo/feed/video/video_playback_core.dart';
import 'package:flutterweibo/feed/video/video_quality_and_subtitles.dart';
import 'package:flutterweibo/feed/video/video_stream_loading.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';

mixin VideoFloatingHandoff
    on
        VideoPlaybackCore,
        VideoOrientation,
        VideoGestureLayer,
        VideoStreamLoading,
        VideoQualityAndSubtitles {
  void invalidateMedia();

  bool tryHandoffOnPageExit() {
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

  void adoptSession(FloatingVideoSession session) {
    if (!ownsMedia ||
        session.mediaOwner != mediaOwner ||
        session.mediaGeneration != mediaGeneration) {
      pauseForDisposal(session.controller);
      disposeVideo(session.controller, session.localLease);
      invalidateMedia();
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
}
