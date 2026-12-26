import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import '../../feed/feed_data.dart';
import '../media_cache.dart';
import 'storage.dart';

/// File operations share the same queue as snapshots and reservations.
abstract class MediaStorage extends StoreStorage {
  MediaStorage({super.directory});
  Future<void> evictCachedMedia(String uid, String url) {
    forgetImageUrl(url);
    final expected = generation;
    return enqueue(() async {
      if (!isCurrent(uid, expected)) return;
      await indexFiles();
      final root = await mediaRoot(), key = _mediaKey(url);
      final db = openedDatabase;
      final alias = await db?.aliasPath(uid, key);
      if (db != null) protectedFiles = await db.protectedMedia();
      if (!isCurrent(uid, expected)) return;
      final prefix = '${root.path}/$uid/';
      String? aliasFile;
      if (alias != null) {
        await db!.removeAlias(uid, key);
        if (alias.startsWith(prefix) && await File(alias).exists()) {
          // Aliases are persisted absolute paths. Reject traversal and links
          // before using one as an owner-scoped deletion target.
          final relative = alias.substring(prefix.length);
          final resolved = await File(alias).resolveSymbolicLinks();
          if (!relative.split('/').contains('..') &&
              resolved ==
                  '${await root.resolveSymbolicLinks()}/$uid/$relative') {
            aliasFile = alias;
          }
        }
      }
      var removed = false;
      for (final path in {
        '${prefix}media/$key.img',
        '${prefix}media/$key.mp4',
        '${prefix}media/$key.bin',
        '${prefix}thumbnails/$key.img',
        if (aliasFile != null) aliasFile,
      }) {
        final file = File(path);
        if (protectedFiles.contains(file.path)) continue;
        if (await file.exists()) {
          await deleteFile(file);
          removed = true;
        }
      }
      if (removed) await publishUsage();
    });
  }

  String _mediaKey(String url) => sha256.convert(utf8.encode(url)).toString();
  Future<File?> cachedMedia(String uid, String url,
      {void Function(File)? onFound}) {
    final generation = this.generation;
    return enqueue(() async {
      if (!isCurrent(uid, generation)) return null;
      final root = await mediaRoot(), key = _mediaKey(url);
      Future<File?> ready(File file) async {
        if (deleteAfterRead.contains(file.path)) return null;
        if (!await file.exists() || await file.length() == 0) return null;
        if (!isCurrent(uid, generation)) return null;
        touchMedia(file.path);
        onFound?.call(file);
        return file;
      }

      for (final path in [
        '$uid/media/$key.img',
        '$uid/media/$key.mp4',
        '$uid/media/$key.bin',
        '$uid/thumbnails/$key.img'
      ]) {
        final file = await ready(File('${root.path}/$path'));
        if (file != null) return file;
      }
      if (!isCurrent(uid, generation)) return null;
      final alias = await (await databaseForStore).aliasPath(uid, key);
      if (alias != null && alias.startsWith('${root.path}/$uid/')) {
        return ready(File(alias));
      }
      return null;
    });
  }

  Future<void> linkImageVariants(String uid, PostImage image) async {
    final generation = this.generation;
    final file = await cachedMedia(uid, image.fullUrl);
    if (file == null) return;
    await enqueue(() async {
      if (!isCurrent(uid, generation)) throw const MediaCacheCancelled();
      final db = await databaseForStore;
      for (final url in {image.thumbnailUrl, image.viewerUrl}) {
        if (url != image.fullUrl)
          await db.alias(uid, _mediaKey(url), file.path);
      }
    });
  }

  Future<File> temporaryMedia(String uid, String job, int generation) =>
      enqueue(() async {
        if (!isCurrent(uid, generation)) throw const MediaCacheCancelled();
        await databaseForStore;
        final file = File('${(await mediaRoot()).path}/$uid/media/$job.tmp');
        await file.parent.create(recursive: true);
        if (!isCurrent(uid, generation)) throw const MediaCacheCancelled();
        temporary.add(file.path);
        return file;
      });

