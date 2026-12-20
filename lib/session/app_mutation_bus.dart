import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

enum AppMutationDomain {
  myPosts,
  myLikes,
  myFavorites,
  myComments,
  followGroups,
  subscriptions,
  chats,
}

class AppMutationBus extends ChangeNotifier {
  AppMutationBus._();

  static final instance = AppMutationBus._();
  static const _delays = [
    Duration(minutes: 2),
    Duration(minutes: 5),
    Duration(minutes: 10),
  ];

  final _dirty = <(String, AppMutationDomain), DateTime>{};
  final _backoffs = <String, ({int count, DateTime until})>{};

  void markDirty(AppMutationDomain domain, {String? ownerUid}) {
    final owner = ownerUid?.trim().isNotEmpty == true ? ownerUid!.trim() : '*';
    _dirty[(owner, domain)] = clock.now();
    notifyListeners();
  }

  bool isDirty(AppMutationDomain domain, {DateTime? since, String? ownerUid}) {
    final owner = ownerUid?.trim();
    bool changed(String key) {
      final timestamp = _dirty[(key, domain)];
      return timestamp != null && (since == null || timestamp.isAfter(since));
    }

    return changed('*') ||
        (owner != null && owner.isNotEmpty && changed(owner));
  }

  void clearDirty(AppMutationDomain domain, {String? ownerUid}) {
    final owner = ownerUid?.trim();
    if (owner != null && owner.isNotEmpty) _dirty.remove((owner, domain));
    _dirty.remove(('*', domain));
  }

  void recordRateLimit(String scope) {
    final count = (_backoffs[scope]?.count ?? 0) + 1;
    final delay = _delays[(count - 1).clamp(0, _delays.length - 1)];
    _backoffs[scope] = (count: count, until: clock.now().add(delay));
    notifyListeners();
  }

  void recordSuccess(String scope) {
    _backoffs.remove(scope);
  }

  bool isBackedOff(String scope) {
    final entry = _backoffs[scope];
    if (entry == null) return false;
    return clock.now().isBefore(entry.until);
  }

  void reset() {
    _dirty.clear();
    _backoffs.clear();
    notifyListeners();
  }

  @visibleForTesting
  void resetForTest() => reset();
}
