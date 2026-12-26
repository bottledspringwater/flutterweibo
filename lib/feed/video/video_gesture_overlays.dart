import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/feed/media_viewer_surface.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/ui/app_ui.dart';

enum VideoGestureEdge { left, right }

class VideoHudPill extends StatelessWidget {
  const VideoHudPill({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: .72),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: child,
        ),
      );
}

class VideoBoostOverlay extends StatelessWidget {
  const VideoBoostOverlay({
    super.key,
    required this.viewerChrome,
    required this.boostLocked,
    required this.boostLockedHud,
    required this.boosting,
    required this.preLockSpeed,
    required this.strings,
    required this.speedLabel,
    required this.onRestoreSpeed,
  });

  final MediaViewerController viewerChrome;
  final bool boostLocked;
  final bool boostLockedHud;
  final bool boosting;
  final double preLockSpeed;
  final AppLocalizations strings;
  final String Function(double rate) speedLabel;
  final Future<void> Function() onRestoreSpeed;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: viewerChrome,
        builder: (context, _) {
          final showRestore = viewerChrome.showsControls &&
              boostLocked &&
              !boostLockedHud &&
              !boosting;
          if (!(boostLockedHud && !boosting) && !showRestore) {
            return const SizedBox.shrink();
          }
          final top = MediaQuery.paddingOf(context).top + kToolbarHeight + 12;
          return Positioned(
            top: top,
            left: 12,
            right: 12,
            child: Center(
              child: MediaViewerControlRegion(
                controller: viewerChrome,
                child: boostLockedHud
                    ? AppPressable(
                        key: const ValueKey('video-boost-locked-hud'),
                        borderRadius: BorderRadius.circular(24),
                        onPressed: () => unawaited(onRestoreSpeed()),
                        child: VideoHudPill(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.lock_rounded,
                                  color: Colors.white, size: 16),
                              const SizedBox(width: 6),
                              Text(
                                strings.videoSpeedBoostLocked,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                      )
                    : AppPressable(
                        key: const ValueKey('video-boost-restore-pill'),
                        borderRadius: BorderRadius.circular(24),
                        onPressed: () => unawaited(onRestoreSpeed()),
                        child: VideoHudPill(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.replay_rounded,
                                  color: Colors.white, size: 16),
                              const SizedBox(width: 6),
                              Text(
                                strings.videoSpeedRestore(speedLabel(
                                    preLockSpeed == 2.0 ? 1.0 : preLockSpeed)),
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
          );
        },
      );
}

class VideoGestureHud extends StatelessWidget {
  const VideoGestureHud({
    super.key,
    required this.boosting,
    required this.canLockBoost,
    required this.boostLockArmed,
    required this.seekHud,
    required this.seekAccumulatedSeconds,
    required this.levelHud,
    required this.brightness,
    required this.volume,
    required this.strings,
  });

  final bool boosting;
  final bool canLockBoost;
  final bool boostLockArmed;
  final VideoGestureEdge? seekHud;
  final int seekAccumulatedSeconds;
  final VideoGestureEdge? levelHud;
  final double brightness;
  final double volume;
  final AppLocalizations strings;

  @override
  Widget build(BuildContext context) => Stack(children: [
        if (boosting)
          Positioned(
            top: MediaQuery.paddingOf(context).top + kToolbarHeight + 12,
            left: 12,
            right: 12,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  KeyedSubtree(
                    key: const ValueKey('video-boost-hud'),
                    child: VideoHudPill(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.fast_forward_rounded,
                              color: Colors.white, size: 18),
                          const SizedBox(width: 6),
                          Text(
                            strings.videoSpeedBoost,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (canLockBoost) ...[
                    const SizedBox(height: 8),
                    _BoostLockHintPill(
                      armed: boostLockArmed,
                      strings: strings,
                    ),
                  ],
                ],
              ),
            ),
          ),
        if (seekHud case final edge?)
          Align(
            alignment: Alignment(edge == VideoGestureEdge.left ? -.65 : .65, 0),
            child: KeyedSubtree(
              key: const ValueKey('video-seek-hud'),
              child: VideoHudPill(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: edge == VideoGestureEdge.left
                      ? [
                          const Icon(Icons.fast_rewind_rounded,
                              color: Colors.white, size: 18),
                          const SizedBox(width: 6),
                          Text(
                            strings.videoSeekBackwardSeconds(
                                seekAccumulatedSeconds),
                            style: const TextStyle(
                              color: Colors.white,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ]
                      : [
                          Text(
                            strings.videoSeekForwardSeconds(
                                seekAccumulatedSeconds),
                            style: const TextStyle(
                              color: Colors.white,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Icon(Icons.fast_forward_rounded,
                              color: Colors.white, size: 18),
                        ],
                ),
              ),
            ),
          ),
        if (levelHud case final edge?)
          Align(
            alignment: Alignment(edge == VideoGestureEdge.left ? -.9 : .9, 0),
            child: _VideoLevelIndicator(
              isLeft: edge == VideoGestureEdge.left,
              level: edge == VideoGestureEdge.left ? brightness : volume,
              strings: strings,
            ),
          ),
      ]);
}

class _BoostLockHintPill extends StatelessWidget {
  const _BoostLockHintPill({required this.armed, required this.strings});

  final bool armed;
  final AppLocalizations strings;

  @override
  Widget build(BuildContext context) {
    final disableAnimations = appReduceMotion(context);
    return AnimatedContainer(
      key: const ValueKey('video-boost-lock-hint'),
      duration:
          disableAnimations ? Duration.zero : const Duration(milliseconds: 140),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: armed
            ? Theme.of(context).colorScheme.primary
            : Colors.black.withValues(alpha: .56),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: armed ? Colors.transparent : Colors.white24,
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            armed ? Icons.lock_rounded : Icons.keyboard_arrow_up_rounded,
            color: armed ? Colors.white : Colors.white70,
            size: armed ? 15 : 16,
          ),
          const SizedBox(width: 4),
          Text(
            armed
                ? strings.videoSpeedBoostReleaseToLock
                : strings.videoSpeedBoostSlideUpToLock,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: armed ? Colors.white : Colors.white70,
              fontSize: 12,
              fontWeight: armed ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class _VideoLevelIndicator extends StatelessWidget {
  const _VideoLevelIndicator({
    required this.isLeft,
    required this.level,
    required this.strings,
  });

  final bool isLeft;
  final double level;
  final AppLocalizations strings;

  @override
  Widget build(BuildContext context) {
    final label = isLeft ? strings.videoBrightness : strings.videoVolume;
    return Semantics(
      label: label,
      value: '${(level * 100).round()}%',
      child: VideoHudPill(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: 6,
            height: 65,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: ColoredBox(
                color: Colors.white30,
                child: FractionallySizedBox(
                  heightFactor: level.clamp(0.0, 1.0),
                  alignment: Alignment.bottomCenter,
                  child: const ColoredBox(color: Colors.white),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Icon(
            isLeft
                ? Icons.brightness_6_outlined
                : (level <= 0.01
                    ? Icons.volume_off_outlined
                    : Icons.volume_up_outlined),
            color: Colors.white,
            size: 20,
          ),
        ]),
      ),
    );
  }
}
