import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../reading/media_cache.dart';
import 'feed_data.dart';
import 'floating_video_overlay.dart';
import 'media_viewer_surface.dart';

import 'video/video_playback_core.dart';
import 'video/video_playback_controller.dart';
import 'video/video_controls_overlay.dart';

export 'video/video_menus_and_headers.dart' hide openOriginalVideo;

class VideoViewer extends StatelessWidget {
  const VideoViewer({
    super.key,
    required this.video,
    this.refresh,
    this.onOpenWebFallback,
    this.initialSession,
  });

  final PostVideo video;
  final Future<PostVideo?> Function()? refresh;
  final Future<void> Function(BuildContext)? onOpenWebFallback;
  final FloatingVideoSession? initialSession;

  @override
  Widget build(BuildContext context) => MediaVideoPlayback(
        video: video,
        refresh: refresh,
        onOpenWebFallback: onOpenWebFallback,
        initialSession: initialSession,
        localSource: initialSession?.localSource,
        onSaveLocal: initialSession?.onSaveLocal,
      );
}

/// Fullscreen playback for authenticated media resolved to an owned cache file.
class VideoViewerPage extends StatelessWidget {
  const VideoViewerPage({
    super.key,
    required this.video,
    required this.localSource,
    this.onSave,
  });

  final PostVideo video;
  final Future<MediaFileLease?> Function(bool Function()) localSource;
  final Future<void> Function(BuildContext)? onSave;

  @override
  Widget build(BuildContext context) => MediaVideoPlayback(
        video: video,
        localSource: localSource,
        onSaveLocal: onSave,
      );
}

/// Plays the current video in either a standalone route or a gallery page.
class MediaVideoPlayback extends StatefulWidget implements VideoPlaybackConfig {
  const MediaVideoPlayback({
    super.key,
    required this.video,
    this.refresh,
    this.onOpenWebFallback,
    this.galleryChrome,
    this.active = true,
    this.onVideoRefreshed,
    this.localSource,
    this.onSaveLocal,
    this.initialSession,
  });

  final PostVideo video;
  final Future<PostVideo?> Function()? refresh;
  final Future<void> Function(BuildContext)? onOpenWebFallback;
  final MediaViewerController? galleryChrome;
  final bool active;
  final ValueChanged<PostVideo>? onVideoRefreshed;
  final Future<MediaFileLease?> Function(bool Function())? localSource;
  final Future<void> Function(BuildContext)? onSaveLocal;
  final FloatingVideoSession? initialSession;

  @override
  State<MediaVideoPlayback> createState() => _MediaVideoPlaybackState();
}

class _MediaVideoPlaybackState extends State<MediaVideoPlayback>
    with AutomaticKeepAliveClientMixin {
  late final _playback = VideoPlaybackController(() => widget, () => context);

  @override
  bool get wantKeepAlive => widget.galleryChrome != null;

  @override
  void initState() {
    super.initState();
    _playback.attach();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _playback.didChangeDependencies();
  }

  @override
  void didUpdateWidget(covariant MediaVideoPlayback oldWidget) {
    super.didUpdateWidget(oldWidget);
    _playback.didUpdateWidget(oldWidget);
    if (oldWidget.galleryChrome != widget.galleryChrome) updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: _playback,
      builder: (_, __) => VideoControlsOverlay(playback: _playback),
    );
  }

  @override
  void dispose() {
    _playback.dispose();
    super.dispose();
  }
}
