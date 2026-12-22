import 'dart:async';
import 'dart:io' show IOException, FileSystemException;
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../feed/feed_data.dart';
import '../../feed/media_saver.dart';
import '../../feed/saved_image_tracker.dart';
import '../../l10n/app_localizations.dart';
import '../../reading/media_cache.dart';
import '../../ui/app_ui.dart';

import 'post_detail_controller.dart';

enum _MediaSaveChoice { unsaved, all, cancel }

extension DetailMediaSave on PostDetailController {
  Future<void> saveAllMedia(List<SaveablePostMedia> items) async {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final hasVideos = items.any((item) => item is SaveableMediaVideo);
    final tracker = SavedImageTracker.instance;
    final unsaved =
        items.where((item) => !tracker.hasSavedSync(item.trackingUrl)).toList();
    var targets = items;
    if (unsaved.isEmpty) {
      final single = !hasVideos && items.length == 1;
      final confirmed = await showAppConfirmDialog(
        context,
        title: single
            ? strings.mediaAlreadySaved
            : hasVideos
                ? strings.detailAllMediaSaved
                : strings.detailAllImagesSaved,
        message: single
            ? strings.mediaAlreadySavedMessage
            : hasVideos
                ? strings.detailAllMediaSavedMessage(items.length)
                : strings.detailAllImagesSavedMessage(items.length),
        cancelLabel: strings.cancel,
        confirmLabel: strings.mediaSaveAgain,
      );
      if (!confirmed || !mounted) return;
    } else if (unsaved.length < items.length) {
      final choice = await showAppActionSheet<_MediaSaveChoice>(
        context,
        title: hasVideos
            ? strings.detailSomeMediaSaved
            : strings.detailSomeImagesSaved,
        actions: [
          AppSheetAction(
            value: _MediaSaveChoice.unsaved,
            highlighted: true,
            label: hasVideos
                ? strings.detailSaveUnsavedMedia(unsaved.length)
                : strings.detailSaveUnsavedImages(unsaved.length),
          ),
          AppSheetAction(
            value: _MediaSaveChoice.all,
            label: strings.detailSaveAllAgain(items.length),
          ),
        ],
        footerAction: AppSheetAction(
          value: _MediaSaveChoice.cancel,
          label: strings.cancel,
        ),
      );
      if (!mounted || choice == null || choice == _MediaSaveChoice.cancel)
        return;
      if (choice == _MediaSaveChoice.unsaved) targets = unsaved;
    }
    await _executeSaveMedia(targets);
  }

  Future<void> _executeSaveMedia(List<SaveablePostMedia> targets) async {
    if (!mounted || targets.isEmpty) return;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final progress = ValueNotifier<int>(0);
    final total = targets.length;
    final hasVideos = targets.any((item) => item is SaveableMediaVideo);
    final failed = <SaveablePostMedia>[];
    var cancelled = false;
    var permissionDenied = false;
    ModalRoute<void>? dialog;
    bool active() => mounted && !cancelled && dialog?.isCurrent == true;

    final closed = showAppDialog<void>(
      context,
      barrierDismissible: false,
      builder: (dialogContext) {
        dialog = ModalRoute.of<void>(dialogContext);
        return PopScope(
          canPop: false,
          child: AppDialog(
            title: Text(strings.mediaSaving),
            content: ValueListenableBuilder<int>(
              valueListenable: progress,
              builder: (_, completed, child) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LinearProgressIndicator(value: completed / total),
                  const SizedBox(height: 12),
                  Text('${math.min(completed + 1, total)} / $total'),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  cancelled = true;
                  Navigator.of(dialogContext).pop();
                },
                child: Text(strings.cancel),
              ),
            ],
          ),
        );
      },
    );
    try {
      // Wait for the route even when the saver completes synchronously.
      await WidgetsBinding.instance.endOfFrame;
      final saver = inputs.mediaSaverFactory?.call(isActive: active) ??
          MediaSaver(store: localStore, isActive: active);
      for (var i = 0; i < total && active(); i++) {
        final item = targets[i];
        final candidates = switch (item) {
          SaveableMediaImage(:final image) => originalImageCandidates(image),
          SaveableMediaVideo(:final video) => videoSaveCandidates(video),
        };
        try {
          if (candidates.isEmpty) throw const FormatException();
          for (final url in candidates) {
            if (!active()) return;
            try {
              switch (item) {
                case SaveableMediaImage(:final image):
                  await saver.save(url,
                      livePhotoVideoUrl: image.isLivePhoto
                          ? mediaUrl(image.liveVideoUrl)
                          : null);
                case SaveableMediaVideo():
                  await saver.save(url, video: true);
              }
              unawaited(
                  SavedImageTracker.instance.recordSaved(item.trackingUrl));
              break;
            } on IOException catch (error) {
              if (error is FileSystemException || url == candidates.last)
                rethrow;
            }
          }
        } on MediaCacheCancelled {
          return;
        } on PlatformException catch (error) {
          if (error.code == 'photos_permission') {
            permissionDenied = true;
            break;
          }
          failed.add(item);
        } catch (_) {
          failed.add(item);
        }
        progress.value = i + 1;
      }
      if (!active()) return;
    } finally {
      final route = dialog;
      if (route != null && route.isActive) route.navigator?.removeRoute(route);
      await closed;
      progress.dispose();
    }
    if (!mounted || cancelled) return;
    if (permissionDenied) {
      showAppToast(context, strings.mediaPhotoPermission,
          tone: AppToastTone.error);
    } else if (failed.isEmpty) {
      unawaited(AppHaptics.medium(context));
      showAppToast(context, strings.mediaSavedToPhotos,
          tone: AppToastTone.success);
    } else {
      showAppToast(
        context,
        failed.length == total
            ? strings.mediaSaveFailed
            : hasVideos
                ? strings.detailMediaSavePartial(
                    total - failed.length, failed.length)
                : strings.detailImagesSavePartial(
                    total - failed.length, failed.length),
        tone: AppToastTone.error,
        actionLabel: strings.retry,
        onAction: () => _executeSaveMedia(failed),
      );
    }
  }
}
