import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../reading/media_cache.dart';
import '../reading/reading_history.dart';
import '../ui/app_ui.dart';
import 'feed_data.dart';
import 'media_saver.dart';
import 'saved_image_tracker.dart';

List<PostImage> deduplicateOriginalImages(Iterable<PostImage> images) {
  final seen = <String>{};
  return [
    for (final image in images)
      if (seen.add(canonicalImageKey(resolveOriginalImageUrl(image)))) image,
  ];
}

List<PostImage> collectGalleryOriginalImages(Iterable<PostMedia> media) =>
    deduplicateOriginalImages(
        media.whereType<PostMediaImage>().map((entry) => entry.image));

bool _batchSaveBusy = false;

Future<void> saveAllOriginalImages(
  BuildContext context,
  List<PostImage> images, {
  MediaSaver Function({
    bool Function()? isActive,
    void Function()? onPublishing,
    void Function(double)? onProgress,
  })? saverFactory,
  SavedImageTracker? tracker,
  ValueChanged<int>? onProgressUpdate,
}) async {
  final targets = deduplicateOriginalImages(images);
  if (targets.isEmpty || _batchSaveBusy || !context.mounted) return;
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));
  final effectiveTracker = tracker ?? SavedImageTracker.instance;
  final store = ReadingScope.of(context);
  final owner = store?.owner.value;
  final generation = store?.generation;
  var cancelled = false;
  bool sessionActive() =>
      !cancelled &&
      context.mounted &&
      (store == null ||
          (store.owner.value == owner &&
              store.generation == generation &&
              (owner == null || store.isCurrent(owner, generation!))));

  try {
    // Include the choice dialog in the lock to prevent overlapping prompts.
    _batchSaveBusy = true;
    final unsaved = [
      for (final image in targets)
        if (!effectiveTracker.hasSavedSync(resolveOriginalImageUrl(image)))
          image,
    ];
    var queue = targets;
    if (unsaved.isEmpty) {
      final confirmed = await showAppConfirmDialog(context,
          title: strings.mediaAlreadySaved,
          message: strings.mediaBatchAlreadySavedMessage(targets.length),
          cancelLabel: strings.cancel,
          confirmLabel: strings.mediaSaveAgain);
      if (!confirmed) return;
    } else if (unsaved.length < targets.length) {
      final onlyNew = await showAppActionSheet<bool>(context,
          title: strings.mediaSaveAllOriginals,
          actions: [
            AppSheetAction(
                value: true,
                label: strings.mediaSaveUnsavedOnlyCount(unsaved.length),
                icon: Icons.collections_outlined),
            AppSheetAction(
                value: false,
                label: strings.mediaResaveAllCount(targets.length),
                icon: Icons.refresh_rounded),
          ]);
      if (onlyNew == null) return;
      if (onlyNew) queue = unsaved;
    }
    if (!context.mounted || !sessionActive()) return;

    final current = ValueNotifier<int>(1);
    final itemProgress = ValueNotifier<double?>(null);
    final failedImages = <PostImage>[];
    var permissionDenied = false;
    var savedCount = 0;
    BuildContext? dialogContext;
    var dialogOpen = true;

    void dismiss() {
      final ctx = dialogContext;
      if (!dialogOpen || ctx == null || !ctx.mounted) return;
      dialogOpen = false;
      final route = ModalRoute.of(ctx);
      if (route == null || !route.isActive) return;
      if (route.isCurrent) {
        Navigator.of(ctx).pop();
      } else {
        Navigator.of(ctx).removeRoute(route);
      }
    }

    try {
      var dialogDisposed = false;
      void disposeDialogNotifiers() {
        if (dialogDisposed) return;
        dialogDisposed = true;
        current.dispose();
        itemProgress.dispose();
      }

      unawaited(showAppDialog<void>(
        context,
        barrierDismissible: false,
        builder: (ctx) {
          dialogContext = ctx;
          return PopScope(
            canPop: false,
            child: AppDialog(
              title: ValueListenableBuilder<int>(
                valueListenable: current,
                builder: (_, value, child) =>
                    Text(strings.mediaBatchSavingProgress(value, queue.length)),
              ),
              content: ValueListenableBuilder<double?>(
                valueListenable: itemProgress,
                builder: (_, value, child) => LinearProgressIndicator(value: value),
              ),
              actions: [
                AppPillButton(
                  label: Text(strings.cancel),
                  onPressed: () {
                    cancelled = true;
                    dismiss();
                  },
                ),
              ],
            ),
          );
        },
      ).whenComplete(() {
        dialogOpen = false;
        dialogContext = null;
        disposeDialogNotifiers();
      }));
      // Ensure even an immediately completed save has a mounted dialog to close.
      await WidgetsBinding.instance.endOfFrame;
      for (var i = 0; i < queue.length; i++) {
        if (!sessionActive()) break;
        current.value = i + 1;
        itemProgress.value = null;
        onProgressUpdate?.call(i + 1);
        final image = queue[i];
        void progress(double value) {
          if (dialogOpen && sessionActive() && current.value == i + 1) {
            itemProgress.value = value <= 0 ? null : value;
          }
        }

        try {
          final saver = saverFactory?.call(
                  isActive: sessionActive,
                  onPublishing: () {},
                  onProgress: progress) ??
              MediaSaver(
                  store: store,
                  isActive: sessionActive,
                  onPublishing: () {},
                  onProgress: progress);
          final url = resolveOriginalImageUrl(image);
          await saver.save(url,
              livePhotoVideoUrl:
                  image.isLivePhoto ? mediaUrl(image.liveVideoUrl) : null);
          unawaited(effectiveTracker.recordSaved(url));
          savedCount++;
        } on MediaCacheCancelled {
          break;
        } on PlatformException catch (error) {
          if (error.code == 'photos_permission') {
            permissionDenied = true;
            break;
          }
          failedImages.add(image);
        } catch (_) {
          // Storage, format, I/O and timeout failures are all retryable per image.
          failedImages.add(image);
        }
      }
    } finally {
      dismiss();
    }

    if (!context.mounted || !sessionActive()) return;
    if (permissionDenied) {
      showAppToast(context, strings.mediaPhotoPermission,
          tone: AppToastTone.error);
    } else if (failedImages.isEmpty && savedCount > 0) {
      unawaited(AppHaptics.medium(context));
      showAppToast(context, strings.mediaBatchSavedAll(savedCount),
          tone: AppToastTone.success);
    } else if (failedImages.isNotEmpty) {
      showAppToast(
          context,
          strings.mediaBatchSavedPartial(
              savedCount, queue.length, failedImages.length),
          tone: AppToastTone.error,
          actionLabel: strings.retry, onAction: () {
        if (!sessionActive()) return;
        unawaited(saveAllOriginalImages(context, failedImages,
            saverFactory: saverFactory,
            tracker: effectiveTracker,
            onProgressUpdate: onProgressUpdate));
      });
    }
  } finally {
    _batchSaveBusy = false;
  }
}
