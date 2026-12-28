import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../ui/app_ui.dart';
import '../feed_data.dart';
import '../video_playback_settings.dart';
import 'video_menus_and_headers.dart';
import 'video_playback_core.dart';

final _languageSeparator = RegExp('[-_]');

String? subtitleLanguageName(AppLocalizations strings, String? code) {
  final language = code?.toLowerCase().split(_languageSeparator).first;
  const names = {
    'en': ('英', 'English'),
    'ja': ('日', 'Japanese'),
    'ko': ('韩', 'Korean'),
    'de': ('德', 'German'),
    'fr': ('法', 'French'),
    'ru': ('俄', 'Russian'),
    'es': ('西', 'Spanish'),
    'it': ('意', 'Italian'),
    'pt': ('葡', 'Portuguese'),
    'th': ('泰', 'Thai')
  };
  final name = names[language];
  return strings.localeName.startsWith('zh') ? name?.$1 : name?.$2;
}

Future<String> _fetchSubtitle(Uri uri) async {
  const timeout = Duration(seconds: 10);
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(uri).timeout(timeout);
    videoHttpHeaders(isLive: false).forEach(request.headers.set);
    final response = await request.close().timeout(timeout);
    const limit = 1024 * 1024;
    if (response.statusCode != 200 || response.contentLength > limit)
      throw const FormatException();
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(timeout)) {
      if (bytes.length + chunk.length > limit) throw const FormatException();
      bytes.add(chunk);
    }
    return utf8.decode(bytes.takeBytes(), allowMalformed: true);
  } finally {
    client.close(force: true);
  }
}

