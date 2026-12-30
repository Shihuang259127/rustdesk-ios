import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/ios_monitor_switch.dart';
import 'package:flutter_hbb/mobile/widgets/ios_unlock.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'monitor switch hides when a display disconnects and scrolls on narrow screens',
      (tester) async {
    final selected = <int>[];
    Widget build(int count) => MaterialApp(
        home: Center(
            child: SizedBox(
                width: 144,
                child: IosMonitorSwitch(
                    count: count,
                    current: 0,
                    color: Colors.blue,
                    onSelect: selected.add))));
    await tester.pumpWidget(build(8));
    await tester.tap(find.text('1'));
    await tester.tap(find.text('2'));
    expect(selected, [1]);
    await tester.drag(
        find.byType(SingleChildScrollView), const Offset(-320, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('8'));
    expect(selected, [1, 7]);
    await tester.pumpWidget(build(1));
    expect(find.byType(InkWell), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('delayed readiness prompts once and never retries a prompt',
      (tester) async {
    final check = IosUnlockCheck();
    var ready = false;
    var calls = 0;
    check.schedule(() => ready, () => calls++);
    await tester.pump(const Duration(milliseconds: 450));
    expect(calls, 0);
    ready = true;
    await tester.pump(const Duration(seconds: 4));
    expect(calls, 1);
  });

  testWidgets('late lock replaces pending check, stale checks expire or cancel',
      (tester) async {
    final check = IosUnlockCheck();
    final calls = <String>[];
    check.schedule(() => false, () => calls.add('old'));
    await tester.pump();
    check.schedule(() => true, () => calls.add('locked'));
    await tester.pump(const Duration(milliseconds: 1));
    expect(calls, ['locked']);
    check.schedule(() => true, () => calls.add('disconnected'));
    check.cancel();
    await tester.pump();
    var ready = false;
    check.schedule(() => ready, () => calls.add('expired'));
    await tester.pump(const Duration(seconds: 4));
    ready = true;
    await tester.pump(const Duration(seconds: 1));
    expect(calls, ['locked']);
  });

  const channel = MethodChannel('rustdesk/mobile-session');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('only the latest peer sees the timeout and credential failure',
      (tester) async {
    final old = IosUnlockStatus('old');
    final status = IosUnlockStatus('peer');
    old.message = 'stale';
    expect(IosUnlockStatus.forPeer('old'), isNull);
    final check = IosUnlockCheck();
    check.schedule(() => false, () => fail('unexpected authentication'),
        onTimeout: () => status.message = 'timeout');
    await tester.pump(const Duration(seconds: 4));
    expect(IosUnlockStatus.forPeer('peer'), 'timeout');
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'unlock_unavailable');
    });
    var checks = 0;
    await iosUnlockOnConnect('peer', 'fp', () => checks++ == 0,
        (_) async => fail('unexpected password'),
        windowsLocked: true, status: status);
    expect(IosUnlockStatus.forPeer('peer'), contains('钥匙串'));
  });

  test('unlocked, missing and malformed lock reports never request biometrics',
      () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    for (final state in [false, null, 'true', 1]) {
      await iosUnlockOnConnect(
          'peer', 'fp', () => true, (_) async => fail('unexpected login'),
          windowsLocked: state);
    }
    expect(calls, List.filled(4, 'rememberUnlockPeer'));
  });

  test('only the bound eligible session receives one login request', () async {
    var requests = 0;
    final sent = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'readUnlock');
      expect(call.arguments, {'session': 'peer', 'fingerprint': 'fp'});
      requests++;
      return 'fixture';
    });
    Future<void> send(String p) async => sent.add(p);
    await iosUnlockOnConnect('peer', '', () => true, send, windowsLocked: true);
    await iosUnlockOnConnect('peer', 'fp', () => false, send,
        windowsLocked: true);
    expect(requests, 0);
    await iosUnlockOnConnect('peer', 'fp', () => true, send,
        windowsLocked: true);
    expect(requests, 1);
    expect(sent, ['fixture']);
  });

  testWidgets('Face ID waits for resume but cannot survive backgrounding',
      (tester) async {
    final sent = <String>[];
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    messenger.setMockMethodCallHandler(channel, (_) async {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      return 'fixture';
    });
    Future<void> run() => iosUnlockOnConnect(
        'peer',
        'fp',
        () => binding.lifecycleState == AppLifecycleState.resumed,
        (p) async => sent.add(p),
        windowsLocked: true);
    for (final background in [false, true]) {
      final pending = run();
      await tester.pump(const Duration(milliseconds: 600));
      if (background) {
        binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      }
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pending;
      expect(sent, ['fixture']);
    }
  });

  test('cancelled authentication or a stale session cannot submit a password',
      () async {
    var active = true;
    Future<void> run() => iosUnlockOnConnect(
        'peer', 'fp', () => active, (_) async => fail('unexpected login'),
        windowsLocked: true);
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    await run();
    messenger.setMockMethodCallHandler(
        channel, (_) async => throw PlatformException(code: 'cancel'));
    await run();
    messenger.setMockMethodCallHandler(channel, (_) async {
      active = false;
      return 'fixture';
    });
    await run();
  });
}
