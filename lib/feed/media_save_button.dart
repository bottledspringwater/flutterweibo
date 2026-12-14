import 'dart:io';
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../l10n/app_localizations.dart';
import 'media_saver.dart';
import '../reading/media_cache.dart';
import '../reading/reading_history.dart';
import '../ui/app_ui.dart';

class MediaSaveButton extends StatefulWidget {
  const MediaSaveButton(
      {super.key,
      required this.url,
      this.video = false,
      this.livePhotoVideoUrl,
      this.rowLabel,
      this.inGlassGroup = false});
  final String url;
  final bool video, inGlassGroup;
  final String? livePhotoVideoUrl, rowLabel;
  @override
  MediaSaveButtonState createState() => MediaSaveButtonState();
}

class MediaSaveButtonState extends State<MediaSaveButton> {
  bool _saving = false;
  bool _publishing = false;
  int _attempt = 0;
  double? _progress;
  @override
  void didUpdateWidget(covariant MediaSaveButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.url != oldWidget.url ||
        widget.video != oldWidget.video ||
        widget.livePhotoVideoUrl != oldWidget.livePhotoVideoUrl) {
      _attempt++;
      _saving = false;
      _publishing = false;
      _progress = null;
    }
  }

  Future<void> save() async {
    if (!mounted || _saving) return;
    final attempt = ++_attempt;
    setState(() {
      _saving = true;
      _publishing = false;
      _progress = null;
    });
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    String message;
    bool active() =>
        mounted &&
        attempt == _attempt &&
        ModalRoute.of(context)?.isCurrent != false;
    final saver = MediaSaver(
        store: ReadingScope.of(context),
        isActive: active,
        onPublishing: () {
          if (active()) setState(() => _publishing = true);
        },
        onProgress: (value) {
          if (active()) setState(() => _progress = value <= 0 ? null : value);
        });
    try {
      final result = await saver.save(widget.url,
          video: widget.video, livePhotoVideoUrl: widget.livePhotoVideoUrl);
      message = switch (result) {
        MediaSaveResult.standard => strings.mediaSavedToPhotos,
        MediaSaveResult.livePhoto => strings.mediaLivePhotoSaved,
        MediaSaveResult.motionPhoto => strings.mediaMotionPhotoSaved,
      };
    } on MediaCacheCancelled {
      return;
    } on PlatformException catch (error) {
      message = switch (error.code) {
        'photos_permission' => strings.mediaPhotoPermission,
        'live_photo_unsupported' ||
        'unsupported_format' =>
          strings.mediaFormatUnsupported,
        'media_too_large' => strings.mediaTooLarge,
        _ => strings.mediaSaveFailed,
      };
    } on OfflineStorageFull {
      message = strings.offlineStorageFull;
    } on FormatException {
      message = strings.mediaFormatUnsupported;
    } on IOException {
      message = strings.mediaDownloadFailed;
    } on TimeoutException {
      message = strings.mediaDownloadFailed;
    } catch (_) {
      // Keep signed resource URLs and platform internals out of UI/errors.
      message = strings.mediaSaveFailed;
    } finally {
      if (mounted && attempt == _attempt) setState(() => _saving = false);
    }
    if (active()) {
      final saved = message == strings.mediaSavedToPhotos ||
          message == strings.mediaLivePhotoSaved ||
          message == strings.mediaMotionPhotoSaved;
      if (saved) unawaited(AppHaptics.medium(context));
      showAppToast(context, message,
          tone: saved ? AppToastTone.success : AppToastTone.error,
          actionLabel: saved ? null : strings.retry,
          onAction: saved ? null : save);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final VoidCallback? onPressed = _publishing && _saving
        ? null
        : _saving
            ? () => setState(() {
                  _attempt++;
                  _saving = false;
                  _progress = null;
                })
            : save;
    if (widget.rowLabel case final label?) {
      return AppRow(
        icon: Icons.save_outlined,
        title: _saving ? strings.mediaSaving : label,
        value: _saving && !_publishing ? strings.cancel : null,
        onTap: onPressed,
      );
    }
    final tooltip = _saving
        ? (_publishing ? strings.mediaSaving : strings.cancel)
        : strings.mediaDownload;
    final icon = _saving
        ? SizedBox.square(
            dimension: 22,
            child: Stack(alignment: Alignment.center, children: [
              CircularProgressIndicator(
                  strokeWidth: 2, value: _progress, color: Colors.white),
              if (!_publishing) const Icon(Icons.close, size: 14),
            ]),
          )
        : const Icon(Icons.save_outlined);
    if (widget.inGlassGroup) {
      return GlassTopAction(tooltip: tooltip, onPressed: onPressed, icon: icon);
    }
    return IconButton(
        style: IconButton.styleFrom(
          backgroundColor: Colors.white.withValues(alpha: 0.14),
          disabledBackgroundColor: Colors.white.withValues(alpha: 0.14),
          foregroundColor: Colors.white,
          disabledForegroundColor: Colors.white,
          fixedSize: const Size.square(38),
          minimumSize: const Size.square(38),
          iconSize: 20,
          shape: const CircleBorder(),
        ),
        tooltip: tooltip,
        onPressed: onPressed,
        icon: icon);
  }
}
