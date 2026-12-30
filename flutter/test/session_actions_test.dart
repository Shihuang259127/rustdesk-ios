import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/session_actions.dart';
import 'package:flutter_hbb/mobile/widgets/ios_voice_panel.dart' show VoiceFade;

void main() {
  test('pointer speed defaults independently and preserves manual choices', () {
    expect(SessionActions().pointerSpeed, 125);
    expect(SessionActions('{}').pointerSpeed, 125);
    expect(SessionActions('{"pointerSpeed":0}').pointerSpeed, 125);
    expect(SessionActions('{"scrollSpeed":75}').scrollSpeed, 75);
    for (final speed in [25, 100, 125, 200]) {
      final prefs = SessionActions()..pointerSpeed = speed;
      final saved = SessionActions(prefs.encode());
      expect(saved.pointerSpeed, speed);
      expect(saved.scrollSpeed, 100);
    }
  });

  test('keyboard defaults to direct and saves the local editing preference', () {
    final prefs = SessionActions('{}');
    expect(prefs.editLocally, isFalse);
    prefs.editLocally = true;
    expect(SessionActions(prefs.encode()).editLocally, isTrue);
    prefs.editLocally = false;
    expect(SessionActions(prefs.encode()).editLocally, isFalse);
  });

  testWidgets('swipe down on local actions keeps the unsent draft', (t) async {
    final draft = TextEditingController(text: '未发送');
    var visible = true;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(builder: (context, update) {
          if (!visible) return const SizedBox.shrink();
          return SizedBox(
            width: 340,
            height: 112,
            child: DictationSheet(
              ios: true,
              focusKeyboard: true,
              controller: draft,
              onCollapse: () => update(() => visible = false),
              onSubmit: (_) async => fail('Unexpected submission'),
            ),
          );
        }),
      ),
    ));
    await t.pumpAndSettle();
    final start = Offset(130, t.getCenter(find.text('发送')).dy);
    await t.dragFrom(start, const Offset(0, -50));
    await t.dragFrom(start, const Offset(0, 24));
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await t.dragFrom(start, const Offset(0, 80));
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(t.testTextInput.isVisible, isFalse);
    expect(draft.text, '未发送');
    draft.dispose();
  });

  testWidgets('local IME revisions stay on phone until explicit submission',
      (t) async {
    final draft = TextEditingController();
    final sent = <String>[];
    var landscape = false;
    Widget page(bool editing) => MaterialApp(
            home: Scaffold(
          body: editing
              ? Align(
                  alignment: Alignment.bottomCenter,
                  child: SizedBox(
                      height: landscape ? 72 : 112,
                      width: landscape ? 640 : 340,
                      child: DictationSheet(
                        ios: true,
                        focusKeyboard: true,
                        controller: draft,
                        onSubmit: (value) async {
                          await value.deliver(
                              canSend: () => true,
                              input: (text) async {
                                sent.add(text);
                              },
                              pressEnter: () async {
                                sent.add('Enter');
                              });
                          draft.clear();
                        },
                      )))
              : const SizedBox.shrink(),
        ));
    await t.pumpWidget(page(true));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '好像现现');
    await t.enterText(find.byType(TextField), '好像现在好了');
    await t.pumpWidget(page(false));
    await t.pumpWidget(page(true));
    await t.pumpAndSettle();
    expect(find.byType(VoiceFade), findsOneWidget);
    expect(draft.text, '好像现在好了');
    expect(sent, isEmpty);
    await t.tap(find.text('仅输入'));
    await t.pumpAndSettle();
    expect(sent, ['好像现在好了']);
    landscape = true;
    await t.pumpWidget(page(true));
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
    expect(find.byType(VoiceFade), findsOneWidget);
    expect(find.text('发送').hitTestable(), findsOneWidget);
    final send = t.widget<FilledButton>(find.widgetWithText(FilledButton, '发送'));
    expect(send.style!.backgroundColor!.resolve({}),
        Theme.of(t.element(find.byType(TextField))).colorScheme.primary);
    await t.enterText(find.byType(TextField), '再试试');
    await t.pump();
    await t.tap(find.text('发送'));
    await t.tap(find.text('发送'));
    await t.pumpAndSettle();
    expect(sent, ['好像现在好了', '再试试', 'Enter']);
    await t.pumpWidget(page(false));
    draft.dispose();
  });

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
  test(
      'submit inputs the final text once before Enter and checks the session again',
      () async {
    final events = <String>[];
    var connected = true;
    Future<void> send(bool enter, {bool disconnect = false}) =>
        DraftSubmission('定稿', enter: enter).deliver(
          canSend: () => connected,
          input: (text) async {
            await Future<void>.delayed(Duration.zero);
            events.add(text);
            if (disconnect) connected = false;
          },
          pressEnter: () async => events.add('Enter'),
        );
    await send(true);
    await send(false);
    await send(true, disconnect: true);
    await send(true);
    expect(events, ['定稿', 'Enter', '定稿', '定稿']);
  });

  testWidgets('keyboard revisions stay local until input only is tapped',
      (t) async {
    DraftSubmission? result;
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () async {
                      result = await showModalBottomSheet<DraftSubmission>(
                          context: context,
                          isScrollControlled: true,
                          builder: (_) => const DictationSheet(
                              ios: true, focusKeyboard: true));
                    },
                    child: const Text('open'))))));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(t.testTextInput.isVisible, isTrue);
    t.testTextInput.updateEditingValue(const TextEditingValue(
        text: '先先测试', composing: TextRange(start: 0, end: 4)));
    await t.pump();
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await t.enterText(find.byType(TextField), '先测试');
    await t.enterText(find.byType(TextField), '先测试一下。');
    expect(result, isNull);
    await t.tap(find.text('仅输入'));
    await t.pumpAndSettle();
    expect(result?.text, '先测试一下。');
    expect(result?.enter, isFalse);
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
    DraftSubmission? sent;
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (ctx) => Scaffold(
                body: TextButton(
                    child: const Text('open'),
                    onPressed: () async {
                      sent = await showModalBottomSheet<DraftSubmission>(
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
    expect(sent?.text, '修改后再发');
    expect(sent?.enter, isTrue);
    expect(calls, isNot(contains('listen')));
  });

  testWidgets('editing an existing draft stays above a changing landscape IME',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(956, 440);
    addTearDown(t.view.reset);
    final text = '这是一段需要修改的文字。' * 30;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) => TextButton(
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            constraints: const BoxConstraints(maxWidth: double.infinity),
            builder: (_) => DictationSheet(ios: true, initialDraft: text),
          ),
          child: const Text('编辑'),
        )),
      ),
    ));
    await t.tap(find.text('编辑'));
    await t.pumpAndSettle();
    final field = find.byType(TextField);
    final send = find.text('发送');
    await t.tap(field);
    await t.pumpAndSettle();
    final editor = t.state<EditableTextState>(find.byType(EditableText));
    for (final inset in [230.0, 270.0, 230.0]) {
      t.view.viewInsets = FakeViewPadding(bottom: inset);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      final rect = t.getRect(field);
      expect(rect.right, lessThan(t.getTopLeft(send).dx));
      expect(rect.center.dy, closeTo(t.getCenter(send).dy, 3));
      expect(t.getBottomRight(find.byType(FilledButton)).dy,
          lessThanOrEqualTo(440 - inset));
      expect(find.text('仅输入').hitTestable(), findsOneWidget);
      expect(find.byTooltip('取消').hitTestable(), findsOneWidget);
      expect(editor.widget.focusNode.hasFocus, isTrue);
      final controller = editor.widget.controller;
      for (final offset in [0, text.length]) {
        t.testTextInput.updateEditingValue(TextEditingValue(
          text: offset == 0 ? '改$text' : text,
          selection: TextSelection.collapsed(offset: offset),
        ));
        await t.pumpAndSettle();
        final render = editor.renderEditable;
        final caret = render.getLocalRectForCaret(controller.selection.extent);
        expect(rect.inflate(2).contains(render.localToGlobal(caret.center)),
            isTrue);
      }
    }
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    expect(t.getBottomRight(field).dy, lessThan(t.getTopLeft(send).dy));
    expect(editor.widget.controller.text, text);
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
    DraftSubmission? sent;
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (ctx) => Scaffold(
                body: TextButton(
                    child: const Text('open'),
                    onPressed: () async {
                      sent = await showModalBottomSheet<DraftSubmission>(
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
    DraftSubmission? sent;
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (ctx) => Scaffold(
                body: TextButton(
                    child: const Text('open'),
                    onPressed: () async {
                      sent = await showModalBottomSheet<DraftSubmission>(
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
    expect(sent?.text, '你好，电脑');
    expect(sent?.enter, isTrue);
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
    expect(sent?.text, '先在这里');
    expect(sent?.enter, isTrue);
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
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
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
