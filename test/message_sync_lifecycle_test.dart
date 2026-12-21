import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/message_sync.dart';

class _Host extends StatefulWidget {
  const _Host(this.onSync);
  final VoidCallback onSync;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> with MessageSync<_Host> {
  @override
  void initState() {
    super.initState();
    startMessageSync(widget.onSync);
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  testWidgets('periodic retry timer stops in background and restarts on resume',
      (tester) async {
    var syncs = 0;
    await tester.pumpWidget(_Host(() => syncs++));
    final state = tester.state<_HostState>(find.byType(_Host));
    expect(state.messageSyncTimerActive, isTrue);
    await tester.pump(MessageSync.messageSyncInterval);
    expect(syncs, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(state.messageSyncTimerActive, isFalse);
    await tester.pump(MessageSync.messageSyncInterval * 3);
    expect(syncs, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(state.messageSyncTimerActive, isTrue);
    expect(syncs, 2, reason: 'resume triggers one immediate sync');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(syncs, 2, reason: 'rapid resumes share one sync');
    await tester.pump(MessageSync.messageSyncInterval);
    expect(syncs, 3);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(syncs, 4, reason: 'resume after the cooldown syncs again');

    await tester.pumpWidget(const SizedBox());
    expect(state.messageSyncTimerActive, isFalse);
  });
}
