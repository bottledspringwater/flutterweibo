import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../ui/app_ui.dart';

const _recorder = MethodChannel('weibo/audio_recorder');

Future<File?> showChatVoiceRecorder(BuildContext context) {
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));
  return showAppBottomSheet<File>(
    context,
    title: strings.chatRecordVoice,
    builder: (_) => const _VoiceRecorder(),
  );
}

String chatMediaDuration(Duration duration) {
  final seconds = max(0, duration.inSeconds);
  final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
  return '$minutes:${(seconds % 60).toString().padLeft(2, '0')}';
}

Future<void> deleteChatRecording(File file) async {
  try {
    await file.delete();
  } on FileSystemException {
    // The native recorder or OS may have removed the temporary file.
  }
}

enum _RecordState { idle, starting, recording, stopping }

class _VoiceRecorder extends StatefulWidget {
  const _VoiceRecorder();

  @override
  State<_VoiceRecorder> createState() => _VoiceRecorderState();
}

class _VoiceRecorderState extends State<_VoiceRecorder> {
  final _session =
      Random.secure().nextInt(1 << 32).toRadixString(16).padLeft(8, '0');
  Map<String, String> get _arguments => {'session': _session};
  _RecordState _state = _RecordState.idle;
  Timer? _samples;
  bool _reading = false, _ownsRecorder = false;
  int _revision = 0;
  int _elapsed = 0;
  double _peak = 0;
  String? _error;

  AppLocalizations get _strings =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));

  Future<void> _start() async {
    if (_state != _RecordState.idle) return;
    final revision = ++_revision;
    setState(() {
      _state = _RecordState.starting;
      _ownsRecorder = true;
      _elapsed = 0;
      _peak = 0;
      _error = null;
    });
    try {
      await _recorder.invokeMethod<void>('start', _arguments);
      if (!mounted || revision != _revision) return;
      setState(() => _state = _RecordState.recording);
      _samples = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (!_reading) unawaited(_sample(revision));
      });
    } catch (error) {
      await _fail(revision, error);
    }
  }

  Future<void> _sample(int revision) async {
    _reading = true;
    try {
      final info = await _recorder.invokeMapMethod<String, Object?>(
          'status', _arguments);
      if (!mounted || revision != _revision) return;
      final elapsed = info?['elapsedMs'], peak = info?['peak'];
      if (elapsed is! int || elapsed < 0 || peak is! num || !peak.isFinite) {
        throw const FormatException('Invalid recording status');
      }
      setState(() {
        _elapsed = elapsed;
        _peak = peak.clamp(0, 1).toDouble();
      });
    } catch (error) {
      await _fail(revision, error);
    } finally {
      _reading = false;
    }
  }

  Future<void> _stop() async {
    if (_state != _RecordState.recording) return;
    final revision = ++_revision;
    _samples?.cancel();
    setState(() => _state = _RecordState.stopping);
    File? recording;
    try {
      final result =
          await _recorder.invokeMapMethod<String, Object?>('stop', _arguments);
      final path = result?['path'], elapsed = result?['elapsedMs'];
      if (path is! String || !path.startsWith('/') || !path.endsWith('.m4a')) {
        throw const FormatException('Invalid recording result');
      }
      recording = File(path);
      if (!mounted || revision != _revision) return;
      _ownsRecorder = false;
      if (elapsed is! int || elapsed < 350) {
        throw PlatformException(code: 'recording_too_short');
      }
      Navigator.of(context).pop(recording);
      recording = null;
    } catch (error) {
      await _fail(revision, error);
    } finally {
      if (recording != null) await deleteChatRecording(recording);
    }
  }

  Future<void> _fail(int revision, Object error) async {
    if (!mounted || revision != _revision) return;
    final code = error is PlatformException ? error.code : '';
    final strings = _strings;
    await _release();
    if (!mounted || _revision != revision + 1) return;
    setState(() {
      _state = _RecordState.idle;
      _error = switch (code) {
        'microphone_permission' => strings.chatRecordingPermission,
        'recording_too_short' => strings.chatRecordingTooShort,
        _ => strings.chatRecordingFailed,
      };
    });
  }

  Future<void> _release() async {
    _revision++;
    _samples?.cancel();
    if (!_ownsRecorder) return;
    _ownsRecorder = false;
    try {
      await _recorder.invokeMethod<void>('cancel', _arguments);
    } catch (_) {
      // Native lifecycle cleanup also discards an interrupted session.
    }
  }

  @override
  void dispose() {
    unawaited(_release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = _strings;
    final media = MediaQuery.of(context);
    final colors = Theme.of(context).colorScheme;
    final recording = _state == _RecordState.recording;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        if (_error case final error?)
          Padding(padding: const EdgeInsets.all(8), child: Text(error)),
        if (recording)
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              Text(strings.chatRecording),
              Text(chatMediaDuration(Duration(milliseconds: _elapsed)),
                  style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()])),
              if (!media.disableAnimations && !media.accessibleNavigation)
                ExcludeSemantics(
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (var i = 1; i <= 8; i++)
                      Container(
                        width: 3,
                        height: 15,
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(3),
                          color: _peak * 10 >= i
                              ? colors.primary
                              : colors.outlineVariant,
                        ),
                      ),
                  ]),
                ),
            ],
          ),
        if (_state == _RecordState.starting || _state == _RecordState.stopping)
          const Center(child: CircularProgressIndicator()),
        Wrap(
          spacing: 12,
          alignment: WrapAlignment.center,
          children: [
            TextButton(
                onPressed: () {
                  unawaited(_release());
                  Navigator.of(context).pop();
                },
                child: Text(strings.cancel)),
            if (_state == _RecordState.idle)
              FilledButton(
                  onPressed: _start, child: Text(strings.chatStartRecording)),
            if (recording)
              FilledButton(onPressed: _stop, child: Text(strings.send)),
          ],
        ),
      ],
    );
  }
}
