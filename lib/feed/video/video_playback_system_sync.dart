import 'dart:async';

import 'package:clock/clock.dart';
import 'package:video_player/video_player.dart';

import 'package:flutterweibo/feed/floating_video_overlay.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/video/video_gesture_layer.dart';
import 'package:flutterweibo/feed/video/video_playback_core.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutterweibo/feed/weibo_live_api.dart'
    show localizeWeiboMediaTitle;
import 'package:flutterweibo/ui/app_ui.dart';

const _playbackSpeedOptions = [.75, 1.0, 1.25, 1.5, 2.0];

bool isVideoBackgroundAudioAllowed({required bool muted}) =>
    !muted &&
    VideoPlaybackSettings.backgroundExitBehavior.value ==
        VideoExitBehavior.audioOnly;

bool isVideoAutoPipEnabled() =>
    VideoPlaybackSettings.backgroundExitBehavior.value ==
    VideoExitBehavior.floatingWindow;

void handleVideoRemoteCommand(
  VideoPlaybackCore controller,
  MediaRemoteCommand command,
) {
  final player = controller.playerController;
  if (!controller.mounted ||
      player == null ||
      !controller.canPlay ||
      !controller.isRouteTicking ||
      controller.webFallbackOpen ||
      controller.handedOffToFloating) {
    return;
  }
  switch (command.action) {
    case MediaRemoteAction.play:
      if (!player.value.isPlaying) {
        unawaited(controller.toggle(allowBackground: true));
      }
    case MediaRemoteAction.pause:
      unawaited(controller.applyVideoChange(() => player.pause()));
    case MediaRemoteAction.togglePlayPause:
      unawaited(controller.toggle(allowBackground: true));
    case MediaRemoteAction.seekForward:
      if (controller.isLive) return;
      final v = player.value;
      final target = (v.position + const Duration(seconds: 10))
          .inMicroseconds
          .clamp(0, v.duration.inMicroseconds);
      unawaited(controller.applyVideoChange(
          () => player.seekTo(Duration(microseconds: target))));
    case MediaRemoteAction.seekBackward:
      if (controller.isLive) return;
      final v = player.value;
      final target = (v.position - const Duration(seconds: 10))
          .inMicroseconds
          .clamp(0, v.duration.inMicroseconds);
      unawaited(controller.applyVideoChange(
          () => player.seekTo(Duration(microseconds: target))));
    case MediaRemoteAction.stop:
      unawaited(controller.applyVideoChange(() => player.pause()));
      unawaited(MediaSystemControl.setAutoPip(
        enabled: false,
        owner: controller.keepScreenOnOwner,
      ));
      unawaited(MediaSystemControl.clearNowPlaying(
        owner: controller.keepScreenOnOwner,
      ));
    case MediaRemoteAction.pipRestored:
      if (controller.pausedForNativePip) {
        controller.pausedForNativePip = false;
        if (!controller.isLive) {
          if (command.positionMs case final ms? when ms >= 0) {
            unawaited(controller.applyVideoChange(
                () => player.seekTo(Duration(milliseconds: ms))));
          }
        }
        if (command.isPlaying == true) {
          unawaited(controller.applyVideoChange(() => player.play()));
        }
      }
  }
}

mixin VideoPlaybackSystemSync on VideoPlaybackCore, VideoGestureLayer {
  Future<void> chooseSpeed() async {
    final player = playerController;
    if (player == null || !canPlay || isSpeedSheetOpen || isLive) return;
    isSpeedSheetOpen = true;
    syncControlsAutoHide();
    try {
      final selected = await showAppActionSheet<double>(
        context,
        title: strings.videoPlaybackSpeed,
        selectionFeedback: true,
        actions: [
          for (final rate in _playbackSpeedOptions)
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
      if (mounted && player == playerController) syncNowPlaying(force: true);
    } finally {
      isSpeedSheetOpen = false;
      if (mounted) syncControlsAutoHide(reset: true);
    }
  }

  bool get isSpeedSheetOpen;
  set isSpeedSheetOpen(bool value);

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
    if (!mounted || playerController != player) return;
    syncControlsAutoHide(reset: true);
  }

  @override
  Future<void> applyMute(VideoPlayerController player, bool muted) async {
    bool current() =>
        mounted &&
        !handedOffToFloating &&
        canPlay &&
        playerController == player &&
        this.muted == muted;
    if (!current()) return;
    if (muted) {
      await applyVideoChange(() => player.setVolume(0.0));
      if (!current()) return;
    }
    await syncVideoAudioMix(muted, current);
    if (!current()) return;
    if (muted) {
      unawaited(MediaSystemControl.clearNowPlaying(owner: keepScreenOnOwner));
      if (isVideoAutoPipEnabled()) {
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
                unawaited(VideoPlaybackSettings.setMuteVideo(true)
                    .catchError((Object _) {}));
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
    if (!mounted || handedOffToFloating || isLive) return;
    final next = !VideoPlaybackSettings.loopVideo.value;
    unawaited(AppHaptics.selection(context));
    final player = playerController;
    try {
      await VideoPlaybackSettings.setLoopVideo(next);
    } catch (_) {
      return;
    }
    if (!mounted ||
        handedOffToFloating ||
        playerController != player ||
        VideoPlaybackSettings.loopVideo.value != next) return;
    if (player != null) {
      await applyVideoChange(() => player.setLooping(next));
    }
    if (mounted && playerController == player && !handedOffToFloating) {
      showAppToast(
        context,
        next ? strings.videoLoopEnabledToast : strings.videoLoopDisabledToast,
      );
      syncControlsAutoHide(reset: true);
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
    if (!mounted ||
        player == null ||
        !player.value.isInitialized ||
        player.value.hasError ||
        !canPlay ||
        !isRouteTicking ||
        handedOffToFloating ||
        webFallbackOpen) {
      return;
    }
    final size = player.value.size;
    unawaited(MediaSystemControl.setAutoPip(
      enabled: isVideoAutoPipEnabled(),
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
    if (!mounted ||
        player == null ||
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
      backgroundAllowed: isVideoBackgroundAudioAllowed(muted: muted),
      isLive: isLive,
      owner: keepScreenOnOwner,
    ));
  }
}
