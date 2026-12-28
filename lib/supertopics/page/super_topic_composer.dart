import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../detail/action_composer.dart';
import '../../detail/composer_preferences.dart';
import '../../detail/original_post_draft.dart';
import '../../feed/feed_data.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import '../supertopic_actions.dart';

import 'topic_shared.dart';

/// Opens the composer for a super topic and returns whether a post was sent.
///
/// Throws when the account/scope stops being current or the draft store
/// fails; the caller owns toasts and state restoration.
Future<bool> composeSuperTopicPost({
  required BuildContext context,
  required SuperTopicActionState state,
  required SuperTopicActionsApi actions,
  required OriginalPostDraftStore store,
  required bool Function() isCurrent,
}) async {
  final current = isCurrent;
  void requireCurrent() {
    if (!current()) {
      throw const FeedException(Copy.yourLoginHasChangedReopenTheComposer);
    }
  }

  var draft = await store.load();
  var recoveredMotionPhoto = false;
  requireCurrent();
  try {
    final recovered = await store.recoverPicker(ImagePicker());
    requireCurrent();
    final photos = [...draft.photos];
    var strippedMotion = false;
    for (final photo
        in recovered.take(OriginalPostDraft.maxPhotos - photos.length)) {
      photos.add(await store.savePhoto(photo,
          onMotionPhotoStripped: () => strippedMotion = true));
      requireCurrent();
    }
    if (photos.length != draft.photos.length) {
      draft = draft.copyWith(photos: photos);
      recoveredMotionPhoto = strippedMotion;
      await store.save(draft);
      requireCurrent();
    }
  } catch (_) {
    requireCurrent();
    // An unavailable picker attachment does not discard the existing draft.
  }

  if (!context.mounted) return false;

  Future<void> pendingSave = Future.value();
  var syncToProfile =
      state.canSyncToProfile && ComposerPreferences.superTopicSyncToProfile.value;
  Future<void> save(OriginalPostDraft value) {
    final write = pendingSave.then((_) async {
      requireCurrent();
      await store.save(value);
      requireCurrent();
      await store.prune(value);
    });
    pendingSave = write.catchError((Object _) {});
    return write;
  }

  final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => StatefulBuilder(
        builder: (context, setOptionsState) => ActionComposer(
              title: state.name,
              submitLabel: Copy.superTopicPublish,
              recoveredMotionPhoto: recoveredMotionPhoto,
              original: draft,
              store: store,
              showVisibility: false,
              hasUnsavedOptions: false,
              extraOptions: state.canSyncToProfile
                  ? AppSwitchRow(
                      title: ui(context, Copy.superTopicSyncToProfile),
                      value: syncToProfile,
                      onChanged: (value) {
                        setOptionsState(() => syncToProfile = value);
                        unawaited(
                            ComposerPreferences.setSuperTopicSyncToProfile(
                                    value)
                                .catchError((Object _) {}));
                      },
                    )
                  : null,
              onDraftChanged: save,
              onDiscardDraft: () => save(const OriginalPostDraft()),
              isCurrent: current,
              getEntitySuggestions: (uri) async {
                requireCurrent();
                final result = await actions.postActions.getJson(uri);
                requireCurrent();
                return result;
              },
              checkPhotoAccess: () async {
                requireCurrent();
                await actions.postActions
                    .checkPhotoAccess(expectedUid: state.ownerUid);
                requireCurrent();
              },
              sendOriginal: (value) async {
                requireCurrent();
                await pendingSave;
                requireCurrent();
                try {
                  await actions.publish(state, value.text,
                      photos: value.photos,
                      syncToProfile: syncToProfile,
                      originalPhotos: value.originalPhotos);
                } catch (error) {
                  throw FeedException(actionMessage(error));
                }
                await store.save(const OriginalPostDraft());
                await store.prune(const OriginalPostDraft());
              },
            )),
  ));
  requireCurrent();
  return sent == true;
}
