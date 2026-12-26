/// Serializes storage operations and shares a completion for consecutive
/// pending saves of the same document. In-flight writes are never mutated.
class StoreQueue {
  Future<void> _pending = Future.value();
  Future<void> get drained => _pending;

  // A read, clear, or any unrelated operation is an ordering barrier.
  final _queuedSaves = <(String, String), _PendingTimelineSave>{};
  Future<void> queueTimeline(
      int expected,
      String uid,
      String name,
      Map<String, dynamic> value,
      Future<void> Function(Map<String, dynamic>, int) save) {
    final key = (uid, name);
    final queued = _queuedSaves[key];
    if (queued != null && queued.generation == expected) {
      queued.value = value;
      return queued.done;
    }
    final entry = _PendingTimelineSave(value, expected);
    _queuedSaves[key] = entry;
    return entry.done = _schedule(() async {
      if (identical(_queuedSaves[key], entry)) _queuedSaves.remove(key);
      await save(entry.value, expected);
    }).catchError((Object _) {});
  }

  Future<T> enqueue<T>(Future<T> Function() work) {
    _queuedSaves.clear();
    return _schedule(work);
  }

  Future<T> _schedule<T>(Future<T> Function() work) {
    final next = _pending.then((_) => work());
    _pending = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }
}

class _PendingTimelineSave {
  _PendingTimelineSave(this.value, this.generation);
  Map<String, dynamic> value;
  final int generation;
  late final Future<void> done;
}
