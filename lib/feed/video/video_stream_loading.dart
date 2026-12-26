import 'dart:async';

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../diagnostics/diagnostic_log.dart';
import '../../l10n/ui_text.dart';
import '../../reading/media_cache.dart';
import '../feed_data.dart';
import '../floating_video_overlay.dart';
import '../media_system_control.dart';
import '../video_playback_settings.dart';

import 'video_playback_core.dart';
import 'video_menus_and_headers.dart';

/// Owns player creation, stale attempt checks, failover and lease disposal.
mixin VideoStreamLoading on VideoPlaybackCore {
  int playbackAttempt = 0;
  int activeCandidateIndex = 0;
  final _skipCacheUrls = <String>{};
  int runtimeRecoveries = 0;
  bool _recoveringRuntimeError = false;
  bool _refreshed = false;
  Duration lastPosition = Duration.zero;
  Timer? _recoveryTimer;

  void resetCandidates() {
    resolved = null;
    activeCandidateIndex = 0;
    _skipCacheUrls.clear();
    runtimeRecoveries = 0;
    _recoveringRuntimeError = false;
    _refreshed = false;
    lastPosition = Duration.zero;
    _recoveryTimer?.cancel();
    _recoveryTimer = null;
  }

  @override
  Future<void> reloadQuality(Duration? position) {
    final video = resolved;
    resetCandidates();
    resolved = video;
    playbackStartedAt = null;
    return _start(resumePosition: position);
  }

  Future<void> _fallbackToAuto(Duration? position) {
    onPlaybackQualityExhausted();
    runtimeRecoveries = 0;
    return _start(refreshed: _refreshed, resumePosition: position);
  }

  void onControllerTick() {
    syncKeepScreenOn();
    final player = playerController;
    if (player == null) return;
    final value = player.value;
    if (value.hasError) {
      if (_recoveringRuntimeError || !canPlay || handedOffToFloating) return;
      _recoveringRuntimeError = true;
      final resumePos = isLive
          ? null
          : (lastPosition > Duration.zero ? lastPosition : value.position);
      final candidates =
          resolvePlaybackCandidates().map(webUrl).whereType<String>().toList();
      final url =
          candidates.isNotEmpty && activeCandidateIndex < candidates.length
              ? candidates[activeCandidateIndex]
              : null;
      final classified = classifyPlaybackFailure(
        null,
        description: value.errorDescription,
        url: url,
      );
      DiagnosticLog.app.record(
        DiagnosticEvent.videoPlayback,
        DiagnosticOutcome.failed,
        target: isLive ? DiagnosticTarget.liveStream : DiagnosticTarget.video,
        stage: DiagnosticStage.runtime,
        reason: classified.reason,
        http: classified.http,
        path: url,
      );
      if (widget.localSource == null && runtimeRecoveries < 2) {
        runtimeRecoveries++;
        final store = boundStore, owner = mediaOwner;
        final hadLocal = localLease != null;
        if (hadLocal && url != null) {
          _skipCacheUrls.add(url);
          if (store != null && owner != null) {
            unawaited(store.evictCachedMedia(owner, url));
          }
        }
        final nextCandidateIndex =
            (!hadLocal && activeCandidateIndex + 1 < candidates.length)
                ? activeCandidateIndex + 1
                : activeCandidateIndex;
        final shouldRefresh = !hadLocal &&
            nextCandidateIndex == activeCandidateIndex &&
            !_refreshed &&
            widget.refresh != null;
        final immediate =
            hadLocal || nextCandidateIndex != activeCandidateIndex;
        final delay = immediate
            ? Duration.zero
            : shouldRefresh
                ? const Duration(milliseconds: 300)
                : Duration(
                    milliseconds: runtimeRecoveries == 1 ? 400 : 1200,
                  );

        final attempt = playbackAttempt;
        Future<void> recover() async {
          if (!isCurrentAttempt(attempt)) return;
          if (shouldRefresh) {
            try {
              final fresh = await widget.refresh!();
              if (!isCurrentAttempt(attempt)) return;
              if (fresh != null &&
                  fresh.effectiveStreamCandidates
                      .any((u) => webUrl(u) != null)) {
                applyRefreshedVideo(fresh);
                _skipCacheUrls.clear();
                await _start(
                  refreshed: true,
                  candidateIndex: 0,
                  resumePosition: resumePos,
                );
                return;
              }
            } catch (_) {
              if (!isCurrentAttempt(attempt)) return;
            }
          }
          await _start(
            refreshed: _refreshed,
            candidateIndex: nextCandidateIndex,
            resumePosition: resumePos,
          );
        }

        _recoveryTimer?.cancel();
        if (delay == Duration.zero) {
          _recoveryTimer = null;
          scheduleMicrotask(() => unawaited(recover()));
        } else {
          _recoveryTimer = Timer(delay, () {
            _recoveryTimer = null;
            unawaited(recover());
          });
        }
        return;
      }
      if (manualQualityActive) {
        unawaited(_fallbackToAuto(resumePos));
        return;
      }
      player.removeListener(onControllerTick);
      final lease = localLease;
      localLease = null;
      if (mounted) {
        update(() {
          playerController = null;
          playbackError = Copy.unableToPlayThisVideoTryAgain;
        });
        viewerChrome.showControls();
      } else {
        playerController = null;
      }
      syncKeepScreenOn(force: false);
      syncControlsAutoHide();
      if (!handedOffToFloating && !FloatingVideoManager.instance.isActive) {
        unawaited(MediaSystemControl.setAutoPip(
          enabled: false,
          owner: keepScreenOnOwner,
        ));
        unawaited(MediaSystemControl.clearNowPlaying(owner: keepScreenOnOwner));
      }
      disposeVideo(player, lease);
      return;
    }
    if (!value.isInitialized) return;
    syncControlsAutoHide();
    if (!isLive) {
      lastPosition = value.position;
    }
    final playing = value.isPlaying;
    // Loop, seek and volume changes can notify listeners before manual play.
    if (!playing && playbackStartedAt == null && !lastSyncedPlaying) return;
    if (playing) {
      playbackStartedAt ??= clock.now();
      checkUnmutedWatchStreak();
      if (runtimeRecoveries > 0 &&
          clock.now().difference(playbackStartedAt!) >
              const Duration(seconds: 10)) {
        runtimeRecoveries = 0;
      }
    }
    final now = DateTime.now();
    if (playing != lastSyncedPlaying) {
      lastSyncedPlaying = playing;
      syncAutoPip();
      syncNowPlaying(force: true);
    } else if (now.difference(lastNowPlayingSync).inMilliseconds >= 1000) {
      syncNowPlaying(force: true);
    }
  }

  void startNewPlayback() {
    if (!canPlay) return;
    FloatingVideoManager.instance.close();
    unawaited(_start());
  }

  bool isCurrentAttempt(int attempt) =>
      mounted && canPlay && attempt == playbackAttempt;

  void retryFromUser() {
    if (playbackError == null && playerController?.value.hasError != true)
      return;
    activeCandidateIndex = 0;
    _skipCacheUrls.clear();
    runtimeRecoveries = 0;
    _recoveringRuntimeError = false;
    _refreshed = false;
    lastPosition = Duration.zero;
    unawaited(_start());
  }

  Future<void> _start({
    bool refreshed = false,
    int candidateIndex = 0,
    Duration? resumePosition,
  }) async {
    _recoveryTimer?.cancel();
    _recoveryTimer = null;
    if (!canPlay) return;
    final attempt = ++playbackAttempt;
    _refreshed = refreshed;
    activeCandidateIndex = candidateIndex;
    _recoveringRuntimeError = false;
    if (resumePosition == null) {
      lastPosition = Duration.zero;
    } else {
      lastPosition = resumePosition;
    }
    final previous = playerController, previousLease = localLease;
    previous?.removeListener(onControllerTick);
    localLease = null;
    update(() {
      clearGestureState();
      playerController = null;
      playbackError = null;
    });
    syncKeepScreenOn();
    if (previous != null || previousLease != null) {
      disposeVideo(previous, previousLease);
    }
    if (!isCurrentAttempt(attempt)) return;
    var candidates =
        resolvePlaybackCandidates().map(webUrl).whereType<String>().toList();
    final source = widget.localSource;
    if (source == null &&
        !refreshed &&
        widget.refresh != null &&
        candidates.isNotEmpty &&
        candidates.every((u) => isVideoStreamUrlExpired(u, now: clock.now()))) {
      DiagnosticLog.app.record(
        DiagnosticEvent.videoPlayback,
        DiagnosticOutcome.expired,
        target: isLive ? DiagnosticTarget.liveStream : DiagnosticTarget.video,
        stage: DiagnosticStage.refresh,
        reason: DiagnosticReason.expired,
        path: candidates.first,
      );
      try {
        final fresh = await widget.refresh!();
        if (!isCurrentAttempt(attempt)) return;
        if (fresh != null &&
            fresh.effectiveStreamCandidates.any((u) => webUrl(u) != null)) {
          applyRefreshedVideo(fresh);
          refreshed = true;
          _refreshed = true;
          _skipCacheUrls.clear();
          candidateIndex = 0;
          activeCandidateIndex = 0;
          candidates = resolvePlaybackCandidates()
              .map(webUrl)
              .whereType<String>()
              .toList();
        }
      } catch (_) {
        if (!isCurrentAttempt(attempt)) return;
      }
    }
    if (candidates.isEmpty && source == null) {
      if (manualQualityActive) return _fallbackToAuto(resumePosition);
      update(() => playbackError = Copy.thisVideoCanOnlyBeViewedOn);
      return;
    }
    final activeIndex =
        source != null ? 0 : candidateIndex.clamp(0, candidates.length - 1);
    activeCandidateIndex = activeIndex;
    final url = source != null ? null : candidates[activeIndex];
    VideoPlayerController? controller;
    MediaFileLease? local;
    var attached = false;
    try {
      final store = boundStore, owner = mediaOwner;
      local = source != null
          ? await source(() => isCurrentAttempt(attempt))
          : (store == null || owner == null || _skipCacheUrls.contains(url!))
              ? null
              : await store.media.cachedLease(owner, url);
      if (!isCurrentAttempt(attempt)) {
        local?.release();
        local = null;
        return;
      }
      if (source != null && local == null) {
        update(() => playbackError = Copy.unableToPlayThisVideoTryAgain);
        return;
      }
      final autoPlay = autoPlayAfterSwitch;
      if (autoPlay || muted) {
        await MediaSystemControl.setAudioMixWithOthers(muted);
        if (!isCurrentAttempt(attempt)) {
          local?.release();
          return;
        }
      }
      final options = VideoPlayerOptions(
        mixWithOthers: muted || !autoPlay,
        allowBackgroundPlayback: true,
        preventsDisplaySleepDuringVideoPlayback: false,
      );
      final created = local != null
          ? VideoPlayerController.file(local.file, videoPlayerOptions: options)
          : VideoPlayerController.networkUrl(
              Uri.parse(url!),
              httpHeaders: videoHttpHeaders(isLive: isLive),
              formatHint: isHlsUrl(url) ? VideoFormat.hls : null,
              videoPlayerOptions: options,
            );
      controller = created;
      await created.initialize().timeout(const Duration(seconds: 25));
      if (!isCurrentAttempt(attempt)) {
        disposeVideo(created, local);
        return;
      }
      update(() {
        playerController = created;
        localLease = local;
      });
      attached = true;
      created.addListener(onControllerTick);
      if (!isLive) {
        await created.setLooping(VideoPlaybackSettings.loopVideo.value);
        if (baseSpeed != 1.0) {
          await created.setPlaybackSpeed(baseSpeed);
        }
        if (resumePosition != null && resumePosition > Duration.zero) {
          final duration = created.value.duration;
          final target = duration > Duration.zero && resumePosition > duration
              ? duration
              : resumePosition;
          await created.seekTo(target);
        }
      }
      await created.setVolume(muted ? 0.0 : 1.0);
      if (!isCurrentAttempt(attempt)) return;
      if (muted) {
        // The ExoPlayer only exists after initialize. Disable its audio track
        // before play can start a silent AudioTrack.
        await MediaSystemControl.setAudioMixWithOthers(true);
        if (!isCurrentAttempt(attempt)) return;
      }
      if (foreground && isRouteTicking && !webFallbackOpen && autoPlay) {
        await created.play();
        playbackStartedAt = clock.now();
        clearedQuickMuteStreak = false;
      }
      if (!isCurrentAttempt(attempt)) return;
      clearAutoPlayOverride();
      syncKeepScreenOn();
      syncAutoPip();
      syncControlsAutoHide(reset: true);
      if (created.value.isPlaying) {
        syncNowPlaying(force: true);
      }
      evaluateCurrentSensorForPrompt();
    } catch (error) {
      final failedLease = local;
      final stillAttached =
          controller != null && identical(playerController, controller);
      if (stillAttached && mounted) {
        update(() {
          playerController = null;
          localLease = null;
        });
      }
      syncKeepScreenOn();
      if (!attached || stillAttached) {
        controller?.removeListener(onControllerTick);
        disposeVideo(controller, failedLease);
      }
      if (!isCurrentAttempt(attempt)) return;
      final classified = classifyPlaybackFailure(error, url: url);
      DiagnosticLog.app.record(
        DiagnosticEvent.videoPlayback,
        error is TimeoutException
            ? DiagnosticOutcome.timedOut
            : DiagnosticOutcome.failed,
        target: isLive ? DiagnosticTarget.liveStream : DiagnosticTarget.video,
        stage:
            failedLease != null ? DiagnosticStage.cache : DiagnosticStage.init,
        reason: classified.reason,
        errorType:
            DiagnosticLog.sanitizeErrorType(error.runtimeType.toString()),
        http: classified.http,
        path: url,
      );
      final store = boundStore, owner = mediaOwner;
      if (failedLease != null && source == null && url != null) {
        _skipCacheUrls.add(url);
        if (store != null && owner != null) {
          unawaited(store.evictCachedMedia(owner, url));
        }
        await _start(
          refreshed: refreshed,
          candidateIndex: activeIndex,
          resumePosition: resumePosition,
        );
        return;
      }
      if (source == null && activeIndex + 1 < candidates.length) {
        await _start(
          refreshed: refreshed,
          candidateIndex: activeIndex + 1,
          resumePosition: resumePosition,
        );
        return;
      }
      if (!refreshed && widget.refresh != null) {
        try {
          final fresh = await widget.refresh!();
          if (!isCurrentAttempt(attempt)) return;
          if (fresh != null &&
              fresh.effectiveStreamCandidates.any((u) => webUrl(u) != null)) {
            applyRefreshedVideo(fresh);
            _skipCacheUrls.clear();
            await _start(
              refreshed: true,
              candidateIndex: 0,
              resumePosition: resumePosition,
            );
            return;
          }
        } catch (_) {/* Keep the existing retry and original-page actions. */}
      }
      if (isCurrentAttempt(attempt)) {
        if (manualQualityActive) return _fallbackToAuto(resumePosition);
        clearAutoPlayOverride();
        update(() => playbackError = Copy.unableToPlayThisVideoTryAgain);
        viewerChrome.showControls();
        syncControlsAutoHide();
        syncKeepScreenOn(force: false);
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
  }

  void stop() {
    clearAutoPlayOverride();
    cancelControlsAutoHide();
    teardownFullscreenAndSensor();
    syncKeepScreenOn(force: false);
    playbackAttempt++;
    _recoveryTimer?.cancel();
    _recoveryTimer = null;
    _recoveringRuntimeError = false;
    clearGestureState();
    playbackStartedAt = null;
    clearedQuickMuteStreak = false;
    if (handedOffToFloating) return;
    final controller = playerController, lease = localLease;
    controller?.removeListener(onControllerTick);
    playerController = null;
    localLease = null;
    if (controller != null) pauseForDisposal(controller);
    disposeVideo(controller, lease);
    if (!FloatingVideoManager.instance.isActive) {
      unawaited(MediaSystemControl.setAutoPip(
        enabled: false,
        owner: keepScreenOnOwner,
      ));
      unawaited(MediaSystemControl.clearNowPlaying(owner: keepScreenOnOwner));
    }
  }

  void pauseForDisposal(VideoPlayerController controller) {
    if (controller.value.isPlaying) {
      unawaited(
          Future<void>.microtask(controller.pause).catchError((Object _) {}));
    }
  }

  void disposeVideo(VideoPlayerController? controller, MediaFileLease? lease) {
    if (controller == null) {
      lease?.release();
      return;
    }
    Future<void> release() async {
      try {
        await controller.dispose();
      } catch (_) {
        // The platform player may already be gone during teardown.
      } finally {
        lease?.release();
      }
    }

    if (mounted) {
      final binding = WidgetsBinding.instance;
      binding.addPostFrameCallback((_) => unawaited(release()));
      binding.ensureVisualUpdate();
    } else {
      unawaited(release());
    }
  }
}
