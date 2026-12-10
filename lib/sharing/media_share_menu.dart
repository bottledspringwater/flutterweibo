import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import '../l10n/app_localizations.dart';
import '../feed/media_saver.dart';
import '../reading/reading_history.dart';
import '../reading/media_cache.dart';
import '../ui/app_ui.dart';
import 'share_menu.dart';

enum _MediaShareChoice { save, share, still, original, scan, recognize }

class MediaShareExtraAction {
  const MediaShareExtraAction({
    required this.label,
    required this.onSelected,
    this.icon,
    this.selected = false,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final FutureOr<void> Function() onSelected;
}

class MediaShareMenu extends StatefulWidget {
  const MediaShareMenu({
    super.key,
    required this.url,
    this.video = false,
    this.livePhotoVideoUrl,
    this.isActive,
    this.onSave,
    this.onOpenOriginal,
    this.originalLabel,
    this.onScan,
    this.onRecognize,
    this.extraActionsBuilder,
  });
  final String url;
  final bool video;
  final String? livePhotoVideoUrl;
  final bool Function()? isActive;
  final VoidCallback? onSave;
  final VoidCallback? onOpenOriginal;
  final String? originalLabel;
  final Future<void> Function()? onScan, onRecognize;
  final List<MediaShareExtraAction> Function(BuildContext)? extraActionsBuilder;
  @override
  MediaShareMenuState createState() => MediaShareMenuState();
}

class MediaShareMenuState extends State<MediaShareMenu> {
  bool _busy = false;
  bool _publishing = false;
  int _revision = 0;
  int _attempt = 0;
  double? _progress;
  @override
  void didUpdateWidget(covariant MediaShareMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.url != oldWidget.url ||
        widget.video != oldWidget.video ||
        widget.livePhotoVideoUrl != oldWidget.livePhotoVideoUrl) _revision++;
  }

  Future<void> _share({bool includeMotion = true}) async {
    if (_busy || widget.isActive?.call() == false) return;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    final attempt = ++_attempt;
    final url = widget.url, video = widget.video;
    final motion = includeMotion ? widget.livePhotoVideoUrl : null;
    final store = ReadingScope.of(context), revision = _revision;
    bool active() =>
        mounted &&
        revision == _revision &&
        attempt == _attempt &&
        widget.isActive?.call() != false &&
        ModalRoute.of(context)?.isCurrent != false;
    final share =
        ShareScope.of(context)?.systemShare ?? SharePlus.instance.share;
    setState(() {
      _busy = true;
      _publishing = false;
      _progress = null;
    });
    try {
      final saver = MediaSaver(
          store: store,
          isActive: active,
          onPublishing: () {
            if (active()) setState(() => _publishing = true);
          },
          onProgress: (value) {
            if (active()) setState(() => _progress = value <= 0 ? null : value);
          });
      Rect? origin() {
        final box = context.findRenderObject();
        return box is RenderBox && box.hasSize
            ? box.localToGlobal(Offset.zero) & box.size
            : null;
      }

      if (motion != null) {
        await saver.withDownloadedLivePhoto(url, motion, (asset) async {
          if (!active()) return;
          if (asset.kind == MediaSaveResult.livePhoto) {
            final rect = origin();
            await asset.shareNative(
                origin: rect == null
                    ? null
                    : {
                        'x': rect.left,
                        'y': rect.top,
                        'width': rect.width,
                        'height': rect.height,
                      });
          } else {
            await share(ShareParams(
                files: [XFile(asset.image.path, mimeType: 'image/jpeg')],
                sharePositionOrigin: origin()));
          }
        });
      } else {
        await saver.withDownloadedFile(url, (file, mime) async {
          if (!active()) return;
          final box = context.findRenderObject();
          final origin = box is RenderBox && box.hasSize
              ? box.localToGlobal(Offset.zero) & box.size
              : null;
          await share(ShareParams(
              files: [XFile(file.path, mimeType: mime)],
              sharePositionOrigin: origin));
        }, video: video);
      }
    } on MediaCacheCancelled {
      // A departed route or account must never open a system share sheet.
    } catch (_) {
      if (active())
        showAppToast(context,
            motion == null ? strings.shareFailed : strings.shareLivePhotoFailed,
            tone: AppToastTone.error,
            actionLabel: strings.retry,
            onAction: () => _share(includeMotion: includeMotion));
    } finally {
      if (mounted && attempt == _attempt) setState(() => _busy = false);
    }
  }

  AppLocalizations get _strings =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(
          Localizations.maybeLocaleOf(context) ?? const Locale('zh'));

  Future<void> showOptions() async {
    if (_busy ||
        widget.isActive?.call() == false ||
        ModalRoute.of(context)?.isCurrent == false) return;
    final strings = _strings;
    final revision = _revision;
    final live = widget.livePhotoVideoUrl != null;
    final extras = widget.extraActionsBuilder?.call(context) ??
        const <MediaShareExtraAction>[];
    final choice = await showAppActionSheet<Object>(
      context,
      title: strings.moreOptions,
      subtitle: live ? strings.mediaLivePhotoShareHint : null,
      actions: [
        for (var i = 0; i < extras.length; i++)
          AppSheetAction<Object>(
            value: i,
            label: extras[i].label,
            icon: extras[i].icon,
            selected: extras[i].selected,
          ),
        if (widget.onSave != null)
          AppSheetAction<Object>(
            value: _MediaShareChoice.save,
            label: strings.posterSave,
            icon: Icons.save_outlined,
          ),
        AppSheetAction<Object>(
          value: _MediaShareChoice.share,
          label: live
              ? strings.shareLivePhoto
              : widget.video
                  ? strings.shareVideo
                  : strings.shareImage,
          icon: Icons.ios_share_outlined,
        ),
        if (live)
          AppSheetAction<Object>(
            value: _MediaShareChoice.still,
            label: strings.shareStillImageOnly,
            icon: Icons.image_outlined,
          ),
        if (widget.onScan != null)
          AppSheetAction<Object>(
            value: _MediaShareChoice.scan,
            label: strings.imageVisionScan,
            icon: Icons.qr_code_scanner,
          ),
        if (widget.onRecognize != null)
          AppSheetAction<Object>(
            value: _MediaShareChoice.recognize,
            label: strings.imageVisionText,
            icon: Icons.document_scanner_outlined,
          ),
        if (widget.onOpenOriginal != null)
          AppSheetAction<Object>(
            value: _MediaShareChoice.original,
            label: widget.originalLabel ?? strings.openOriginalVideo,
            icon: Icons.open_in_new,
          ),
      ],
    );
    if (!mounted || revision != _revision || widget.isActive?.call() == false) {
      return;
    }
    if (choice is int && choice >= 0 && choice < extras.length) {
      await extras[choice].onSelected();
      return;
    }
    switch (choice) {
      case _MediaShareChoice.save:
        widget.onSave?.call();
      case _MediaShareChoice.share:
        await _share();
      case _MediaShareChoice.still:
        await _share(includeMotion: false);
      case _MediaShareChoice.scan:
        await widget.onScan?.call();
      case _MediaShareChoice.recognize:
        await widget.onRecognize?.call();
      case _MediaShareChoice.original:
        widget.onOpenOriginal?.call();
      case _:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = _strings;
    if (_busy)
      return GlassTopAction(
          tooltip: _publishing ? strings.share : strings.cancel,
          onPressed: _publishing
              ? null
              : () => setState(() {
                    _attempt++;
                    _busy = false;
                    _progress = null;
                  }),
          icon: SizedBox.square(
              dimension: 22,
              child: Stack(alignment: Alignment.center, children: [
                CircularProgressIndicator(
                    strokeWidth: 2, value: _progress, color: Colors.white),
                if (!_publishing) const Icon(Icons.close, size: 14),
              ])));
    return GlassTopAction(
        tooltip: strings.moreOptions,
        icon: const Icon(Icons.more_horiz),
        onPressed: showOptions);
  }
}
