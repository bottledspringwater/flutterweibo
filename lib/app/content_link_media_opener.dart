import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../feed/card/inline_image_link.dart';
import '../feed/feed_data.dart';
import '../feed/floating_video_overlay.dart';
import '../feed/image_viewer.dart';
import '../feed/media_viewer_surface.dart';
import '../feed/models/weibo_rich_text.dart' show inlineVideoFid;
import '../feed/video_viewer.dart';
import '../feed/weibo_live_api.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../session/content_web_page.dart';
import '../ui/app_ui.dart';

Future<T?> runWithCancelableLoading<T>(
  BuildContext context,
  Future<T> Function() work, {
  String? message,
}) async {
  final nav = Navigator.of(context);
  var cancelled = false;
  var dismissedByCaller = false;
  var dialogOpen = true;
  final colors = Theme.of(context).colorScheme;
  final dialogFuture = showAppDialog<void>(
    context,
    barrierDismissible: true,
    builder: (dialogContext) => PopScope(
      canPop: true,
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.inverseSurface,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: colors.onInverseSurface,
                  ),
                ),
                if (message != null && message.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  Text(
                    message,
                    style:
                        TextStyle(color: colors.onInverseSurface, fontSize: 14),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  ).then((_) {
    dialogOpen = false;
    if (!dismissedByCaller) cancelled = true;
  });
  try {
    final result = await work();
    if (dialogOpen && nav.mounted) {
      dismissedByCaller = true;
      dialogOpen = false;
      nav.pop();
    }
    await dialogFuture;
    if (!context.mounted || cancelled) return null;
    return result;
  } catch (_) {
    if (dialogOpen && nav.mounted) {
      dismissedByCaller = true;
      dialogOpen = false;
      nav.pop();
    }
    await dialogFuture;
    return null;
  }
}

Future<void> showUnplayableLinkDialog(
  BuildContext context, {
  required Uri uri,
  WeiboLiveRoom? liveRoom,
  Future<bool> Function(Uri)? openExternal,
}) async {
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('zh'));
  final (title, message) = switch (liveRoom) {
    WeiboLiveRoom(
      state: WeiboLiveState.ended,
      title: final roomTitle,
      :final message
    ) =>
      (
        strings.liveEndedTitle,
        '${roomTitle.isNotEmpty && roomTitle != '微博直播' ? '「$roomTitle」\n' : ''}'
            '${message ?? strings.liveEndedNoReplayMessage}',
      ),
    WeiboLiveRoom(state: WeiboLiveState.restricted, :final message) => (
        strings.liveUnavailableTitle,
        message ?? strings.liveRestrictedMessage,
      ),
    WeiboLiveRoom(state: WeiboLiveState.unavailable, :final message) => (
        strings.unrecognizedLinkTitle,
        message ?? strings.liveUnavailableMessage,
      ),
    _ => (strings.unrecognizedLinkTitle, strings.unrecognizedLinkMessage),
  };
  final confirmed = await showAppConfirmDialog(
    context,
    title: title,
    message: message,
    cancelLabel: strings.linkDialogClose,
    confirmLabel: strings.openInSystemBrowser,
  );
  if (!confirmed) return;
  try {
    final opened = await (openExternal ??
        (target) =>
            launchUrl(target, mode: LaunchMode.externalApplication))(uri);
    if (opened) return;
  } catch (_) {
    // Show the same error whether the launcher declines or throws.
  }
  if (context.mounted) {
    showAppToast(context, ui(context, Copy.unableToOpenTheWeiboWebsite),
        tone: AppToastTone.error);
  }
}

final _positiveMid = RegExp(r'^[1-9]\d*$');

class ContentLinkMediaOpener {
  ContentLinkMediaOpener(
      {required this.liveApi,
      required this.generation,
      required this.openContentWeb,
      required this.resolveVideo});

  final WeiboLiveApi liveApi;
  final int Function() generation;
  final Future<void> Function(BuildContext, Uri) openContentWeb;
  final Future<PostVideo?> Function(String, PostVideo) resolveVideo;

  Future<bool> open(BuildContext context, Uri uri) async {
    final opened = generation();
    var images = weiboImagesFromInlineUri(uri);
    if (images.isEmpty && isPostImageLink(uri)) {
      final result = await runWithCancelableLoading(
          context, () => resolveInlinePostImages(uri));
      if (!context.mounted || generation() != opened || result == null)
        return true;
      images = result;
    }
    if (images.isNotEmpty) {
      await Navigator.of(context).push<void>(MediaViewerRoute<void>(
        builder: (_) => ImageViewer(images: images, initialIndex: 0),
      ));
      return true;
    }
    final fid = inlineVideoFid(uri);
    if (fid != null && isWeiboContentUri(uri)) {
      await _openVideo(context, uri, fid);
      return true;
    }
    if (weiboLiveIdFromUri(uri) case final liveId?) {
      await _openWeiboLive(context, liveId, fallbackUri: uri);
      return true;
    }
    if (isWeiboLiveUri(uri)) {
      await showUnplayableLinkDialog(context,
          uri: uri,
          liveRoom: WeiboLiveRoom(
              liveId: '',
              state: WeiboLiveState.unavailable,
              pageUrl: uri.toString()));
      return true;
    }
    return false;
  }

  Future<void> _openVideo(BuildContext context, Uri uri, String fid) async {
    final opened = generation();
    final params = {...uri.queryParameters};
    final mid = params.remove('mid');
    final clean = mid == null ? uri : uri.replace(queryParameters: params);
    if (mid != null && _positiveMid.hasMatch(mid)) {
      // A null result means dismissal. A completed lookup can itself return null.
      final result = await runWithCancelableLoading(context, () async {
        try {
          final video = await resolveVideo(
              mid,
              PostVideo(
                  title: '微博视频', pageUrl: clean.toString(), objectId: fid));
          return (video: video,);
        } catch (_) {
          return (video: null,);
        }
      });
      if (!context.mounted || opened != generation() || result == null) return;
      final fresh = result.video;
      if (fresh != null && fresh.effectiveStreamCandidates.isNotEmpty) {
        FloatingVideoManager.instance.close();
        await Navigator.of(context).push<void>(MediaViewerRoute<void>(
          builder: (_) => VideoViewer(
              video: fresh,
              refresh: () => resolveVideo(mid, fresh),
              onOpenWebFallback: (ctx) => openContentWeb(ctx, clean)),
        ));
        return;
      }
    }
    await openContentWeb(context, clean);
  }

  Future<void> _openWeiboLive(
    BuildContext context,
    String liveId, {
    required Uri fallbackUri,
  }) async {
    final opened = generation();
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    final room = await runWithCancelableLoading<WeiboLiveRoom>(
      context,
      () => liveApi.fetchRoom(liveId, originalUri: fallbackUri),
      message: strings.liveLoading,
    );
    if (room == null || !context.mounted || opened != generation()) {
      return;
    }
    if (room.canPlayNatively) {
      FloatingVideoManager.instance.close();
      await Navigator.of(context).push<void>(
        MediaViewerRoute<void>(
          builder: (_) => VideoViewer(
            video: room.toPostVideo(),
            refresh: () async {
              final fresh = await liveApi.fetchRoom(
                liveId,
                originalUri: fallbackUri,
              );
              return fresh.canPlayNatively ? fresh.toPostVideo() : null;
            },
            onOpenWebFallback: (viewerContext) async {
              await openContentWeb(viewerContext, fallbackUri);
            },
          ),
        ),
      );
      return;
    }
    await showUnplayableLinkDialog(context, uri: fallbackUri, liveRoom: room);
  }
}
