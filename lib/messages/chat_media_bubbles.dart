import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../feed/floating_video_overlay.dart';
import '../l10n/app_localizations.dart';
import '../reading/media_cache.dart';
import '../reading/reading_store.dart';
import '../ui/app_theme_data.dart' show appInputRadius;
import '../ui/app_ui.dart';
import 'chat_file_attachment.dart';
import 'chat_voice_recorder.dart';

AppLocalizations _strings(BuildContext context) =>
    AppLocalizations.of(context) ??
    lookupAppLocalizations(Localizations.localeOf(context));

final _playbackExtensionPattern = RegExp(r'^[a-z0-9]{1,12}$');

/// The download cache stores private attachments as .bin. Give native media
/// players a temporary typed URL without renaming or exposing the cache entry.
Future<MediaFileLease> prepareChatPlaybackFile(
  MediaFileLease source,
  String extension,
  bool Function() isActive,
) async {
  Directory? staging;
  var returnedOriginal = false;
  Future<void> clean(Directory? directory) async {
    try {
      await directory?.delete(recursive: true);
    } on FileSystemException {
      // Temporary media is also subject to the OS cache policy.
    }
  }

  try {
    if (!isActive()) throw const MediaCacheCancelled();
    if (!_playbackExtensionPattern.hasMatch(extension)) {
      throw const FormatException('Invalid playback extension');
    }
    if (source.file.path.endsWith('.$extension')) {
      returnedOriginal = true;
      return source;
    }
    if (await source.file.length() > 100 * 1024 * 1024) {
      throw const FormatException('Attachment too large');
    }
    final folder = staging =
        await (await getTemporaryDirectory()).createTemp('weibo-chat-play-');
    final file = await source.file.copy('${folder.path}/attachment.$extension');
    if (!isActive()) throw const MediaCacheCancelled();
    staging = null;
    return MediaFileLease(file, () => unawaited(clean(folder)));
  } finally {
    if (!returnedOriginal) source.release();
    await clean(staging);
  }
}

/// A thread owns one player. Starting a voice message in another thread also
/// releases the previous player and its cache lease.
class ChatVoicePlayback extends ChangeNotifier with WidgetsBindingObserver {
  ChatVoicePlayback() {
    WidgetsBinding.instance.addObserver(this);
  }

  static ChatVoicePlayback? _active;
  Object? _id;
  ReadingStore? _store;
  VideoPlayerController? _player;
  MediaFileLease? _lease;
  int _revision = 0;
  bool _loading = false, _failed = false, _disposed = false;

  bool isPlaying(Object id) => _id == id && _player?.value.isPlaying == true;
  bool isLoading(Object id) => _id == id && _loading;
  bool failed(Object id) => _id == id && _failed;
  VideoPlayerValue? valueFor(Object id) => _id == id ? _player?.value : null;

  Future<void> toggle(
    Object id, {
    required ReadingStore? store,
    required bool Function() current,
    required Future<MediaFileLease?> Function(bool Function()) load,
  }) async {
    if (_disposed || !current() || isLoading(id)) return;
    if (_player case final player? when _id == id && !_failed) {
      try {
        if (player.value.isPlaying) {
          await player.pause();
        } else {
          if (player.value.position >= player.value.duration) {
            await player.seekTo(Duration.zero);
          }
          if (!_disposed && current() && identical(_player, player)) {
            FloatingVideoManager.instance.close();
            await player.play();
          }
        }
      } catch (_) {
        if (!_disposed && identical(_player, player)) _playbackFailed(id);
      }
      return;
    }

    final previous = _active != this ? _active?.stop() : null;
    final stopped = stop();
    _active = this;
    _id = id;
    _store = store;
    _store?.cacheRevision.addListener(stop);
    _loading = true;
    final revision = _revision;
    bool valid() => !_disposed && revision == _revision && current();
    notifyListeners();
    try {
      await previous;
      await stopped;
      if (!valid()) return;
      final lease = await load(valid);
      if (!valid()) {
        lease?.release();
        return;
      }
      if (lease == null) throw StateError('Voice attachment unavailable');
      _lease = lease;
      final player = VideoPlayerController.file(lease.file);
      _player = player;
      player.addListener(_playerChanged);
      await player.initialize().timeout(const Duration(seconds: 20));
      if (valid()) {
        FloatingVideoManager.instance.close();
        await player.play();
      }
    } catch (_) {
      if (valid()) _playbackFailed(id);
    } finally {
      if (valid()) {
        _loading = false;
        notifyListeners();
      } else if (!_disposed && revision == _revision) {
        stop();
      }
    }
  }

  void _playerChanged() {
    final player = _player;
    if (_id case final id? when player?.value.hasError == true) {
      _playbackFailed(id);
    } else if (!_disposed) {
      notifyListeners();
    }
  }

