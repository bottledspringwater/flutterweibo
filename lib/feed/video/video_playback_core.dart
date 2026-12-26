import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../l10n/app_localizations.dart';
import '../../reading/media_cache.dart';
import '../../reading/reading_store.dart';
import '../feed_data.dart';
import '../floating_video_overlay.dart';
import '../media_viewer_surface.dart';
import '../video_playback_settings.dart';

abstract interface class VideoPlaybackConfig {
  PostVideo get video;
  Future<PostVideo?> Function()? get refresh;
  Future<void> Function(BuildContext)? get onOpenWebFallback;
  MediaViewerController? get galleryChrome;
  bool get active;
  ValueChanged<PostVideo>? get onVideoRefreshed;
  Future<MediaFileLease?> Function(bool Function())? get localSource;
  Future<void> Function(BuildContext)? get onSaveLocal;
  FloatingVideoSession? get initialSession;
}

/// State shared by the playback, stream, orientation and gesture coordinators.
abstract class VideoPlaybackCore extends ChangeNotifier
    with WidgetsBindingObserver {
  VideoPlaybackCore(this._readConfig, this._readContext);

  final VideoPlaybackConfig Function() _readConfig;
  final BuildContext Function() _readContext;
  VideoPlaybackConfig get widget => _readConfig();
  BuildContext get context => _readContext();
  bool _mounted = true;
  bool get mounted => _mounted;

  @protected
  void update(VoidCallback change) {
    change();
    if (mounted) notifyListeners();
  }

  @override
  void dispose() {
    _mounted = false;
    super.dispose();
  }

  List<String> resolvePlaybackCandidates() =>
      currentVideo.effectiveStreamCandidates;
  void onPlaybackQualityExhausted() {}
  bool get manualQualityActive => false;
  void syncInitialTrackState() {}
  void applyRefreshedVideo(PostVideo fresh) {
    resolved = fresh.withFallback(currentVideo);
    widget.onVideoRefreshed?.call(resolved!);
  }

  bool get autoPlayAfterSwitch => VideoPlaybackSettings.autoPlayVideo.value;
  void clearAutoPlayOverride() {}
  Future<void> reloadQuality(Duration? position);

  void syncKeepScreenOn({bool? force});
  void syncAutoPip();
  void syncNowPlaying({bool force = false});
  void checkUnmutedWatchStreak();
  Future<void> applyMute(VideoPlayerController player, bool muted);
  Future<void> toggle({bool allowBackground = false});
  void clearGestureState();
  bool get isGestureActive => false;
  void syncControlsAutoHide({bool reset = false});
  void cancelControlsAutoHide();
  void evaluateCurrentSensorForPrompt();
  void teardownFullscreenAndSensor({MediaViewerController? chrome});

  late final standaloneChrome = MediaViewerController();
  MediaViewerController get viewerChrome =>
      widget.galleryChrome ?? standaloneChrome;

  final idleValue = ValueNotifier(const VideoPlayerValue.uninitialized());
  VideoPlayerController? playerController;
  MediaFileLease? localLease;
  Object? playbackError;
  bool foreground =
      (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) ==
          AppLifecycleState.resumed;
  bool isRouteTicking = true;
  bool isRouteCurrent = true;
  bool webFallbackOpen = false;
  bool mediaInvalidated = false;
  late final String keepScreenOnOwner = 'viewer:${identityHashCode(this)}';
  bool handedOffToFloating = false;
  bool pausedForNativePip = false;
  PostVideo? resolved;
  PostVideo get currentVideo => resolved ?? widget.video;
  ReadingStore? boundStore;
  String? mediaOwner;
  int? mediaGeneration;
  late double baseSpeed = widget.initialSession?.speed ?? 1;
  late bool muted = widget.initialSession?.muted ??
      VideoPlaybackSettings.initialMutedFor(isLive: currentVideo.isLive);
  DateTime lastNowPlayingSync = DateTime.fromMillisecondsSinceEpoch(0);
  bool lastSyncedPlaying = false;
  DateTime? playbackStartedAt;
  bool clearedQuickMuteStreak = false;
  AppLocalizations cachedStrings = lookupAppLocalizations(const Locale('zh'));

  AppLocalizations get strings =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));

  bool get gesturesEnabled => VideoPlaybackSettings.gesturesEnabled.value;
  bool get isLive => currentVideo.isLive;
  String speedLabel(double rate) => strings.videoSpeedValue(
      rate == rate.roundToDouble() ? rate.toStringAsFixed(1) : rate.toString());

  Future<void> applyVideoChange(Future<void> Function() change) async {
    try {
      await change();
    } catch (_) {
      // An interrupted gesture or closing player can race the native command.
    }
  }

  bool get ownsMedia =>
      !mediaInvalidated &&
      (boundStore == null ||
          (boundStore!.owner.value == mediaOwner &&
              boundStore!.generation == mediaGeneration));

  bool get canPlay => ownsMedia && widget.active && !viewerChrome.closing;
}
