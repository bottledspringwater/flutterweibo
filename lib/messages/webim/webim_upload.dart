import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../settings/photo_exif_settings.dart';
import 'webim_transport.dart';

const webImImageExtensions = {
  'jpg',
  'jpeg',
  'jpe',
  'jfif',
  'png',
  'webp',
  'gif',
  'heic',
  'heif',
  'hif',
  'tif',
  'tiff',
  'bmp',
  'dib',
  'avif',
  'dng',
  'cr2',
  'nef',
  'arw',
  'orf',
  'rw2',
  'ico',
};
const _heifBrands = {
  'heic',
  'heix',
  'hevc',
  'hevx',
  'heif',
  'mif1',
  'msf1',
  'avif',
  'avis',
};

final _unsafeNameChars = RegExp(r'[\x00-\x1f\x7f"\\]');
final _lineBreak = RegExp(r'[\r\n]');
final _fidForbidden = RegExp(r'[\s\x00-\x1f\x7f]');

const _gif87aMagic = [0x47, 0x49, 0x46, 0x38, 0x37, 0x61];
const _gif89aMagic = [0x47, 0x49, 0x46, 0x38, 0x39, 0x61];
const _riffMagic = [0x52, 0x49, 0x46, 0x46];
const _webpMagic = [0x57, 0x45, 0x42, 0x50];
const _ftypMagic = [0x66, 0x74, 0x79, 0x70];

String _basename(String pathOrName) {
  final slash = pathOrName.lastIndexOf('/');
  final backslash = pathOrName.lastIndexOf('\\');
  final sep = slash > backslash ? slash : backslash;
  return sep < 0 ? pathOrName : pathOrName.substring(sep + 1);
}

String? _fileExtension(String pathOrName) {
  final base = _basename(pathOrName);
  final dot = base.lastIndexOf('.');
  if (dot < 0 || dot == base.length - 1) return null;
  return base.substring(dot + 1).toLowerCase();
}

Future<bool> _isImageUpload(
    File file, int fileSize, String? displayName) async {
  final nameExt = displayName == null ? null : _fileExtension(displayName);
  final pathExt = _fileExtension(file.path);
  if ((nameExt != null && webImImageExtensions.contains(nameExt)) ||
      (pathExt != null && webImImageExtensions.contains(pathExt))) {
    return true;
  }
  final handle = await file.open();
  final List<int> header;
  try {
    header = await handle.read(min(128, fileSize));
  } finally {
    await handle.close();
  }
  return _hasImageMagicBytes(header);
}

