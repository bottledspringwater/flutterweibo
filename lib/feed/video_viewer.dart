import 'dart:async';
import 'dart:io' show Platform, SocketException;

import 'package:clock/clock.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../diagnostics/diagnostic_log.dart';
import '../emoji/safe_emoji_text.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../reading/cached_image.dart';
import '../reading/media_cache.dart';
import '../reading/reading_history.dart';
import '../reading/reading_store.dart';
import '../session/weibo_site.dart';
import '../sharing/media_share_menu.dart';
import '../ui/app_ui.dart';
import 'live_stream_badge.dart';
import 'feed_data.dart';
import 'floating_video_overlay.dart';
import 'media_save_button.dart';
import 'media_system_control.dart';
import 'media_viewer_surface.dart';
import 'video_playback_settings.dart';
import 'weibo_live_api.dart' show localizeWeiboMediaTitle;

Map<String, String> videoHttpHeaders({required bool isLive}) => {
      'Referer': isLive ? 'https://weibo.com/' : 'https://m.weibo.cn/',
      'User-Agent':
          isLive ? WeiboSite.desktopUserAgent : WeiboSite.mobileUserAgent,
      'Accept-Language': WeiboSite.acceptLanguage,
    };

({DiagnosticReason reason, int? http}) classifyPlaybackFailure(
  Object? error, {
  String? description,
  String? url,
}) {
  if (error is TimeoutException) {
    return (reason: DiagnosticReason.timeout, http: null);
  }
  final text = [
    if (description != null) description,
    if (error != null) '$error',
  ].join(' ');
  final match = RegExp(r'\b(401|403|404|410|416|418|429|500|502|503|504)\b')
      .firstMatch(text);
  final status = match != null ? int.tryParse(match.group(1)!) : null;
  if (status != null) {
    if (status == 401) {
      return (reason: DiagnosticReason.sessionExpired, http: status);
    }
    if (status == 403 || status == 410) {
      return (
        reason: isVideoStreamUrlExpired(url)
            ? DiagnosticReason.expired
            : DiagnosticReason.invalidResponse,
        http: status,
      );
    }
    if (status == 418 || status == 429) {
      return (reason: DiagnosticReason.rateLimited, http: status);
    }
    if (status >= 500) {
      return (reason: DiagnosticReason.serverError, http: status);
    }
    return (reason: DiagnosticReason.invalidResponse, http: status);
  }
  final lower = text.toLowerCase();
  if (lower.contains('timed out') || lower.contains('timeout')) {
    return (reason: DiagnosticReason.timeout, http: null);
  }
  if (error is SocketException ||
      lower.contains('socketexception') ||
      lower.contains('unable to connect') ||
      lower.contains('httpdatasource') ||
      lower.contains('unknownhost') ||
      lower.contains('connection')) {
    return (reason: DiagnosticReason.network, http: null);
  }
  return (reason: DiagnosticReason.playbackError, http: null);
}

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

String videoExitBehaviorLabel(
  AppLocalizations strings,
  VideoExitBehavior behavior,
) =>
    switch (behavior) {
      VideoExitBehavior.off => strings.videoExitBehaviorOff,
      VideoExitBehavior.floatingWindow => strings.videoExitBehaviorFloating,
      VideoExitBehavior.audioOnly => strings.videoExitBehaviorAudioOnly,
    };

Future<VideoExitBehavior?> pickVideoExitBehavior(
  BuildContext context, {
  required String title,
  required VideoExitBehavior current,
}) =>
    showAppActionSheet<VideoExitBehavior>(
      context,
      title: title,
      selectionFeedback: true,
      actions: [
        AppSheetAction<VideoExitBehavior>(
          value: VideoExitBehavior.off,
          label: videoExitBehaviorLabel(
            AppLocalizations.of(context) ??
                lookupAppLocalizations(Localizations.localeOf(context)),
            VideoExitBehavior.off,
          ),
          icon: Icons.stop_circle_outlined,
          selected: current == VideoExitBehavior.off,
        ),
        AppSheetAction<VideoExitBehavior>(
          value: VideoExitBehavior.floatingWindow,
          label: videoExitBehaviorLabel(
            AppLocalizations.of(context) ??
                lookupAppLocalizations(Localizations.localeOf(context)),
            VideoExitBehavior.floatingWindow,
          ),
          icon: Icons.picture_in_picture_alt_rounded,
          selected: current == VideoExitBehavior.floatingWindow,
        ),
        AppSheetAction<VideoExitBehavior>(
          value: VideoExitBehavior.audioOnly,
          label: videoExitBehaviorLabel(
            AppLocalizations.of(context) ??
                lookupAppLocalizations(Localizations.localeOf(context)),
            VideoExitBehavior.audioOnly,
          ),
          icon: Icons.headphones_rounded,
          selected: current == VideoExitBehavior.audioOnly,
        ),
      ],
    );

List<MediaShareExtraAction> buildVideoPlaybackMenuActions(
  BuildContext context,
) {
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));
  final bgBehavior = VideoPlaybackSettings.backgroundExitBehavior.value;
  final pageBehavior = VideoPlaybackSettings.pageExitBehavior.value;
  final gestures = VideoPlaybackSettings.gesturesEnabled.value;
  return [
    MediaShareExtraAction(
      label: strings.videoMenuBackgroundExit(
        videoExitBehaviorLabel(strings, bgBehavior),
      ),
      icon: bgBehavior == VideoExitBehavior.audioOnly
          ? Icons.headphones_rounded
          : Icons.picture_in_picture_rounded,
      onSelected: () async {
        final picked = await pickVideoExitBehavior(
          context,
          title: strings.settingsVideoBackgroundExit,
          current: VideoPlaybackSettings.backgroundExitBehavior.value,
        );
        if (picked == null) return;
        await VideoPlaybackSettings.setBackgroundExitBehavior(picked);
        await MediaSystemControl.setBackgroundPlaybackEnabled(
          picked == VideoExitBehavior.audioOnly,
        );
        if (context.mounted) {
          showAppToast(
            context,
            strings.videoBackgroundExitToast(
              videoExitBehaviorLabel(strings, picked),
            ),
          );
        }
      },
    ),
    MediaShareExtraAction(
      label: strings.videoMenuPageExit(
        videoExitBehaviorLabel(strings, pageBehavior),
      ),
      icon: pageBehavior == VideoExitBehavior.audioOnly
          ? Icons.headphones_rounded
          : Icons.picture_in_picture_alt_rounded,
      onSelected: () async {
        final picked = await pickVideoExitBehavior(
          context,
          title: strings.settingsVideoPageExit,
          current: VideoPlaybackSettings.pageExitBehavior.value,
        );
        if (picked == null) return;
        await VideoPlaybackSettings.setPageExitBehavior(picked);
        if (context.mounted) {
          showAppToast(
            context,
            strings.videoPageExitToast(
              videoExitBehaviorLabel(strings, picked),
            ),
          );
        }
      },
    ),
    MediaShareExtraAction(
      label: gestures
          ? strings.videoMenuGesturesEnabled
          : strings.videoMenuGesturesDisabled,
      icon: gestures ? Icons.touch_app_outlined : Icons.do_not_touch_outlined,
      onSelected: () async {
        final next = !VideoPlaybackSettings.gesturesEnabled.value;
        await VideoPlaybackSettings.setGesturesEnabled(next);
        if (context.mounted) {
          showAppToast(
            context,
            next
                ? strings.videoGesturesEnabledToast
                : strings.videoGesturesDisabledToast,
          );
        }
      },
    ),
  ];
}

Future<void> showVideoMoreOptionsSheet(
  BuildContext context, {
  VoidCallback? onOpenOriginal,
  String? originalLabel,
}) async {
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));
  final extras = buildVideoPlaybackMenuActions(context);
  final choice = await showAppActionSheet<Object>(
    context,
    title: strings.moreOptions,
    actions: [
      for (var i = 0; i < extras.length; i++)
        AppSheetAction<Object>(
          value: i,
          label: extras[i].label,
          icon: extras[i].icon,
          selected: extras[i].selected,
        ),
      if (onOpenOriginal != null)
        AppSheetAction<Object>(
          value: 'original',
          label: originalLabel ?? strings.openOriginalVideo,
          icon: Icons.open_in_new,
        ),
    ],
  );
  if (!context.mounted || choice == null) return;
  if (choice is int && choice >= 0 && choice < extras.length) {
    await extras[choice].onSelected();
  } else if (choice == 'original') {
    onOpenOriginal?.call();
  }
}

List<Widget> videoViewerActions(
  BuildContext context,
  MediaViewerController chrome,
  PostVideo video, {
  Future<void> Function(BuildContext)? onOpenWebFallback,
}) {
  final url = webUrl(video.streamUrl);
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('zh'));
  final original = onOpenWebFallback != null
      ? () => unawaited(onOpenWebFallback(context))
      : webUrl(video.pageUrl) == null
          ? null
          : () => _openOriginal(context, video);
  if (video.isLive) {
    return [
      if (original != null)
        GlassTopAction(
          tooltip: strings.liveOpenWebRoom,
          onPressed: original,
          icon: const Icon(Icons.open_in_browser_rounded),
        ),
      GlassTopAction(
        tooltip: strings.moreOptions,
        icon: const Icon(Icons.more_horiz),
        onPressed: () => unawaited(showVideoMoreOptionsSheet(
          context,
          onOpenOriginal: original,
          originalLabel: strings.liveOpenWebRoom,
        )),
      ),
    ];
  }
  return [
    if (url != null) ...[
      MediaSaveButton(url: url, video: true, inGlassGroup: true),
      MediaShareMenu(
          isActive: () => !chrome.closing,
          url: url,
          video: true,
          onOpenOriginal: original,
          extraActionsBuilder: buildVideoPlaybackMenuActions),
    ] else ...[
      if (original != null)
        GlassTopAction(
            tooltip: ui(context, Copy.openOriginalVideo),
            onPressed: original,
            icon: const Icon(Icons.open_in_new_rounded)),
      GlassTopAction(
        tooltip: strings.moreOptions,
        icon: const Icon(Icons.more_horiz),
        onPressed: () => unawaited(showVideoMoreOptionsSheet(
          context,
          onOpenOriginal: original,
        )),
      ),
    ],
  ];
}

