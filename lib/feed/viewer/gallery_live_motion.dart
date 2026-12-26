import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../diagnostics/diagnostic_log.dart';
import '../../reading/cached_image.dart';
import '../../reading/media_cache.dart';
import '../../reading/reading_history.dart';
import '../feed_data.dart';
import '../floating_video_overlay.dart';
import '../media_system_control.dart';
import '../video_playback_settings.dart';
import '../video_viewer.dart';
import '../../ui/app_ui.dart';

bool canUpdateLivePhotoAudioMix(bool mix) {
  if (!mix) return true;
  final session = FloatingVideoManager.instance.session;
  return session == null || session.muted;
}

/// Live Photo motion pre-warm / press-to-play state shared by the gallery
/// image page. UI-facing changes are announced through [motionRevision] so
/// only the clip overlay and pill rebuild, not the zoomable image.
mixin GalleryLiveMotion<T extends StatefulWidget> on State<T> {
  PostImage get motionImage;
  bool get motionActive;
  void onMotionHold(bool holding);

  /// Bumped whenever motion UI state changes.
  final motionRevision = ValueNotifier<int>(0);

  void updateMotionUi(VoidCallback change) {
    change();
    motionRevision.value++;
  }

  void initMotion() {
    VideoPlaybackSettings.muteLivePhoto.addListener(syncMotionVolume);
    if (motionActive) scheduleWarm();
  }

  void disposeMotion() {
    VideoPlaybackSettings.muteLivePhoto.removeListener(syncMotionVolume);
  }

  void disposeMotionRevision() => motionRevision.dispose();

  /// Applies the live-clip part of `didUpdateWidget`.
  void motionDidUpdate({
    required bool wasActive,
    required String? oldLiveVideoUrl,
  }) {
    if (!motionActive || motionImage.liveVideoUrl != oldLiveVideoUrl) {
      releaseMotion();
      motionFailed = false;
    }
    if (motionActive &&
        (!wasActive || motionImage.liveVideoUrl != oldLiveVideoUrl)) {
      scheduleWarm();
    }
  }

  VideoPlayerController? motion;
  MediaFileLease? motionLease;
  // Pre-warmed decoder state: `motionLoading` while initializing,
  // `motionReady` once the paused controller sits on frame 0, and
  // `showMotion` only after playback has really started.
  bool motionLoading = false, motionReady = false, motionFailed = false;
  bool showMotion = false, pressing = false;
  int motionRequest = 0;
  Timer? revealTimer;
  Future<void> motionOps = Future<void>.value();

  void scheduleWarm() {
    final request = motionRequest;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && request == motionRequest) _startWarmMotion();
    });
  }

  void _startWarmMotion() {
    final pending = warmMotion();
    final request = motionRequest;
    unawaited(pending.catchError((Object _) {
      if (mounted && motionRequest == request && motionLoading) failMotion();
    }));
  }

  /// Initializes the clip in the background so a long press can start playing
  /// at once. At most one decoder exists per active page.
  Future<void> warmMotion({bool skipCache = false}) async {
    if (!mounted || !motionActive) return;
    final url = mediaUrl(motionImage.liveVideoUrl);
    if (url == null ||
        !motionImage.isLivePhoto ||
        motion != null ||
        motionLoading) return;
    final request = ++motionRequest;
    bool current() => mounted && motionActive && request == motionRequest;
    final store = ReadingScope.of(context);
    final owner = store?.owner.value;
    updateMotionUi(() {
      motionLoading = true;
      motionFailed = false;
    });
    MediaFileLease? lease;
    if (!skipCache && store != null && owner != null) {
      try {
        lease = await store.media.cachedLease(owner, url);
      } catch (_) {
        lease = null; // Falls back to streaming the URL directly.
      }
    }
    if (!current() || (store != null && store.owner.value != owner)) {
      lease?.release();
      if (current()) updateMotionUi(() => motionLoading = false);
      return;
    }
    final muted = VideoPlaybackSettings.muteLivePhoto.value;
    if (canUpdateLivePhotoAudioMix(muted)) {
      unawaited(MediaSystemControl.setAudioMixWithOthers(muted));
    }
    motionLease = lease;
    final options = VideoPlayerOptions(mixWithOthers: muted);
    VideoPlayerController? controller;
    try {
      controller = lease != null
          ? VideoPlayerController.file(lease.file, videoPlayerOptions: options)
          : VideoPlayerController.networkUrl(Uri.parse(url),
              httpHeaders: cachedImageHeaders(url) ?? const {},
              videoPlayerOptions: options);
      motion = controller;
      await controller.initialize().timeout(const Duration(seconds: 20));
      if (!current() || motion != controller) {
        if (motion == controller) releaseMotion();
        return;
      }
      await controller.setLooping(false);
      if (!current() || motion != controller) return;
      final muteOnStart = VideoPlaybackSettings.muteLivePhoto.value;
      await controller.setVolume(muteOnStart ? 0.0 : 1.0);
      if (!current() || motion != controller) return;
      if ((muteOnStart || muted) && canUpdateLivePhotoAudioMix(muteOnStart)) {
        unawaited(MediaSystemControl.setAudioMixWithOthers(muteOnStart));
      }
      await controller.seekTo(Duration.zero);
      if (!current() || motion != controller) {
        if (motion == controller) releaseMotion();
        return;
      }
      controller.addListener(motionChanged);
      updateMotionUi(() {
        motionLoading = false;
        motionReady = true;
      });
      if (pressing) beginPlayback();
    } catch (error) {
      final isActiveTarget = current() && motion == controller;
      final classified = classifyPlaybackFailure(error, url: url);
      DiagnosticLog.app.record(
        DiagnosticEvent.videoPlayback,
        error is TimeoutException
            ? DiagnosticOutcome.timedOut
            : DiagnosticOutcome.failed,
        target: DiagnosticTarget.livePhoto,
        stage: lease != null ? DiagnosticStage.cache : DiagnosticStage.init,
        reason: classified.reason,
        errorType:
            DiagnosticLog.sanitizeErrorType(error.runtimeType.toString()),
        http: classified.http,
        path: url,
      );
      if (isActiveTarget && !skipCache && lease != null) {
        releaseMotion();
        if (store != null && owner != null) {
          unawaited(Future<void>.sync(() => store.evictCachedMedia(owner, url))
              .catchError((Object _) {}));
        }
        await warmMotion(skipCache: true);
        return;
      }
      if (isActiveTarget) failMotion();
    }
  }

  void failMotion() {
    releaseMotion();
    if (mounted) updateMotionUi(() => motionFailed = true);
  }

  void queueMotion(Future<void> Function() operation) {
    final request = motionRequest;
    motionOps = motionOps.then((_) async {
      if (!mounted || request != motionRequest) return;
      try {
        await operation();
      } catch (_) {
        /* A failing platform call is surfaced by the controller listener. */
      }
    });
  }

  void startMotion() {
    pressing = true;
    onMotionHold(true);
    unawaited(AppHaptics.medium(context));
    if (motionReady) {
      beginPlayback();
    } else if (motion == null && !motionLoading) {
      _startWarmMotion(); // Plays as soon as it is ready.
    }
  }

  void syncMotionVolume() {
    final muted = VideoPlaybackSettings.muteLivePhoto.value;
    if (canUpdateLivePhotoAudioMix(muted)) {
      unawaited(MediaSystemControl.setAudioMixWithOthers(muted));
    }
    final controller = motion;
    if (controller == null || !motionReady) return;
    final volume = muted ? 0.0 : 1.0;
    queueMotion(() async {
      if (motion == controller) await controller.setVolume(volume);
    });
  }

  void beginPlayback() {
    final controller = motion;
    if (controller == null) return;
    queueMotion(() async {
      if (!mounted || !pressing || motion != controller) return;
      await controller
          .setVolume(VideoPlaybackSettings.muteLivePhoto.value ? 0.0 : 1.0);
      if (!mounted || !pressing || motion != controller) return;
      if (controller.value.position != Duration.zero) {
        await controller.seekTo(Duration.zero);
        if (!mounted || !pressing || motion != controller) return;
      }
      await controller.play();
      if (!mounted || !pressing || motion != controller) return;
      // The still photo stays up until a real frame is on screen.
      revealTimer?.cancel();
      revealTimer = Timer(const Duration(milliseconds: 80), revealMotion);
    });
  }

  void revealMotion() {
    final value = motion?.value;
    if (!mounted ||
        !pressing ||
        showMotion ||
        value == null ||
        !value.isPlaying) return;
    updateMotionUi(() => showMotion = true);
  }

  void motionChanged() {
    final value = motion?.value;
    if (value == null) return;
    if (value.hasError) {
      failMotion();
    } else if (value.isCompleted) {
      rewindMotion();
    } else if (pressing && value.isPlaying && value.position > Duration.zero) {
      revealMotion();
    }
  }

  /// Pauses on frame 0 without disposing, so the next press starts at once.
  void rewindMotion() {
    revealTimer?.cancel();
    final controller = motion;
    if (showMotion && mounted) updateMotionUi(() => showMotion = false);
    if (controller == null || !motionReady) return;
    queueMotion(() async {
      await controller.pause();
      if (motion == controller) await controller.seekTo(Duration.zero);
    });
  }

  void endMotion() {
    onMotionHold(false);
    pressing = false;
    rewindMotion();
  }

  void releaseMotion() {
    motionRequest++;
    revealTimer?.cancel();
    final controller = motion, lease = motionLease;
    motion = null;
    motionLease = null;
    motionLoading = motionReady = showMotion = pressing = false;
    controller?.removeListener(motionChanged);
    if (controller != null) {
      final pending = motionOps;
      motionOps = Future<void>.value();
      void release() {
        unawaited(pending.whenComplete(() async {
          try {
            await controller.dispose();
          } catch (_) {
            // The native player may already be gone during teardown.
          } finally {
            lease?.release();
          }
        }).catchError((Object _) {}));
      }

      if (mounted) {
        final binding = WidgetsBinding.instance;
        binding.addPostFrameCallback((_) => release());
        binding.ensureVisualUpdate();
      } else {
        release();
      }
    } else {
      lease?.release();
    }
  }
}
