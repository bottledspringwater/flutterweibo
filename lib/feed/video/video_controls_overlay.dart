import 'dart:async';
import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../l10n/ui_text.dart';
import '../../reading/cached_image.dart';
import '../../ui/app_ui.dart';
import '../live_stream_badge.dart';
import '../feed_data.dart' show VideoSubtitleMode;
import '../media_system_control.dart';
import '../media_viewer_surface.dart';
import '../video_playback_settings.dart';
import '../weibo_live_api.dart' show localizeWeiboMediaTitle;

import 'video_playback_controller.dart';
import 'video_menus_and_headers.dart';

class VideoControlsOverlay extends StatelessWidget {
  const VideoControlsOverlay({super.key, required this.playback});
  final VideoPlaybackController playback;

  @override
  Widget build(BuildContext context) {
    if (!playback.ownsMedia) {
      return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            automaticallyImplyLeading: false,
            leading:
                GlassCircleButton.maybeLeadingOf(context, darkOverlay: true),
          ));
    }
    if (!playback.widget.active) return _cover();
    final inAndroidPip =
        MediaSystemControl.isInPictureInPicture.value && Platform.isAndroid;
    return ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: playback.playerController ?? playback.idleValue,
        builder: (context, value, child) {
          if (playback.handedOffToFloating &&
              playback.widget.galleryChrome != null) {
            return _cover();
          }
          final player = playback.playerController;
          final failed = playback.playbackError != null || value.hasError;
          final ready = !failed && value.isInitialized && player != null;
          if (inAndroidPip && ready) {
            return ColoredBox(
              color: Colors.black,
              child: _canvas(value, true),
            );
          }
          final canvas = failed || !ready
              ? MediaViewerGestureRegion(
                  controller: playback.viewerChrome,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: playback.viewerChrome.toggleControls,
                    child: failed
                        ? _failure(
                            context,
                            playback.playbackError ??
                                Copy.unableToPlayThisVideoTryAgain)
                        : _canvas(value, ready),
                  ),
                )
              : playback.gestureSurface(value,
                  canvas: _canvas(value, true),
                  centerPlayButton: _centerPlayButton);
          final controls = ready ? _playbackControls(context, value) : null;
          if (playback.widget.galleryChrome != null) {
            return Stack(fit: StackFit.expand, children: [
              canvas,
              _rotatePrompt(),
              if (controls != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: MediaViewerPlaybackControls(
                      controller: playback.viewerChrome, child: controls),
                ),
            ]);
          }
          return MediaViewerScaffold(
              controller: playback.viewerChrome,
              title: SafeEmojiText(
                  localizeWeiboMediaTitle(
                      playback.currentVideo.title, playback.strings),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16)),
              actions: [
                if (playback.widget.localSource == null)
                  ...videoViewerActions(
                    context,
                    playback.viewerChrome,
                    playback.currentVideo,
                    onOpenWebFallback: playback.widget.onOpenWebFallback != null
                        ? playback.openWebFallback
                        : null,
                  )
                else ...[
                  if (playback.widget.onSaveLocal case final save?
                      when playback.localLease != null)
                    GlassTopAction(
                      tooltip: playback.strings.chatSaveAttachment,
                      icon: const Icon(Icons.save_outlined),
                      onPressed: () => save(context),
                    ),
                  GlassTopAction(
                    tooltip: playback.strings.moreOptions,
                    icon: const Icon(Icons.more_horiz),
                    onPressed: () =>
                        unawaited(showVideoMoreOptionsSheet(context)),
                  ),
                ],
              ],
              bodyBuilder: (_, __) => playback.handedOffToFloating
                  ? _cover()
                  : Stack(fit: StackFit.expand, children: [
                      canvas,
                      _rotatePrompt(),
                    ]),
              bottomControls: controls);
        });
  }

  Widget _centerPlayButton(BuildContext context) => Semantics(
        button: true,
        label: ui(context, Copy.playVideo),
        child: AppPressable(
          key: const ValueKey('video-center-play-button'),
          borderRadius: BorderRadius.circular(32),
          onPressed: playback.toggle,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: .56),
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: .22),
                width: 1,
              ),
            ),
            child: const SizedBox.square(
              dimension: 64,
              child: Icon(
                Icons.play_arrow_rounded,
                color: Colors.white,
                size: 38,
              ),
            ),
          ),
        ),
      );

  Widget _rotatePrompt() => ListenableBuilder(
        listenable: playback.viewerChrome,
        builder: (context, _) {
          final orientation = playback.rotatePromptOrientation;
          if (orientation == null) return const SizedBox.shrink();
          final bottom = (playback.viewerChrome.showsControls ? 96.0 : 24.0) +
              MediaQuery.paddingOf(context).bottom;
          return Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(bottom: bottom),
              child: MediaViewerControlRegion(
                controller: playback.viewerChrome,
                child: AppPressable(
                  key: const ValueKey('video-rotate-prompt-pill'),
                  borderRadius: BorderRadius.circular(20),
                  onPressed: () => playback.enterFullscreen(orientation),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: .66),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white24, width: 1),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.screen_rotation_rounded,
                            color: Colors.white, size: 18),
                        const SizedBox(width: 6),
                        Text(
                          playback.strings.videoRotateToFullscreen,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 13),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );

  Widget _cover() => Center(
          child: switch (playback.currentVideo.coverUrl) {
        final url? => CachedImage(url,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const SizedBox()),
        null => const SizedBox(),
      });

  Widget _canvas(VideoPlayerValue value, bool ready) {
    const spinner =
        Center(child: CircularProgressIndicator(color: Colors.white));
    final player = playback.playerController;
    if (!ready || player == null) {
      return Stack(fit: StackFit.expand, children: [_cover(), spinner]);
    }
    final subtitle = playback.activeSubtitleText(value.position);
    return Stack(fit: StackFit.expand, children: [
      Center(
        child: AspectRatio(
          aspectRatio: value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
          child: Stack(fit: StackFit.expand, children: [
            VideoPlayer(player),
            if (value.isBuffering) spinner,
          ]),
        ),
      ),
      if (subtitle != null && subtitle.isNotEmpty)
        IgnorePointer(
            child: ListenableBuilder(
                listenable: playback.viewerChrome,
                builder: (context, child) => Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                        padding: EdgeInsets.only(
                            left: 20,
                            right: 20,
                            bottom: (playback.viewerChrome.showsControls
                                    ? 104.0
                                    : 24.0) +
                                MediaQuery.paddingOf(context).bottom),
                        child: child)),
                child: Container(
                    decoration: BoxDecoration(
                        color: const Color(0xB3000000),
                        borderRadius: BorderRadius.circular(8)),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: SafeEmojiText(subtitle,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            height: 1.3,
                            decoration: TextDecoration.none))))),
    ]);
  }

  Widget _controlIcon({
    Key? key,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
    bool active = false,
  }) =>
      Tooltip(
        message: tooltip,
        child: AppPressable(
          key: key,
          borderRadius: BorderRadius.circular(20),
          onPressed: onPressed,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(
              icon,
              size: 20,
              color: active ? Colors.white : Colors.white70,
            ),
          ),
        ),
      );

  Widget _playbackControls(BuildContext context, VideoPlayerValue value) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
              color: Colors.black54, borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                8, playback.isLive ? 6 : 0, 8, playback.isLive ? 6 : 0),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (!playback.isLive && playback.playerController != null)
                VideoProgressIndicator(playback.playerController!,
                    allowScrubbing: true,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    colors: const VideoProgressColors(
                        playedColor: Colors.white,
                        bufferedColor: Colors.white38,
                        backgroundColor: Colors.white12)),
              LayoutBuilder(builder: (context, constraints) {
                // Preserve a readable time counter on compact portrait screens.
                final minWidth = 230.0 +
                    (playback.hasSubtitles ? 36 : 0) +
                    (playback.shouldShowQualityButton ? 56 : 0);
                final row = Row(children: [
                  Tooltip(
                    message:
                        ui(context, value.isPlaying ? Copy.pause : Copy.play),
                    child: AppPressable(
                      borderRadius: BorderRadius.circular(20),
                      onPressed: playback.toggle,
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Icon(
                          value.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: playback.isLive
                        ? Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: LiveStreamBadge(
                                key: const ValueKey('video-live-badge'),
                                label: playback.strings.liveStatusLive),
                          )
                        : Text(
                            '${videoTime(value.position)} / ${videoTime(value.duration)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white70,
                                fontFeatures: [FontFeature.tabularFigures()],
                                fontSize: 12),
                          ),
                  ),
                  _controlIcon(
                    tooltip: playback.muted
                        ? playback.strings.videoUnmute
                        : playback.strings.videoMute,
                    icon: playback.muted
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded,
                    active: !playback.muted,
                    onPressed: () => unawaited(playback.toggleMute()),
                  ),
                  if (!playback.isLive)
                    _controlIcon(
                      tooltip: VideoPlaybackSettings.loopVideo.value
                          ? playback.strings.videoLoopOn
                          : playback.strings.videoLoopOff,
                      icon: VideoPlaybackSettings.loopVideo.value
                          ? Icons.repeat_one_rounded
                          : Icons.repeat_rounded,
                      active: VideoPlaybackSettings.loopVideo.value,
                      onPressed: () => unawaited(playback.toggleLoop()),
                    ),
                  if (playback.hasSubtitles)
                    _controlIcon(
                        key: const ValueKey('video-subtitle-button'),
                        tooltip: playback.strings.videoSubtitles,
                        icon: playback.subtitleMode == VideoSubtitleMode.off
                            ? Icons.closed_caption_off_rounded
                            : Icons.closed_caption_rounded,
                        active: playback.subtitleMode != VideoSubtitleMode.off,
                        onPressed: playback.chooseSubtitles),
                  if (playback.shouldShowQualityButton)
                    Tooltip(
                        message: playback.strings.videoQuality,
                        child: AppPressable(
                            key: const ValueKey('video-quality-button'),
                            borderRadius: BorderRadius.circular(8),
                            onPressed: playback.chooseQuality,
                            child: Container(
                                width: 56,
                                height: 36,
                                alignment: Alignment.center,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 5),
                                decoration: BoxDecoration(
                                    color: Colors.white12,
                                    borderRadius: BorderRadius.circular(8)),
                                child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                        playback.currentQualityBadgeLabel,
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w500)))))),
                  if (!playback.isLive) ...[
                    const SizedBox(width: 4),
                    Tooltip(
                      message: playback.strings.videoPlaybackSpeed,
                      child: AppPressable(
                        borderRadius: BorderRadius.circular(8),
                        onPressed: playback.chooseSpeed,
                        child: Container(
                          width: 48,
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          decoration: BoxDecoration(
                            color: playback.baseSpeed != 1.0
                                ? Theme.of(context)
                                    .colorScheme
                                    .primary
                                    .withValues(alpha: .35)
                                : Colors.white12,
                            borderRadius: BorderRadius.circular(8),
                            border: playback.baseSpeed != 1.0
                                ? Border.all(color: Colors.white24, width: 1)
                                : null,
                          ),
                          alignment: Alignment.center,
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                playback.speedLabel(playback.baseSpeed),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              )),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 2),
                  _controlIcon(
                    key: const ValueKey('video-fullscreen-button'),
                    tooltip: playback.isEffectiveLandscape
                        ? playback.strings.videoExitFullscreen
                        : playback.strings.videoEnterFullscreen,
                    icon: playback.isEffectiveLandscape
                        ? Icons.fullscreen_exit_rounded
                        : Icons.fullscreen_rounded,
                    active: playback.isEffectiveLandscape,
                    onPressed: playback.toggleFullscreen,
                  ),
                ]);
                if (constraints.maxWidth >= minWidth) return row;
                return FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(width: minWidth, child: row));
              }),
            ]),
          ),
        ),
      );

  Widget _failure(BuildContext context, Object message) => Center(
      child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.videocam_off_outlined,
                color: Colors.white70, size: 40),
            const SizedBox(height: 12),
            UiText(message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, height: 1.5)),
            const SizedBox(height: 16),
            if (playback.currentVideo.effectiveStreamCandidates.isNotEmpty ||
                playback.widget.localSource != null ||
                playback.widget.refresh != null)
              MediaViewerControlRegion(
                  controller: playback.viewerChrome,
                  child: AppPillButton(
                      prominent: true,
                      onPressed: playback.retryFromUser,
                      label: const UiText(Copy.retry))),
            if (playback.currentVideo.pageUrl != null) ...[
              const SizedBox(height: 8),
              MediaViewerControlRegion(
                  controller: playback.viewerChrome,
                  child: AppPillButton(
                      onPressed: playback.widget.onOpenWebFallback != null
                          ? () => unawaited(playback.openWebFallback(context))
                          : () =>
                              openOriginalVideo(context, playback.currentVideo),
                      label: playback.isLive
                          ? Text(playback.strings.liveOpenWebRoom)
                          : const UiText(Copy.openOriginalVideo))),
            ],
          ])));
}