Future<void> _openOriginal(BuildContext context, PostVideo video) async {
  final url = webUrl(video.pageUrl);
  if (url == null) return;
  try {
    if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
      return;
    }
  } catch (_) {/* Show a usable error without exposing the signed URL. */}
  if (context.mounted) {
    showAppToast(context, ui(context, Copy.unableToOpenTheVideoPageTry),
        tone: AppToastTone.error);
  }
}

/// Plays the current video in either a standalone route or a gallery page.
class MediaVideoPlayback extends StatefulWidget {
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

enum _VideoEdge { left, right }

class _MediaVideoPlaybackState extends State<MediaVideoPlayback>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  late final _standaloneChrome = MediaViewerController();
  MediaViewerController get _chrome =>
      widget.galleryChrome ?? _standaloneChrome;

  final _idle = ValueNotifier(const VideoPlayerValue.uninitialized());
  VideoPlayerController? _controller;
  MediaFileLease? _localVideo;
  Object? _error;
  bool _foreground =
      (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) ==
          AppLifecycleState.resumed;
  bool _routeTicking = true;
  bool _routeCurrent = true;
  bool _webFallbackOpen = false;
  int _attempt = 0;
  bool _started = false;
  bool _mediaInvalidated = false;
  late final String _keepScreenOnOwner = 'viewer:${identityHashCode(this)}';
  bool _handedOffToFloating = false;
  bool _pausedForNativePip = false;
  PostVideo? _resolved;
  PostVideo get _video => _resolved ?? widget.video;
  ReadingStore? _mediaStore;
  String? _mediaOwner;
  int? _mediaGeneration;
  int _candidateIndex = 0;
  final _skipCacheUrls = <String>{};
  int _runtimeRecoveries = 0;
  bool _recoveringRuntimeError = false;
  bool _refreshed = false;
  Duration _lastPosition = Duration.zero;
  Timer? _recoveryTimer;

  PhysicalDeviceOrientation? _forcedLandscapeOrientation;
  bool _pinnedPortraitAfterExit = false;
  PhysicalDeviceOrientation? _rotatePromptOrientation;
  PhysicalDeviceOrientation? _suppressedPromptOrientation;
  Timer? _rotateSettleTimer;
  Timer? _rotatePromptTimer;
  StreamSubscription<PhysicalOrientationEvent>? _orientationSub;
  bool _windowIsLandscape = false;
  bool _windowIsCompact = false;
  bool _sawCompactPortraitWindow = false;
  bool _autoImmersive = false;
  bool _chromeFullscreenOwned = false;
  bool _disposing = false;
  bool _windowSyncScheduled = false;

  bool get _autoEnteredCompactLandscape =>
      _forcedLandscapeOrientation == null &&
      !_pinnedPortraitAfterExit &&
      _windowIsCompact &&
      _windowIsLandscape &&
      _sawCompactPortraitWindow;

  bool get _isEffectiveLandscape =>
      _forcedLandscapeOrientation != null || _autoEnteredCompactLandscape;

  bool get _locksChromeFullscreen => widget.galleryChrome != null
      ? _forcedLandscapeOrientation != null
      : _isEffectiveLandscape;

  static const _speeds = [.75, 1.0, 1.25, 1.5, 2.0];
  static const _boostLockDistance = 56.0;
  static const _boostLockReleaseDistance = 36.0;
  static const _boostLockedHudDuration = Duration(milliseconds: 1400);
  late double _baseSpeed = widget.initialSession?.speed ?? 1;
  late bool _muted =
      widget.initialSession?.muted ?? VideoPlaybackSettings.muteVideo.value;
  bool _wasInPip = false;
  double _brightness = 0.5;
  double _volume = 0.5;
  bool _brightnessAdjusted = false;
  bool _boosting = false;
  bool _boostLockArmed = false;
  bool _boostLockedHud = false;
  bool _speedSheetOpen = false;
  _VideoEdge? _dragEdge, _levelHud, _seekHud;
  double _dragLevel = 0.5;
  Timer? _hudTimer;
  Timer? _boostLockedHudTimer;
  StreamSubscription<MediaRemoteCommand>? _remoteSub;
  DateTime _lastNowPlayingSync = DateTime.fromMillisecondsSinceEpoch(0);
  bool _lastSyncedPlaying = false;
  DateTime? _playbackStartedAt;
  bool _clearedQuickMuteStreak = false;
  AppLocalizations _cachedStrings = lookupAppLocalizations(const Locale('zh'));

