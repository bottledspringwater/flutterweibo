import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';
import 'feed_data.dart';

enum TimelineImageNetwork { wifi, mobile }

enum TimelineImageLoading { always, wifiOnly, off }

class TimelineImageSettings extends ChangeNotifier with WidgetsBindingObserver {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(
        resetOnError: false, storageNamespace: 'weibo_timeline_images'),
    iOptions: IOSOptions(accountName: 'weibo_timeline_images'),
  );

  static const _squareSingleImageKey = 'squareSingleImage';
  static String _prefKey(String key) => 'weibo.timeline_images.$key';

  final _connectivity = Connectivity();
  final _enabled = <TimelineImageNetwork>{};
  final _edited = <TimelineImageNetwork>{};
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  List<ConnectivityResult> _connections = const [];
  Future<void> _writes = Future.value();
  int _networkRevision = 0;
  bool _disposed = false;
  bool _squareSingleImage = false;
  bool _squareImageEdited = false;

  bool get squareSingleImage => _squareSingleImage;

  bool enabled(TimelineImageNetwork network) => _enabled.contains(network);

  TimelineImageLoading get loading => enabled(TimelineImageNetwork.mobile)
      ? TimelineImageLoading.always
      : enabled(TimelineImageNetwork.wifi)
          ? TimelineImageLoading.wifiOnly
          : TimelineImageLoading.off;

  Future<void> setLoading(TimelineImageLoading loading) async {
    final values = {
      TimelineImageNetwork.wifi: loading != TimelineImageLoading.off,
      TimelineImageNetwork.mobile: loading == TimelineImageLoading.always,
    };
    _edited.addAll(values.keys);
    _enabled
      ..clear()
      ..addAll(values.entries
          .where((entry) => entry.value)
          .map((entry) => entry.key));
    notifyListeners();
    await Future.wait(values.entries.map(
      (entry) => _savePreference(entry.key.name, entry.value),
    ));
  }

  bool get useLargerImages {
    // Prefer the mobile-data setting when the route also reports cellular.
    if (_connections.contains(ConnectivityResult.mobile)) {
      return enabled(TimelineImageNetwork.mobile);
    }
    return _connections.contains(ConnectivityResult.wifi) &&
        enabled(TimelineImageNetwork.wifi);
  }

  String imageUrl(PostImage image) =>
      useLargerImages ? image.viewerUrl : image.thumbnailUrl;

  late final Future<void> _initialPreferences = _restorePreferences();

  Future<void> initializePreferences() => _initialPreferences;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _subscription = _connectivity.onConnectivityChanged.listen(
      _updateNetwork,
      onError: (Object _) => _updateNetwork(const []),
    );
    unawaited(_checkNetwork());
    unawaited(initializePreferences());
  }

  Future<void> _restorePreferences() async {
    try {
      final square = await AppPreferencesStore.instance.read(
        _prefKey(_squareSingleImageKey),
        legacy: _storage,
        legacyKey: _squareSingleImageKey,
      );
      if (!_disposed && !_squareImageEdited && square == 'true') {
        _squareSingleImage = true;
        notifyListeners();
      }
    } catch (_) {
      // Keep the default image layout if its preference is unavailable.
    }

    for (final network in TimelineImageNetwork.values) {
      try {
        final saved = await AppPreferencesStore.instance.read(
          _prefKey(network.name),
          legacy: _storage,
          legacyKey: network.name,
        );
        if (_disposed) return;
        if (saved == 'true' && !_edited.contains(network)) {
          _enabled.add(network);
          notifyListeners();
        }
      } catch (_) {
        // Keep thumbnails if preferences are unavailable.
      }
    }
  }

  Future<void> restorePreferences({
    required bool wifi,
    required bool mobile,
    required bool square,
  }) async {
    for (final network in TimelineImageNetwork.values) {
      final enabled = network == TimelineImageNetwork.wifi ? wifi : mobile;
      if (enabled == this.enabled(network)) {
        await _savePreference(network.name, enabled);
      } else {
        await setEnabled(network, enabled);
      }
    }
    await setSquareSingleImage(square);
  }

  Future<void> setEnabled(TimelineImageNetwork network, bool value) {
    _edited.add(network);
    final old = enabled(network);
    if (value == old) return Future.value();
    if (value) {
      _enabled.add(network);
    } else {
      _enabled.remove(network);
    }
    notifyListeners();
    return _savePreference(network.name, value);
  }

  Future<void> setSquareSingleImage(bool value) {
    _squareImageEdited = true;
    if (_squareSingleImage != value) {
      _squareSingleImage = value;
      notifyListeners();
    }
    return _savePreference(_squareSingleImageKey, value);
  }

  Future<void> _savePreference(String key, bool value) {
    final write = _writes.then((_) => AppPreferencesStore.instance.write(
          _prefKey(key),
          value.toString(),
          legacy: _storage,
          legacyKey: key,
        ));
    _writes = write.catchError((Object _) {});
    return write;
  }

  void _updateNetwork(List<ConnectivityResult> connections) {
    if (_disposed) return;
    _networkRevision++;
    final wasLarger = useLargerImages;
    _connections = connections;
    if (wasLarger != useLargerImages) notifyListeners();
  }

  Future<void> _checkNetwork() async {
    final revision = ++_networkRevision;
    try {
      final result = await _connectivity.checkConnectivity();
      if (_networkRevision == revision) _updateNetwork(result);
    } catch (_) {
      if (_networkRevision == revision) _updateNetwork(const []);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_checkNetwork());
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}

class TimelineImageScope extends InheritedNotifier<TimelineImageSettings> {
  const TimelineImageScope({
    super.key,
    required TimelineImageSettings settings,
    required super.child,
  }) : super(notifier: settings);

  static TimelineImageSettings? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<TimelineImageScope>()
      ?.notifier;
}