  Future<void> reserveMedia(
          String uid, String job, int bytes, int generation) =>
      enqueue(() async {
        if (!isCurrent(uid, generation)) throw const MediaCacheCancelled();
        await indexFiles();
        final old = reservations[job];
        final other = reservations.entries
            .where((e) => e.key != job)
            .fold<int>(0, (n, e) => n + e.value);
        final remaining =
            storageLimitMb * StoreStorage.bytesPerMb - other - bytes;
        if (remaining < 0) throw const OfflineStorageFull();
        final db = openedDatabase;
        final dbBytes =
            (await db?.usage())?.values.fold<int>(0, (a, b) => a + b) ?? 0;
        if (db != null) protectedFiles = await db.protectedMedia();
        if (!isCurrent(uid, generation)) throw const MediaCacheCancelled();
        if (indexedBytes + dbBytes > remaining) {
          final fixedBytes = indexedFiles.entries
              .where((entry) => !canEvictFile(entry.key))
              .fold<int>(0, (n, entry) => n + entry.value.size);
          if (fixedBytes > remaining) throw const OfflineStorageFull();
          // Only if even evicting every disposable file would fall short,
          // check the database's remaining pages transactionally. This also
          // accounts for canonical posts shared with protected documents.
          final dbBudget = remaining - fixedBytes;
          if (db != null &&
              dbBytes > dbBudget &&
              !await db.trimDocuments(dbBudget, requireFit: true)) {
            throw const OfflineStorageFull();
          }
        }
        if (!isCurrent(uid, generation)) throw const MediaCacheCancelled();
        reservations[job] = bytes;
        try {
          if (indexedBytes + dbBytes > remaining) {
            await trimStorage();
            if (usage.value.usedBytes >
                storageLimitMb * StoreStorage.bytesPerMb) {
              throw const OfflineStorageFull();
            }
          } else {
            await publishUsage();
          }
        } catch (_) {
          if (old == null) {
            reservations.remove(job);
          } else {
            reservations[job] = old;
          }
          await publishUsage();
          rethrow;
        }
      });
  Future<File> commitMedia(
          String uid, String url, File temporary, String job, int generation,
          {required bool video,
          bool attachment = false,
          bool Function()? isActive,
          void Function(File)? onCommit}) =>
      enqueue(() async {
        void check() {
          if (!isCurrent(uid, generation) || isActive?.call() == false) {
            throw const MediaCacheCancelled();
          }
        }

        check();
        final target = File(
            '${(await mediaRoot()).path}/$uid/media/${_mediaKey(url)}.${attachment ? 'bin' : video ? 'mp4' : 'img'}');
        final exists = await target.exists() && await target.length() > 0;
        check();
        if (!exists) await temporary.rename(target.path);
        deleteAfterRead.remove(target.path);
        reservations.remove(job);
        final stat = await target.stat();
        indexedBytes += stat.size - (indexedFiles[target.path]?.size ?? 0);
        indexedFiles[target.path] = stat;
        onCommit?.call(target);
        await publishUsage();
        return target;
      });

  Future<void> releaseMedia(String job, File? temporary) => enqueue(() async {
        reservations.remove(job);
        if (temporary != null) {
          this.temporary.remove(temporary.path);
          if (await temporary.exists()) await temporary.delete();
        }
        await publishUsage();
      });
  Future<void> protectMedia(String uid, File file, String tag, int generation,
          {bool Function()? isActive}) =>
      enqueue(() async {
        if (!isCurrent(uid, generation) || isActive?.call() == false)
          throw const MediaCacheCancelled();
        if (!await file.exists())
          throw FileSystemException(
              'Offline media is no longer available', file.path);
        await (await databaseForStore).pin(file.path, tag);
        protectedFiles.add(file.path);
        deleteAfterRead.remove(file.path);
        await publishUsage();
      });
  Future<void> removeDownloadMedia(String uid, String tag) => enqueue(() async {
        // An already detached download must release its own pin even after a
        // switch. Only keys issued for this account are eligible.
        if (storeDisposed || !tag.startsWith('download:$uid:')) return;
        final paths = await (await databaseForStore).unpin(tag);
        for (final path in paths) {
          protectedFiles.remove(path);
          await deleteFile(File(path));
        }
        await publishUsage();
      });
}