  AppLocalizations get _strings =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));

  bool get _gesturesEnabled => VideoPlaybackSettings.gesturesEnabled.value;
  bool get _isLive => _video.isLive;
  bool get _canLockBoost => _boosting && _baseSpeed != 2.0;
  bool get _effectiveBackgroundAudio =>
      !_muted &&
      VideoPlaybackSettings.backgroundExitBehavior.value ==
          VideoExitBehavior.audioOnly;
  bool get _effectiveAutoPip =>
      VideoPlaybackSettings.backgroundExitBehavior.value ==
      VideoExitBehavior.floatingWindow;

  _VideoEdge? _edge(double x, double width) {
    if (x < width * .35) return _VideoEdge.left;
    if (x >= width * .65) return _VideoEdge.right;
    return null;
  }

  String _speedLabel(double rate) => _strings.videoSpeedValue(
      rate == rate.roundToDouble() ? rate.toStringAsFixed(1) : rate.toString());

  void _clearGestureState() {
    _hudTimer?.cancel();
    _boostLockedHudTimer?.cancel();
    _boostLockedHudTimer = null;
    _boosting = false;
    _boostLockArmed = false;
    _boostLockedHud = false;
    _dragEdge = _levelHud = _seekHud = null;
  }

  void _hideHudAfter(Duration delay) {
    _hudTimer?.cancel();
    _hudTimer = Timer(delay, () {
      if (mounted) setState(() => _levelHud = _seekHud = null);
    });
  }

  Future<void> _applyVideoChange(Future<void> Function() change) async {
    try {
      await change();
    } catch (_) {
      // An interrupted gesture or closing player can race the native command.
    }
  }

  Future<void> _syncHardwareLevels() async {
    final results = await Future.wait([
      MediaSystemControl.getScreenBrightness(),
      MediaSystemControl.getSystemVolume(),
    ]);
    if (!mounted) return;
    if (results[0] case final b? when _dragEdge != _VideoEdge.left) {
      _brightness = b;
    }
    if (results[1] case final v? when _dragEdge != _VideoEdge.right) {
      _volume = v;
    }
  }

  void _boostSpeed() {
    if (!_gesturesEnabled || _isLive) return;
    final player = _controller;
    if (player == null || !_canPlay || _chrome.isMultitouchSequence) return;
    _boostLockedHudTimer?.cancel();
    _boostLockedHudTimer = null;
    setState(() {
      _boosting = true;
      _boostLockArmed = false;
      _boostLockedHud = false;
    });
    unawaited(AppHaptics.medium(context));
    unawaited(_applyVideoChange(() => player.setPlaybackSpeed(2)));
  }

  void _updateBoostLock(LongPressMoveUpdateDetails details) {
    if (!_canLockBoost || !_gesturesEnabled || _chrome.isMultitouchSequence) {
      return;
    }
    final upward = -details.offsetFromOrigin.dy;
    final horizontal = details.offsetFromOrigin.dx.abs();
    if (!_boostLockArmed &&
        upward >= _boostLockDistance &&
        upward >= horizontal * .75) {
      setState(() => _boostLockArmed = true);
      unawaited(AppHaptics.selection(context));
    } else if (_boostLockArmed &&
        (upward < _boostLockReleaseDistance || upward < horizontal * .5)) {
      setState(() => _boostLockArmed = false);
    }
  }

  void _endBoost({bool allowLock = false}) {
    if (!_boosting) return;
    if (allowLock && _boostLockArmed && _baseSpeed != 2.0) {
      _boostLockedHudTimer?.cancel();
      setState(() {
        _boosting = false;
        _boostLockArmed = false;
        _baseSpeed = 2.0;
        _boostLockedHud = true;
      });
      unawaited(AppHaptics.light(context));
      _syncNowPlaying(force: true);
      _boostLockedHudTimer = Timer(_boostLockedHudDuration, () {
        if (mounted) setState(() => _boostLockedHud = false);
      });
      return;
    }
    setState(() {
      _boosting = false;
      _boostLockArmed = false;
    });
    if (_controller case final player?) {
      unawaited(_applyVideoChange(() => player.setPlaybackSpeed(_baseSpeed)));
    }
  }

  Future<void> _chooseSpeed() async {
    final player = _controller;
    if (player == null || !_canPlay || _speedSheetOpen || _isLive) return;
    _speedSheetOpen = true;
    try {
      final selected = await showAppActionSheet<double>(
        context,
        title: _strings.videoPlaybackSpeed,
        selectionFeedback: true,
        actions: [
          for (final rate in _speeds)
            AppSheetAction(
                value: rate,
                label: _speedLabel(rate),
                selected: rate == _baseSpeed),
        ],
      );
      if (!mounted ||
          !_canPlay ||
          player != _controller ||
          selected == null ||
          selected == _baseSpeed) return;
      _boostLockedHudTimer?.cancel();
      _boostLockedHudTimer = null;
      setState(() {
        _baseSpeed = selected;
        _boostLockedHud = false;
      });
      if (!_boosting) {
        await _applyVideoChange(() => player.setPlaybackSpeed(selected));
      }
      _syncNowPlaying(force: true);
    } finally {
      _speedSheetOpen = false;
    }
  }

  void _checkUnmutedWatchStreak() {
    if (_clearedQuickMuteStreak || _muted) return;
    final startedAt = _playbackStartedAt;
    if (startedAt == null) return;
    if (clock.now().difference(startedAt) > const Duration(seconds: 3)) {
      _clearedQuickMuteStreak = true;
      VideoPlaybackSettings.resetQuickMuteStreak();
    }
  }

  Future<void> _toggleMute() async {
    final player = _controller;
    if (player == null || !_canPlay) return;
    setState(() => _muted = !_muted);
    unawaited(AppHaptics.selection(context));
    await _applyMute(player, _muted);
  }

  Future<void> _applyMute(VideoPlayerController player, bool muted) async {
    bool current() =>
        mounted && _canPlay && _controller == player && _muted == muted;
    if (muted) {
      await _applyVideoChange(() => player.setVolume(0.0));
      if (!current()) return;
    }
    await syncVideoAudioMix(muted, current);
    if (!current()) return;
    if (muted) {
      unawaited(MediaSystemControl.clearNowPlaying(owner: _keepScreenOnOwner));
      if (_effectiveAutoPip) {
        _syncAutoPip();
      }
      final startedAt = _playbackStartedAt;
      if (startedAt != null &&
          clock.now().difference(startedAt) <= const Duration(seconds: 3)) {
        if (VideoPlaybackSettings.recordQuickVideoMute() && mounted) {
          showAppToast(
            context,
            _strings.videoMuteHabitPrompt,
            actionLabel: _strings.composeGuardEnable,
            persist: false,
            onAction: () {
              unawaited(VideoPlaybackSettings.setMuteVideo(true));
              if (mounted) {
                showAppToast(
                  context,
                  _strings.settingsEnabled,
                  tone: AppToastTone.success,
                );
              }
            },
          );
        }
      } else {
        VideoPlaybackSettings.resetQuickMuteStreak();
      }
    } else {
      await _applyVideoChange(() => player.setVolume(1.0));
      if (!current()) return;
      VideoPlaybackSettings.resetQuickMuteStreak();
      _syncNowPlaying(force: true);
    }
  }

  Future<void> _toggleLoop() async {
    if (_isLive) return;
    final next = !VideoPlaybackSettings.loopVideo.value;
    unawaited(AppHaptics.selection(context));
    await VideoPlaybackSettings.setLoopVideo(next);
    if (_controller case final player?) {
      await _applyVideoChange(() => player.setLooping(next));
    }
    if (mounted) {
      showAppToast(
        context,
        next ? _strings.videoLoopEnabledToast : _strings.videoLoopDisabledToast,
      );
    }
  }

  bool _tryHandoffOnPageExit() {
    final behavior = VideoPlaybackSettings.pageExitBehavior.value;
    if (behavior == VideoExitBehavior.off ||
        !widget.active ||
        !_ownsMedia ||
        !FloatingVideoManager.instance.hasHost) {
      return false;
    }
    final player = _controller;
    if (player == null ||
        !player.value.isInitialized ||
        player.value.hasError ||
        !player.value.isPlaying) {
      return false;
    }
    final audioOnly = behavior == VideoExitBehavior.audioOnly;
    if (audioOnly && _muted) {
      return false;
    }
    _teardownFullscreenAndSensor();
    _endBoost();
    _finishLevelDrag();
    player.removeListener(_onControllerTick);
    final lease = _localVideo;
    _controller = null;
    _localVideo = null;
    _handedOffToFloating = true;
    if (_brightnessAdjusted) {
      _brightnessAdjusted = false;
      unawaited(MediaSystemControl.restoreScreenBrightness());
    }
    FloatingVideoManager.instance.updateLocalizations(_cachedStrings);
    FloatingVideoManager.instance.minimize(
      FloatingVideoSession(
        video: _video,
        controller: player,
        localLease: lease,
        localSource: widget.localSource,
        onSaveLocal: widget.onSaveLocal,
        refresh: widget.refresh,
        onOpenWebFallback: widget.onOpenWebFallback,
        speed: _baseSpeed,
        muted: _muted,
        audioOnly: audioOnly,
        mediaOwner: _mediaOwner,
        mediaGeneration: _mediaGeneration,
        candidateIndex: _candidateIndex,
        runtimeRecoveries: _runtimeRecoveries,
        lastPosition: _lastPosition,
      ),
    );
    _syncKeepScreenOn();
    return true;
  }

  void _seek(_VideoEdge? edge) {
    if (edge == null || _isLive) {
      unawaited(_toggle());
      return;
    }
    if (!_gesturesEnabled) return;
    final player = _controller;
    if (player == null || !_canPlay || _chrome.isMultitouchSequence) return;
    final value = player.value;
    final delta = Duration(seconds: edge == _VideoEdge.left ? -10 : 10);
    final micros = (value.position + delta)
        .inMicroseconds
        .clamp(0, value.duration.inMicroseconds);
    setState(() {
      _seekHud = edge;
      _levelHud = null;
    });
    _hideHudAfter(const Duration(milliseconds: 800));
    unawaited(AppHaptics.light(context));
    unawaited(
        _applyVideoChange(() => player.seekTo(Duration(microseconds: micros))));
  }

  void _startLevelDrag(_VideoEdge? edge) {
    if (!_gesturesEnabled) {
      _dragEdge = null;
      return;
    }
    _dragEdge = edge;
    if (edge == null) return;
    _dragLevel = edge == _VideoEdge.left ? _brightness : _volume;
    // Refresh from real hardware so the first drag aligns with actual OS level.
    if (edge == _VideoEdge.left) {
      unawaited(MediaSystemControl.getScreenBrightness().then((live) {
        if (mounted &&
            live != null &&
            _dragEdge == _VideoEdge.left &&
            _levelHud == null) {
          _brightness = live;
          _dragLevel = live;
        }
      }));
    } else {
      unawaited(MediaSystemControl.getSystemVolume().then((live) {
        if (mounted &&
            live != null &&
            _dragEdge == _VideoEdge.right &&
            _levelHud == null) {
          _volume = live;
          _dragLevel = live;
        }
      }));
    }
  }

  void _changeLevel(double delta, double height) {
    if (!_gesturesEnabled) return;
    final edge = _dragEdge;
    final player = _controller;
    if (player == null ||
        edge == null ||
        !_canPlay ||
        _chrome.isMultitouchSequence) return;
    final left = edge == _VideoEdge.left;
    _dragLevel =
        (_dragLevel - delta / (height * .65)).clamp(left ? .01 : 0.0, 1.0);
    _hudTimer?.cancel();
    setState(() {
      _levelHud = edge;
      _seekHud = null;
      if (left) {
        _brightness = _dragLevel;
        _brightnessAdjusted = true;
      } else {
        _volume = _dragLevel;
        if (_muted && _volume > 0) {
          _muted = false;
          unawaited(_applyMute(player, false));
        }
      }
    });
    if (left) {
      unawaited(MediaSystemControl.setScreenBrightness(_brightness));
    } else {
      unawaited(MediaSystemControl.setSystemVolume(_volume));
    }
  }

  void _finishLevelDrag() {
    if (_dragEdge == null) return;
    _dragEdge = null;
    if (_levelHud != null) _hideHudAfter(const Duration(milliseconds: 600));
  }

  @override
  bool get wantKeepAlive => widget.galleryChrome != null;

  bool get _ownsMedia =>
      !_mediaInvalidated &&
      (_mediaStore == null ||
          (_mediaStore!.owner.value == _mediaOwner &&
              _mediaStore!.generation == _mediaGeneration));

  bool get _canPlay => _ownsMedia && widget.active && !_chrome.closing;

  void _mediaOwnerChanged() {
    if (!_ownsMedia) _invalidateMedia();
  }

  void _invalidateMedia() {
    if (_mediaInvalidated || !mounted) return;
    _mediaInvalidated = true;
    _stop();
    setState(() {});
  }

  void _chromeChanged() {
    _syncOrientationSensor();
    if (_chrome.closing) _teardownFullscreenAndSensor();
    if (!_chrome.closing) {
      if (_chrome.isMultitouchSequence) {
        _endBoost();
        _finishLevelDrag();
      }
      return;
    }
    _attempt++;
    if (!_handedOffToFloating) {
      if (_tryHandoffOnPageExit()) {
        setState(() {});
      } else {
        _controller?.pause();
        _syncKeepScreenOn(force: false);
      }
    }
  }

  VideoFullscreenOrientation _fullscreenModeFor(
          PhysicalDeviceOrientation side) =>
      side == PhysicalDeviceOrientation.landscapeReverse
          ? VideoFullscreenOrientation.landscapeReverse
          : VideoFullscreenOrientation.landscape;

  void _syncOrientationSensor() {
    final active = mounted &&
        widget.active &&
        _ownsMedia &&
        _foreground &&
        _routeCurrent &&
        _routeTicking &&
        !_webFallbackOpen &&
        !_handedOffToFloating &&
        !_chrome.closing &&
        !MediaSystemControl.isInPictureInPicture.value;
    unawaited(
        MediaSystemControl.setOrientationSensorFor(_keepScreenOnOwner, active));
  }

  bool _promptEligible(PhysicalDeviceOrientation orientation) {
    final player = _controller;
    if (player == null ||
        !player.value.isInitialized ||
        player.value.hasError ||
        _error != null) {
      return false;
    }
    final aspect = player.value.aspectRatio;
    if (aspect > 0 && aspect < 1.0) return false;
    return !_windowIsLandscape &&
        !_isEffectiveLandscape &&
        _suppressedPromptOrientation != orientation;
  }

  void _cancelRotateTimers() {
    _rotateSettleTimer?.cancel();
    _rotateSettleTimer = null;
    _rotatePromptTimer?.cancel();
    _rotatePromptTimer = null;
  }

  void _scheduleRotatePromptIfEligible(
    PhysicalDeviceOrientation orientation, {
    bool? systemRotationLocked,
  }) {
    if (!mounted || !widget.active || !_promptEligible(orientation)) return;
    if (_rotatePromptOrientation == orientation) return;
    _rotateSettleTimer?.cancel();
    final delay =
        Duration(milliseconds: systemRotationLocked == true ? 80 : 320);
    _rotateSettleTimer = Timer(delay, () {
      _rotateSettleTimer = null;
      if (!mounted || !widget.active || !_promptEligible(orientation)) return;
      setState(() => _rotatePromptOrientation = orientation);
      _rotatePromptTimer?.cancel();
      _rotatePromptTimer = Timer(const Duration(milliseconds: 3500), () {
        _rotatePromptTimer = null;
        if (!mounted) return;
        setState(() {
          _suppressedPromptOrientation = _rotatePromptOrientation;
          _rotatePromptOrientation = null;
        });
      });
    });
  }

  void _evaluateCurrentSensorForPrompt() {
    final latest = MediaSystemControl.physicalOrientation.value;
    if (latest == null ||
        latest.orientation == PhysicalDeviceOrientation.portrait) {
      return;
    }
    _scheduleRotatePromptIfEligible(
      latest.orientation,
      systemRotationLocked: latest.systemRotationLocked,
    );
  }

  bool get _fullscreenActive =>
      widget.active && _ownsMedia && !_handedOffToFloating && !_chrome.closing;

  void _onPhysicalOrientationEvent(PhysicalOrientationEvent event) {
    if (!mounted || !_fullscreenActive) return;
    final forced = _forcedLandscapeOrientation;
    if (forced != null &&
        event.orientation != PhysicalDeviceOrientation.portrait &&
        event.orientation != forced) {
      setState(() => _forcedLandscapeOrientation = event.orientation);
      unawaited(MediaSystemControl.setVideoFullscreenOrientation(
        owner: _keepScreenOnOwner,
        mode: _fullscreenModeFor(event.orientation),
        immersive: true,
      ));
    }
    if (_pinnedPortraitAfterExit &&
        event.orientation == PhysicalDeviceOrientation.portrait) {
      _pinnedPortraitAfterExit = false;
      unawaited(MediaSystemControl.setVideoFullscreenOrientation(
        owner: _keepScreenOnOwner,
        mode: VideoFullscreenOrientation.systemDefault,
        immersive: false,
      ));
    }
    if (event.orientation == PhysicalDeviceOrientation.portrait) {
      _cancelRotateTimers();
      _suppressedPromptOrientation = null;
      if (_rotatePromptOrientation != null) {
        setState(() => _rotatePromptOrientation = null);
      }
    } else {
      _scheduleRotatePromptIfEligible(
        event.orientation,
        systemRotationLocked: event.systemRotationLocked,
      );
    }
  }

  void _updateWindowOrientation() {
    final size = MediaQuery.maybeSizeOf(context);
    final landscape = size != null && size.width > size.height;
    final compact =
        size != null && size.shortestSide > 0 && size.shortestSide < 600;
    if (compact && !landscape) _sawCompactPortraitWindow = true;
    if (landscape == _windowIsLandscape && compact == _windowIsCompact) return;
    _windowIsLandscape = landscape;
    _windowIsCompact = compact;
    if (_windowSyncScheduled) return;
    _windowSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _windowSyncScheduled = false;
      _syncLandscapeState();
    });
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateWindowOrientation();
    });
  }

  void _syncLandscapeState() {
    if (!mounted || !_fullscreenActive) return;
    final autoLandscape = _autoEnteredCompactLandscape;
    if (_windowIsLandscape) _cancelRotateTimers();
    if (autoLandscape) {
      if (_autoImmersive == false) {
        _autoImmersive = true;
        unawaited(MediaSystemControl.setVideoFullscreenOrientation(
          owner: _keepScreenOnOwner,
          mode: VideoFullscreenOrientation.systemDefault,
          immersive: true,
        ));
      }
    } else if (_autoImmersive) {
      _autoImmersive = false;
      if (_forcedLandscapeOrientation == null) {
        unawaited(MediaSystemControl.setVideoFullscreenOrientation(
          owner: _keepScreenOnOwner,
          mode: VideoFullscreenOrientation.systemDefault,
          immersive: false,
        ));
      }
    }
    setState(() {
      if (_windowIsLandscape || autoLandscape) _rotatePromptOrientation = null;
    });
    _applyChromeFullscreen(_locksChromeFullscreen);
  }

  void _applyChromeFullscreen(bool value) {
    if (value) {
      _chrome.onExitFullscreenRequested = _exitFullscreen;
      _chromeFullscreenOwned = true;
    } else {
      if (_chrome.onExitFullscreenRequested == _exitFullscreen) {
        _chrome.onExitFullscreenRequested = null;
      }
      if (!_chromeFullscreenOwned) return;
      _chromeFullscreenOwned = false;
    }
    _chrome.isLandscapeFullscreen = value;
  }

  void _toggleFullscreen() {
    if (_isEffectiveLandscape) {
      _exitFullscreen();
      return;
    }
    final latest = MediaSystemControl.physicalOrientation.value?.orientation;
    _enterFullscreen(latest == PhysicalDeviceOrientation.landscapeReverse
        ? PhysicalDeviceOrientation.landscapeReverse
        : PhysicalDeviceOrientation.landscape);
  }

  void _enterFullscreen(PhysicalDeviceOrientation side) {
    unawaited(AppHaptics.selection(context));
    _cancelRotateTimers();
    setState(() {
      _forcedLandscapeOrientation = side;
      _pinnedPortraitAfterExit = false;
      _rotatePromptOrientation = null;
      _suppressedPromptOrientation = null;
    });
    _applyChromeFullscreen(true);
    unawaited(MediaSystemControl.setVideoFullscreenOrientation(
      owner: _keepScreenOnOwner,
      mode: _fullscreenModeFor(side),
      immersive: true,
    ));
  }

  void _exitFullscreen() {
    if (!mounted) return;
    unawaited(AppHaptics.selection(context));
    _cancelRotateTimers();
    final wasAutoCompactLandscape =
        _forcedLandscapeOrientation == null && _autoEnteredCompactLandscape;
    final latest = MediaSystemControl.physicalOrientation.value;
    final physicallySideways = latest != null &&
        latest.orientation != PhysicalDeviceOrientation.portrait;
    final pin = (physicallySideways && latest.systemRotationLocked != true) ||
        wasAutoCompactLandscape;
    _autoImmersive = false;
    setState(() {
      _forcedLandscapeOrientation = null;
      _pinnedPortraitAfterExit = pin;
      _rotatePromptOrientation = null;
      if (physicallySideways) _suppressedPromptOrientation = latest.orientation;
    });
    _applyChromeFullscreen(false);
    unawaited(MediaSystemControl.setVideoFullscreenOrientation(
      owner: _keepScreenOnOwner,
      mode: pin
          ? VideoFullscreenOrientation.portrait
          : VideoFullscreenOrientation.systemDefault,
      immersive: false,
    ));
  }

  void _teardownFullscreenAndSensor({MediaViewerController? chrome}) {
    _cancelRotateTimers();
    final target = chrome ?? _chrome;
    final hadNative = _forcedLandscapeOrientation != null ||
        _pinnedPortraitAfterExit ||
        _autoImmersive;
    _forcedLandscapeOrientation = null;
    _pinnedPortraitAfterExit = false;
    _autoImmersive = false;
    _rotatePromptOrientation = null;
    _suppressedPromptOrientation = null;
    if (target.onExitFullscreenRequested == _exitFullscreen) {
      target.onExitFullscreenRequested = null;
    }
    if (_chromeFullscreenOwned) {
      _chromeFullscreenOwned = false;
      if (!_disposing) {
        target.isLandscapeFullscreen = false;
      } else if (widget.galleryChrome != null || chrome != null) {
        scheduleMicrotask(() {
          try {
            target.isLandscapeFullscreen = false;
          } catch (_) {}
        });
      }
    }
    if (hadNative) {
      unawaited(MediaSystemControl.setVideoFullscreenOrientation(
        owner: _keepScreenOnOwner,
        mode: VideoFullscreenOrientation.systemDefault,
        immersive: false,
      ));
    }
    unawaited(
        MediaSystemControl.setOrientationSensorFor(_keepScreenOnOwner, false));
  }

  Widget _rotatePrompt() => ListenableBuilder(
        listenable: _chrome,
        builder: (context, _) {
          final orientation = _rotatePromptOrientation;
          if (orientation == null) return const SizedBox.shrink();
          final bottom = (_chrome.showsControls ? 96.0 : 24.0) +
              MediaQuery.paddingOf(context).bottom;
          return Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(bottom: bottom),
              child: MediaViewerControlRegion(
                controller: _chrome,
                child: AppPressable(
                  key: const ValueKey('video-rotate-prompt-pill'),
                  borderRadius: BorderRadius.circular(20),
                  onPressed: () => _enterFullscreen(orientation),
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
                          _strings.videoRotateToFullscreen,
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

  void _syncKeepScreenOn({bool? force}) {
    final player = _controller;
    final value = player?.value;
    final inPip = MediaSystemControl.isInPictureInPicture.value;
    final visible = _routeTicking &&
        !_webFallbackOpen &&
        (_routeCurrent || inPip) &&
        (_foreground || inPip);
    final enabled = force ??
        (mounted &&
            _canPlay &&
            visible &&
            _error == null &&
            !_handedOffToFloating &&
            value != null &&
            value.isInitialized &&
            !value.hasError &&
            value.isPlaying);
    unawaited(
        MediaSystemControl.setKeepScreenOnFor(_keepScreenOnOwner, enabled));
  }

  void _onControllerTick() {
    _syncKeepScreenOn();
    final player = _controller;
    if (player == null) return;
    final value = player.value;
    if (value.hasError) {
      if (_recoveringRuntimeError || !_canPlay || _handedOffToFloating) return;
      _recoveringRuntimeError = true;
      final resumePos = _isLive
          ? null
          : (_lastPosition > Duration.zero ? _lastPosition : value.position);
      final candidates = _video.effectiveStreamCandidates
          .map(webUrl)
          .whereType<String>()
          .toList();
      final url = candidates.isNotEmpty && _candidateIndex < candidates.length
          ? candidates[_candidateIndex]
          : null;
      final classified = classifyPlaybackFailure(
        null,
        description: value.errorDescription,
        url: url,
      );
      DiagnosticLog.app.record(
        DiagnosticEvent.videoPlayback,
        DiagnosticOutcome.failed,
        target: _isLive ? DiagnosticTarget.liveStream : DiagnosticTarget.video,
        stage: DiagnosticStage.runtime,
        reason: classified.reason,
        http: classified.http,
        path: url,
      );
      if (widget.localSource == null && _runtimeRecoveries < 2) {
        _runtimeRecoveries++;
        final store = _mediaStore, owner = _mediaOwner;
        final hadLocal = _localVideo != null;
        if (hadLocal && url != null) {
          _skipCacheUrls.add(url);
          if (store != null && owner != null) {
            unawaited(store.evictCachedMedia(owner, url));
          }
        }
        final nextCandidateIndex =
            (!hadLocal && _candidateIndex + 1 < candidates.length)
                ? _candidateIndex + 1
                : _candidateIndex;
        final shouldRefresh = !hadLocal &&
            nextCandidateIndex == _candidateIndex &&
            !_refreshed &&
            widget.refresh != null;
        final immediate = hadLocal || nextCandidateIndex != _candidateIndex;
        final delay = immediate
            ? Duration.zero
            : shouldRefresh
                ? const Duration(milliseconds: 300)
                : Duration(
                    milliseconds: _runtimeRecoveries == 1 ? 400 : 1200,
                  );

        Future<void> recover() async {
          if (!mounted || !_canPlay) return;
          if (shouldRefresh) {
            try {
              final fresh = await widget.refresh!();
              if (!mounted || !_canPlay) return;
              if (fresh != null &&
                  fresh.effectiveStreamCandidates
                      .any((u) => webUrl(u) != null)) {
                _resolved = fresh.withFallback(_video);
                widget.onVideoRefreshed?.call(_resolved!);
                _skipCacheUrls.clear();
                await _start(
                  refreshed: true,
                  candidateIndex: 0,
                  resumePosition: resumePos,
                );
                return;
              }
            } catch (_) {
              if (!mounted || !_canPlay) return;
            }
          }
          await _start(
            refreshed: _refreshed,
            candidateIndex: nextCandidateIndex,
            resumePosition: resumePos,
          );
        }

        _recoveryTimer?.cancel();
        if (delay == Duration.zero) {
          _recoveryTimer = null;
          scheduleMicrotask(() => unawaited(recover()));
        } else {
          _recoveryTimer = Timer(delay, () {
            _recoveryTimer = null;
            unawaited(recover());
          });
        }
        return;
      }
      player.removeListener(_onControllerTick);
      final lease = _localVideo;
      _localVideo = null;
      if (mounted) {
        setState(() {
          _controller = null;
          _error = Copy.unableToPlayThisVideoTryAgain;
        });
      } else {
        _controller = null;
      }
      _syncKeepScreenOn(force: false);
      if (!_handedOffToFloating && !FloatingVideoManager.instance.isActive) {
        unawaited(MediaSystemControl.setAutoPip(
          enabled: false,
          owner: _keepScreenOnOwner,
        ));
        unawaited(
            MediaSystemControl.clearNowPlaying(owner: _keepScreenOnOwner));
      }
      _disposeVideo(player, lease);
      return;
    }
    if (!value.isInitialized) return;
    if (!_isLive) {
      _lastPosition = value.position;
    }
    final playing = value.isPlaying;
    // Loop, seek and volume changes can notify listeners before manual play.
    if (!playing && _playbackStartedAt == null && !_lastSyncedPlaying) return;
    if (playing) {
      _playbackStartedAt ??= clock.now();
      _checkUnmutedWatchStreak();
      if (_runtimeRecoveries > 0 &&
          clock.now().difference(_playbackStartedAt!) >
              const Duration(seconds: 10)) {
        _runtimeRecoveries = 0;
      }
    }
    final now = DateTime.now();
    if (playing != _lastSyncedPlaying) {
      _lastSyncedPlaying = playing;
      _syncAutoPip();
      _syncNowPlaying(force: true);
    } else if (now.difference(_lastNowPlayingSync).inMilliseconds >= 1000) {
      _syncNowPlaying(force: true);
    }
  }

  void _syncAutoPip() {
    final player = _controller;
    if (player == null ||
        !player.value.isInitialized ||
        player.value.hasError ||
        !_canPlay ||
        !_routeTicking ||
        _webFallbackOpen) {
      return;
    }
    final size = player.value.size;
    unawaited(MediaSystemControl.setAutoPip(
      enabled: _effectiveAutoPip,
      aspectWidth: size.width > 0 ? size.width.round() : 16,
      aspectHeight: size.height > 0 ? size.height.round() : 9,
      isLive: _isLive,
      isPlaying: player.value.isPlaying,
      owner: _keepScreenOnOwner,
    ));
  }

  void _syncNowPlaying({bool force = false}) {
    final player = _controller;
    if (player == null ||
        !player.value.isInitialized ||
        player.value.hasError ||
        !_canPlay ||
        !_routeTicking ||
        _webFallbackOpen ||
        _handedOffToFloating ||
        _muted) {
      return;
    }
    final value = player.value;
    _lastNowPlayingSync = DateTime.now();
    _lastSyncedPlaying = value.isPlaying;
    final localizedTitle =
        localizeWeiboMediaTitle(_video.title, _cachedStrings);
    unawaited(MediaSystemControl.updateNowPlaying(
      title: localizedTitle.isNotEmpty ? localizedTitle : 'FlutterWeibo',
      isPlaying: value.isPlaying,
      position: value.position,
      duration: value.duration,
      speed: _isLive ? 1.0 : _baseSpeed,
      backgroundAllowed: _effectiveBackgroundAudio,
      isLive: _isLive,
      owner: _keepScreenOnOwner,
    ));
  }

  void _onRemoteCommand(MediaRemoteCommand command) {
    final player = _controller;
    if (player == null ||
        !_canPlay ||
        !_routeTicking ||
        _webFallbackOpen ||
        _handedOffToFloating) {
      return;
    }
    switch (command.action) {
      case MediaRemoteAction.play:
        if (!player.value.isPlaying) {
          unawaited(_toggle(allowBackground: true));
        }
      case MediaRemoteAction.pause:
        unawaited(_applyVideoChange(() => player.pause()));
      case MediaRemoteAction.togglePlayPause:
        unawaited(_toggle(allowBackground: true));
      case MediaRemoteAction.seekForward:
        if (_isLive) return;
        final v = player.value;
        final target = (v.position + const Duration(seconds: 10))
            .inMicroseconds
            .clamp(0, v.duration.inMicroseconds);
        unawaited(_applyVideoChange(
            () => player.seekTo(Duration(microseconds: target))));
      case MediaRemoteAction.seekBackward:
        if (_isLive) return;
        final v = player.value;
        final target = (v.position - const Duration(seconds: 10))
            .inMicroseconds
            .clamp(0, v.duration.inMicroseconds);
        unawaited(_applyVideoChange(
            () => player.seekTo(Duration(microseconds: target))));
      case MediaRemoteAction.stop:
        unawaited(_applyVideoChange(() => player.pause()));
        unawaited(MediaSystemControl.setAutoPip(
          enabled: false,
          owner: _keepScreenOnOwner,
        ));
        unawaited(
            MediaSystemControl.clearNowPlaying(owner: _keepScreenOnOwner));
      case MediaRemoteAction.pipRestored:
        if (_pausedForNativePip) {
          _pausedForNativePip = false;
          if (!_isLive) {
            if (command.positionMs case final ms? when ms >= 0) {
              unawaited(_applyVideoChange(
                  () => player.seekTo(Duration(milliseconds: ms))));
            }
          }
          if (command.isPlaying == true) {
            unawaited(_applyVideoChange(() => player.play()));
          }
        }
    }
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    if (!_gesturesEnabled) {
      _endBoost();
      _finishLevelDrag();
    }
    if (_controller case final player? when player.value.isInitialized) {
      unawaited(_applyVideoChange(
          () => player.setLooping(VideoPlaybackSettings.loopVideo.value)));
    }
    _syncAutoPip();
    _syncNowPlaying(force: true);
    setState(() {});
  }

  void _onPipChanged() {
    final inPip = MediaSystemControl.isInPictureInPicture.value;
    if (_wasInPip &&
        !inPip &&
        !_foreground &&
        _effectiveAutoPip &&
        _controller?.value.isPlaying == true) {
      unawaited(_controller!.pause());
    }
    _wasInPip = inPip;
    if (inPip) _teardownFullscreenAndSensor();
    _syncOrientationSensor();
    _syncKeepScreenOn();
    if (mounted) setState(() {});
  }

  void _pauseForCoveredRoute() {
    _endBoost();
    _finishLevelDrag();
    final player = _controller;
    if (player != null && player.value.isPlaying) {
      unawaited(_applyVideoChange(() => player.pause()));
    }
    _syncKeepScreenOn(force: false);
    if (!_handedOffToFloating && !FloatingVideoManager.instance.isActive) {
      unawaited(MediaSystemControl.setAutoPip(
        enabled: false,
        owner: _keepScreenOnOwner,
      ));
      unawaited(MediaSystemControl.clearNowPlaying(owner: _keepScreenOnOwner));
    }
  }

  Future<void> _openWebFallback(BuildContext ctx) async {
    final callback = widget.onOpenWebFallback;
    if (callback == null) return;
    _webFallbackOpen = true;
    _syncOrientationSensor();
    _pauseForCoveredRoute();
    try {
      await callback(ctx);
    } finally {
      _webFallbackOpen = false;
      if (mounted) {
        _syncOrientationSensor();
        _syncKeepScreenOn();
      }
    }
  }

  @override
  void initState() {
    super.initState();
    MediaSystemControl.ensureInitialized();
    WidgetsBinding.instance.addObserver(this);
    _chrome.addListener(_chromeChanged);
    _orientationSub = MediaSystemControl.physicalOrientationChanges
        .listen(_onPhysicalOrientationEvent);
    _remoteSub = MediaSystemControl.remoteCommands.listen(_onRemoteCommand);
    MediaSystemControl.isInPictureInPicture.addListener(_onPipChanged);
    VideoPlaybackSettings.loopVideo.addListener(_onSettingsChanged);
    VideoPlaybackSettings.gesturesEnabled.addListener(_onSettingsChanged);
    VideoPlaybackSettings.backgroundExitBehavior
        .addListener(_onSettingsChanged);
    VideoPlaybackSettings.pageExitBehavior.addListener(_onSettingsChanged);
    unawaited(_syncHardwareLevels());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _cachedStrings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    final mediaStore = ReadingScope.of(context);
    final routeTicking = TickerMode.valuesOf(context).enabled;
    final routeCurrent = ModalRoute.isCurrentOf(context) != false;
    final wasTicking = _routeTicking;
    final wasCurrent = _routeCurrent;
    _routeTicking = routeTicking;
    _routeCurrent = routeCurrent;
    _updateWindowOrientation();
    _syncOrientationSensor();
    if (_started) {
      if (mediaStore != _mediaStore) {
        _invalidateMedia();
        return;
      }
      if (wasTicking && !routeTicking) {
        _pauseForCoveredRoute();
      } else if (wasTicking != routeTicking || wasCurrent != routeCurrent) {
        _syncKeepScreenOn();
      }
      return;
    }
    _started = true;
    if (widget.galleryChrome == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.isCurrentOf(context) != false) {
          unawaited(AppHaptics.tap(context));
        }
      });
    }
    _mediaStore = mediaStore;
    _mediaOwner = _mediaStore?.owner.value;
    _mediaGeneration = _mediaStore?.generation;
    _mediaStore?.owner.addListener(_mediaOwnerChanged);
    _mediaStore?.cacheRevision.addListener(_mediaOwnerChanged);

    if (widget.initialSession case final adopted?) {
      _adoptSession(adopted);
    } else {
      _startNewPlayback();
    }
  }

  void _adoptSession(FloatingVideoSession session) {
    if (!_ownsMedia ||
        session.mediaOwner != _mediaOwner ||
        session.mediaGeneration != _mediaGeneration) {
      _pauseForDisposal(session.controller);
      _disposeVideo(session.controller, session.localLease);
      _invalidateMedia();
      return;
    }
    _controller = session.controller;
    _localVideo = session.localLease;
    _baseSpeed = session.speed;
    _muted = session.muted;
    unawaited(MediaSystemControl.setAudioMixWithOthers(_muted));
    _candidateIndex = session.candidateIndex;
    _runtimeRecoveries = session.runtimeRecoveries;
    _lastPosition = session.lastPosition;
    _clearedQuickMuteStreak = false;
    _playbackStartedAt =
        session.controller.value.isPlaying ? clock.now() : null;
    session.controller.addListener(_onControllerTick);
    _syncKeepScreenOn();
    _syncAutoPip();
    _syncNowPlaying(force: true);
    setState(() {});
    _evaluateCurrentSensorForPrompt();
  }

  @override
  void didUpdateWidget(covariant MediaVideoPlayback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((!widget.active && oldWidget.active) ||
        oldWidget.galleryChrome != widget.galleryChrome) {
      _teardownFullscreenAndSensor(
          chrome: oldWidget.galleryChrome ?? _standaloneChrome);
    }
    _syncOrientationSensor();
    if (oldWidget.galleryChrome != widget.galleryChrome) {
      (oldWidget.galleryChrome ?? _standaloneChrome)
          .removeListener(_chromeChanged);
      _chrome.addListener(_chromeChanged);
      updateKeepAlive();
    }
    if (oldWidget.video != widget.video) {
      _resolved = null;
      _candidateIndex = 0;
      _skipCacheUrls.clear();
      _runtimeRecoveries = 0;
      _recoveringRuntimeError = false;
      _refreshed = false;
      _lastPosition = Duration.zero;
      _recoveryTimer?.cancel();
      _recoveryTimer = null;
    }
    if (oldWidget.active && !widget.active) {
      _stop();
    } else if ((!oldWidget.active && widget.active) ||
        oldWidget.video != widget.video) {
      _startNewPlayback();
    }
  }

  void _startNewPlayback() {
    if (!_canPlay) return;
    FloatingVideoManager.instance.close();
    unawaited(_start());
  }

  bool _isCurrent(int attempt) => mounted && _canPlay && attempt == _attempt;

  void _retryFromUser() {
    if (_error == null && _controller?.value.hasError != true) return;
    _candidateIndex = 0;
    _skipCacheUrls.clear();
    _runtimeRecoveries = 0;
    _recoveringRuntimeError = false;
    _refreshed = false;
    _lastPosition = Duration.zero;
    unawaited(_start());
  }

  Future<void> _start({
    bool refreshed = false,
    int candidateIndex = 0,
    Duration? resumePosition,
  }) async {
    _recoveryTimer?.cancel();
    _recoveryTimer = null;
    if (!_canPlay) return;
    final attempt = ++_attempt;
    _refreshed = refreshed;
    _candidateIndex = candidateIndex;
    _recoveringRuntimeError = false;
    if (resumePosition == null) {
      _lastPosition = Duration.zero;
    } else {
      _lastPosition = resumePosition;
    }
    final previous = _controller, previousLease = _localVideo;
    previous?.removeListener(_onControllerTick);
    _localVideo = null;
    setState(() {
      _clearGestureState();
      _controller = null;
      _error = null;
    });
    _syncKeepScreenOn();
    if (previous != null || previousLease != null) {
      _disposeVideo(previous, previousLease);
    }
    if (!_isCurrent(attempt)) return;
    var candidates = _video.effectiveStreamCandidates
        .map(webUrl)
        .whereType<String>()
        .toList();
    final source = widget.localSource;
    if (source == null &&
        !refreshed &&
        widget.refresh != null &&
        candidates.isNotEmpty &&
        candidates.every((u) => isVideoStreamUrlExpired(u, now: clock.now()))) {
      DiagnosticLog.app.record(
        DiagnosticEvent.videoPlayback,
        DiagnosticOutcome.expired,
        target: _isLive ? DiagnosticTarget.liveStream : DiagnosticTarget.video,
        stage: DiagnosticStage.refresh,
        reason: DiagnosticReason.expired,
        path: candidates.first,
      );
      try {
        final fresh = await widget.refresh!();
        if (!_isCurrent(attempt)) return;
        if (fresh != null &&
            fresh.effectiveStreamCandidates.any((u) => webUrl(u) != null)) {
          _resolved = fresh.withFallback(_video);
          widget.onVideoRefreshed?.call(_resolved!);
          refreshed = true;
          _refreshed = true;
          _skipCacheUrls.clear();
          candidateIndex = 0;
          _candidateIndex = 0;
          candidates = _video.effectiveStreamCandidates
              .map(webUrl)
              .whereType<String>()
              .toList();
        }
      } catch (_) {
        if (!_isCurrent(attempt)) return;
      }
    }
    if (candidates.isEmpty && source == null) {
      setState(() => _error = Copy.thisVideoCanOnlyBeViewedOn);
      return;
    }
    final activeIndex =
        source != null ? 0 : candidateIndex.clamp(0, candidates.length - 1);
    _candidateIndex = activeIndex;
    final url = source != null ? null : candidates[activeIndex];
    VideoPlayerController? controller;
    MediaFileLease? local;
    var attached = false;
    try {
      final store = _mediaStore, owner = _mediaOwner;
      local = source != null
          ? await source(() => _isCurrent(attempt))
          : (store == null || owner == null || _skipCacheUrls.contains(url!))
              ? null
              : await store.media.cachedLease(owner, url);
      if (!_isCurrent(attempt)) {
        local?.release();
        local = null;
        return;
      }
      if (source != null && local == null) {
        setState(() => _error = Copy.unableToPlayThisVideoTryAgain);
        return;
      }
      final autoPlay = VideoPlaybackSettings.autoPlayVideo.value;
      if (autoPlay || _muted) {
        await MediaSystemControl.setAudioMixWithOthers(_muted);
        if (!_isCurrent(attempt)) {
          local?.release();
          return;
        }
      }
      final options = VideoPlayerOptions(
        mixWithOthers: _muted || !autoPlay,
        allowBackgroundPlayback: true,
        preventsDisplaySleepDuringVideoPlayback: false,
      );
      final created = local != null
          ? VideoPlayerController.file(local.file, videoPlayerOptions: options)
          : VideoPlayerController.networkUrl(
              Uri.parse(url!),
              httpHeaders: videoHttpHeaders(isLive: _isLive),
              formatHint: isHlsUrl(url) ? VideoFormat.hls : null,
              videoPlayerOptions: options,
            );
      controller = created;
      await created.initialize().timeout(const Duration(seconds: 25));
      if (!_isCurrent(attempt)) {
        _disposeVideo(created, local);
        return;
      }
      setState(() {
        _controller = created;
        _localVideo = local;
      });
      attached = true;
      created.addListener(_onControllerTick);
      if (!_isLive) {
        await created.setLooping(VideoPlaybackSettings.loopVideo.value);
        if (_baseSpeed != 1.0) {
          await created.setPlaybackSpeed(_baseSpeed);
        }
        if (resumePosition != null && resumePosition > Duration.zero) {
          final duration = created.value.duration;
          final target = duration > Duration.zero && resumePosition > duration
              ? duration
              : resumePosition;
          await created.seekTo(target);
        }
      }
      await created.setVolume(_muted ? 0.0 : 1.0);
      if (!_isCurrent(attempt)) return;
      if (_muted) {
        // The ExoPlayer only exists after initialize. Disable its audio track
        // before play can start a silent AudioTrack.
        await MediaSystemControl.setAudioMixWithOthers(true);
        if (!_isCurrent(attempt)) return;
      }
      if (_foreground && _routeTicking && !_webFallbackOpen && autoPlay) {
        await created.play();
        _playbackStartedAt = clock.now();
        _clearedQuickMuteStreak = false;
      }
      _syncKeepScreenOn();
      _syncAutoPip();
      if (created.value.isPlaying) {
        _syncNowPlaying(force: true);
      }
      _evaluateCurrentSensorForPrompt();
    } catch (error) {
      final failedLease = local;
      final stillAttached =
          controller != null && identical(_controller, controller);
      if (stillAttached && mounted) {
        setState(() {
          _controller = null;
          _localVideo = null;
        });
      }
      _syncKeepScreenOn();
      if (!attached || stillAttached) {
        controller?.removeListener(_onControllerTick);
        _disposeVideo(controller, failedLease);
      }
      if (!_isCurrent(attempt)) return;
      final classified = classifyPlaybackFailure(error, url: url);
      DiagnosticLog.app.record(
        DiagnosticEvent.videoPlayback,
        error is TimeoutException
            ? DiagnosticOutcome.timedOut
            : DiagnosticOutcome.failed,
        target: _isLive ? DiagnosticTarget.liveStream : DiagnosticTarget.video,
        stage:
            failedLease != null ? DiagnosticStage.cache : DiagnosticStage.init,
        reason: classified.reason,
        errorType:
            DiagnosticLog.sanitizeErrorType(error.runtimeType.toString()),
        http: classified.http,
        path: url,
      );
      final store = _mediaStore, owner = _mediaOwner;
      if (failedLease != null && source == null && url != null) {
        _skipCacheUrls.add(url);
        if (store != null && owner != null) {
          unawaited(store.evictCachedMedia(owner, url));
        }
        await _start(
          refreshed: refreshed,
          candidateIndex: activeIndex,
          resumePosition: resumePosition,
        );
        return;
      }
      if (source == null && activeIndex + 1 < candidates.length) {
        await _start(
          refreshed: refreshed,
          candidateIndex: activeIndex + 1,
          resumePosition: resumePosition,
        );
        return;
      }
      if (!refreshed && widget.refresh != null) {
        try {
          final fresh = await widget.refresh!();
          if (!_isCurrent(attempt)) return;
          if (fresh != null &&
              fresh.effectiveStreamCandidates.any((u) => webUrl(u) != null)) {
            _resolved = fresh.withFallback(_video);
            widget.onVideoRefreshed?.call(_resolved!);
            _skipCacheUrls.clear();
            await _start(
              refreshed: true,
              candidateIndex: 0,
              resumePosition: resumePosition,
            );
            return;
          }
        } catch (_) {/* Keep the existing retry and original-page actions. */}
      }
      if (_isCurrent(attempt)) {
        setState(() => _error = Copy.unableToPlayThisVideoTryAgain);
        _syncKeepScreenOn(force: false);
        if (!_handedOffToFloating && !FloatingVideoManager.instance.isActive) {
          unawaited(MediaSystemControl.setAutoPip(
            enabled: false,
            owner: _keepScreenOnOwner,
          ));
          unawaited(
              MediaSystemControl.clearNowPlaying(owner: _keepScreenOnOwner));
        }
      }
    }
  }

  void _stop() {
    _teardownFullscreenAndSensor();
    _syncKeepScreenOn(force: false);
    _attempt++;
    _recoveryTimer?.cancel();
    _recoveryTimer = null;
    _recoveringRuntimeError = false;
    _clearGestureState();
    _playbackStartedAt = null;
    _clearedQuickMuteStreak = false;
    if (_handedOffToFloating) return;
    final controller = _controller, lease = _localVideo;
    controller?.removeListener(_onControllerTick);
    _controller = null;
    _localVideo = null;
    if (controller != null) _pauseForDisposal(controller);
    _disposeVideo(controller, lease);
    if (!FloatingVideoManager.instance.isActive) {
      unawaited(MediaSystemControl.setAutoPip(
        enabled: false,
        owner: _keepScreenOnOwner,
      ));
      unawaited(MediaSystemControl.clearNowPlaying(owner: _keepScreenOnOwner));
    }
  }

  void _pauseForDisposal(VideoPlayerController controller) {
    if (controller.value.isPlaying) {
      unawaited(
          Future<void>.microtask(controller.pause).catchError((Object _) {}));
    }
  }

  void _disposeVideo(VideoPlayerController? controller, MediaFileLease? lease) {
    if (controller == null) {
      lease?.release();
      return;
    }
    Future<void> release() async {
      try {
        await controller.dispose();
      } catch (_) {
        // The platform player may already be gone during teardown.
      } finally {
        lease?.release();
      }
    }

    if (mounted) {
      final binding = WidgetsBinding.instance;
      binding.addPostFrameCallback((_) => unawaited(release()));
      binding.ensureVisualUpdate();
    } else {
      unawaited(release());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncOrientationSensor();
    if (_foreground) {
      unawaited(MediaSystemControl.resyncKeepScreenOn());
    }
    _syncKeepScreenOn();
    if (!_foreground) {
      _endBoost();
      _finishLevelDrag();
      final keepPlaying = _effectiveBackgroundAudio ||
          _effectiveAutoPip ||
          MediaSystemControl.isInPictureInPicture.value;
      if (!keepPlaying) {
        _controller?.pause();
      }
    }
  }

  Future<void> _toggle({bool allowBackground = false}) async {
    final controller = _controller;
    final attempt = _attempt;
    if (controller == null || !_isCurrent(attempt)) return;
    try {
      if (controller.value.isPlaying) {
        await controller.pause();
      } else {
        if (!_isLive &&
            controller.value.position >= controller.value.duration &&
            controller.value.duration > Duration.zero) {
          await controller.seekTo(Duration.zero);
        }
        if (_isCurrent(attempt) &&
            (_foreground || allowBackground || _effectiveBackgroundAudio)) {
          if (_muted) {
            await MediaSystemControl.setAudioMixWithOthers(true);
          } else {
            await syncVideoAudioMix(
                false, () => _isCurrent(attempt) && !_muted);
          }
          if (_isCurrent(attempt) &&
              (_foreground || allowBackground || _effectiveBackgroundAudio)) {
            await controller.play();
            _playbackStartedAt ??= clock.now();
            _clearedQuickMuteStreak = false;
          }
        }
      }
      _syncAutoPip();
      _syncNowPlaying(force: true);
    } catch (_) {
      if (_isCurrent(attempt)) {
        setState(() => _error = Copy.unableToPlayThisVideoTryAgain);
        if (!_handedOffToFloating && !FloatingVideoManager.instance.isActive) {
          unawaited(MediaSystemControl.setAutoPip(
            enabled: false,
            owner: _keepScreenOnOwner,
          ));
          unawaited(
              MediaSystemControl.clearNowPlaying(owner: _keepScreenOnOwner));
        }
      }
    }
    _syncKeepScreenOn();
  }

  @override
  void dispose() {
    _disposing = true;
    _orientationSub?.cancel();
    _teardownFullscreenAndSensor();
    _syncKeepScreenOn(force: false);
    _checkUnmutedWatchStreak();
    _remoteSub?.cancel();
    MediaSystemControl.isInPictureInPicture.removeListener(_onPipChanged);
    VideoPlaybackSettings.loopVideo.removeListener(_onSettingsChanged);
    VideoPlaybackSettings.gesturesEnabled.removeListener(_onSettingsChanged);
    VideoPlaybackSettings.backgroundExitBehavior
        .removeListener(_onSettingsChanged);
    VideoPlaybackSettings.pageExitBehavior.removeListener(_onSettingsChanged);
    _mediaStore?.owner.removeListener(_mediaOwnerChanged);
    _mediaStore?.cacheRevision.removeListener(_mediaOwnerChanged);
    WidgetsBinding.instance.removeObserver(this);
    _chrome.removeListener(_chromeChanged);
    if (_brightnessAdjusted) {
      _brightnessAdjusted = false;
      unawaited(MediaSystemControl.restoreScreenBrightness());
    }
    _stop();
    _idle.dispose();
    if (widget.galleryChrome == null) _standaloneChrome.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!_ownsMedia) {
      return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            automaticallyImplyLeading: false,
            leading:
                GlassCircleButton.maybeLeadingOf(context, darkOverlay: true),
          ));
    }
    if (!widget.active) return _cover();
    final inAndroidPip =
        MediaSystemControl.isInPictureInPicture.value && Platform.isAndroid;
    return ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: _controller ?? _idle,
        builder: (context, value, child) {
          if (_handedOffToFloating && widget.galleryChrome != null) {
            return _cover();
          }
          final player = _controller;
          final failed = _error != null || value.hasError;
          final ready = !failed && value.isInitialized && player != null;
          if (inAndroidPip && ready) {
            return ColoredBox(
              color: Colors.black,
              child: _canvas(value, true),
            );
          }
          final canvas = failed || !ready
              ? MediaViewerGestureRegion(
                  controller: _chrome,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _chrome.toggleControls,
                    child: failed
                        ? _failure(_error ?? Copy.unableToPlayThisVideoTryAgain)
                        : _canvas(value, ready),
                  ),
                )
              : _gestureSurface(value);
          final controls = ready ? _playbackControls(value) : null;
          if (widget.galleryChrome != null) {
            return Stack(fit: StackFit.expand, children: [
              canvas,
              _rotatePrompt(),
              if (controls != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: MediaViewerPlaybackControls(
                      controller: _chrome, child: controls),
                ),
            ]);
          }
          return MediaViewerScaffold(
              controller: _chrome,
              title: SafeEmojiText(
                  localizeWeiboMediaTitle(_video.title, _strings),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16)),
              actions: [
                if (widget.localSource == null)
                  ...videoViewerActions(
                    context,
                    _chrome,
                    _video,
                    onOpenWebFallback: widget.onOpenWebFallback != null
                        ? _openWebFallback
                        : null,
                  )
                else ...[
                  if (widget.onSaveLocal case final save?
                      when _localVideo != null)
                    GlassTopAction(
                      tooltip: _strings.chatSaveAttachment,
                      icon: const Icon(Icons.save_outlined),
                      onPressed: () => save(context),
                    ),
                  GlassTopAction(
                    tooltip: _strings.moreOptions,
                    icon: const Icon(Icons.more_horiz),
                    onPressed: () =>
                        unawaited(showVideoMoreOptionsSheet(context)),
                  ),
                ],
              ],
              bodyBuilder: (_, __) => _handedOffToFloating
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
          onPressed: _toggle,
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

  Widget _gestureSurface(VideoPlayerValue value) => LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth, height = constraints.maxHeight;
          final gesturesOn = _gesturesEnabled;
          return Stack(fit: StackFit.expand, children: [
            MediaViewerGestureRegion(
              controller: _chrome,
              canDismiss: (start, size) =>
                  !gesturesOn ||
                  (!_boosting && _edge(start.dx, size.width) == null),
              child: AppLongPressDetector(
                behavior: HitTestBehavior.opaque,
                onLongPressStart: gesturesOn ? (_) => _boostSpeed() : null,
                onLongPressMoveUpdate: gesturesOn ? _updateBoostLock : null,
                onLongPressEnd:
                    gesturesOn ? (_) => _endBoost(allowLock: true) : null,
                onLongPressCancel: gesturesOn ? () => _endBoost() : null,
                child: GestureDetector(
                  key: const ValueKey('video-gesture-surface'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _chrome.toggleControls,
                  onDoubleTapDown: gesturesOn
                      ? (event) => _seekStart = event.localPosition.dx
                      : null,
                  onDoubleTap:
                      gesturesOn ? () => _seek(_edge(_seekStart, width)) : null,
                  dragStartBehavior: DragStartBehavior.down,
                  onVerticalDragStart: gesturesOn
                      ? (event) =>
                          _startLevelDrag(_edge(event.localPosition.dx, width))
                      : null,
                  onVerticalDragUpdate: gesturesOn
                      ? (event) => _changeLevel(event.primaryDelta ?? 0, height)
                      : null,
                  onVerticalDragEnd:
                      gesturesOn ? (_) => _finishLevelDrag() : null,
                  onVerticalDragCancel: gesturesOn ? _finishLevelDrag : null,
                  child: Stack(fit: StackFit.expand, children: [
                    _canvas(value, true),
                    IgnorePointer(child: _gestureHud()),
                  ]),
                ),
              ),
            ),
            if (!value.isPlaying && !value.isBuffering)
              Center(
                child: MediaViewerControlRegion(
                  controller: _chrome,
                  child: _centerPlayButton(context),
                ),
              ),
          ]);
        },
      );

  double _seekStart = 0;

  Widget _boostLockHintPill() {
    final armed = _boostLockArmed;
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
                ? _strings.videoSpeedBoostReleaseToLock
                : _strings.videoSpeedBoostSlideUpToLock,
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

  Widget _gestureHud() => Stack(children: [
        if (_boosting)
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
                    child: _hudPill(Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.fast_forward_rounded,
                            color: Colors.white, size: 18),
                        const SizedBox(width: 6),
                        Text(
                          _strings.videoSpeedBoost,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                    )),
                  ),
                  if (_canLockBoost) ...[
                    const SizedBox(height: 8),
                    _boostLockHintPill(),
                  ],
                ],
              ),
            ),
          )
        else if (_boostLockedHud)
          Positioned(
            top: MediaQuery.paddingOf(context).top + kToolbarHeight + 12,
            left: 12,
            right: 12,
            child: Center(
              child: KeyedSubtree(
                key: const ValueKey('video-boost-locked-hud'),
                child: _hudPill(Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.lock_rounded,
                        color: Colors.white, size: 16),
                    const SizedBox(width: 6),
                    Text(
                      _strings.videoSpeedBoostLocked,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                )),
              ),
            ),
          ),
        if (_seekHud case final edge?)
          Align(
            alignment: Alignment(edge == _VideoEdge.left ? -.65 : .65, 0),
            child: _hudPill(Text(
              edge == _VideoEdge.left
                  ? _strings.videoSeekBackward
                  : _strings.videoSeekForward,
              style: const TextStyle(color: Colors.white),
            )),
          ),
        if (_levelHud case final edge?)
          Align(
            alignment: Alignment(edge == _VideoEdge.left ? -.9 : .9, 0),
            child: _levelIndicator(edge),
          ),
      ]);

  Widget _hudPill(Widget child) => DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: .72),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: child,
        ),
      );

  Widget _levelIndicator(_VideoEdge edge) {
    final left = edge == _VideoEdge.left;
    final label = left ? _strings.videoBrightness : _strings.videoVolume;
    final level = left ? _brightness : _volume;
    return Semantics(
      label: label,
      value: '${(level * 100).round()}%',
      child: _hudPill(Column(mainAxisSize: MainAxisSize.min, children: [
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
          left
              ? Icons.brightness_6_outlined
              : (level <= 0.01
                  ? Icons.volume_off_outlined
                  : Icons.volume_up_outlined),
          color: Colors.white,
          size: 20,
        ),
      ])),
    );
  }

  Widget _cover() => Center(
          child: switch (_video.coverUrl) {
        final url? => CachedImage(url,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const SizedBox()),
        null => const SizedBox(),
      });

  Widget _canvas(VideoPlayerValue value, bool ready) {
    const spinner =
        Center(child: CircularProgressIndicator(color: Colors.white));
    final player = _controller;
    if (!ready || player == null) {
      return Stack(fit: StackFit.expand, children: [_cover(), spinner]);
    }
    return Center(
      child: AspectRatio(
        aspectRatio: value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
        child: Stack(fit: StackFit.expand, children: [
          VideoPlayer(player),
          if (value.isBuffering) spinner,
        ]),
      ),
    );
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

  Widget _playbackControls(VideoPlayerValue value) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
              color: Colors.black54, borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding:
                EdgeInsets.fromLTRB(8, _isLive ? 6 : 0, 8, _isLive ? 6 : 0),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (!_isLive && _controller != null)
                VideoProgressIndicator(_controller!,
                    allowScrubbing: true,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    colors: const VideoProgressColors(
                        playedColor: Colors.white,
                        bufferedColor: Colors.white38,
                        backgroundColor: Colors.white12)),
              Row(children: [
                Tooltip(
                  message:
                      ui(context, value.isPlaying ? Copy.pause : Copy.play),
                  child: AppPressable(
                    borderRadius: BorderRadius.circular(20),
                    onPressed: _toggle,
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
                  child: _isLive
                      ? Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: LiveStreamBadge(
                              key: const ValueKey('video-live-badge'),
                              label: _strings.liveStatusLive),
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
                  tooltip: _muted ? _strings.videoUnmute : _strings.videoMute,
                  icon: _muted
                      ? Icons.volume_off_rounded
                      : Icons.volume_up_rounded,
                  active: !_muted,
                  onPressed: () => unawaited(_toggleMute()),
                ),
                if (!_isLive)
                  _controlIcon(
                    tooltip: VideoPlaybackSettings.loopVideo.value
                        ? _strings.videoLoopOn
                        : _strings.videoLoopOff,
                    icon: VideoPlaybackSettings.loopVideo.value
                        ? Icons.repeat_one_rounded
                        : Icons.repeat_rounded,
                    active: VideoPlaybackSettings.loopVideo.value,
                    onPressed: () => unawaited(_toggleLoop()),
                  ),
                if (!_isLive) ...[
                  const SizedBox(width: 4),
                  Tooltip(
                    message: _strings.videoPlaybackSpeed,
                    child: AppPressable(
                      borderRadius: BorderRadius.circular(8),
                      onPressed: _chooseSpeed,
                      child: Container(
                        constraints:
                            const BoxConstraints(minWidth: 48, minHeight: 36),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: _baseSpeed != 1.0
                              ? Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: .35)
                              : Colors.white12,
                          borderRadius: BorderRadius.circular(8),
                          border: _baseSpeed != 1.0
                              ? Border.all(color: Colors.white24, width: 1)
                              : null,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          _speedLabel(_baseSpeed),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 2),
                _controlIcon(
                  key: const ValueKey('video-fullscreen-button'),
                  tooltip: _isEffectiveLandscape
                      ? _strings.videoExitFullscreen
                      : _strings.videoEnterFullscreen,
                  icon: _isEffectiveLandscape
                      ? Icons.fullscreen_exit_rounded
                      : Icons.fullscreen_rounded,
                  active: _isEffectiveLandscape,
                  onPressed: _toggleFullscreen,
                ),
              ]),
            ]),
          ),
        ),
      );

  Widget _failure(Object message) => Center(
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
            if (_video.effectiveStreamCandidates.isNotEmpty ||
                widget.localSource != null ||
                widget.refresh != null)
              MediaViewerControlRegion(
                  controller: _chrome,
                  child: AppPillButton(
                      prominent: true,
                      onPressed: _retryFromUser,
                      label: const UiText(Copy.retry))),
            if (_video.pageUrl != null) ...[
              const SizedBox(height: 8),
              MediaViewerControlRegion(
                  controller: _chrome,
                  child: AppPillButton(
                      onPressed: widget.onOpenWebFallback != null
                          ? () => unawaited(_openWebFallback(context))
                          : () => _openOriginal(context, _video),
                      label: _isLive
                          ? Text(_strings.liveOpenWebRoom)
                          : const UiText(Copy.openOriginalVideo))),
            ],
          ])));
}

String videoTime(Duration duration) {
  String two(int value) => '$value'.padLeft(2, '0');
  final seconds = duration.inSeconds.clamp(0, 864000);
  return '${seconds >= 3600 ? '${seconds ~/ 3600}:' : ''}'
      '${seconds >= 3600 ? two(seconds ~/ 60 % 60) : seconds ~/ 60}:${two(seconds % 60)}';
}
