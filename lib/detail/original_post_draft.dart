import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ChangeNotifier, Listenable;
import 'package:flutter/widgets.dart' show BuildContext, InheritedWidget;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import 'jpeg_motion_photo.dart';
import 'page/numeric_id.dart';
import 'post_detail_api.dart' show DetailEntry;

enum PostVisibility {
  everyone(0),
  followers(10),
  friends(6),
  onlyMe(1);

  const PostVisibility(this.code);
  final int code;
}

class OriginalPostDraft {
  const OriginalPostDraft({
    this.text = '',
    this.visibility = PostVisibility.everyone,
    this.photos = const [],
    this.originalPhotos = false,
  });

  static const maxPhotos = 9;
  static const maxPhotoBytes = 5 * 1024 * 1024;
  static const maxOriginalPhotoBytes = 25 * 1024 * 1024;
  final String text;
  final PostVisibility visibility;
  final List<File> photos;
  final bool originalPhotos;

  bool get hasContent => text.trim().isNotEmpty || photos.isNotEmpty;

  OriginalPostDraft copyWith({
    String? text,
    PostVisibility? visibility,
    List<File>? photos,
    bool? originalPhotos,
  }) =>
      OriginalPostDraft(
        text: text ?? this.text,
        visibility: visibility ?? this.visibility,
        photos: photos ?? this.photos,
        originalPhotos: originalPhotos ?? this.originalPhotos,
      );
}

final _scopePattern = RegExp(r'^[A-Za-z0-9_-]{1,120}$');

class OriginalPostDraftStore {
  OriginalPostDraftStore(this.storage, this.uid, {this.scope = 'original'})
      : assert(uid == 'guest' || isPositiveDecimalId(uid)) {
    if (!_scopePattern.hasMatch(scope)) {
      throw ArgumentError.value(scope, 'scope');
    }
  }

  final FlutterSecureStorage storage;
  final String uid;
  final String scope;
  static final _random = Random.secure();
  String get _legacyKey => 'weibo.drafts.$scope.$uid';
  String get _key => '$_legacyKey.v2';
  String get _pickerOwnerKey => 'weibo.drafts.$scope.picker_owner';
  static final _fileName = RegExp(r'^photo-[0-9a-f]{24}\.[a-z]+$');

