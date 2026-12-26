import 'dart:io';

import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../performance/fast_patterns.dart';
import '../../settings/photo_exif_settings.dart';
import '../original_post_draft.dart';
import '../photo_upload_processor.dart';
import 'action_session.dart';

final photoIdPattern = RegExp(r'^[A-Za-z0-9_-]+$');

extension PhotoActions on ActionSession {
  Future<void> checkPhotoAccess(
      {String? expectedUid, bool commentAttachment = false}) {
    final desktopBefore = transport.desktopGeneration?.call();
    return runPostingSession((_, uid, ensureCurrent) async {
      if (!commentAttachment) {
        if (transport.uploadDesktopPhoto == null &&
            transport.uploadPreparedPostPhoto == null &&
            transport.uploadPostPhoto == null) {
          throw const FeedException(Copy.composerPhotoAccessUnknown);
        }
        return;
      }
      final failure = await _checkMobilePhotoMembership(uid);
      ensureCurrent();
      if (failure == null) return;

      final readDesktop = transport.desktopGetJson;
      if (transport.uploadDesktopPhoto != null &&
          readDesktop != null &&
          isPositiveNumericId(uid)) {
        final Map<String, dynamic> config;
        try {
          config = await readDesktop(
              Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
        } on FeedException {
          ensureCurrent();
          throw failure;
        }
        ensureCurrent();
        if (transport.desktopGeneration?.call() != desktopBefore) {
          throw const FeedException(Copy.yourLoginHasChangedTryAgain);
        }
        if ('${config['data']}' == uid) return;
      }
      throw failure;
    }, expectedUid: expectedUid);
  }

  Future<FeedException?> _checkMobilePhotoMembership(String uid) async {
    const unknown = FeedException(Copy.composerPhotoAccessUnknown);
    if ((transport.uploadPostPhoto == null &&
            transport.uploadPreparedPostPhoto == null) ||
        !isPositiveNumericId(uid)) {
      return unknown;
    }
    final Map<String, dynamic> response;
    try {
      response =
          await transport.getJson(Uri.https('m.weibo.cn', '/api/users/show'));
      requireSuccess(response);
    } on FeedException catch (error) {
      if (transport.uploadDesktopPhoto == null) rethrow;
      return error;
    }
    final profile = asMap(response['data']);
    final rank = int.tryParse('${profile['mbrank']}');
    final type = int.tryParse('${profile['mbtype']}');
    if ('${profile['idstr'] ?? profile['id']}' != uid) return unknown;
    if (rank == 0 || type == 0) {
      return const FeedException(Copy.composerPhotoMembersOnly);
    }
    if (rank == null || type == null || rank < 0 || type < 0) return unknown;
    return null;
  }

  static String _uploadedPhotoId(Map<String, dynamic> response) {
    if (response['ok'] == -100 || response['ok'] == '-100') {
      throw const FeedException(Copy.logInToContinue, needsSession: true);
    }
    final id = response['pic_id'] ?? response['pid'];
    if ((response['ok'] == 0 ||
            response['ok'] == '0' ||
            response['ok'] == false) ||
        id is! String ||
        !photoIdPattern.hasMatch(id)) {
      final message =
          plainText('${response['msg'] ?? response['message'] ?? ''}');
      throw FeedException(
          message.isEmpty ? Copy.composerPhotoUploadFailed : message);
    }
    return id;
  }

  Future<String> _uploadPhoto(
    File photo,
    String token,
    String uid, {
    required bool originalPhotos,
    bool commentAttachment = false,
    required void Function({bool submitted}) ensureCurrent,
    required Future<bool> Function() checkDesktopOwnership,
    required Future<FeedException?> Function() checkMobileMembership,
  }) async {
    final uploadMobile = transport.uploadPostPhoto;
    final uploadPrepared = transport.uploadPreparedPostPhoto;
    final uploadDesktop = transport.uploadDesktopPhoto;
    Future<void> checkMobileAccess() async {
      final failure = await checkMobileMembership();
      ensureCurrent();
      if (failure != null) throw failure;
    }

    try {
      if (uploadPrepared == null && uploadDesktop == null) {
        if (uploadMobile == null)
          throw const FeedException(Copy.composerPhotoAccessUnknown);
        if (commentAttachment) await checkMobileAccess();
        ensureCurrent();
        return _uploadedPhotoId(await uploadMobile(photo, token));
      }
      final stripExif = PhotoExifSettings.enabled.value;
      final prepared = await PhotoUploadProcessor.prepareForUpload(photo,
          original: originalPhotos, stripExif: stripExif);
      ensureCurrent();
      FeedException? desktopError;
      if (uploadDesktop != null && await checkDesktopOwnership()) {
        ensureCurrent();
        try {
          return _uploadedPhotoId(await uploadDesktop(photo,
              uid: uid,
              original: originalPhotos,
              preparedBytes: prepared.bytes,
              preparedFormat: prepared.format,
              maxBytes: OriginalPostDraft.maxOriginalPhotoBytes));
        } on FeedException catch (error) {
          ensureCurrent();
          if (error.rateLimited ||
              (uploadPrepared == null && uploadMobile == null) ||
              (originalPhotos && prepared.requiresDesktopChannel)) {
            rethrow;
          }
          desktopError = error;
        }
      } else {
        ensureCurrent();
        if (uploadPrepared == null && uploadMobile == null) {
          throw const FeedException(Copy.composerPhotoAccessUnknown);
        }
      }

      if (commentAttachment) await checkMobileAccess();
      ensureCurrent();
      var mobilePrepared = prepared;
      if (prepared.requiresDesktopChannel) {
        final compressed = originalPhotos
            ? null
            : await PhotoUploadProcessor.compressForMobileFallback(
                photo, prepared,
                stripExif: stripExif);
        ensureCurrent();
        if (compressed == null ||
            compressed.size >= PhotoUploadProcessor.defaultMobileLimitBytes) {
          throw desktopError ?? const FeedException(Copy.composerPhotoTooLarge);
        }
        mobilePrepared = compressed;
      }
      return _uploadedPhotoId(await (uploadPrepared != null
          ? uploadPrepared(photo, token,
              preparedBytes: mobilePrepared.bytes,
              preparedFormat: mobilePrepared.format)
          : uploadMobile!(photo, token)));
    } on FeedException {
      rethrow;
    } catch (_) {
      throw const FeedException(Copy.composerPhotoUploadFailed);
    }
  }

  Future<List<String>> uploadPhotosForSession(List<File> photos, String token,
      String uid, void Function({bool submitted}) ensureCurrent,
      {bool originalPhotos = false, bool commentAttachment = false}) async {
    if (photos.length > OriginalPostDraft.maxPhotos) {
      throw const FeedException(Copy.composerPhotoUploadFailed);
    }
    if (photos.isEmpty) return const [];
    final attachments = List<File>.of(photos);
    final desktopBefore = transport.desktopGeneration?.call();
    void check({bool submitted = false}) {
      ensureCurrent(submitted: submitted);
      if (transport.uploadDesktopPhoto != null &&
          transport.desktopGeneration?.call() != desktopBefore) {
        throw const FeedException(Copy.yourLoginHasChangedTryAgain);
      }
    }

    Future<bool>? desktopOwnership;
    Future<bool> checkDesktopOwnership() {
      if (transport.desktopGetJson == null) return Future<bool>.value(true);
      return desktopOwnership ??= () async {
        try {
          final desktopConfig = await transport.desktopGetJson!(
              Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
          check();
          return weiboFlag(desktopConfig['ok']) == true &&
              '${desktopConfig['data']}' == uid;
        } on FeedException catch (error) {
          check();
          if (error.rateLimited) rethrow;
          return false;
        } catch (_) {
          check();
          return false;
        }
      }();
    }

    Future<FeedException?>? membership;
    Future<FeedException?> checkMobileMembership() =>
        membership ??= _checkMobilePhotoMembership(uid);

    check();
    final ids = <String>[];
    for (final photo in attachments) {
      ids.add(await _uploadPhoto(photo, token, uid,
          originalPhotos: originalPhotos,
          commentAttachment: commentAttachment,
          ensureCurrent: check,
          checkDesktopOwnership: checkDesktopOwnership,
          checkMobileMembership: checkMobileMembership));
      check();
    }
    return ids;
  }
}
