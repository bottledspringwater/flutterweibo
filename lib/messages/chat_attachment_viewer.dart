import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import '../emoji/safe_emoji_text.dart';
import '../feed/floating_video_overlay.dart';
import '../feed/media_system_control.dart';
import '../feed/video_playback_settings.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../reading/media_cache.dart';
import '../reading/reading_store.dart';
import '../reading/reading_history.dart';
import 'chat_file_attachment.dart';
import 'chat_media_bubbles.dart';
import 'chat_files.dart';
import '../ui/app_ui.dart';

class ChatAttachmentViewer extends StatefulWidget {
  const ChatAttachmentViewer(
      {super.key,
      required this.attachment,
      required this.uid,
      this.preview = true});
  final ChatFileAttachment attachment;
  final String uid;
  final bool preview;
  @override
  State<ChatAttachmentViewer> createState() => _ChatAttachmentViewerState();
}

class _ChatAttachmentViewerState extends State<ChatAttachmentViewer>
    with WidgetsBindingObserver {
  ReadingStore? _store;
  File? _file;
  VideoPlayerController? _player;
  bool _videoMuted = false;
  bool _started = false,
      _loading = true,
      _exporting = false,
      _playbackError = false,
      _foreground = true;
  Object? _error;
  // Cache lease protecting the file shown (or its temporary playback copy)
  // from eviction while the viewer may play or export it.
  MediaFileLease? _lease;
  int _loadRevision = 0;
  bool get _current => mounted && _store?.owner.value == widget.uid;

  /// Disposes the player before releasing the lease that protects its file.
  void _releaseResources() {
    final player = _player, lease = _lease;
    _player = null;
    _lease = null;
    if (player == null) {
      lease?.release();
      return;
    }
    unawaited(() async {
      try {
        await player.dispose();
      } catch (_) {}
      lease?.release();
    }());
  }

  void _ownerChanged() {
    if (_store?.owner.value == widget.uid) return;
    _loadRevision++;
    _releaseResources();
    if (mounted) {
      setState(() {
        _file = null;
        _loading = false;
        _error = Copy.logInToContinue;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _store = ReadingScope.of(context);
      _store?.owner.addListener(_ownerChanged);
      _load();
    }
  }

  Future<void> _play(VideoPlayerController player) async {
    bool current() => _current && _foreground && identical(_player, player);
    if (widget.attachment.kind == ChatAttachmentKind.video) {
      await syncVideoAudioMix(_videoMuted, current);
    }
    if (current()) await player.play();
  }

  Future<void> _load() async {
    final revision = ++_loadRevision;
    bool active() => revision == _loadRevision && _current;
    if (widget.preview && widget.attachment.kind == ChatAttachmentKind.video) {
      FloatingVideoManager.instance.close();
    }
    // A reload replaces whatever the previous attempt left behind.
    _releaseResources();
    setState(() {
      _loading = true;
      _error = null;
      _playbackError = false;
      _file = null;
    });
    // Owned locally until it is handed to `_lease`.
    MediaFileLease? pending;
    try {
      pending = await _store?.media.obtainLease(
          widget.uid, widget.attachment.url,
          attachment: true, isActive: active);
      if (!active()) return;
      if (pending == null)
        throw const FileSystemException('Attachment unavailable');
      final playback =
          widget.preview && widget.attachment.kind != ChatAttachmentKind.file;
      if (playback) {
        // prepareChatPlaybackFile owns (and releases) the source lease.
        final source = pending;
        pending = null;
        pending = await prepareChatPlaybackFile(
            source, widget.attachment.extension, active);
        if (!active()) return;
      }
      final lease = pending;
      pending = null;
      _lease = lease;
      final file = lease.file;
      setState(() => _file = file);
      if (playback) {
        final isVideo = widget.attachment.kind == ChatAttachmentKind.video;
        final muted = isVideo && VideoPlaybackSettings.muteVideo.value;
        final autoPlay = isVideo && VideoPlaybackSettings.autoPlayVideo.value;
        if (muted || autoPlay) {
          await MediaSystemControl.setAudioMixWithOthers(muted);
          if (!active()) return;
        }
        _videoMuted = muted;
        final player = VideoPlayerController.file(
          file,
          videoPlayerOptions: isVideo
              ? VideoPlayerOptions(mixWithOthers: muted || !autoPlay)
              : null,
        );
        _player = player;
        try {
          await player.initialize();
          if (!active()) return;
          if (muted) {
            await player.setVolume(0.0);
            if (!active()) return;
            await MediaSystemControl.setAudioMixWithOthers(true);
            if (!active()) return;
          }
          if (_foreground && autoPlay) {
            await player.play();
          }
          if (active()) setState(() {});
        } catch (_) {
          // A failed or overtaken initialization never keeps its controller.
          if (identical(_player, player)) {
            _player = null;
            unawaited(player.dispose().catchError((Object _) {}));
          }
          if (active()) setState(() => _playbackError = true);
        }
      }
    } catch (_) {
      if (revision == _loadRevision &&
          (_current || mounted && _store == null)) {
        setState(() => _error = Copy.unableToLoadPleaseTryAgainLater);
      }
    } finally {
      pending?.release();
      if (revision == _loadRevision) {
        // Still the latest load, but the owner is gone: nothing may stay held.
        if (!_current) _releaseResources();
        if (mounted) setState(() => _loading = false);
      }
    }
  }

  Future<void> _export() async {
    final file = _file;
    if (!_current || file == null || _exporting) return;
    setState(() => _exporting = true);
    try {
      await ChatFiles.export(
          file,
          widget.attachment.name.isEmpty
              ? 'attachment.${widget.attachment.extension}'
              : widget.attachment.name);
    } catch (_) {
      if (_current)
        showAppToast(context, ui(context, Copy.unableToLoadPleaseTryAgainLater),
            tone: AppToastTone.error);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) _player?.pause();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _store?.owner.removeListener(_ownerChanged);
    _loadRevision++;
    _releaseResources();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final attachment = widget.attachment;
    final player = _player;
    return Scaffold(
      appBar: AppBar(
          title: SafeEmojiText(attachment.name.isNotEmpty
              ? attachment.name
              : strings.chatAttachment)),
      body: Stack(children: [
        Center(
            child: _loading && _file == null
                ? const CircularProgressIndicator()
                : _error != null
                    ? AppStateView(
                        title: _error!, onRetry: _current ? _load : null)
                    : player != null &&
                            player.value.isInitialized &&
                            !_playbackError &&
                            _current
                        ? ValueListenableBuilder<VideoPlayerValue>(
                            valueListenable: player,
                            builder: (context, value, _) => Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (attachment.kind ==
                                          ChatAttachmentKind.video)
                                        AspectRatio(
                                            aspectRatio: value.aspectRatio > 0
                                                ? value.aspectRatio
                                                : 16 / 9,
                                            child: VideoPlayer(player)),
                                      IconButton(
                                          tooltip: value.isPlaying
                                              ? strings.chatPause
                                              : strings.chatPlay,
                                          onPressed: () => value.isPlaying
                                              ? player.pause()
                                              : _play(player),
                                          icon: Icon(
                                              value.isPlaying
                                                  ? Icons.pause_circle_outline
                                                  : Icons.play_circle_outline,
                                              size: 48)),
                                      Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 20),
                                          child: VideoProgressIndicator(player,
                                              allowScrubbing: true)),
                                    ]))
                        : Column(mainAxisSize: MainAxisSize.min, children: [
                            Icon(
                                attachment.kind == ChatAttachmentKind.voice
                                    ? Icons.graphic_eq
                                    : Icons.description_outlined,
                                size: 48),
                            if (_playbackError || !widget.preview)
                              Text(strings.chatPlaybackUnavailable),
                            if (attachment.bytes != null)
                              Text('${(attachment.bytes! / 1024).ceil()} KB'),
                          ])),
        if (_file != null && _current)
          PositionedDirectional(
              end: 20,
              bottom: 24,
              child: SafeArea(
                  child: IconButton.filledTonal(
                      tooltip: strings.mediaDownload,
                      onPressed: _exporting ? null : _export,
                      icon: _exporting
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.save_outlined)))),
      ]),
    );
  }
}
