import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/session_actions.dart';

void main() {
  test('gesture assignments and hotkeys survive restart independently', () {
    final c = SessionActions();
    c.actions[0] = QuickAction.shortcut;
    c.actions[1] = QuickAction.voice;
    c.actions[2] = QuickAction.none;
    c.keys[0] = 'Win + H';
    c.autoPip = true;
    c.dock = true;
    final other = SessionActions(c.encode());
    expect(other.actions, c.actions);
    expect(other.keys, c.keys);
    expect(other.dock, isTrue);
    expect(other.autoPip, isTrue);
    expect(SessionActions('{').autoPip, isFalse);
    expect(SessionActions('{"a1":"unknown"}').actions[1], QuickAction.lock);
  });
  test('reject partially parsed shortcuts and duplicate modifiers', () {
    for (final k in [
      '',
      'Ctrl +',
      'Ctrl + ctrl + s',
      'Cmd + Win + H',
      'foo + s',
      'Ctrl + abc',
      'F13'
    ]) {
      expect(Chord.parse(k), isNull);
    }
    expect(Chord.parse('Ctrl + Shift + S')!.modifiers, {'ctrl', 'shift'});
    expect(Chord.parse('Alt + Tab')!.key, 'VK_TAB');
    expect(Chord.parse('Tab')!.key, 'VK_TAB');
    expect(Chord.parse('Enter')!.key, 'VK_RETURN');
    expect(Chord.parse('Win + H')!.key, 'h');
  });
  testWidgets('tap, double tap, long press and drag do not trigger each other',
      (t) async {
    final calls = <int>[];
    final c = SessionActions()..position = const Offset(.5, .5);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SessionButton(config: c, execute: calls.add, save: () {}))));
    final icon = find.byIcon(Icons.mic);
    await t.tap(icon);
    await t.pump(const Duration(milliseconds: 400));
    expect(calls, [0]);
    await t.tap(icon);
    await t.pump(const Duration(milliseconds: 80));
    await t.tap(icon);
    await t.pump(const Duration(milliseconds: 400));
    expect(calls, [0, 1]);
    await t.longPress(icon);
    await t.pumpAndSettle();
    expect(calls, [0, 1, 2]);
    await t.drag(icon, const Offset(500, 0));
    await t.pumpAndSettle();
    expect(c.dock, isTrue);
    await t.tap(find.byIcon(Icons.chevron_left));
    await t.pumpAndSettle();
    expect(c.dock, isFalse);
    expect(calls, [0, 1, 2]);
  });
  testWidgets('voice input returns only explicitly confirmed text', (t) async {
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(remoteChannel, (c) async {
      calls.add(c.method);
      return c.method == 'listen' ? true : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(remoteChannel, null));
    String? sent;
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (ctx) => Scaffold(
                body: TextButton(
                    child: const Text('open'),
                    onPressed: () async {
                      sent = await showModalBottomSheet<String>(
                          context: ctx,
                          builder: (_) => const DictationSheet(ios: true));
                    })))));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.byType(TextField));
    await t.pump();
    expect(t.testTextInput.isVisible, isFalse);
    await messenger.handlePlatformMessage(
        remoteChannel.name,
        const StandardMethodCodec()
            .encodeMethodCall(const MethodCall('partial', '你好')),
        (_) {});
    await t.pump();
    expect(find.text('你好'), findsOneWidget);
    expect(sent, isNull);
    await t.tap(find.text('停止听写'));
    await t.pump();
    expect(t.testTextInput.isVisible, isFalse);
    await t.enterText(find.byType(TextField), '你好，电脑');
    await t.tap(find.text('发送到电脑'));
    await t.pumpAndSettle();
    expect(sent, '你好，电脑');
    expect(calls, ['listen', 'stopListening']);
  });

  testWidgets(
      'denied microphone falls back to an editable draft without sending',
      (t) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        remoteChannel, (call) async => call.method == 'listen' ? false : null);
    addTearDown(() => messenger.setMockMethodCallHandler(remoteChannel, null));
    await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: DictationSheet(ios: true))));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField)).readOnly, isFalse);
    expect(t.testTextInput.isVisible, isFalse);
    expect(find.textContaining('不可用'), findsOneWidget);
    await t.tap(find.text('发送到电脑'));
    await t.pumpAndSettle();
    expect(find.byType(DictationSheet), findsOneWidget);
  });

  testWidgets('background stops microphone and drops late recognition events',
      (t) async {
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(remoteChannel, (call) async {
      calls.add(call.method);
      return call.method == 'listen' ? true : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(remoteChannel, null));
    await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: DictationSheet(ios: true))));
    await t.pumpAndSettle();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(calls, ['listen', 'stopListening']);
    expect(find.text('开始听写'), findsOneWidget);
    await messenger.handlePlatformMessage(
        remoteChannel.name,
        const StandardMethodCodec()
            .encodeMethodCall(const MethodCall('partial', 'late')),
        (_) {});
    await t.pump();
    expect(find.text('late'), findsNothing);
  });
}
