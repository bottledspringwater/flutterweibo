import 'dart:async';
import 'dart:io' show SocketException;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../diagnostics/diagnostic_log.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../session/weibo_site.dart';
import '../../sharing/media_share_menu.dart';
import '../../ui/app_ui.dart';
import '../feed_data.dart';
import '../media_save_button.dart';
import '../media_system_control.dart';
import '../media_viewer_surface.dart';
import '../video_playback_settings.dart';

final _httpStatusPattern =
    RegExp(r'\b(401|403|404|410|416|418|429|500|502|503|504)\b');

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
  final match = _httpStatusPattern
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
  BuildContext context, {
  bool isLive = false,
}) {
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));
  final liveMuted = VideoPlaybackSettings.muteLiveStream.value;
  final bgBehavior = VideoPlaybackSettings.backgroundExitBehavior.value;
  final pageBehavior = VideoPlaybackSettings.pageExitBehavior.value;
  final gestures = VideoPlaybackSettings.gesturesEnabled.value;
  return [
    if (isLive)
      MediaShareExtraAction(
        label: liveMuted
            ? strings.liveMenuDefaultMuteEnabled
            : strings.liveMenuDefaultMuteDisabled,
        icon: liveMuted ? Icons.volume_off_outlined : Icons.volume_up_outlined,
        onSelected: () async {
          final next = !VideoPlaybackSettings.muteLiveStream.value;
          await VideoPlaybackSettings.setMuteLiveStream(next);
          if (context.mounted) {
            showAppToast(
              context,
              next
                  ? strings.liveDefaultMuteEnabledToast
                  : strings.liveDefaultMuteDisabledToast,
            );
          }
        },
      ),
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
  bool isLive = false,
  List<MediaShareExtraAction> Function(BuildContext)? extraActionsBuilder,
}) async {
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));
  final extras = [
    ...buildVideoPlaybackMenuActions(context, isLive: isLive),
    if (extraActionsBuilder != null) ...extraActionsBuilder(context),
  ];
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
  List<MediaShareExtraAction> Function(BuildContext)? extraActionsBuilder,
}) {
  final url = webUrl(video.streamUrl);
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('zh'));
  final original = onOpenWebFallback != null
      ? () => unawaited(onOpenWebFallback(context))
      : webUrl(video.pageUrl) == null
          ? null
          : () => _openOriginal(context, video);
  List<MediaShareExtraAction> combinedExtras(BuildContext ctx) => [
        ...buildVideoPlaybackMenuActions(ctx, isLive: video.isLive),
        if (extraActionsBuilder != null) ...extraActionsBuilder(ctx),
      ];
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
          isLive: true,
          extraActionsBuilder: extraActionsBuilder,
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
          extraActionsBuilder: combinedExtras),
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
          extraActionsBuilder: extraActionsBuilder,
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

String videoTime(Duration duration) {
  String two(int value) => '$value'.padLeft(2, '0');
  final seconds = duration.inSeconds.clamp(0, 864000);
  return '${seconds >= 3600 ? '${seconds ~/ 3600}:' : ''}'
      '${seconds >= 3600 ? two(seconds ~/ 60 % 60) : seconds ~/ 60}:${two(seconds % 60)}';
}

/// Fallback shared with the playback error view.
Future<void> openOriginalVideo(BuildContext context, PostVideo video) =>
    _openOriginal(context, video);
