import '../feed/feed_data.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

final _whitespace = RegExp(r'\s+');

/// Identity and viewport-relative position; pixels are only a lazy-layout hint.
class ReadingPosition {
  const ReadingPosition(
      {required this.id,
      required this.leading,
      required this.pixels,
      this.neighbours = const []});
  final String id;
  final double leading, pixels;
  final List<String> neighbours;
  Map<String, dynamic> toJson() => {
        'id': id,
        'leading': leading,
        'pixels': pixels,
        'neighbours': neighbours,
      };
  static ReadingPosition? fromJson(Object? raw) {
    if (raw is! Map ||
        raw['id'] is! String ||
        raw['leading'] is! num ||
        raw['pixels'] is! num) return null;
    final leading = (raw['leading'] as num).toDouble(),
        pixels = (raw['pixels'] as num).toDouble();
    if ((raw['id'] as String).isEmpty || !leading.isFinite || !pixels.isFinite)
      return null;
    return ReadingPosition(
        id: raw['id'] as String,
        leading: leading,
        pixels: pixels,
        neighbours: raw['neighbours'] is List
            ? (raw['neighbours'] as List).whereType<String>().take(12).toList()
            : const []);
  }
}

/// The newest published timeline post actually seen by a profile visitor.
class LatestSeenPost {
  const LatestSeenPost(this.id, this.publishedAt, this.preview);

  final String id, preview;
  final DateTime publishedAt;

  static LatestSeenPost? fromPost(WeiboPost post) {
    final date = post.createdAt;
    if (post.id.isEmpty || post.pinned == true || date == null) return null;
    final text = post.text.replaceAll(_whitespace, ' ').trim();
    return LatestSeenPost(post.id, date, text.characters.take(90).toString());
  }

  bool isNewerThan(LatestSeenPost? previous) {
    if (previous == null) return true;
    if (id == previous.id) return false;
    if (publishedAt != previous.publishedAt) {
      return publishedAt.isAfter(previous.publishedAt);
    }
    final currentId = BigInt.tryParse(id);
    final previousId = BigInt.tryParse(previous.id);
    return currentId != null && previousId != null && currentId > previousId;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'publishedAt': publishedAt.toUtc().toIso8601String(),
        'preview': preview,
      };

  static LatestSeenPost? fromJson(Map<String, dynamic> json) {
    final id = json['id'],
        time = json['publishedAt'],
        preview = json['preview'];
    if (id is! String || id.isEmpty || time is! String || preview is! String) {
      return null;
    }
    final date = DateTime.tryParse(time);
    return date == null ? null : LatestSeenPost(id, date, preview);
  }
}

/// Tracks mounted rows without forcing the entire lazy list to build.
class ReadingViewport {
  ReadingViewport({Map<String, GlobalKey>? keys}) : keys = keys ?? {};
  final Map<String, GlobalKey> keys;
  Widget item(String id, Widget child) =>
      KeyedSubtree(key: keys.putIfAbsent(id, GlobalKey.new), child: child);
  void retain(Iterable<String> ids) {
    final retained = ids.toSet();
    keys.removeWhere((id, _) => !retained.contains(id));
  }

