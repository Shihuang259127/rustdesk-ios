import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/ios_live_dictation.dart';
import 'package:flutter_hbb/mobile/widgets/mobile_surface.dart';
import 'package:flutter_hbb/mobile/widgets/session_actions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late int id;
  late List<String> calls, sent;
  late bool allowed;
  late IosLiveDictation voice;

  Future<void> event({String? text, bool error = false, int? attempt}) async {
    final call = MethodCall(text == null ? 'liveFinished' : 'livePartial',
        {'id': attempt ?? id, 'text': text, 'error': error});
    await messenger.handlePlatformMessage(remoteChannel.name,
        const StandardMethodCodec().encodeMethodCall(call), (_) {});
  }

  setUp(() {
    calls = [];
    sent = [];
    allowed = true;
    messenger.setMockMethodCallHandler(remoteChannel, (call) async {
      calls.add(call.method);
      if (call.method == 'listen') id = call.arguments as int;
      return true;
    });
  });

  Future<DictationResult> start({Future<void> Function(String)? send}) {
    voice = IosLiveDictation(
      canSend: () => allowed,
      send: send ?? (text) async => sent.add(text),
      onChanged: () {},
    );
    addTearDown(voice.cancel);
    return voice.start();
  }

  tearDown(() {
    messenger.setMockMethodCallHandler(remoteChannel, null);
  });

  testWidgets('Dock shrinks without losing the microphone or tapping tools',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 568);
    addTearDown(t.view.reset);
    bool hidden = false, held = false, atEnd = false;
    int taps = 0, releases = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        bottomNavigationBar: StatefulBuilder(builder: (context, update) {
          return SessionDock(
            collapsed: hidden,
            onShow: () => update(() => hidden = false),
            microphone: (
              icon: Icons.mic_none_rounded,
              label: held ? 'Stop' : 'Speak',
              onTap: () => taps++,
            ),
            listeningStatus: held ? 'Listening' : null,
            atEnd: atEnd,
            onHide: (end) => update(() {
              atEnd = end;
              hidden = true;
            }),
            onHold: () => update(() => held = true),
            onRelease: () => update(() {
              releases++;
              held = false;
            }),
            actions: [
              for (final name in ['Keys', 'Enter', 'Tab', 'More'])
                (icon: Icons.keyboard, label: name, onTap: () => taps++),
            ],
          );
        }),
      ),
    ));
    final speak = find.byTooltip('Speak');
    final position = t.getCenter(speak);
    final press = await t.startGesture(position);
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();
    expect(t.getCenter(find.byTooltip('Stop')), position);
    expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
    await press.up();
    await t.pumpAndSettle();
    expect(releases, 1);
    final enter = find.byTooltip('Enter');
    expect(t.getCenter(find.byTooltip('Tab')).dx, greaterThan(position.dx));
    expect(t.getCenter(enter).dx, lessThan(position.dx));
    await t.drag(enter, const Offset(0, 65));
    await t.pumpAndSettle();
    expect(hidden, isFalse);
    final handle = find.byIcon(Icons.home_rounded);
    for (final direction in [-1.0, 1.0]) {
      final swipe = Offset(80 * direction, 0);
      await t.drag(enter, swipe);
      await t.pumpAndSettle();
      expect(handle, findsOneWidget);
      expect(
          (t.getCenter(handle).dx - position.dx) * direction, greaterThan(90));
      expect(speak, findsNothing);
      expect(enter, findsNothing);
      expect(taps, 0);
      await t.drag(handle, swipe);
      await t.pumpAndSettle();
      expect(handle, findsOneWidget);
      await t.drag(handle, -swipe);
      await t.pumpAndSettle();
      expect(t.getCenter(speak), position);
    }
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(t.getCenter(handle).dx, greaterThan(position.dx));
    await t.tap(handle);
    await t.pumpAndSettle();
    expect(enter, findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('landscape Dock separates gestures, voice and the exposed canvas',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(844, 390);
    t.view.padding = const FakeViewPadding(left: 44, right: 44, bottom: 20);
    addTearDown(t.view.reset);
    bool hidden = false, live = false, atEnd = false, paused = false;
    int canvasTaps = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
          body: Stack(fit: StackFit.expand, children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => canvasTaps++,
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          child: StatefulBuilder(builder: (context, update) {
            return SessionDock(
              vertical: true,
              collapsed: hidden,
              onShow: () => update(() => hidden = false),
              microphone: (
                icon: Icons.mic_none_rounded,
                label: live ? 'Stop' : 'Speak',
                onTap: () => update(() => live = !live),
              ),
              listeningStatus: live ? 'Listening' : null,
              atEnd: atEnd,
              paused: paused,
              onHide: (end) => update(() {
                atEnd = end;
                hidden = true;
              }),
              actions: [
                for (final label in ['Keyboard', 'Enter', 'Tab', 'More'])
                  (icon: Icons.keyboard, label: label, onTap: () {}),
              ],
            );
          }),
        ),
      ])),
    ));
    final center = t.getCenter(find.byTooltip('Tab'));
    final voice = t.getCenter(find.byTooltip('Speak'));
    expect(center.dx, inInclusiveRange(700, 800));
    expect(center.dx, voice.dx);
    expect(center.dy, greaterThan(voice.dy));
    expect(t.getCenter(find.byTooltip('Enter')).dy, lessThan(voice.dy));
    expect(t.getCenter(find.byTooltip('Keyboard')).dy, lessThan(voice.dy));
    await t.tapAt(const Offset(420, 195));
    await t.tapAt(const Offset(760, 20));
    expect(canvasTaps, 2);
    await t.dragFrom(center, const Offset(65, 0));
    await t.pumpAndSettle();
    expect(hidden, isFalse);
    await t.tapAt(voice);
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 6));
    expect(hidden, isFalse);
    paused = true;
    await t.tapAt(voice);
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 6));
    expect(hidden, isFalse);
    paused = false;
    final home = find.byIcon(Icons.home_rounded);
    for (final direction in [-1.0, 1.0]) {
      final swipe = Offset(0, 80 * direction);
      await t.dragFrom(center, swipe);
      await t.pumpAndSettle();
      expect((t.getCenter(home).dy - voice.dy) * direction, greaterThan(100));
      expect(find.byTooltip('Speak'), findsNothing);
      await t.tapAt(voice);
      await t.drag(home, -swipe);
      await t.pumpAndSettle();
      expect(find.byTooltip('Tab'), findsOneWidget);
    }
    expect(canvasTaps, 4);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the glass follows a drag and springs back without pressing keys',
      (t) async {
    int taps = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
          bottomNavigationBar: SessionDock(
        actions: [
          for (final icon in [
            Icons.keyboard,
            Icons.mouse_outlined,
            Icons.more_horiz
          ])
            (icon: icon, label: 'Action', onTap: () => taps++),
        ],
      )),
    ));
    final lens = find.byKey(const ValueKey('dock-highlight'));
    expect(lens, findsNothing);
    final rest = t.getRect(find.byType(InkWell).at(1));
    final press = await t.startGesture(rest.center);
    await t.pump();
    await t.pump(const Duration(milliseconds: 120));
    expect(t.getRect(lens).height, greaterThan(rest.height));
    for (var i = 0; i < 8; i++) {
      await press.moveBy(Offset(rest.width / 10, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(t.getRect(lens).center.dx,
        greaterThan(rest.center.dx + rest.width / 2));
    expect(t.getRect(lens).width, greaterThan(rest.width));
    await press.up();
    await t.pumpAndSettle();
    expect(lens, findsNothing);
    expect(taps, 0);
  });

  test('existing preferences default to live input and preserve opt-out', () {
    final prefs = SessionActions('{"auto":true,"k0":"Ctrl + S"}');
    expect(prefs.liveDictation, isTrue);
    prefs.liveDictation = false;
    final saved = SessionActions(prefs.encode());
    expect(saved.liveDictation, isFalse);
    expect(saved.autoPip, isTrue);
    expect(saved.keys.first, 'Ctrl + S');
  });

  testWidgets('only stable new text is typed, with no implicit key presses',
      (t) async {
    final done = start();
    await t.pump();
    await event(text: '我想去北');
    await event(text: '我想去北京');
    await event(text: '我想去北海');
    await event(text: '我想去北海');
    await t.pump();
    expect(sent, ['我想去北']);
    await t.pump(const Duration(milliseconds: 700));
    expect(sent, ['我想去北', '海']);
    await event(text: '我想去北海\n看看');
    await event();
    expect(await done, DictationResult.sent);
    expect(sent.join(), '我想去北海 看看');
    expect(calls, ['listen', 'stopListening']);
  });

  testWidgets('stop waits for final words and ordered input before completing',
      (t) async {
    final first = Completer<void>();
    final done = start(send: (text) async {
      sent.add(text);
      if (sent.length == 1) await first.future;
    });
    await t.pump();
    await event(text: 'hi 👨');
    await event(text: 'hi 👨‍👧');
    await t.pump();
    expect(sent, ['hi ']);
    final stopped = voice.finish();
    voice.finish();
    await event(text: 'hi 👨‍👧!');
    await event();
    await t.pump();
    expect(sent, ['hi ']);
    first.complete();
    expect(await stopped, DictationResult.sent);
    expect(await done, DictationResult.sent);
    expect(sent.join(), 'hi 👨‍👧!');
    expect(calls, ['listen', 'finishListening', 'stopListening']);
  });

  testWidgets('release while permission is pending ignores a late grant',
      (t) async {
    final reply = Completer<bool>();
    messenger.setMockMethodCallHandler(remoteChannel, (call) async {
      calls.add(call.method);
      if (call.method == 'listen') return reply.future;
      return null;
    });
    final done = start();
    await t.pump();
    voice.finish();
    expect(await done, DictationResult.cancelled);
    reply.complete(true);
    await t.pump();
    expect(voice.started, isFalse);
    expect(calls, ['listen', 'stopListening']);
    expect(sent, isEmpty);
  });

  testWidgets('a new attempt rejects late text and completion after reconnect',
      (t) async {
    final first = start();
    await t.pump();
    final old = id;
    await event(text: '上一段话');
    voice.cancel();
    expect(await first, DictationResult.cancelled);
    final second = start();
    await t.pump();
    await event(text: '不能发给新会话', attempt: old);
    await event(attempt: old);
    await event(text: '新会话');
    await event();
    expect(await second, DictationResult.sent);
    expect(sent, ['新会话']);
  });

  testWidgets('a send error stops the queue and blocks a pending Enter',
      (t) async {
    final done = start(send: (text) async {
      sent.add(text);
      throw StateError('session closed');
    });
    await t.pump();
    await event(text: '第一段');
    await event(text: '第一段第二段');
    await event();
    expect(await done, DictationResult.failed);
    expect(sent, ['第一段']);
  });

  testWidgets('a late revision never deletes or repeats remote text',
      (t) async {
    final done = start();
    await t.pump();
    await event(text: '现在');
    await t.pump(const Duration(milliseconds: 700));
    await event(text: '先在这里');
    await event();
    expect(await done, DictationResult.revised);
    expect(sent, ['现在']);
  });

  testWidgets('permission loss discards pending text and stale callbacks',
      (t) async {
    final done = start();
    await t.pump();
    await event(text: '上一段', attempt: id - 1);
    await event(text: '还没确认');
    allowed = false;
    await t.pump(const Duration(seconds: 1));
    expect(await done, DictationResult.cancelled);
    allowed = true;
    await event(text: '迟到的文字');
    await event();
    expect(sent, isEmpty);
  });

  testWidgets('background cancellation drops a pending final result',
      (t) async {
    final done = start();
    await t.pump();
    await event(text: '不能发送');
    voice.finish();
    voice.cancel();
    await event();
    await t.pump(const Duration(seconds: 2));
    expect(await done, DictationResult.cancelled);
    expect(sent, isEmpty);
  });

  testWidgets('an interrupted recognizer never submits the pending draft',
      (t) async {
    final done = start();
    await t.pump();
    await event(text: '未完成');
    await event(error: true);
    expect(await done, DictationResult.failed);
    expect(sent, isEmpty);
  });

  testWidgets('missing final event cannot keep the microphone running',
      (t) async {
    final done = start();
    await t.pump();
    await event(text: '到这里');
    voice.finish();
    await t.pump(const Duration(seconds: 2));
    expect(await done, DictationResult.failed);
    expect(sent, ['到这里']);
    expect(calls.last, 'stopListening');
  });
}