mixin VideoQualityAndSubtitles on VideoPlaybackCore {
  String? selectedQualityId;
  bool _sessionQualitySelected = false;
  bool _qualityExhausted = false;
  bool _switchingQuality = false;
  bool _subtitleSheetOpen = false;
  bool get trackMenuOpen => _switchingQuality || _subtitleSheetOpen;
  bool? _autoPlayOverride;
  @override
  bool get autoPlayAfterSwitch =>
      _autoPlayOverride ?? super.autoPlayAfterSwitch;
  @override
  void clearAutoPlayOverride() => _autoPlayOverride = null;
  @override
  bool get manualQualityActive => selectedQualityId != null;
  PostVideoQualityOption? get selectedQualityOption => currentVideo.qualities
      .where((q) => q.id == selectedQualityId)
      .firstOrNull;
  String get currentQualityBadgeLabel =>
      selectedQualityOption?.label ?? strings.videoQualityAuto;
  @override
  List<String> resolvePlaybackCandidates() =>
      selectedQualityOption?.urls ?? super.resolvePlaybackCandidates();
  bool get shouldShowQualityButton =>
      !isLive &&
      widget.localSource == null &&
      (currentVideo.qualities.length > 1 || widget.refresh != null);

  @override
  void onPlaybackQualityExhausted() {
    _qualityExhausted = true;
    if (!manualQualityActive) return;
    selectedQualityId = null;
    clearAutoPlayOverride();
    showAppToast(context, strings.videoQualityFailedFallback);
  }

  Future<void> chooseQuality() async {
    if (!shouldShowQualityButton || trackMenuOpen || !canPlay) return;
    final player = playerController;
    bool current() => mounted && canPlay && player == playerController;
    _switchingQuality = true;
    cancelControlsAutoHide();
    try {
      if (currentVideo.qualities.length <= 1 && widget.refresh != null) {
        PostVideo? fresh;
        try {
          fresh = await widget.refresh!();
        } catch (_) {/* Use available tracks. */}
        if (!current()) return;
        if (fresh != null) {
          applyRefreshedVideo(fresh);
          if (mounted) notifyListeners();
        }
        if (!current()) return;
        if (currentVideo.qualities.length <= 1) {
          showAppToast(context, strings.videoQualityUnavailable);
          return;
        }
      }
      final picked = await showAppActionSheet<String>(context,
          title: strings.videoQuality,
          selectionFeedback: true,
          actions: [
            AppSheetAction(
                value: 'auto',
                label: strings.videoQualityAuto,
                selected: selectedQualityId == null),
            for (final q in currentVideo.qualities)
              AppSheetAction(
                  value: q.id,
                  label: q.displayLabel,
                  selected: selectedQualityId == q.id)
          ]);
      if (!current() || picked == null) return;
      final next = picked == 'auto' ? null : picked;
      final changed = next != selectedQualityId;
      _sessionQualitySelected = true;
      _qualityExhausted = false;
      unawaited(
          VideoPlaybackSettings.setPreferredQuality(next).catchError((Object _) {}));
      if (!changed) return;
      final position = player?.value.position;
      _autoPlayOverride = player?.value.isPlaying ?? true;
      selectedQualityId = next;
      showAppToast(
          context, strings.videoQualitySwitched(currentQualityBadgeLabel));
      await reloadQuality(position);
    } finally {
      _switchingQuality = false;
      if (mounted) syncControlsAutoHide(reset: true);
    }
  }

  VideoSubtitleMode subtitleMode = VideoSubtitleMode.off;
  VideoSubtitleMode? _sessionSubtitleOverride;
  final _subtitleCuesByUrl = <String, List<SrtSubtitleCue>>{};
  String? _loadingSubtitleUrl;
  int _request = 0;
  @visibleForTesting
  static Future<String> Function(Uri)? initialSubtitleFetcherForTest;
  @visibleForTesting
  Future<String> Function(Uri)? subtitleFetcherOverride =
      initialSubtitleFetcherForTest;
  bool get hasSubtitles => !isLive && currentVideo.subtitles.isNotEmpty;
  PostVideoSubtitleTrack? get primarySubtitleTrack =>
      currentVideo.subtitles.where((t) => !t.isTranslated).firstOrNull;
  PostVideoSubtitleTrack? get translatedSubtitleTrack =>
      currentVideo.subtitles.where((t) => t.isTranslated).firstOrNull;
  PostVideoSubtitleTrack? get _track => switch (subtitleMode) {
        VideoSubtitleMode.off => null,
        VideoSubtitleMode.primary => primarySubtitleTrack,
        VideoSubtitleMode.translated => translatedSubtitleTrack,
      };

  VideoSubtitleMode _resolveEffectiveSubtitleMode(VideoSubtitleMode preferred) {
    if (!hasSubtitles || preferred == VideoSubtitleMode.off) {
      return VideoSubtitleMode.off;
    }
    if (preferred == VideoSubtitleMode.translated &&
        translatedSubtitleTrack != null) {
      return VideoSubtitleMode.translated;
    }
    if (primarySubtitleTrack != null) return VideoSubtitleMode.primary;
    return translatedSubtitleTrack != null
        ? VideoSubtitleMode.translated
        : VideoSubtitleMode.off;
  }

  @override
  void syncInitialTrackState() {
    _request++;
    _loadingSubtitleUrl = null;
    _subtitleCuesByUrl.clear();
    clearAutoPlayOverride();
    _sessionQualitySelected = false;
    _qualityExhausted = false;
    selectedQualityId = widget.initialSession?.qualityId ??
        PostVideoQualityOption.resolvePreferredId(
          VideoPlaybackSettings.preferredQuality.value,
          currentVideo.qualities,
        );
    _sessionSubtitleOverride = null;
    final preferred = widget.initialSession?.subtitleMode ??
        VideoPlaybackSettings.subtitleMode.value;
    subtitleMode = _resolveEffectiveSubtitleMode(preferred);
    if (_track == null || !hasSubtitles) {
      subtitleMode = VideoSubtitleMode.off;
      return;
    }
    unawaited(_loadSubtitle());
  }

  @override
  void applyRefreshedVideo(PostVideo fresh) {
    final previousUrl = _track?.url;
    final previousMode = subtitleMode;
    super.applyRefreshedVideo(fresh);
    if (!_sessionQualitySelected &&
        !_qualityExhausted &&
        widget.initialSession?.qualityId == null) {
      selectedQualityId = PostVideoQualityOption.resolvePreferredId(
        VideoPlaybackSettings.preferredQuality.value,
        currentVideo.qualities,
      );
    }
    final preferred = _sessionSubtitleOverride ??
        widget.initialSession?.subtitleMode ??
        VideoPlaybackSettings.subtitleMode.value;
    subtitleMode = _resolveEffectiveSubtitleMode(preferred);
    if (mounted &&
        (previousMode != subtitleMode || previousUrl != _track?.url)) {
      if (_track != null) {
        unawaited(_loadSubtitle());
      } else {
        notifyListeners();
      }
    }
  }

  String? activeSubtitleText(Duration position) {
    final cues = _subtitleCuesByUrl[_track?.url];
    return cues == null ? null : SrtSubtitleCue.activeTextAt(cues, position);
  }

  Future<void> _loadSubtitle({bool announce = false}) async {
    final url = _track?.url;
    if (url == null || _loadingSubtitleUrl == url) return;
    final request = ++_request;
    _loadingSubtitleUrl = url;
    bool current() =>
        mounted && ownsMedia && request == _request && _track?.url == url;
    try {
      if (!_subtitleCuesByUrl.containsKey(url)) {
        final valid = webUrl(url);
        if (valid == null) throw const FormatException();
        final raw =
            await (subtitleFetcherOverride ?? _fetchSubtitle)(Uri.parse(valid));
        if (!current()) return;
        final cues = SrtSubtitleCue.parse(raw);
        if (cues.isEmpty) throw const FormatException();
        update(() => _subtitleCuesByUrl[url] = cues);
      }
      if (announce && current())
        showAppToast(context, strings.videoSubtitlesEnabledToast);
    } catch (_) {
      if (!current()) return;
      update(() => subtitleMode = VideoSubtitleMode.off);
      showAppToast(context, strings.videoSubtitlesLoadFailed);
    } finally {
      if (request == _request) _loadingSubtitleUrl = null;
    }
  }

  Future<void> chooseSubtitles() async {
    if (!hasSubtitles || !canPlay || trackMenuOpen) return;
    final translated = translatedSubtitleTrack;
    var next = subtitleMode == VideoSubtitleMode.off
        ? VideoSubtitleMode.primary
        : VideoSubtitleMode.off;
    if (translated != null) {
      final language =
          subtitleLanguageName(strings, translated.sourceLanguageCode);
      final video = currentVideo;
      _subtitleSheetOpen = true;
      cancelControlsAutoHide();
      try {
        final picked = await showAppActionSheet<VideoSubtitleMode>(context,
            title: strings.videoSubtitles,
            selectionFeedback: true,
            actions: [
              AppSheetAction(
                  value: VideoSubtitleMode.off,
                  label: strings.videoSubtitlesOff,
                  selected: subtitleMode == VideoSubtitleMode.off),
              if (primarySubtitleTrack != null)
                AppSheetAction(
                    value: VideoSubtitleMode.primary,
                    label: strings.videoSubtitlesOriginal,
                    selected: subtitleMode == VideoSubtitleMode.primary),
              AppSheetAction(
                  value: VideoSubtitleMode.translated,
                  label: language == null
                      ? strings.videoSubtitlesTranslated
                      : strings.videoSubtitlesTranslatedLang(language),
                  selected: subtitleMode == VideoSubtitleMode.translated),
            ]);
        if (!mounted ||
            !canPlay ||
            currentVideo != video ||
            picked == null ||
            picked == subtitleMode) return;
        next = picked;
      } finally {
        _subtitleSheetOpen = false;
        if (mounted) syncControlsAutoHide(reset: true);
      }
    }
    _request++;
    _loadingSubtitleUrl = null;
    _sessionSubtitleOverride = next;
    unawaited(VideoPlaybackSettings.setSubtitleMode(next));
    update(() => subtitleMode = next);
    if (next == VideoSubtitleMode.off) {
      showAppToast(context, strings.videoSubtitlesDisabledToast);
    } else {
      await _loadSubtitle(announce: true);
    }
  }
}
