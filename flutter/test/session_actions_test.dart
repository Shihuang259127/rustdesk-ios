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
  test('Dock transparency defaults to 40 and saves the selected percentage',
      () {
    expect(SessionActions().dockTransparency, 40);
    for (final raw in [
      '{"dockSeconds":5}',
      '{"dockTransparency":-1}',
      '{"dockTransparency":81}',
      '{"dockTransparency":"40"}',
    ]) {
      expect(SessionActions(raw).dockTransparency, 40);
    }
    for (final percent in [0, 35, 40, 80]) {
      final settings = SessionActions()..dockTransparency = percent;
      expect(SessionActions(settings.encode()).dockTransparency, percent);
    }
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
  testWidgets('review a held draft without starting another recording',
      (t) async {
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(remoteChannel, (call) async {
      calls.add(call.method);
      return true;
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
                          isScrollControlled: true,
                          builder: (_) => const DictationSheet(
                              ios: true, initialDraft: '测试草稿'));
                    })))));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('测试草稿'), findsOneWidget);
    expect(t.testTextInput.isVisible, isFalse);
    await t.enterText(find.byType(TextField), '修改后再发');
    expect(sent, isNull);
    await t.tap(find.text('发送'));
    await t.pumpAndSettle();
    expect(sent, '修改后再发');
    expect(calls, isNot(contains('listen')));
  });

  testWidgets('the iOS editor keeps its actions above a landscape keyboard',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(568, 320);
    t.view.viewInsets = const FakeViewPadding(bottom: 216);
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
            resizeToAvoidBottomInset: false,
            body: Align(
                alignment: Alignment.bottomCenter,
                child: DictationSheet(
                    ios: true, initialDraft: '这是一段需要滚动查看的长句。' * 12)))));
    await t.tap(find.byType(TextField));
    await t.pumpAndSettle();
    expect(t.testTextInput.isVisible, isTrue);
    expect(
        t.getBottomRight(find.byType(FilledButton)).dy, lessThanOrEqualTo(104));
    expect(find.text('按住补充').hitTestable(), findsOneWidget);
    await t.enterText(find.byType(TextField), '');
    await t.pump();
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    expect(find.text('按住说话'), findsOneWidget);
  });

  testWidgets(
      'continue speaking appends to the edited draft, cancel discards it',
      (t) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(remoteChannel, (call) async => true);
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
                          builder: (_) => const DictationSheet(
                              ios: true, initialDraft: '草稿'));
                    })))));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '已改好');
    await t.tap(find.text('按住补充'));
    await t.pumpAndSettle();
    expect(find.text('松手完成'), findsNothing);
    final press = await t.startGesture(t.getCenter(find.text('按住补充')));
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();
    expect(t.testTextInput.isVisible, isFalse);
    await messenger.handlePlatformMessage(
        remoteChannel.name,
        const StandardMethodCodec()
            .encodeMethodCall(const MethodCall('partial', '的文字')),
        (_) {});
    await t.pump();
    expect(find.text('已改好的文字'), findsOneWidget);
    await press.up();
    await t.pump();
    await t.tap(find.byTooltip('取消'));
    await t.pumpAndSettle();
    expect(find.byType(DictationSheet), findsNothing);
    expect(sent, isNull);
  });

  testWidgets('voice input returns only explicitly confirmed text', (t) async {
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(remoteChannel, (c) async {
      calls.add(c.method);
      return c.method == 'listen' || c.method == 'finishListening'
          ? true
          : null;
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
    Future<TestGesture> hold() async {
      final press = await t.startGesture(t.getCenter(find.text('按住说话')));
      await t.pump(const Duration(milliseconds: 600));
      await t.pumpAndSettle();
      expect(t.testTextInput.isVisible, isFalse);
      return press;
    }

    final first = await hold();
    await messenger.handlePlatformMessage(
        remoteChannel.name,
        const StandardMethodCodec()
            .encodeMethodCall(const MethodCall('partial', '你好')),
        (_) {});
    await t.pump();
    expect(find.text('你好'), findsOneWidget);
    expect(sent, isNull);
    await first.up();
    await t.pump();
    expect(t.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
    for (final call in const [
      MethodCall('partial', '你好啊'),
      MethodCall('finished', false)
    ]) {
      await messenger.handlePlatformMessage(remoteChannel.name,
          const StandardMethodCodec().encodeMethodCall(call), (_) {});
    }
    await t.pump();
    expect(find.text('你好啊'), findsOneWidget);
    expect(sent, isNull);
    expect(t.testTextInput.isVisible, isFalse);
    await t.enterText(find.byType(TextField), '你好，电脑');
    await t.tap(find.text('发送'));
    await t.pumpAndSettle();
    expect(sent, '你好，电脑');
    expect(calls, ['listen', 'finishListening', 'stopListening']);

    sent = null;
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    Future<void> event(String type, Object value) async {
      await messenger.handlePlatformMessage(
          remoteChannel.name,
          const StandardMethodCodec().encodeMethodCall(MethodCall(type, value)),
          (_) {});
      await t.pump();
    }

    final second = await hold();
    await event('partial', '现在');
    await second.up();
    await t.pump();
    await t.tap(find.text('发送'));
    await t.pump();
    expect(sent, isNull);
    await event('partial', '先在这里');
    await event('finished', false);
    await t.pumpAndSettle();
    expect(sent, isNull);
    await t.tap(find.text('发送'));
    await t.pumpAndSettle();
    expect(sent, '先在这里');
    sent = null;
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    final third = await hold();
    await event('partial', '未完成');
    await third.up();
    await t.pump();
    await t.tap(find.text('发送'));
    await t.pump(const Duration(seconds: 2));
    expect(sent, isNull);
    expect(find.textContaining('请核对'), findsOneWidget);
    expect(t.widget<TextField>(find.byType(TextField)).readOnly, isFalse);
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
    await t.longPress(find.text('按住说话'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField)).readOnly, isFalse);
    expect(t.testTextInput.isVisible, isFalse);
    expect(find.textContaining('不可用'), findsOneWidget);
    await t.tap(find.text('发送'));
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
    final press = await t.startGesture(t.getCenter(find.text('按住说话')));
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await press.up();
    await t.pumpAndSettle();
    expect(calls, ['listen', 'stopListening']);
    expect(find.text('按住说话'), findsOneWidget);
    await messenger.handlePlatformMessage(
        remoteChannel.name,
        const StandardMethodCodec()
            .encodeMethodCall(const MethodCall('partial', 'late')),
        (_) {});
    await t.pump();
    expect(find.text('late'), findsNothing);
  });
}
