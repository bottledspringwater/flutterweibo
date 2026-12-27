import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Serialize the entire read-modify-rename cycle, including media cleanup.
class ChatOutboxDisk {
  ChatOutboxDisk(String base)
      : index = File('$base.json'),
        media = Directory('${base}_media'),
        _sent = Directory('${base}_sent');

  final File index;
  final Directory media;
  final Directory _sent;
  static final _tails = <String, Future<void>>{};

  Future<T> locked<T>(Future<T> Function() operation) async {
    final key = index.absolute.path;
    final previous = _tails[key];
    final done = Completer<void>();
    _tails[key] = done.future;
    try {
      if (previous != null) await previous;
      return await operation();
    } finally {
      done.complete();
      if (identical(_tails[key], done.future)) _tails.remove(key);
    }
  }

  Future<List> read() async {
    try {
      return jsonDecode(await index.readAsString()) as List;
    } on PathNotFoundException {
      return const [];
    }
  }

  Future<void> write(List<Object> rows) async {
    await index.parent.create(recursive: true);
    final temp = File('${index.path}.tmp');
    await temp.writeAsString(jsonEncode(rows), flush: true);
    await temp.rename(index.path);
  }

  File marker(String id) => File('${_sent.path}/$id');

  Future<void> markDelivered(String id) async {
    await _sent.create(recursive: true);
    await marker(id).create();
  }
}
