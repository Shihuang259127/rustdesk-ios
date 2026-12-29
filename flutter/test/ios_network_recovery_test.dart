import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/ios_diagnostics.dart';
import 'package:flutter_hbb/mobile/ios_network_recovery.dart';

void main() {
  const wifi = DiagnosticEvent.wifi;
  const cellular = DiagnosticEvent.cellular;
  const offline = DiagnosticEvent.offline;
  const zero = {'speed': '0.00kB/s', 'fps': '{"0":0}'};
  const settle = Duration(milliseconds: 750);
  late ValueNotifier<DiagnosticEvent?> path;
  late IosNetworkRecovery recovery;
  late List<String> calls;
  late bool foreground;

  void start({bool ready = true}) {
    calls = [];
    foreground = true;
    path = ValueNotifier<DiagnosticEvent?>(wifi);
    recovery = IosNetworkRecovery(path,
        refresh: () => calls.add('refresh'),
        retry: () => calls.add('retry'),
        waitOffline: () => calls.add('wait'),
        canProbe: () => foreground);
    if (ready) recovery.firstFrame();
    addTearDown(recovery.dispose);
  }

  Future<void> silence(WidgetTester tester, int count) async {
    for (var n = 0; n < count; n++) {
      await tester.pump(const Duration(seconds: 1));
      recovery.quality(zero);
    }
  }

  testWidgets('healthy switch and static desktop never reconnect', (t) async {
    start();
    await silence(t, 12);
    path.value = cellular;
    await t.pump(settle);
    await silence(t, 1);
    recovery.quality({'speed': '0.03kB/s', 'fps': '{"0":0}'});
    await silence(t, 15);
    expect(calls, isEmpty);
  });
  testWidgets('switch probes once then retries once on sustained silence',
      (t) async {
    start();
    path.value = cellular;
    await t.pump(settle);
    await silence(t, 10);
    expect(calls, ['refresh']);
    await silence(t, 4);
    expect(calls, ['refresh', 'retry']);
    expect(recovery.recovering, isTrue);
    path.value = wifi;
    await t.pump(settle);
    expect(calls, ['refresh', 'retry']);
    recovery.firstFrame();
    expect(recovery.recovering, isFalse);
  });
  testWidgets('new frame or missing telemetry leaves retry to the transport',
      (t) async {
    start();
    path.value = cellular;
    await t.pump(settle);
    await silence(t, 4);
    recovery.receivedFrame();
    await silence(t, 11);
    path.value = wifi;
    await t.pump(settle);
    await silence(t, 4);
    await t.pump(const Duration(seconds: 4));
    await silence(t, 11);
    expect(calls, ['refresh', 'refresh']);
  });

  testWidgets('heartbeat after refresh cancels early retry', (t) async {
    start();
    path.value = cellular;
    await t.pump(settle);
    await silence(t, 5);
    recovery.quality({'delay': '100'});
    await silence(t, 12);
    expect(calls, ['refresh']);
  });
  testWidgets('offline waits for a stable return and supersedes backoff',
      (t) async {
    start();
    expect(recovery.pendingRetry(), isFalse);
    path.value = offline;
    await t.pump(const Duration(minutes: 1));
    expect(calls, ['wait']);
    path.value = cellular;
    await t.pump(const Duration(milliseconds: 300));
    path.value = wifi;
    await t.pump(settle);
    expect(calls, ['wait', 'retry']);
    recovery.firstFrame();
    path.value = offline;
    expect(recovery.pendingRetry(), isTrue);
    path.value = wifi;
    await t.pump(settle);
    expect(calls, ['wait', 'retry', 'wait', 'retry']);
  });
  testWidgets('no probing on startup, suspended app or batched reports',
      (t) async {
    start(ready: false);
    path.value = cellular;
    await t.pump(settle);
    await silence(t, 12);
    recovery.firstFrame();
    path.value = wifi;
    await t.pump(settle);
    foreground = false;
    await silence(t, 12);
    expect(calls, isEmpty);
    foreground = true;
    path.value = cellular;
    await t.pump(settle);
    for (var i = 0; i < 20; i++) {
      recovery.quality(zero);
    }
    await t.pump(const Duration(seconds: 20));
    expect(calls, isNot(contains('retry')));
  });
  testWidgets('manual reconnect, rejection and close invalidate pending work',
      (t) async {
    start();
    recovery.pendingRetry();
    path.value = cellular;
    recovery.connecting();
    await t.pump(settle);
    recovery.firstFrame();
    path.value = offline;
    recovery.pendingRetry();
    recovery.stop();
    path.value = wifi;
    await t.pump(settle);
    recovery.firstFrame();
    path.value = cellular;
    await t.pump(settle);
    await silence(t, 3);
    recovery.dispose();
    path.value = wifi;
    await silence(t, 12);
    expect(calls, ['wait']);
  });
}
