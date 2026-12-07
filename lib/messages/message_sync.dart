import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/ui_text.dart';

/// Retry while an open message page is visible, including after app resume.
mixin MessageSync<T extends StatefulWidget> on State<T> {
  static const messageSyncInterval = Duration(minutes: 2);

  /// Whether the periodic foreground retry timer is currently scheduled.
  @visibleForTesting
  bool get messageSyncTimerActive => _messageSyncTimer?.isActive ?? false;

  Timer? _messageSyncTimer;
  AppLifecycleListener? _messageLifecycle;
  StreamSubscription<List<ConnectivityResult>>? _messageConnectivity;
  Listenable? _messageSession;
  VoidCallback? _messageSessionListener;

  bool get messageViewVisible =>
      mounted &&
      TickerMode.valuesOf(context).enabled &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState ==
              AppLifecycleState.resumed) &&
      ModalRoute.of(context)?.isCurrent != false;

  void startMessageSync(VoidCallback sync, {bool Function()? hasFailed}) {
    void whileVisible() {
      if (messageViewVisible) sync();
    }

    void startTimer() {
      _messageSyncTimer?.cancel();
      _messageSyncTimer =
          Timer.periodic(messageSyncInterval, (_) => whileVisible());
    }

    void stopTimer() {
      _messageSyncTimer?.cancel();
      _messageSyncTimer = null;
    }

    startTimer();
    _messageLifecycle?.dispose();
    // The periodic timer is paused while backgrounded and restarted on resume
    // (resume itself already triggers a sync).
    _messageLifecycle = AppLifecycleListener(
        onResume: () {
          startTimer();
          whileVisible();
        },
        onHide: stopTimer,
        onPause: stopTimer);
    unawaited(_watchConnectivity(whileVisible, hasFailed));
  }

  Future<void> _watchConnectivity(
      VoidCallback sync, bool Function()? hasFailed) async {
    bool online(List<ConnectivityResult> results) =>
        results.any((result) => result != ConnectivityResult.none);

    try {
      final connectivity = Connectivity();
      // Check plugin availability before listening. An unsupported event
      // channel reports activation errors outside the stream.
      var wasOnline = online(await connectivity.checkConnectivity());
      if (!mounted) return;
      _messageConnectivity = connectivity.onConnectivityChanged.listen(
        (results) {
          final isOnline = online(results);
          final recovered =
              isOnline && (!wasOnline || hasFailed?.call() == true);
          wasOnline = isOnline;
          if (recovered) sync();
        },
        onError: (Object _) {},
      );
    } on Exception {
      // Resume and periodic refresh still work without a connectivity plugin.
    }
  }

  void watchMessageSession(
      Listenable? session, bool Function() isVerified, VoidCallback recover) {
    _unwatchMessageSession();
    if (session == null) return;
    var wasVerified = isVerified();
    void changed() {
      final verified = isVerified();
      final recovered = verified && !wasVerified;
      wasVerified = verified;
      if (recovered) {
        final binding = WidgetsBinding.instance;
        // Let the account builder publish the updated API before retrying.
        binding.addPostFrameCallback((_) {
          if (_messageSessionListener == changed &&
              isVerified() &&
              messageViewVisible) {
            recover();
          }
        });
        binding.ensureVisualUpdate();
      }
    }

    _messageSession = session;
    _messageSessionListener = changed;
    session.addListener(changed);
  }

  void _unwatchMessageSession() {
    if (_messageSessionListener case final listener?) {
      _messageSession?.removeListener(listener);
      _messageSessionListener = null;
      _messageSession = null;
    }
  }

  @override
  void dispose() {
    _messageSyncTimer?.cancel();
    _messageLifecycle?.dispose();
    unawaited(_messageConnectivity?.cancel());
    _unwatchMessageSession();
    super.dispose();
  }
}

bool explicitlyDeleted(Map<String, dynamic> row) =>
    row['deleted'] == true ||
    row['deleted'] == 1 ||
    row['deleted'] == '1' ||
    row['is_deleted'] == true ||
    row['is_deleted'] == 1 ||
    row['is_deleted'] == '1';

class DeletedMessageLabel extends StatelessWidget {
  const DeletedMessageLabel({super.key});

  @override
  Widget build(BuildContext context) => UiText(
        Copy.deleted,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      );
}
