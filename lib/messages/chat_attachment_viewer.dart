import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import '../feed/floating_video_overlay.dart';
import '../feed/video_playback_settings.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../reading/reading_store.dart';
import '../reading/reading_history.dart';
import 'chat_file_attachment.dart';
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
  bool _started = false,
      _loading = true,
      _exporting = false,
      _playbackError = false,
      _foreground = true;
  Object? _error;
  bool get _current => mounted && _store?.owner.value == widget.uid;
  void _ownerChanged() {
    if (_store?.owner.value == widget.uid) return;
    _player?.pause();
    if (mounted)
      setState(() {
        _file = null;
        _error = Copy.logInToContinue;
      });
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

  Future<void> _load() async {
    if (widget.preview && widget.attachment.kind == ChatAttachmentKind.video) {
      FloatingVideoManager.instance.close();
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final file = await _store?.media
          .obtain(widget.uid, widget.attachment.url, attachment: true);
      if (!_current) return;
      if (file == null)
        throw const FileSystemException('Attachment unavailable');
      setState(() => _file = file);
      if (widget.preview && widget.attachment.kind != ChatAttachmentKind.file) {
        final player = VideoPlayerController.file(file);
        _player = player;
        try {
          await player.initialize();
          if (_current &&
              _foreground &&
              widget.attachment.kind == ChatAttachmentKind.video &&
              VideoPlaybackSettings.autoPlayVideo.value) {
            await player.play();
          }
          if (_current) setState(() {});
        } catch (_) {
          if (_current) setState(() => _playbackError = true);
        }
      }
    } catch (_) {
      if (_current || mounted && _store == null)
        setState(() => _error = Copy.unableToLoadPleaseTryAgainLater);
    } finally {
      if (mounted) setState(() => _loading = false);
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
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final attachment = widget.attachment;
    final player = _player;
    return Scaffold(
      appBar: AppBar(
          title: Text(attachment.name.isNotEmpty
              ? attachment.name
              : strings.chatAttachment)),
      body: Stack(children: [
        Center(
            child: _loading && _file == null
                ? const CircularProgressIndicator()
                : _error != null
                    ? Column(mainAxisSize: MainAxisSize.min, children: [
                        UiText(_error!),
                        TextButton(onPressed: _load, child: Text(strings.retry))
                      ])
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
                                              : player.play(),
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
