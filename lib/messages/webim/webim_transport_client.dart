import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data' show Uint8List;

import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;

import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../performance/fast_patterns.dart';
import '../../session/native_http_client.dart';
import '../../session/request_scheduler.dart';
import '../../session/web_session.dart';
import '../../session/weibo_site.dart';
import 'webim_ack.dart';
import 'webim_authority.dart';
import 'webim_transport.dart';
import 'webim_cookies.dart' as cookies;
import 'webim_models.dart';
import 'webim_request.dart';
import 'webim_upload.dart';

/// Structural deep copy of decoded JSON, typed like `jsonDecode` output.
dynamic _deepCloneJsonValue(dynamic value) {
  if (value is Map) {
    if (value.isEmpty) return <String, dynamic>{};
    final copy = <String, dynamic>{};
    value.forEach((key, v) {
      copy[key is String ? key : '$key'] = _deepCloneJsonValue(v);
    });
    return copy;
  }
  if (value is List) {
    final length = value.length;
    if (length == 0) return <dynamic>[];
    final copy = List<dynamic>.filled(length, null, growable: true);
    for (var i = 0; i < length; i++) {
      copy[i] = _deepCloneJsonValue(value[i]);
    }
    return copy;
  }
  return value;
}

const _sharedSourceOnly = {'source': webImSource};
final _sharedIdentityUri =
    Uri.https('api.weibo.com', WebImPaths.identityPath, _sharedSourceOnly);

/// The WebIM API has its own cookie scope and identity. Desktop login alone
/// does not authorize it. No credential, URL, body, or local path is logged.
class WebImTransport {
  WebImTransport({
    required this.session,
    required String? Function() owner,
    Future<List<web.Cookie>> Function(Uri)? cookiesFor,
    HttpClient Function()? client,
    DiagnosticLog? diagnostics,
  })  : _usesNativeCookies = cookiesFor == null,
        _client = (client ?? NativeWeiboHttpClient.createDefault)(),
        _diagnostics = diagnostics ?? DiagnosticLog.app {
    _authority = WebImAuthority(
        session: session,
        owner: owner,
        cookiesFor: cookiesFor ?? cookies.nativeWebImCookies);
    _executor = WebImRequestExecutor(
        authority: _authority, client: _client, diagnostics: _diagnostics);
    _client.connectionTimeout = webImTimeout;
    if (_usesNativeCookies) cookies.registerNativeWebImTransport();
  }

  final bool _usesNativeCookies;
  final WebSession session;
  final HttpClient _client;
  final DiagnosticLog _diagnostics;
  late final WebImAuthority _authority;
  late final WebImRequestExecutor _executor;
  final _reads = <(String, int, String, Uri), Future<Map<String, dynamic>>>{};

  static Future<List<web.Cookie>> readCookiesWithRetry(
    Future<List<web.Cookie>> Function() read, {
    Duration attemptTimeout = cookies.webImCookieAttemptTimeout,
    int maxAttempts = cookies.webImCookieMaxAttempts,
    Duration? totalBudget,
    Future<void> Function()? beforeAttempt,
    Future<void> Function()? onTimeout,
  }) =>
      cookies.readCookiesWithRetry(read,
          attemptTimeout: attemptTimeout,
          maxAttempts: maxAttempts,
          totalBudget: totalBudget,
          beforeAttempt: beforeAttempt,
          onTimeout: onTimeout);

  Future<Map<String, dynamic>> _request(
    WebImContext context,
    Uri uri, {
    Map<String, String>? fields,
    List<int>? multipart,
    String? boundary,
    bool intermediate = false,
  }) =>
      _executor.request(context, uri,
          fields: fields,
          multipart: multipart,
          boundary: boundary,
          intermediate: intermediate);

  /// Revalidates the WebIM identity before a separately guarded private read.
  Future<void> verifyAccount(String uid) async {
    await _identify(uid);
  }