  ({RenderBox box, RenderAbstractViewport viewport})? _row(
    String id, {
    Axis? axis,
  }) {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      return null;
    }
    final context = keys[id]?.currentContext;
    if (context == null || !context.mounted) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return null;
    if (axis != null &&
        viewport is RenderViewportBase &&
        viewport.axis != axis) {
      return null;
    }
    return (box: box, viewport: viewport);
  }

  bool isVisible(ScrollController scroll, String id) {
    if (!scroll.hasClients || !scroll.position.hasContentDimensions) {
      return false;
    }
    final position = scroll.position;
    final row = _row(id, axis: position.axis);
    if (row == null) return false;
    final start =
        row.viewport.getOffsetToReveal(row.box, 0).offset - position.pixels;
    return start < position.viewportDimension &&
        start + row.box.size.height > 1;
  }

  ReadingPosition? capture(ScrollController scroll, List<String> ids) {
    if (!scroll.hasClients || !scroll.position.hasContentDimensions)
      return null;
    final position = scroll.position;
    String? first;
    var leading = double.infinity;
    for (final id in ids) {
      final row = _row(id, axis: position.axis);
      if (row == null) continue;
      final start =
          row.viewport.getOffsetToReveal(row.box, 0).offset - position.pixels;
      if (start >= position.viewportDimension ||
          start + row.box.size.height <= 1 ||
          start >= leading) continue;
      first = id;
      leading = start;
    }
    if (first == null) return null;
    final index = ids.indexOf(first);
    return ReadingPosition(
        id: first,
        leading: leading,
        pixels: position.pixels,
        neighbours: [
          for (var delta = 1; delta <= 4; delta++) ...[
            if (index + delta < ids.length) ids[index + delta],
            if (index - delta >= 0) ids[index - delta],
          ]
        ]);
  }

  Future<void> _frame() {
    WidgetsBinding.instance.scheduleFrame();
    return WidgetsBinding.instance.endOfFrame;
  }

  Future<bool> restore(
      ReadingPosition saved, ScrollController scroll, List<String> ids,
      {required bool Function() isCurrent,
      Duration animation = Duration.zero}) async {
    final available = ids.toSet();
    final target =
        [saved.id, ...saved.neighbours].where(available.contains).firstOrNull;
    if (target == null) return false;
    final index = ids.indexOf(target);
    var stable = 0;
    double? lower, upper;
    for (var attempt = 0; attempt < 32; attempt++) {
      await _frame();
      if (!isCurrent() ||
          !scroll.hasClients ||
          !scroll.position.hasContentDimensions) return false;
      final position = scroll.position;
      final row = _row(target, axis: position.axis);
      if (position.maxScrollExtent <= position.minScrollExtent) {
        return row != null;
      }
      double desired;
      if (row != null) {
        desired =
            row.viewport.getOffsetToReveal(row.box, 0).offset - saved.leading;
        desired = desired
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
        if ((desired - position.pixels).abs() < .5) {
          if (++stable >= 2) return true;
          continue;
        }
      } else if (attempt == 0) {
        desired = saved.pixels;
      } else {
        // Bound by mounted identities, not item height: one scroll row may
        // contain several grid tiles and lazy row heights can change.
        int? first, last;
        for (var i = 0; i < ids.length; i++) {
          if (_row(ids[i], axis: position.axis) == null) continue;
          first ??= i;
          last = i;
        }
        if (first == null || last == null) return false;
        if (index >= first && index <= last) return false;
        if (index < first) upper = position.pixels;
        if (index > last) lower = position.pixels;
        final lo = (lower ?? position.minScrollExtent)
            .clamp(position.minScrollExtent, position.maxScrollExtent);
        final hi = (upper ?? position.maxScrollExtent)
            .clamp(position.minScrollExtent, position.maxScrollExtent);
        desired = (lo + hi) / 2;
      }
      stable = 0;
      final offset =
          desired.clamp(position.minScrollExtent, position.maxScrollExtent);
      if (row != null && animation > Duration.zero) {
        await scroll.animateTo(offset,
            duration: animation, curve: Curves.easeOutCubic);
        animation = Duration.zero;
      } else {
        scroll.jumpTo(offset);
      }
    }
    return false;
  }
}

/// Exposes the shell callback invoked when a user taps "Back to previous position".
class BottomTabTapGuardScope extends InheritedWidget {
  const BottomTabTapGuardScope({
    super.key,
    required this.onReturnToReading,
    required super.child,
  });

  final VoidCallback? onReturnToReading;

  static VoidCallback? maybeOf(BuildContext context) => context
      .getInheritedWidgetOfExactType<BottomTabTapGuardScope>()
      ?.onReturnToReading;

  @override
  bool updateShouldNotify(BottomTabTapGuardScope oldWidget) =>
      onReturnToReading != oldWidget.onReturnToReading;
}
