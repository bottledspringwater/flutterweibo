import 'dart:io';
import 'dart:typed_data';

/// Network callbacks shared by all actions for a single account.
class ActionTransport {
  ActionTransport(
      {required this.getJson,
      required this.postForm,
      this.generation,
      this.desktopGetJson,
      this.desktopPostForm,
      this.desktopPostJson,
      this.guardedDesktopPost,
      this.desktopGeneration,
      this.uploadPostPhoto,
      this.uploadPreparedPostPhoto,
      this.uploadDesktopPhoto,
      this.uploadChatPhoto});
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final Future<Map<String, dynamic>> Function(Uri, Map<String, String>)
      postForm;
  final int Function()? generation;
  final Future<Map<String, dynamic>> Function(File, String)? uploadPostPhoto;
  final Future<Map<String, dynamic>> Function(File, String,
      {Uint8List? preparedBytes,
      String? preparedFormat})? uploadPreparedPostPhoto;
  final Future<Map<String, dynamic>> Function(File,
      {required String uid,
      bool original,
      Uint8List? preparedBytes,
      String? preparedFormat,
      int maxBytes})? uploadDesktopPhoto;
  final Future<Map<String, dynamic>> Function(Uri)? desktopGetJson;
  final Future<Map<String, dynamic>> Function(Uri, Map<String, String>)?
      desktopPostForm;
  final Future<Map<String, dynamic>> Function(Uri, Map<String, dynamic>)?
      desktopPostJson;
  final Future<Map<String, dynamic>> Function(
      Uri, Map<String, String>, void Function())? guardedDesktopPost;
  final int Function()? desktopGeneration;
  final Future<Map<String, dynamic>> Function(File, String, String,
      {required bool group})? uploadChatPhoto;
  bool get canBlock => desktopGetJson != null && desktopPostForm != null;
  bool get canSubmitNegativeFeedback => desktopPostJson != null;
}
