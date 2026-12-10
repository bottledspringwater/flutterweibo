import 'package:flutter/foundation.dart';
import '../l10n/copy.dart';
import '../performance/background_work.dart';
import 'account_library_api.dart';
import 'feed_data.dart';

class FavoriteTagsController extends ChangeNotifier {
  FavoriteTagsController({required this.uid, required this.api});
  final String uid;
  final AccountLibraryApi api;
  List<FavoriteTag> tags = const [];
  FeedCursor? next;
  FeedException? error;
  int? favoritesCount, untaggedCount;
  bool loading = false, attempted = false, writing = false;
  bool _disposed = false, _lastRefresh = true;
  int _revision = 0;
  bool get hasMore => next != null;
  bool get complete => attempted && !loading && error == null && !hasMore;

  Future<void> refresh() => _load(true);
  Future<void> loadMore() =>
      loading || error != null || !hasMore ? Future.value() : _load(false);
  Future<void> retry() => _load(_lastRefresh);

  Future<T> write<T>(Future<T> Function() operation) async {
    if (writing || _disposed) {
      throw const FeedException(Copy.favoriteTagsUnavailable);
    }
    writing = true;
    try {
      return await operation();
    } finally {
      writing = false;
    }
  }

  Future<bool> nameExists(String name, {String? exceptId}) async {
    final before = api.generation?.call();
    final seen = <String>{};
    FeedCursor? cursor;
    for (var pageNumber = 0; pageNumber < 10; pageNumber++) {
      if (pageNumber > 0 && useBackgroundWork) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      final page = await api.fetchTags(uid, cursor);
      if (_disposed || before != api.generation?.call()) {
        throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck);
      }
      if (page.tags.any((tag) => !seen.add(tag.id))) {
        throw const FeedException(Copy.favoriteTagsUnavailable);
      }
      if (page.tags.any((tag) => tag.id != exceptId && tag.name == name)) {
        return true;
      }
      cursor = page.next;
      if (cursor == null) break;
    }
    return false;
  }

  Future<void> reconcile({
    String? replacedId,
    List<FavoriteTag> confirmed = const [],
  }) {
    if (_disposed) return Future.value();
    final byId = {
      for (final tag in tags)
        if (tag.id != replacedId) tag.id: tag,
      for (final tag in confirmed) tag.id: tag,
    };
    tags = List.unmodifiable(byId.values);
    // A read started before the write can still contain the old catalog.
    loading = false;
    return refresh();
  }

  Future<void> _load(bool refresh) async {
    if (_disposed || loading && (!refresh || _lastRefresh)) return;
    final revision = ++_revision;
    final cursor = refresh ? null : next;
    _lastRefresh = refresh;
    attempted = loading = true;
    error = null;
    notifyListeners();
    try {
      final page = await api.fetchTags(uid, cursor);
      if (_disposed || revision != _revision) return;
      final ids = refresh ? <String>{} : tags.map((t) => t.id).toSet();
      if (page.tags.any((t) => !ids.add(t.id)))
        throw const FeedException(Copy.favoriteTagsUnavailable);
      tags = List.unmodifiable([if (!refresh) ...tags, ...page.tags]);
      next = page.next;
      favoritesCount = page.favoritesCount;
      untaggedCount = page.untaggedCount;
    } on FeedException catch (failure) {
      if (!_disposed && revision == _revision) error = failure;
    } catch (_) {
      if (!_disposed && revision == _revision)
        error = const FeedException(Copy.favoriteTagsUnavailable);
    } finally {
      if (!_disposed && revision == _revision) {
        loading = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _revision++;
    super.dispose();
  }
}
