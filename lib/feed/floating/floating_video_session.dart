import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart'
    show VideoPlayerPlatform;

import '../../reading/media_cache.dart';
import '../feed_data.dart';
import '../media_system_control.dart';
import '../video_viewer.dart';

/// Update the plugin default as well as the existing native players.
Future<void> syncVideoAudioMix(bool mix, bool Function() current) async {
  try {
    await VideoPlayerPlatform.instance.setMixWithOthers(mix);
  } catch (_) {
    // Some platforms only implement the app's media channel.
  }
  if (current()) await MediaSystemControl.setAudioMixWithOthers(mix);
}

/// Holds a live [VideoPlayerController] handed off between fullscreen
/// [MediaVideoPlayback] and the in-app floating mini-player without rebuffering.
class FloatingVideoSession {
  FloatingVideoSession({
    required this.video,
    required this.controller,
    this.localLease,
    this.localSource,
    this.onSaveLocal,
    this.refresh,
    this.onOpenWebFallback,
    this.speed = 1.0,
    this.muted = false,
    this.audioOnly = false,
    this.mediaOwner,
    this.mediaGeneration,
    this.qualityId,
    this.subtitleMode = VideoSubtitleMode.off,
    this.candidateIndex = 0,
    this.runtimeRecoveries = 0,
    this.lastPosition = Duration.zero,
  });

  PostVideo video;
  VideoPlayerController controller;
  MediaFileLease? localLease;
  final Future<MediaFileLease?> Function(bool Function())? localSource;
  final Future<void> Function(BuildContext)? onSaveLocal;
  final Future<PostVideo?> Function()? refresh;
  final Future<void> Function(BuildContext)? onOpenWebFallback;
  double speed;
  bool muted;
  bool audioOnly;
  final String? mediaOwner;
  final int? mediaGeneration;
  String? qualityId;
  final VideoSubtitleMode subtitleMode;
  List<String> candidatesFor(PostVideo source) =>
      source.qualities.where((q) => q.id == qualityId).firstOrNull?.urls ??
      source.effectiveStreamCandidates;
  int candidateIndex;
  int runtimeRecoveries;
  Duration lastPosition;
}
