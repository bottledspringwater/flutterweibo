import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import '../live_stream_badge.dart';
import '../weibo_live_api.dart' show localizeWeiboMediaTitle;
import 'floating_video_manager.dart';
import 'floating_video_session.dart';

/// Shared chrome for the floating window, audio pill and collapsed handle.
BoxDecoration floatingDecoration(
  BorderRadius borderRadius, {
  bool translucent = true,
}) =>
    BoxDecoration(
      color: translucent ? Colors.black.withValues(alpha: .88) : Colors.black,
      borderRadius: borderRadius,
      border: Border.all(
        color: Colors.white.withValues(alpha: .22),
        width: .8,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: .42),
          blurRadius: translucent ? 16 : 18,
          offset: const Offset(0, 6),
        ),
      ],
    );

class FloatingMiniIconButton extends StatelessWidget {
  const FloatingMiniIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
        label: tooltip,
        button: true,
        child: AppPressable(
          borderRadius: BorderRadius.circular(appCapsuleRadius),
          haptic: true,
          onPressed: onPressed,
          child: SizedBox.square(
              dimension: 40,
              child: Center(
                  child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: .52),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(icon, color: Colors.white, size: 16),
              ))),
        ),
      );
}

class FloatingCollapseButton extends StatelessWidget {
  const FloatingCollapseButton({
    super.key,
    required this.strings,
    required this.dockedLeft,
    required this.onCollapse,
  });

  final AppLocalizations strings;
  final bool dockedLeft;
  final VoidCallback onCollapse;

  @override
  Widget build(BuildContext context) => FloatingMiniIconButton(
        key: const ValueKey('floating-collapse-button'),
        tooltip: strings.videoCollapseFloating,
        icon: dockedLeft
            ? Icons.chevron_left_rounded
            : Icons.chevron_right_rounded,
        onPressed: onCollapse,
      );
}

/// Play/pause button that listens to the controller itself so only the button
/// (not the surrounding window) rebuilds on playback ticks.
class FloatingPlayPauseButton extends StatelessWidget {
  const FloatingPlayPauseButton({
    super.key,
    required this.controller,
    this.onPress,
  });

  final VideoPlayerController controller;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: controller,
        builder: (context, value, _) => FloatingMiniIconButton(
          tooltip: ui(context, value.isPlaying ? Copy.pause : Copy.play),
          icon: value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
          onPressed: () {
            onPress?.call();
            unawaited(FloatingVideoManager.instance.togglePlayPause());
          },
        ),
      );
}

class FloatingCollapsedHandle extends StatelessWidget {
  const FloatingCollapsedHandle({
    super.key,
    required this.session,
    required this.dockedLeft,
  });

  final FloatingVideoSession session;
  final bool dockedLeft;

  @override
  Widget build(BuildContext context) {
    const radius = Radius.circular(24);
    return DecoratedBox(
      decoration: floatingDecoration(
        dockedLeft
            ? const BorderRadius.horizontal(right: radius)
            : const BorderRadius.horizontal(left: radius),
      ),
      child: ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: session.controller,
        builder: (context, value, _) => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (session.audioOnly)
              Icon(
                Icons.headphones_rounded,
                size: 14,
                color: session.video.isLive ? Colors.redAccent : Colors.white,
              )
            else if (session.video.isLive)
              const SizedBox.square(
                dimension: 7,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.redAccent,
                    shape: BoxShape.circle,
                  ),
                ),
              )
            else
              Icon(
                value.isPlaying
                    ? Icons.play_arrow_rounded
                    : Icons.pause_rounded,
                size: 14,
                color: Colors.white,
              ),
            Icon(
              dockedLeft
                  ? Icons.chevron_right_rounded
                  : Icons.chevron_left_rounded,
              size: 16,
              color: Colors.white,
            ),
          ],
        ),
      ),
    );
  }
}

class FloatingAudioPill extends StatelessWidget {
  const FloatingAudioPill({
    super.key,
    required this.session,
    required this.strings,
    required this.dockedLeft,
    required this.onCollapse,
  });