  void _playbackFailed(Object id) {
    stop();
    _id = id;
    _failed = true;
    notifyListeners();
  }

  Future<void> _release(
      VideoPlayerController? player, MediaFileLease? lease) async {
    try {
      await player?.dispose();
    } catch (_) {
      // The native player may already be closed after an interruption.
    } finally {
      lease?.release();
    }
  }

  Future<void> stop() {
    _revision++;
    _store?.cacheRevision.removeListener(stop);
    _store = null;
    if (_active == this) _active = null;
    final player = _player, lease = _lease;
    player?.removeListener(_playerChanged);
    _player = null;
    _lease = null;
    _loading = false;
    _failed = false;
    _id = null;
    final released = _release(player, lease);
    if (!_disposed) notifyListeners();
    return released;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(stop());
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(stop());
    super.dispose();
  }
}

class ChatVoiceBubble extends StatelessWidget {
  const ChatVoiceBubble({
    super.key,
    required this.attachment,
    required this.messageKey,
    required this.playback,
    required this.onPlay,
    required this.onSave,
  });

  final ChatFileAttachment attachment;
  final Object messageKey;
  final ChatVoicePlayback playback;
  final VoidCallback? onPlay, onSave;

  static const _waveform = [
    6.0,
    11.0,
    8.0,
    17.0,
    13.0,
    20.0,
    12.0,
    8.0,
    16.0,
    11.0,
    7.0
  ];

  @override
  Widget build(BuildContext context) {
    final strings = _strings(context);
    final colors = Theme.of(context).colorScheme;
    final media = MediaQuery.of(context);
    return ListenableBuilder(
      listenable: playback,
      builder: (context, _) {
        final playing = playback.isPlaying(messageKey);
        final loading = playback.isLoading(messageKey);
        final failed = playback.failed(messageKey);
        final value = playback.valueFor(messageKey);
        final measured = value?.duration ?? Duration.zero;
        final duration = measured > Duration.zero
            ? measured
            : Duration(seconds: attachment.seconds ?? 0);
        final ratio = !media.disableAnimations &&
                !media.accessibleNavigation &&
                value != null &&
                duration.inMilliseconds > 0
            ? value.position.inMilliseconds / duration.inMilliseconds
            : 0.0;
        return Semantics(
          label: strings.chatVoiceMessage,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 264),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                IconButton.filledTonal(
                  tooltip: playing ? strings.chatPause : strings.chatPlay,
                  onPressed: loading ? null : onPlay,
                  icon: loading
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ExcludeSemantics(
                    child: FittedBox(
                      alignment: AlignmentDirectional.centerStart,
                      fit: BoxFit.scaleDown,
                      child: Row(spacing: 2, children: [
                        for (final (i, height) in _waveform.indexed)
                          Container(
                            width: 3,
                            height: height,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(3),
                              color: ratio * _waveform.length > i
                                  ? colors.primary
                                  : colors.onSurfaceVariant
                                      .withValues(alpha: .55),
                            ),
                          ),
                      ]),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  duration == Duration.zero
                      ? '–:–'
                      : chatMediaDuration(duration),
                  style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()]),
                ),
              ]),
              if (failed)
                AppRow(
                  title: strings.chatPlaybackUnavailable,
                  subtitle: strings.chatSaveAttachment,
                  icon: Icons.save_outlined,
                  onTap: onSave,
                ),
            ]),
          ),
        );
      },
    );
  }
}

class ChatVideoBubble extends StatelessWidget {
  const ChatVideoBubble(
      {super.key, required this.attachment, required this.onOpen});

  final ChatFileAttachment attachment;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final strings = _strings(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final name =
        attachment.name.isEmpty ? strings.chatVideoMessage : attachment.name;
    final seconds = attachment.seconds;
    final border = BorderRadius.circular(appInputRadius);
    return Semantics(
      label: strings.chatVideoMessage,
      button: true,
      enabled: onOpen != null,
      onTap: onOpen,
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 240),
          child: ClipRRect(
            borderRadius: border,
            child: ColoredBox(
              color: colors.surfaceContainerHigh,
              child: AppPressable(
                borderRadius: border,
                onPressed: onOpen,
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(fit: StackFit.expand, children: [
                    Align(
                      alignment: const Alignment(0, -.24),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.onSurface.withValues(alpha: .13),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Icon(Icons.play_arrow_rounded,
                              color: colors.onSurface, size: 26),
                        ),
                      ),
                    ),
                    PositionedDirectional(
                      start: 7,
                      end: 7,
                      bottom: 7,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surface.withValues(alpha: .88),
                          borderRadius: BorderRadius.circular(appInputRadius),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          child: Text(
                            seconds == null
                                ? name
                                : '${chatMediaDuration(Duration(seconds: seconds))} · $name',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onSurface,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
