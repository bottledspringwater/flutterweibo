import 'package:flutter/foundation.dart';
import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import 'profile_sections.dart';

class ProfileSectionController extends ChangeNotifier {
  ProfileSectionController({required this.load, this.restore, this.save});
  final Future<ProfileSectionPage> Function(FeedCursor?) load;
  final Future<ProfileSectionPage?> Function()? restore;
  final Future<void> Function(ProfileSectionPage)? save;
  ProfileSectionPage data = const ProfileSectionPage();
  bool loading = false, attempted = false;
  Object? error;
  String? errorDiagnosticTag;
  int pages = 0, _generation = 0;
  bool _disposed = false, _lastRefresh = true;
  final _visited = <String>{};
  bool get hasMore => data.next != null;

  static String _cursorKey(FeedCursor cursor) => Uri(queryParameters: {
        for (final key in cursor.parameters.keys.toList()..sort())
          key: cursor.parameters[key]!,
      }).query;
  Future<void> refresh() => _fetch(true);
  Future<void> more() => _fetch(false);
  Future<void> retry() => _fetch(_lastRefresh);
  Future<void> _fetch(bool refresh) async {
    if (_disposed || loading || (!refresh && !hasMore)) return;
    final generation = ++_generation, previous = refresh ? null : data.next;
    final first = !attempted;
    loading = true;
    attempted = true;
    error = null;
    errorDiagnosticTag = null;
    _lastRefresh = refresh;
    notifyListeners();
    try {
      if (first && restore != null) {
        try {
          final cached = await restore!();
          if (_disposed || generation != _generation) return;
          if (cached != null) {
            data = cached;
            notifyListeners();
          }
        } catch (_) {/* Cache failure must not prevent a live read. */}
      }
      final result = await load(previous);
      if (_disposed || generation != _generation) return;
      final posts = {
        for (final p in refresh ? <WeiboPost>[] : data.posts) p.id: p
      };
      final images = {
        for (final p in refresh ? <PostImage>[] : data.images) p.fullUrl: p
      };
      final links = {
        for (final p in refresh ? <ProfileSectionLink>[] : data.links) p.url: p
      };
      final before = posts.length + images.length + links.length;
      for (final post in result.posts) {
        posts[post.id] = post;
      }
      for (final image in result.images) {
        final previous = images[image.fullUrl];
        images[image.fullUrl] =
            previous == null ? image : image.withFallback(previous);
      }
      for (final link in result.links) {
        links[link.url] = link;
      }
      final added = posts.length + images.length + links.length > before;
      if (refresh) _visited.clear();
      if (previous != null) _visited.add(_cursorKey(previous));
      final next = result.next;
      final repeated = next != null && !_visited.add(_cursorKey(next));
      // A server can advance through empty filtered pages, but increasing only
      // a page number while repeating content is not meaningful progress.
      final oldOpaque = {...?previous?.parameters}..remove('page');
      final nextOpaque = {...?result.next?.parameters}..remove('page');
      final stalled = !refresh && !added && mapEquals(oldOpaque, nextOpaque);
      data = ProfileSectionPage(
          posts: posts.values.toList(),
          images: images.values.toList(),
          links: links.values.toList(),
          next: repeated || stalled ? null : result.next);
      pages = refresh ? 1 : pages + 1;
      try {
        await save?.call(data);
      } catch (_) {/* Keep live results. */}
    } catch (e) {
      if (!_disposed && generation == _generation) {
        final classified = classifyUnexpectedError(
          e,
          fallbackMessage: Copy.unableToLoadThisProfileTryAgain2,
          diagnostics: DiagnosticLog.app,
        );
        error = classified.displayMessage;
        errorDiagnosticTag = classified.diagnosticTag;
      }
    } finally {
      if (!_disposed && generation == _generation) {
        loading = false;
        notifyListeners();
      }
    }
  }

  void resumeReadingPage(ProfileSectionPage page) {
    if (_disposed) return;
    _generation++;
    _visited.clear();
    final posts = {for (final p in data.posts) p.id: p};
    final images = {for (final p in data.images) p.fullUrl: p};
    final links = {for (final p in data.links) p.url: p};
    for (final p in page.posts) posts.putIfAbsent(p.id, () => p);
    for (final p in page.images) images.putIfAbsent(p.fullUrl, () => p);
    for (final p in page.links) links.putIfAbsent(p.url, () => p);
    data = ProfileSectionPage(
        posts: posts.values.toList(),
        images: images.values.toList(),
        links: links.values.toList(),
        next: page.next);
    loading = false;
    attempted = true;
    error = null;
    errorDiagnosticTag = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}
