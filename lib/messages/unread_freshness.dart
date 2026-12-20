import 'package:clock/clock.dart';

import 'unread_counts.dart';

/// Memory-only. A read receipt invalidates this snapshot immediately.
class UnreadFreshness {
  (String, int, int)? _owner;
  DateTime? _received;
  UnreadCounts? _value;
  int _idle = 0;

  UnreadCounts? recent(String uid, int generation, int revision,
      {bool polling = false}) {
    if (_owner != (uid, generation, revision) || _received == null) return null;
    final age = clock.now().difference(_received!);
    final window = Duration(minutes: polling ? 1 + _idle : 1);
    return !age.isNegative && age < window ? _value : null;
  }

  void observe(String uid, int generation, int revision, UnreadCounts counts) {
    final values = counts.notificationCounters.values.whereType<int>();
    final quiet = values.isNotEmpty &&
        counts.completeMentions &&
        values.every((n) => n == 0);
    final key = (uid, generation, revision);
    final previous = _value;
    final unchanged = values.isNotEmpty &&
        previous != null &&
        previous.completeMentions == counts.completeMentions &&
        _sameCounters(
            previous.notificationCounters, counts.notificationCounters);
    if (!(quiet || unchanged) ||
        key != _owner ||
        _received == null ||
        clock.now().difference(_received!) > const Duration(minutes: 6)) {
      _idle = 0;
    } else {
      _idle = (_idle + 1).clamp(0, 4);
    }
    _value = counts;
    _owner = key;
    _received = clock.now();
  }

  static bool _sameCounters(Map<Object, int?> a, Map<Object, int?> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  Duration get handoff {
    if (_received == null) return Duration.zero;
    final age = clock.now().difference(_received!);
    const window = Duration(minutes: 1);
    return age.isNegative || age >= window ? Duration.zero : window - age;
  }
}
