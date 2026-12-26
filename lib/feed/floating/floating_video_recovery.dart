import 'dart:async';

import 'package:video_player/video_player.dart';

import '../../diagnostics/diagnostic_log.dart';
import '../feed_data.dart';
import '../media_system_control.dart';
import '../video_playback_settings.dart';
import '../video_viewer.dart';
import 'floating_video_manager.dart';
import 'floating_video_session.dart';

/// Runtime stream-recovery flow for [FloatingVideoManager].
extension FloatingVideoRecovery on FloatingVideoManager {
  Future<void> recoverFloatingSession(
    FloatingVideoSession s,
    int generation,
  ) async {
    s.runtimeRecoveries++;
    final resumePosition = s.video.isLive
        ? null
        : (s.lastPosition > Duration.zero
            ? s.lastPosition
            : s.controller.value.position);
    var nextVideo = s.video;
    var candidates =
        s.candidatesFor(nextVideo).map(webUrl).whereType<String>().toList();
    var nextIndex = s.candidateIndex + 1;
    String? nextUrl =
        nextIndex < candidates.length ? candidates[nextIndex] : null;
    if (nextUrl == null && s.refresh != null) {
      try {
        final fresh = await s.refresh!();
        if (!identical(session, s) || generation != recoveryGeneration) {
          return;
        }
        if (fresh != null &&
            fresh.effectiveStreamCandidates.any((u) => webUrl(u) != null)) {
          nextVideo = fresh.withFallback(s.video);
          candidates = s
              .candidatesFor(nextVideo)
              .map(webUrl)
              .whereType<String>()
              .toList();
          nextIndex = 0;
          nextUrl = candidates.firstOrNull;
        }
      } catch (_) {
        if (!identical(session, s) || generation != recoveryGeneration) {
          return;
        }
      }
    }
    if (nextUrl == null && s.qualityId != null) {
      s.qualityId = null;
      nextIndex = 0;
      nextUrl = nextVideo.effectiveStreamCandidates
          .map(webUrl)
          .whereType<String>()
          .firstOrNull;
    }
    if (nextUrl == null) {
      recoveringError = false;
      onPermanentPlaybackError();
      notifyChanged();
      return;
    }

    final options = VideoPlayerOptions(
      mixWithOthers: s.muted,
      allowBackgroundPlayback: true,
      preventsDisplaySleepDuringVideoPlayback: false,
    );
    final replacement = VideoPlayerController.networkUrl(
      Uri.parse(nextUrl),
      httpHeaders: videoHttpHeaders(isLive: nextVideo.isLive),
      formatHint: isHlsUrl(nextUrl) ? VideoFormat.hls : null,
      videoPlayerOptions: options,
    );
    try {
      await replacement.initialize().timeout(const Duration(seconds: 20));
      if (!identical(session, s) || generation != recoveryGeneration) {
        unawaited(replacement.dispose().catchError((Object _) {}));
        return;
      }
      if (!nextVideo.isLive) {
        await replacement.setLooping(VideoPlaybackSettings.loopVideo.value);
        await replacement.setPlaybackSpeed(s.speed);
        if (resumePosition != null && resumePosition > Duration.zero) {
          final dur = replacement.value.duration;
          final target = dur > Duration.zero && resumePosition > dur
              ? dur
              : resumePosition;
          await replacement.seekTo(target);
        }
      }
      await replacement.setVolume(s.muted ? 0.0 : 1.0);
      if (s.muted &&
          identical(session, s) &&
          generation == recoveryGeneration) {
        await MediaSystemControl.setAudioMixWithOthers(true);
      }
      if (identical(session, s) &&
          generation == recoveryGeneration &&
          (foreground || allowsBackgroundPlayback)) {
        await replacement.play();
        if (!foreground && !allowsBackgroundPlayback) {
          await replacement.pause();
        }
      }
      if (!identical(session, s) || generation != recoveryGeneration) {
        unawaited(replacement.dispose().catchError((Object _) {}));
        return;
      }
      final old = s.controller;
      old.removeListener(onControllerTick);
      s.video = nextVideo;
      s.controller = replacement;
      s.candidateIndex = nextIndex;
      replacement.addListener(onControllerTick);
      syncKeepScreenOn();
      recoveringError = false;
      syncAutoPip();
      syncNowPlaying(force: true);
      notifyChanged();
      disposeAfterOverlayUpdate(() => old.dispose().catchError((Object _) {}));
    } catch (error) {
      unawaited(replacement.dispose().catchError((Object _) {}));
      if (identical(session, s) && generation == recoveryGeneration) {
        recoveringError = false;
        final classified = classifyPlaybackFailure(error, url: nextUrl);
        DiagnosticLog.app.record(
          DiagnosticEvent.videoPlayback,
          error is TimeoutException
              ? DiagnosticOutcome.timedOut
              : DiagnosticOutcome.failed,
          target: nextVideo.isLive
              ? DiagnosticTarget.liveStream
              : DiagnosticTarget.video,
          stage: DiagnosticStage.runtime,
          reason: classified.reason,
          errorType:
              DiagnosticLog.sanitizeErrorType(error.runtimeType.toString()),
          http: classified.http,
          path: nextUrl,
        );
        onPermanentPlaybackError();
        notifyChanged();
      }
    }
  }
}