bool _hasImageMagicBytes(List<int> header) {
  bool starts(List<int> prefix, [int offset = 0]) {
    if (header.length < offset + prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (header[offset + i] != prefix[i]) return false;
    }
    return true;
  }

  if (starts(const [0xFF, 0xD8, 0xFF])) return true;
  if (starts(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
    return true;
  }
  if (starts(_gif87aMagic) || starts(_gif89aMagic)) return true;
  if (starts(_riffMagic) && starts(_webpMagic, 8)) return true;
  if (starts(const [0x49, 0x49, 0x2A, 0x00]) ||
      starts(const [0x4D, 0x4D, 0x00, 0x2A]) ||
      starts(const [0x49, 0x49, 0x2B, 0x00]) ||
      starts(const [0x4D, 0x4D, 0x00, 0x2B])) {
    return true;
  }
  if (header.length >= 10 &&
      header[0] == 0x42 &&
      header[1] == 0x4D &&
      header[6] == 0 &&
      header[7] == 0 &&
      header[8] == 0 &&
      header[9] == 0) {
    return true;
  }
  if (header.length >= 12 && starts(_ftypMagic, 4)) {
    final boxSize =
        (header[0] << 24) | (header[1] << 16) | (header[2] << 8) | header[3];
    if (boxSize >= 12) {
      final major = String.fromCharCodes(header, 8, 12);
      if (_heifBrands.contains(major)) return true;
      final limit = min(boxSize, header.length);
      for (var offset = 16; offset + 4 <= limit; offset += 4) {
        final compat = String.fromCharCodes(header, offset, offset + 4);
        if (_heifBrands.contains(compat)) return true;
      }
    }
  }
  return false;
}

/// A validated upload: its size, sanitized name and optionally EXIF-stripped
/// in-memory bytes (null means the file is streamed from disk).
class WebImUploadPlan {
  const WebImUploadPlan(this.stat, this.name, this.strippedBytes);
  final FileStat stat;
  final String name;
  final Uint8List? strippedBytes;
  int get length => strippedBytes?.length ?? stat.size;
}

/// Validates [file] and prepares its upload name and (EXIF-free) bytes.
Future<WebImUploadPlan> prepareWebImUpload(
  File file, {
  required bool asImage,
  String? displayName,
}) async {
  final maxBytes = asImage ? 25 * 1024 * 1024 : webImMaxFileBytes;
  final stat = await file.stat();
  if (stat.type != FileSystemEntityType.file || stat.size <= 0) {
    throw const FeedException(Copy.thisMessageTypeIsNotSupportedYet);
  }
  if (stat.size > maxBytes) {
    throw FeedException(asImage
        ? Copy.chatPhotoTooLarge
        : Copy.thisMessageTypeIsNotSupportedYet);
  }
  Uint8List? strippedBytes;
  if (PhotoExifSettings.enabled.value &&
      (asImage || await _isImageUpload(file, stat.size, displayName))) {
    final rawBytes = await file.readAsBytes();
    try {
      strippedBytes = stripImageExifStrict(rawBytes);
    } on FormatException {
      throw const FeedException(Copy.chatPhotoUnsupported);
    }
    if (strippedBytes.isEmpty || strippedBytes.length > maxBytes) {
      throw const FeedException(Copy.chatPhotoUnsupported);
    }
  }
  var name = _basename(displayName ?? file.path).replaceAll(_unsafeNameChars, '_');
  if (name.isEmpty || name == '.' || name == '..') name = 'attachment';
  return WebImUploadPlan(stat, name, strippedBytes);
}

/// True when the server-issued file token / chunk length cannot be trusted.
bool webImUploadInitInvalid(Object? token, int? length) =>
    token is! String ||
    token.isEmpty ||
    token.length > 4096 ||
    _lineBreak.hasMatch(token) ||
    length == null ||
    length <= 0 ||
    length > webImMaxFileBytes ~/ 1024;

/// Builds one multipart chunk body; returns the boundary and bytes.
({String boundary, List<int> body}) buildWebImChunk({
  required String name,
  required int index,
  required int chunks,
  required Object token,
  required int offset,
  required String target,
  required List<int> data,
}) {
  final boundary = '----WebIm${Random.secure().nextInt(1 << 32)}';
  final header = StringBuffer();
  void addField(String key, Object value) {
    header
      ..write('--')
      ..write(boundary)
      ..write('\r\nContent-Disposition: form-data; name="')
      ..write(key)
      ..write('"\r\n\r\n')
      ..write(value)
      ..write('\r\n');
  }

  addField('name', name);
  addField('chunk', index);
  addField('chunks', chunks);
  addField('source', webImSource);
  addField('filelength', '');
  addField('filecheck', '');
  addField('filetoken', token);
  addField('startloc', offset);
  addField('selectId', target);
  addField('percent', '');
  header
    ..write('--')
    ..write(boundary)
    ..write('\r\nContent-Disposition: form-data; name="file"; filename="')
    ..write(name)
    ..write('"\r\nContent-Type: application/octet-stream\r\n\r\n');

  final headerBytes = utf8.encode(header.toString());
  final trailerBytes = utf8.encode('\r\n--$boundary--\r\n');
  final body = Uint8List(headerBytes.length + data.length + trailerBytes.length)
    ..setAll(0, headerBytes)
    ..setAll(headerBytes.length, data)
    ..setAll(headerBytes.length + data.length, trailerBytes);
  return (boundary: boundary, body: body);
}

/// The final chunk's `fid`, or null when it is missing or malformed.
String? webImUploadedFid(Map<String, dynamic> result) {
  final fid = result['fid'];
  if (fid != null &&
      (fid is String || fid is int) &&
      '$fid'.isNotEmpty &&
      '$fid' != '0' &&
      !_fidForbidden.hasMatch('$fid')) {
    return '$fid';
  }
  return null;
}