  Future<Directory> _directory() async {
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}/$scope-post-drafts/$uid');
  }

  Future<OriginalPostDraft> load() async {
    final value = await storage.read(key: _key);
    if (value == null) {
      return OriginalPostDraft(text: await storage.read(key: _legacyKey) ?? '');
    }
    final saved = asMap(jsonDecode(value));
    final directory = await _directory();
    final names = saved['photos'];
    final photos = <File>[];
    if (names is List) {
      for (final name
          in names.whereType<String>().take(OriginalPostDraft.maxPhotos)) {
        if (!_fileName.hasMatch(name)) continue;
        // Keep missing paths visible so the user can remove or replace them.
        photos.add(File('${directory.path}/$name'));
      }
    }
    final visibility = saved['visibility'];
    return OriginalPostDraft(
      text: saved['text'] is String ? saved['text'] as String : '',
      visibility: PostVisibility.values.firstWhere(
        (option) => option.name == visibility,
        orElse: () => visibility == null
            ? PostVisibility.everyone
            : PostVisibility.onlyMe,
      ),
      photos: photos,
      originalPhotos: saved['originalPhotos'] == true,
    );
  }

  Future<void> preparePicker() =>
      storage.write(key: _pickerOwnerKey, value: uid);

  Future<void> finishPicker() => storage.delete(key: _pickerOwnerKey);

  Future<List<XFile>> recoverPicker(ImagePicker picker) async {
    if (!Platform.isAndroid) return const [];
    final owner = await storage.read(key: _pickerOwnerKey);
    if (owner != uid) return const [];
    try {
      return (await picker.retrieveLostData()).files ?? const [];
    } finally {
      await finishPicker();
    }
  }

  // Photo staging, metadata saves and pruning share one directory, so they run
  // strictly one at a time per scope/account to keep prune from deleting a
  // photo that was staged but not yet recorded by a save.
  static final _queues = <String, Future<void>>{};

  Future<T> _serialized<T>(Future<T> Function() action) {
    final key = '$scope/$uid';
    final previous = _queues[key] ?? Future<void>.value();
    final result = previous.then((_) => action());
    late final Future<void> tail;
    tail = result.then<void>((_) {}, onError: (_) {}).whenComplete(() {
      if (identical(_queues[key], tail)) _queues.remove(key);
    });
    _queues[key] = tail;
    return result;
  }

  Future<File> savePhoto(XFile picked,
          {bool preserveOriginal = false,
          int maxBytes = OriginalPostDraft.maxPhotoBytes,
          void Function()? onMotionPhotoStripped}) =>
      _serialized(() async => stagePhoto(picked, await _directory(),
          preserveOriginal: preserveOriginal,
          maxBytes: maxBytes,
          onMotionPhotoStripped: onMotionPhotoStripped));

  static Future<File> stagePhoto(XFile picked, Directory directory,
      {bool preserveOriginal = false,
      int maxBytes = OriginalPostDraft.maxPhotoBytes,
      void Function()? onMotionPhotoStripped}) async {
    final source = File(picked.path);
    final photo = await _inspectPhoto(source,
        preserveOriginal: preserveOriginal, maxBytes: maxBytes);
    await directory.create(recursive: true);
    final id = List.generate(
            12, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
    final path = '${directory.path}/photo-$id.${photo.format}';
    final still = photo.still;
    if (still == null) return source.copy(path);
    final result = await File(path).writeAsBytes(still);
    onMotionPhotoStripped?.call();
    return result;
  }

  // Also check files restored from drafts created before Motion Photo stripping.
  static Future<({String format, int size, Uint8List? still})>
      inspectUploadPhoto(File source,
              {int maxBytes = OriginalPostDraft.maxPhotoBytes}) =>
          _inspectPhoto(source, maxBytes: maxBytes);

  static Future<({String format, int size, Uint8List? still})> _inspectPhoto(
      File source,
      {bool preserveOriginal = false,
      int maxBytes = OriginalPostDraft.maxPhotoBytes}) async {
    final size = await source.length();
    if (size == 0 || (preserveOriginal && size >= maxBytes)) {
      throw const FeedException(Copy.composerPhotoTooLarge);
    }

    final file = await source.open();
    final List<int> header;
    try {
      header = await file.read(min(12, size));
    } finally {
      await file.close();
    }
    final format = _format(header);
    Uint8List? still;
    if (!preserveOriginal && format == 'jpg') {
      try {
        still = await readMotionPhotoStill(source.path, maxBytes);
      } on FormatException {
        throw const FeedException(Copy.composerUnsupportedPhoto);
      }
    }
    final uploadSize = still?.length ?? size;
    if (uploadSize >= maxBytes) {
      throw const FeedException(Copy.composerPhotoTooLarge);
    }
    if (format == null) {
      throw const FeedException(Copy.composerUnsupportedPhoto);
    }
    return (format: format, size: uploadSize, still: still);
  }

  static String? _format(List<int> header) {
    bool starts(List<int> prefix, [int offset = 0]) =>
        header.length >= offset + prefix.length &&
        List.generate(prefix.length, (i) => i)
            .every((i) => header[offset + i] == prefix[i]);
    if (starts([0xff, 0xd8, 0xff])) return 'jpg';
    if (starts([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) return 'png';
    if (starts('GIF8'.codeUnits)) return 'gif';
    if (starts('RIFF'.codeUnits) && starts('WEBP'.codeUnits, 8)) return 'webp';
    if (starts('BM'.codeUnits)) return 'bmp';
    return null;
  }

  Future<void> save(OriginalPostDraft draft) => _serialized(() async {
        await storage.write(
            key: _key,
            value: jsonEncode({
              'text': draft.text,
              'visibility': draft.visibility.name,
              'originalPhotos': draft.originalPhotos,
              'photos': draft.photos
                  .map((photo) => photo.uri.pathSegments.last)
                  .toList(),
            }));
      });

  /// Clean up only after the metadata has been saved successfully.
  Future<void> prune(OriginalPostDraft draft) => _serialized(() async {
        final directory = await _directory();
        if (!await directory.exists()) return;
        final keep =
            draft.photos.map((photo) => photo.uri.pathSegments.last).toSet();
        await for (final entry in directory.list()) {
          final name = entry.uri.pathSegments.last;
          if (entry is File &&
              _fileName.hasMatch(name) &&
              !keep.contains(name)) {
            await entry.delete();
          }
        }
      });
}

enum DraftKind { post, comment, repost }

class ComposerQuote {
  const ComposerQuote(
      {required this.author,
      required this.text,
      this.uid,
      this.avatar,
      this.image});
  final String author, text;
  final String? uid, avatar, image;

  factory ComposerQuote.post(WeiboPost post) => ComposerQuote(
      author: post.author,
      text: post.text,
      uid: post.authorUid,
      avatar: post.avatarUrl,
      image: post.images.firstOrNull?.thumbnailUrl);

  factory ComposerQuote.comment(DetailEntry entry) => ComposerQuote(
      author: entry.author,
      text: entry.text,
      uid: entry.uid,
      avatar: entry.avatar,
      image: entry.images.firstOrNull?.thumbnailUrl);

  factory ComposerQuote.fromJson(Map<String, dynamic> json) => ComposerQuote(
        author: json['author'] as String,
        text: json['text'] as String,
        uid: json['uid'] as String?,
        avatar: json['avatar'] as String?,
        image: json['image'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'author': author,
        'text': text,
        'uid': uid,
        'avatar': avatar,
        'image': image
      };
}

class DraftTarget {
  const DraftTarget({required this.postId, this.commentId, this.quote});

  final String postId;
  final String? commentId;
  final ComposerQuote? quote;

  factory DraftTarget.fromJson(Map<String, dynamic> json) => DraftTarget(
        postId: json['postId'] as String,
        commentId: json['commentId'] as String?,
        quote: json['quote'] == null
            ? null
            : ComposerQuote.fromJson(asMap(json['quote'])),
      );

  Map<String, dynamic> toJson() =>
      {'postId': postId, 'commentId': commentId, 'quote': quote?.toJson()};
}

class DraftEntry {
  const DraftEntry({
    required this.id,
    required this.kind,
    required this.content,
    required this.updatedAt,
    this.target,
  });

  final String id;
  final DraftKind kind;
  final OriginalPostDraft content;
  final DateTime updatedAt;
  final DraftTarget? target;
}

/// The secure index is committed before removing superseded attachments.
class DraftsBoxStore extends ChangeNotifier {
  DraftsBoxStore(this.storage, {DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final FlutterSecureStorage storage;
  final DateTime Function() _now;
  final _entries = <String, List<DraftEntry>>{};
  Future<void>? _pending;
  bool _disposed = false;

  int count(String? uid) => _entries[_owner(uid)]?.length ?? 0;
  List<DraftEntry> cached(String? uid) => _entries[_owner(uid)] ?? const [];

  String _owner(String? uid) {
    if (uid == null) return 'guest';
    if (!isPositiveDecimalId(uid)) {
      throw ArgumentError.value(uid, 'uid');
    }
    return uid;
  }

  String _key(String owner) => 'weibo.drafts.box.v1.$owner';

  OriginalPostDraftStore pickerStore(String? uid) =>
      OriginalPostDraftStore(storage, _owner(uid));

  Future<T> _run<T>(Future<T> Function() operation) {
    final result =
        _pending?.then((_) => operation()) ?? Future<T>.sync(operation);
    late final Future<void> tail;
    tail = result.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_pending, tail)) _pending = null;
    });
    _pending = tail;
    return result;
  }

  Future<List<DraftEntry>> load(String? uid) => _run(() => _load(_owner(uid)));

  Future<List<DraftEntry>> _load(String owner) async {
    if (_entries[owner] case final entries?) return entries;
    final legacyStore = OriginalPostDraftStore(storage, owner);
    final saved = await storage.read(key: _key(owner));
    if (saved == null) {
      final legacy = await legacyStore.load();
      final entries = <DraftEntry>[
        if (legacy.hasContent)
          DraftEntry(
              id: 'legacy',
              kind: DraftKind.post,
              content: legacy,
              updatedAt: _now()),
      ];
      if (entries.isNotEmpty) {
        await _write(owner, entries);
        // The committed index is the migration marker even if cleanup fails.
        await _removeLegacyMetadata(legacyStore);
      } else {
        _publish(owner, entries);
      }
    } else {
      final directory = await legacyStore._directory();
      final entries = (jsonDecode(saved) as List).map((value) {
        final json = asMap(value);
        final kind = DraftKind.values.byName(json['kind'] as String);
        return DraftEntry(
          id: json['id'] as String,
          kind: kind,
          updatedAt: DateTime.parse(json['updatedAt'] as String),
          target: json['target'] == null
              ? null
              : DraftTarget.fromJson(asMap(json['target'])),
          content: OriginalPostDraft(
            text: json['text'] as String,
            originalPhotos: json['originalPhotos'] == true,
            visibility: PostVisibility.values.asNameMap()[json['visibility']] ??
                PostVisibility.onlyMe,
            photos: [
              for (final name in (json['photos'] as List).whereType<String>())
                if (OriginalPostDraftStore._fileName.hasMatch(name))
                  File('${directory.path}/$name'),
            ],
          ),
        );
      }).toList(growable: false);
      _publish(owner, entries);
      await _removeLegacyMetadata(legacyStore);
    }
    return _entries[owner]!;
  }

  Future<void> _removeLegacyMetadata(OriginalPostDraftStore legacy) async {
    try {
      // Remove the text-only fallback before the V2 index.
      await storage.delete(key: legacy._legacyKey);
      await storage.delete(key: legacy._key);
    } catch (_) {
      // A later load can retry this cleanup.
    }
  }

  void _publish(String owner, List<DraftEntry> entries) {
    _entries[owner] = List.unmodifiable(entries);
    if (!_disposed) notifyListeners();
  }

  Future<void> _write(String owner, List<DraftEntry> entries) async {
    await storage.write(
        key: _key(owner),
        value: jsonEncode([
          for (final entry in entries)
            {
              'id': entry.id,
              'kind': entry.kind.name,
              'updatedAt': entry.updatedAt.toUtc().toIso8601String(),
              'target': entry.target?.toJson(),
              'text': entry.content.text,
              'visibility': entry.content.visibility.name,
              'originalPhotos': entry.content.originalPhotos,
              'photos': [
                for (final photo in entry.content.photos)
                  photo.uri.pathSegments.last
              ],
            },
        ]));
    _publish(owner, entries);
  }

  Future<DraftEntry> save(
    String? uid, {
    required DraftKind kind,
    required OriginalPostDraft content,
    DraftTarget? target,
    String? id,
  }) =>
      _run(() async {
        if (!content.hasContent || (kind != DraftKind.post && target == null)) {
          throw ArgumentError('Incomplete draft');
        }
        final owner = _owner(uid);
        final entries = await _load(owner);
        final directory = await pickerStore(uid)._directory();
        final copied = <File>[];
        try {
          final photos = <File>[];
          for (final photo in content.photos) {
            final name = photo.uri.pathSegments.last;
            if (photo.parent.path == directory.path &&
                OriginalPostDraftStore._fileName.hasMatch(name)) {
              photos.add(photo);
            } else {
              final file = await OriginalPostDraftStore.stagePhoto(
                  XFile(photo.path), directory,
                  maxBytes: OriginalPostDraft.maxOriginalPhotoBytes);
              copied.add(file);
              photos.add(file);
            }
          }
          final entry = DraftEntry(
            id: id ??
                List.generate(
                    16,
                    (_) => OriginalPostDraftStore._random
                        .nextInt(256)
                        .toRadixString(16)
                        .padLeft(2, '0')).join(),
            kind: kind,
            content: content.copyWith(photos: List.unmodifiable(photos)),
            target: target,
            updatedAt: _now(),
          );
          final updated = [
            entry,
            ...entries.where((old) => old.id != entry.id)
          ];
          await _write(owner, updated);
          await _removePhotos(
              entries.where((old) => old.id == entry.id), updated);
          return entry;
        } catch (_) {
          await _deleteFiles(copied);
          rethrow;
        }
      });

  Future<void> delete(String? uid, String id) => _remove(uid, id);
  Future<void> clear(String? uid) => _remove(uid, null);

  Future<void> _remove(String? uid, String? id) => _run(() async {
        final owner = _owner(uid);
        final entries = await _load(owner);
        final removed = entries.where((entry) => id == null || entry.id == id);
        if (removed.isEmpty) return;
        final remaining =
            entries.where((entry) => !removed.contains(entry)).toList();
        await _write(owner, remaining);
        await _removePhotos(removed, remaining);
      });

  Future<void> _removePhotos(
    Iterable<DraftEntry> removed,
    Iterable<DraftEntry> remaining,
  ) {
    final keep = {
      for (final entry in remaining)
        for (final file in entry.content.photos) file.path,
    };
    return _deleteFiles({
      for (final entry in removed)
        for (final file in entry.content.photos)
          if (!keep.contains(file.path)) file.path: file,
    }.values);
  }

  Future<void> _deleteFiles(Iterable<File> photos) async {
    for (final file in photos) {
      try {
        if (await file.exists()) await file.delete();
      } on FileSystemException {
        // An unavailable attachment must not undo the secured index.
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class DraftsBoxScope extends InheritedWidget {
  const DraftsBoxScope(
      {super.key,
      required this.store,
      required this.owner,
      required this.sessionChanges,
      required super.child});

  final DraftsBoxStore store;
  final String? Function() owner;
  final Listenable sessionChanges;

  static DraftsBoxScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DraftsBoxScope>();

  @override
  bool updateShouldNotify(DraftsBoxScope oldWidget) =>
      store != oldWidget.store || sessionChanges != oldWidget.sessionChanges;
}