  Future<Map<String, dynamic>> get(
    String path,
    Map<String, String> params,
    String uid,
  ) =>
      webImOperation(_diagnostics, DiagnosticEvent.chatDirectory, () async {
        _allow(path, WebImPaths.readPaths);
        final uri = _getUri(path, params);
        final sharedUri = _sharedGetUri(path, params);
        final context = await _identify(uid, allowCache: true);
        return _sharedRead(context, uri, sharedUri);
      });

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, String> fields,
    String uid, {
    bool allowCachedIdentity = false,
  }) =>
      webImOperation(
          _diagnostics,
          path.startsWith('/webim/groupchat/')
              ? DiagnosticEvent.chatGroupWrite
              : DiagnosticEvent.chatFileSend, () async {
        _allow(path, WebImPaths.writePaths);
        final useCache =
            allowCachedIdentity && WebImPaths.unreadWritePaths.contains(path);
        final context = await _identify(uid, allowCache: useCache);
        final json = await _request(context, Uri.https('api.weibo.com', path),
            fields: {...fields, 'source': webImSource});
        if (!webImAcknowledged(path, json) &&
            !(WebImPaths.messageActionPaths.contains(path) &&
                webImMessageActionRejected(json))) {
          webImUnconfirmed();
        }
        return json;
      });

  void _allow(String path, Set<String> paths) {
    // Accept a literal source-confirmed path, never a caller-controlled URL,
    // query, escaped separator, fragment, or path-normalization alias.
    if (!paths.contains(path)) {
      throw const FeedException(Copy.actionsCannotBeSubmittedToThisAddress);
    }
  }

  Uri _getUri(String path, Map<String, String> params) =>
      Uri.https('api.weibo.com', path, {
        ...params,
        'source': webImSource,
        't': DateTime.now().millisecondsSinceEpoch.toString(),
      });

  Uri _sharedGetUri(String path, Map<String, String> params) {
    if (params.isEmpty) {
      return Uri.https('api.weibo.com', path, _sharedSourceOnly);
    }
    final query = <String, String>{...params, 'source': webImSource}
      ..remove('t');
    return Uri.https('api.weibo.com', path, query);
  }

  Future<WebImContext> _identify(String uid, {bool allowCache = false}) async {
    if (!isPositiveNumericId(uid) ||
        _authority.owner != uid ||
        _authority.disposed ||
        session.site != WeiboSite.desktop) {
      throw const FeedException(Copy.yourLoginHasChangedTryAgain2);
    }
    final generation = session.generation;
    if (!session.isReadyForRequests) {
      await session.restore();
    }
    _authority.current(uid, generation);
    if (session.restoreFailed) {
      throw const FeedException(Copy.unableToReadYourSavedLoginTry);
    }
    final snapshot = session.snapshot;
    final identityUri = _getUri(WebImPaths.identityPath, const {});
    final jar = await _authority.jar(identityUri, uid, generation);
    _authority.current(uid, generation);
    final cached = allowCache ? _authority.cachedIdentity : null;
    if (cached != null &&
        DateTime.now().isBefore(cached.expiresAt) &&
        cached.context.uid == uid &&
        cached.context.generation == generation &&
        cached.context.jar.fingerprint == jar.fingerprint) {
      RequestStats.app.hits++;
      return cached.context;
    }
    final context = WebImContext(uid, generation, jar, snapshot.userAgent);
    final result = allowCache
        ? await _sharedRead(context, identityUri, _sharedIdentityUri)
        : await _request(context, identityUri);
    final profile = result['profile'];
    if (profile is! Map) {
      _authority.cachedIdentity = null;
      session.reportAuthenticationRejection(generation);
      throw const FeedException(Copy.logInToContinue, needsSession: true);
    }
    if ('${profile['id']}' != uid) {
      _authority.cachedIdentity = null;
      session.reportAuthenticationRejection(generation);
      throw const FeedException(Copy.yourDesktopLoginBelongsToADifferent,
          needsSession: true);
    }
    await _authority.guard(context, identityUri);
    _authority.cachedIdentity = (
      context: context,
      expiresAt: DateTime.now().add(webImIdentityCacheTtl),
    );
    return context;
  }

  Future<Map<String, dynamic>> _sharedRead(
      WebImContext context, Uri uri, Uri sharedUri) async {
    final key =
        (context.uid, context.generation, context.jar.fingerprint, sharedUri);
    final existing = _reads[key];
    if (existing != null) {
      RequestStats.app.merged++;
      final data = await existing;
      await _authority.guard(context, uri);
      return _deepCloneJsonValue(data) as Map<String, dynamic>;
    }
    final operation = _request(context, uri);
    _reads[key] = operation;
    try {
      return await operation;
    } finally {
      _reads.remove(key);
    }
  }

  /// Source: official app.15b59f04.js initfile/BeforeUpload/ChunkUploaded,
  /// plus the official page's embedded plupload defaults (file/name/chunk).
  /// This uploads a private generic file; sending its fid is a separate write.
  Future<String> uploadFile(
    File file,
    String uid, {
    required String target,
    required bool group,
    bool request = false,
    bool asImage = false,
    String? displayName,
  }) =>
      webImOperation(
          _diagnostics,
          DiagnosticEvent.chatFileUpload,
          () => _uploadFile(file, uid,
              target: target,
              group: group,
              request: request,
              asImage: asImage,
              displayName: displayName));

  Future<String> _uploadFile(File file, String uid,
      {required String target,
      required bool group,
      bool request = false,
      bool asImage = false,
      String? displayName}) async {
    if (!isPositiveNumericId(target)) {
      throw const FeedException(Copy.thisMessageTypeIsNotSupportedYet);
    }
    final plan = await prepareWebImUpload(file,
        asImage: asImage, displayName: displayName);
    final stat = plan.stat;
    final name = plan.name;
    final strippedBytes = plan.strippedBytes;
    final uploadLength = plan.length;
    final context = await _identify(uid);
    final init = await _request(
        context, Uri.https('api.weibo.com', '/webim/fileplatform/init.json'),
        fields: {
          'extprops': jsonEncode({
            'uploadType': group ? 3 : (request ? 2 : 1),
            'recipientId': target
          }),
          'length': '$uploadLength',
          'name': name,
          'type': asImage ? 'dm_attachment_pic' : 'dm_attachment_default',
          'source': webImSource,
        });
    final token = init['fileToken'];
    final length = int.tryParse('${init['length']}');
    if (webImUploadInitInvalid(token, length)) webImUnconfirmed();
    final chunkSize = length! * 1024;
    final chunks = (uploadLength / chunkSize).ceil();
    final uploadUri = Uri.https('api.weibo.com', '/webim/uploadx.json',
        {'source': webImSource, 'is_chunk': '1'});
    final handle = strippedBytes == null ? await file.open() : null;
    try {
      for (var index = 0, offset = 0; offset < uploadLength; index++) {
        await _authority.guard(context, uploadUri);
        if (handle != null) {
          final latest = await file.stat();
          if (latest.size != stat.size || latest.modified != stat.modified) {
            throw const FeedException(Copy.thisMessageTypeIsNotSupportedYet);
          }
        }
        final count = min(chunkSize, uploadLength - offset);
        final data = strippedBytes != null
            ? Uint8List.sublistView(strippedBytes, offset, offset + count)
            : await handle!.read(count);
        if (data.length != count) webImUnconfirmed();
        await _authority.guard(context, uploadUri);
        final chunk = buildWebImChunk(
            name: name,
            index: index,
            chunks: chunks,
            token: token as String,
            offset: offset,
            target: target,
            data: data);
        final result = await _request(context, uploadUri,
            multipart: chunk.body,
            boundary: chunk.boundary,
            intermediate: true);
        offset += count;
        if (offset == uploadLength) {
          final fid = webImUploadedFid(result);
          if (fid != null) return fid;
          webImUnconfirmed();
        }
      }
      webImUnconfirmed();
    } finally {
      await handle?.close();
    }
  }

  void dispose() {
    if (_authority.disposed) return;
    _authority.disposed = true;
    _authority.cachedIdentity = null;
    _reads.clear();
    _client.close(force: true);
    if (_usesNativeCookies) cookies.releaseNativeWebImTransport();
  }
}
