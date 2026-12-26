import 'dart:io';

import 'package:flutter/services.dart';

/// OS document pick/save dialogs; file contents stay in private app storage
/// until the user chooses an export destination.
abstract final class ChatFiles {
  static const _channel = MethodChannel('weibo/chat_files');
  static const _maximumBytes = 100 * 1024 * 1024;
  static final _controlChars = RegExp(r'[\x00-\x1f]');
  static final _nameControlChars = RegExp(r'[\x00-\x1f\x7f]');

  static Future<({File file, String name})?> pick(
      {bool jsonOnly = false}) async {
    final response = await _invoke('pick', jsonOnly ? {'type': 'json'} : null);
    if (response == null) return null;
    if (response is! Map ||
        response['path'] is! String ||
        response['name'] is! String) {
      throw PlatformException(code: 'invalid_document');
    }
    final path = response['path'] as String;
    if (!path.startsWith('/') || path.contains(_controlChars)) {
      throw PlatformException(code: 'invalid_document');
    }
    final file = File(path);
    await _validate(file);
    return (file: file, name: _name(response['name'] as String));
  }

  static Future<bool> export(File file, String name) async {
    await _validate(file);
    final response = await _invoke('export', {
      'path': file.absolute.path,
      'name': _name(name),
    });
    if (response is! bool) {
      throw PlatformException(code: 'invalid_document_result');
    }
    return response;
  }

  static Future<Object?> _invoke(String method,
      [Map<String, String>? arguments]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, arguments);
    } on MissingPluginException {
      throw PlatformException(code: 'document_unavailable');
    }
  }

  static Future<void> _validate(File file) async {
    try {
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file || stat.size == 0) {
        throw PlatformException(code: 'invalid_document');
      }
      if (stat.size > _maximumBytes) {
        throw PlatformException(code: 'document_too_large');
      }
    } on FileSystemException {
      throw PlatformException(code: 'invalid_document');
    }
  }

  static String _name(String name) {
    final clean = name
        .replaceAll('\\', '/')
        .split('/')
        .last
        .replaceAll(_nameControlChars, '')
        .trim();
    return clean.isEmpty || clean == '.' || clean == '..'
        ? 'attachment'
        : clean;
  }
}