  final FloatingVideoSession session;
  final AppLocalizations strings;
  final bool dockedLeft;
  final VoidCallback onCollapse;

  @override
  Widget build(BuildContext context) {
    final localizedTitle =
        localizeWeiboMediaTitle(session.video.title, strings);
    return Material(
      color: Colors.transparent,
      child: DecoratedBox(
        key: const ValueKey('floating-audio-pill'),
        decoration: floatingDecoration(BorderRadius.circular(29)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              FloatingCollapseButton(
                strings: strings,
                dockedLeft: dockedLeft,
                onCollapse: onCollapse,
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.headphones_rounded,
                color: session.video.isLive ? Colors.redAccent : Colors.white,
                size: 16,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SafeEmojiText(
                  localizedTitle.isNotEmpty
                      ? localizedTitle
                      : strings.videoAudioOnly,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              FloatingPlayPauseButton(controller: session.controller),
              const SizedBox(width: 4),
              FloatingMiniIconButton(
                tooltip: strings.videoCloseFloating,
                icon: Icons.close_rounded,
                onPressed: FloatingVideoManager.instance.close,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The mini video window. Position/aspect/progress each listen to the
/// controller in their own small builder so the control overlay and chrome are
/// not rebuilt on every playback tick.
class FloatingVideoWindow extends StatelessWidget {
  const FloatingVideoWindow({
    super.key,
    required this.session,
    required this.strings,
    required this.dockedLeft,
    required this.showControls,
    required this.surfaceKey,
    required this.onCollapse,
    required this.onInteract,
  });

  final FloatingVideoSession session;
  final AppLocalizations strings;
  final bool dockedLeft;
  final bool showControls;
  final GlobalKey surfaceKey;
  final VoidCallback onCollapse;
  final VoidCallback onInteract;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: floatingDecoration(
          BorderRadius.circular(14),
          translucent: false,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(13.2),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: ValueListenableBuilder<VideoPlayerValue>(
                  valueListenable: session.controller,
                  builder: (context, value, child) => AspectRatio(
                    aspectRatio:
                        value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
                    child: child,
                  ),
                  child: VideoPlayer(session.controller, key: surfaceKey),
                ),
              ),
              if (session.video.isLive && !showControls)
                Positioned(
                  top: 6,
                  left: 6,
                  child: IgnorePointer(
                    child: LiveStreamBadge(
                        label: strings.liveStatusLive, compact: true),
                  ),
                ),
              if (showControls) _controls(),
              if (!session.video.isLive)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _ProgressBar(controller: session.controller),
                ),
            ],
          ),
        ),
      );

  Widget _controls() => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black.withValues(alpha: .65),
              Colors.transparent,
              Colors.black.withValues(alpha: .72),
            ],
            stops: const [0, .48, 1],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              top: 6,
              left: 6,
              right: 6,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  FloatingCollapseButton(
                    strings: strings,
                    dockedLeft: dockedLeft,
                    onCollapse: onCollapse,
                  ),
                  FloatingMiniIconButton(
                    tooltip: strings.videoCloseFloating,
                    icon: Icons.close_rounded,
                    onPressed: FloatingVideoManager.instance.close,
                  ),
                ],
              ),
            ),
            Positioned(
              bottom: 8,
              left: 6,
              right: 6,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  FloatingPlayPauseButton(
                    controller: session.controller,
                    onPress: onInteract,
                  ),
                  FloatingMiniIconButton(
                    tooltip: session.muted
                        ? strings.videoUnmute
                        : strings.videoMute,
                    icon: session.muted
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded,
                    onPressed: () {
                      onInteract();
                      unawaited(FloatingVideoManager.instance.toggleMute());
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.controller});

  final VideoPlayerController controller;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: controller,
        builder: (context, value, _) => LinearProgressIndicator(
          minHeight: 2.5,
          value: value.duration.inMilliseconds > 0
              ? (value.position.inMilliseconds / value.duration.inMilliseconds)
                  .clamp(0.0, 1.0)
              : null,
          backgroundColor: Colors.white24,
          valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
        ),
      );
}
