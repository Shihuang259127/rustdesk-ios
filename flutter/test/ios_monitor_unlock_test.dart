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

  const channel = MethodChannel('rustdesk/mobile-session');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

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
    await iosUnlockOnConnect('peer', '', () => true, send);
    await iosUnlockOnConnect('peer', 'fp', () => false, send);
    expect(requests, 0);
    await iosUnlockOnConnect('peer', 'fp', () => true, send);
    expect(requests, 1);
    expect(sent, ['fixture']);
  });

  test('cancelled authentication or a stale session cannot submit a password',
      () async {
    var active = true;
    Future<void> run() => iosUnlockOnConnect(
        'peer', 'fp', () => active, (_) async => fail('unexpected login'));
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
