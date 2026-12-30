import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/ios_live_dictation.dart';
import 'package:flutter_hbb/mobile/widgets/ios_voice_panel.dart';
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

  Future<DictationResult> start(
      {bool review = false,
      Future<void> Function(String)? send}) {
    voice = IosLiveDictation(
      canSend: () => allowed,
      review: review,
      send: send ?? (text) async => sent.add(text),
      onChanged: () {},
    );
    addTearDown(voice.cancel);
    return voice.start();
  }

  tearDown(() {
    messenger.setMockMethodCallHandler(remoteChannel, null);
  });

  Future<void> qwenFinished(String text, {bool error = false}) async {
    await messenger.handlePlatformMessage(
        remoteChannel.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall(
            'liveFinished', {'id': id, 'text': text, 'error': error})),
        (_) {});
  }

  testWidgets('Offline recognition can finish after the Apple callback deadline', (t) async {
    final done = start();
    await t.pump();
    await messenger.handlePlatformMessage(
        remoteChannel.name,
        const StandardMethodCodec().encodeMethodCall(
            MethodCall('offlineStarted', {'id': id})),
        (_) {});
    unawaited(voice.finish());
    await t.pump(const Duration(seconds: 3));
    await qwenFinished('千问');
    await t.pump();
    expect(await done, DictationResult.sent);
    expect(sent, ['千问']);
  });

  testWidgets('Apple previews locally and only the offline final is sent',
      (t) async {
    final done = start();
    await t.pump();
    await messenger.handlePlatformMessage(
        remoteChannel.name,
        const StandardMethodCodec().encodeMethodCall(
            MethodCall('offlineStarted', {'id': id})), (_) {});
    await t.pumpWidget(MaterialApp(home: IosVoicePanel(
        slide: VoiceSlide.listen, level: voice.level, transcript: voice.transcript,
        started: true, finishing: false)));
    await event(text: '实时转转');
    await t.pump();
    expect(find.text('实时转转'), findsOneWidget);
    expect(sent, isEmpty);
    await event(text: '实时转写');
    await t.pump();
    expect(find.text('实时转写'), findsOneWidget);
    expect(sent, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
    unawaited(voice.finish());
    await qwenFinished('实时转写。');
    await event(text: '迟到的预览');
    await qwenFinished('重复回调');
    expect(await done, DictationResult.sent);
    expect(sent, ['实时转写。']);
  });

  for (final scenario in ['empty', 'error', 'timeout', 'discard', 'edit']) {
    testWidgets('Offline $scenario never sends the Apple preview', (t) async {
      final done = start();
      await t.pump();
      await messenger.handlePlatformMessage(
          remoteChannel.name,
          const StandardMethodCodec().encodeMethodCall(
              MethodCall('offlineStarted', {'id': id})),
          (_) {});
      await event(text: '苹果草稿');
      unawaited(voice.finish(
          edit: scenario == 'edit', discard: scenario == 'discard'));
      if (scenario == 'timeout') {
        await t.pump(const Duration(seconds: 46));
      }
      await qwenFinished(scenario == 'empty' ? ' ' : '千问定稿',
          error: scenario == 'error');
      expect(sent, isEmpty);
      if (scenario == 'edit') {
        expect(await done, DictationResult.draft);
        expect(voice.draft, '千问定稿');
      } else if (scenario == 'discard') {
        expect(await done, DictationResult.discarded);
      } else {
        expect(await done, DictationResult.failed);
      }
    });
  }

  testWidgets('Dock tap opens input and holding only sends the final text on release', (t) async {
    var taps = 0;
    voice = IosLiveDictation(
        review: false, canSend: () => true, onChanged: () {},
        send: (text) async => sent.add(text));
    addTearDown(voice.cancel);
    late Future<DictationResult> done;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SessionDock(
      autoHideSeconds: 0,
      actions: [(icon: Icons.keyboard, label: 'Key', onTap: () {})],
      microphone: VoiceHold(onTap: () => taps++, start: () => done = voice.start(),
        release: () => voice.finish(), move: (_) {}, cancel: voice.cancel),
    ))));
    final mic = find.byIcon(Icons.mic_none_rounded);
    await t.tap(mic);
    await t.pumpAndSettle();
    expect(taps, 1);
    final press = await t.startGesture(t.getCenter(mic));
    await t.pump(const Duration(milliseconds: 600));
    await t.pump();
    await event(text: '你好好');
    await t.pump();
    expect(sent, isEmpty);
    await press.up();
    await t.pump();
    await event(text: '你好。');
    await event();
    expect(await done, DictationResult.sent);
    expect(sent, ['你好。']);
    expect(taps, 1);
    await t.pumpAndSettle();
  });

  testWidgets('a held draft keeps revisions private until the final result',
      (t) async {
    final done = start(review: true);
    await t.pump();
    await event(text: '现在');
    await t.pump(const Duration(seconds: 2));
    await event(text: '先在这里');
    expect(voice.draft, '先在这里');
    voice.finish();
    await event(text: '先在这里。\n');
    await event();
    expect(await done, DictationResult.draft);
    expect(voice.draft, '先在这里。 ');
    expect(calls, ['listen', 'finishListening', 'stopListening']);
    expect(sent, isEmpty);
  });

  testWidgets('a draft can be discarded after silence, ignoring stale levels',
      (t) async {
    final done = start(review: true);
    await t.pump();
    for (final token in [id - 1, id]) {
      await messenger.handlePlatformMessage(
          remoteChannel.name,
          const StandardMethodCodec().encodeMethodCall(
              MethodCall('liveLevel', {'id': token, 'level': .76})),
          (_) {});
      expect(voice.level.value, token == id ? .76 : 0);
    }
    await event(text: '只在手机上');
    await event();
    expect(voice.level.value, 0);
    voice.cancel();
    await event(text: '迟到的文字');
    expect(await done, DictationResult.cancelled);
    expect(voice.draft, isEmpty);
    expect(sent, isEmpty);
  });

  testWidgets('an interruption preserves the choice to edit until release',
      (t) async {
    final done = start(review: true);
    await t.pump();
    await event(text: '还没说完');
    await event(error: true);
    expect(voice.ended, isTrue);
    expect(calls, ['listen']);
    voice.finish();
    expect(await done, DictationResult.draft);
    expect(voice.draft, '还没说完');
    expect(sent, isEmpty);
  });

  testWidgets('a held draft is lost when control permission is revoked',
      (t) async {
    final done = start(review: true);
    await t.pump();
    await event(text: '临时文字');
    allowed = false;
    voice.finish();
    expect(await done, DictationResult.cancelled);
    expect(voice.draft, isEmpty);
    expect(sent, isEmpty);
  });

  testWidgets('the Dock retains the gesture through slide, return and cancel',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    final level = ValueNotifier<double>(.4);
    addTearDown(level.dispose);
    var slide = VoiceSlide.listen;
    var held = false;
    final releases = <VoiceSlide>[];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: StatefulBuilder(builder: (context, update) {
        return Stack(fit: StackFit.expand, children: [
          Align(
              alignment: Alignment.bottomCenter,
              child: SessionDock(
                actions: [(icon: Icons.keyboard, label: 'Keys', onTap: () {})],
                microphone: VoiceHold(
                  start: () => update(() => held = true),
                  move: (details) => update(() => slide =
                      VoiceSlide.fromDrag(details, MediaQuery.sizeOf(context))),
                  cancel: () => update(() => held = false),
                  release: () => update(() {
                    held = false;
                    releases.add(slide);
                  }),
                ),
              )),
          if (held)
            IosVoicePanel(
                slide: slide, level: level, started: true, finishing: false),
        ]);
      })),
    ));
    for (final cancel in [false, true]) {
      final press =
          await t.startGesture(t.getCenter(find.byTooltip('Hold to talk')));
      await t.pump(const Duration(milliseconds: 600));
      await t.pump();
      expect(find.text('Release to finish · Slide up for options'),
          findsOneWidget);
      await press.moveBy(const Offset(0, -80));
      await t.pump();
      expect(find.text('Release to discard'), findsOneWidget);
      await press.moveBy(const Offset(85, 0));
      await t.pump();
      expect(find.text('Release to edit'), findsOneWidget);
      await press.moveBy(const Offset(-85, 80));
      await t.pump();
      expect(slide, VoiceSlide.listen);
      if (cancel) {
        await press.cancel();
      } else {
        await press.up();
      }
      await t.pumpAndSettle();
      expect(find.byType(IosVoicePanel), findsNothing);
    }
    expect(releases, [VoiceSlide.listen]);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('voice feedback stays compact and leaves the Dock clear',
      (t) async {
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final level = ValueNotifier<double>(1);
    addTearDown(level.dispose);
    for (final size in [const Size(440, 956), const Size(956, 440)]) {
      t.view.physicalSize = size;
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: IosVoicePanel(
                  slide: VoiceSlide.listen,
                  level: level,
                  started: true,
                  finishing: false))));
      await t.pumpAndSettle();
      final box = t.getRect(find.byKey(const ValueKey('voice-feedback')));
      expect(box.size, const Size(240, 88));
      if (size.width > size.height) {
        expect(size.width - box.right, 76);
      } else {
        expect(size.height - box.bottom, 76);
      }
    }
  });

  test('landscape slide targets follow the right-aligned panel', () {
    VoiceSlide at(double x) => VoiceSlide.fromDrag(
        LongPressMoveUpdateDetails(
            globalPosition: Offset(x, 190),
            offsetFromOrigin: Offset(x - 755, 0)),
        const Size(844, 390));
    expect(at(750), VoiceSlide.listen);
    expect(at(680), VoiceSlide.edit);
    expect(at(530), VoiceSlide.discard);
  });

  testWidgets('Dock timer can be disabled or changed while visible', (t) async {
    var hidden = 0;
    Widget dock(int seconds) => MaterialApp(
          home: Scaffold(
            bottomNavigationBar: SessionDock(
              autoHideSeconds: seconds,
              onHide: (_) => hidden++,
              actions: [(icon: Icons.keyboard, label: 'Keys', onTap: () {})],
            ),
          ),
        );
    await t.pumpWidget(dock(5));
    await t.pump(const Duration(seconds: 4));
    await t.pumpWidget(dock(0));
    await t.pump(const Duration(minutes: 1));
    expect(hidden, 0);
    await t.pumpWidget(dock(10));
    await t.pump(const Duration(seconds: 9));
    expect(hidden, 0);
    await t.pump(const Duration(seconds: 1));
    expect(hidden, 1);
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
            microphone: VoiceHold(
              start: () => update(() => held = true),
              move: (_) {},
              cancel: () => update(() => held = false),
              release: () => update(() {
                releases++;
                held = false;
              }),
            ),
            listeningStatus: held ? 'Listening' : null,
            atEnd: atEnd,
            onHide: (end) => update(() {
              atEnd = end;
              hidden = true;
            }),
            actions: [
              for (final name in ['Keys', 'Enter', 'Tab', 'More'])
                (icon: Icons.keyboard, label: name, onTap: () => taps++),
            ],
          );
        }),
      ),
    ));
    final speak = find.byTooltip('Hold to talk');
    final position = t.getCenter(speak);
    await t.tap(speak);
    await t.pumpAndSettle();
    expect(held, isFalse);
    expect(releases, 0);
    final press = await t.startGesture(position);
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();
    expect(t.getCenter(find.byTooltip('Hold to talk')), position);
    expect(find.byIcon(Icons.graphic_eq_rounded), findsOneWidget);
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
              microphone: VoiceHold(
                start: () => update(() => live = true),
                release: () => update(() => live = false),
                cancel: () => update(() => live = false),
                move: (_) {},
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
    final voice = t.getCenter(find.byTooltip('Hold to talk'));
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
    final hold = await t.startGesture(voice);
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 6));
    expect(live, isTrue);
    expect(hidden, isFalse);
    paused = true;
    await hold.up();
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
      expect(find.byTooltip('Hold to talk'), findsNothing);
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

  test('legacy live preferences do not override local review or Dock settings', () {
    final prefs = SessionActions('{"auto":true,"k0":"Ctrl + S"}');
    expect(SessionActions('{"liveDictation":true}').encode(),
        isNot(contains('liveDictation')));
    expect(prefs.dockAutoHide, isTrue);
    expect(prefs.dockSeconds, 5);
    expect(SessionActions('{"dockSeconds":-2}').dockSeconds, 5);
    prefs.dockAutoHide = false;
    prefs.dockSeconds = 15;
    final saved = SessionActions(prefs.encode());
    expect(saved.dockAutoHide, isFalse);
    expect(saved.dockSeconds, 15);
    expect(saved.autoPip, isTrue);
    expect(saved.keys.first, 'Ctrl + S');
  });

  testWidgets(
      'hold previews locally and release sends one phrase without Enter',
      (t) async {
    final done = start();
    await t.pump();
    await event(text: '我想');
    await t.pump();
    expect(sent, isEmpty);
    await event(text: '我想去北京');
    await t.pump();
    await event(text: '我想去北京');
    voice.finish();
    await event(text: '我想去北海\n看看');
    await event();
    expect(await done, DictationResult.sent);
    expect(sent, ['我想去北海 看看']);
    expect(calls, ['listen', 'finishListening', 'stopListening']);
  });

  testWidgets('edit keeps the final words locally without remote writes',
      (t) async {
    final done = start();
    await t.pump();
    await event(text: '你好👨‍👧');
    await t.pump();
    expect(sent, isEmpty);
    voice.finish(edit: true);
    await event(text: '你好，明天见。');
    await event();
    expect(await done, DictationResult.draft);
    expect(voice.draft, '你好，明天见。');
    expect(sent, isEmpty);
  });

  testWidgets('discard skips all remote writes even on repeated release',
      (t) async {
    final done = start();
    await t.pump();
    await event(text: '去北京');
    voice.finish(discard: true);
    voice.finish();
    await event();
    expect(await done, DictationResult.discarded);
    expect(calls, ['listen', 'stopListening']);
    expect(sent, isEmpty);
    expect(voice.draft, isEmpty);
  });

  testWidgets('permission loss between release and final text cancels submission',
      (t) async {
    final done = start();
    await t.pump();
    await event(text: '临时文字');
    voice.finish();
    allowed = false;
    await event();
    expect(await done, DictationResult.cancelled);
    expect(sent, isEmpty);
  });

  testWidgets('duplicate finishes cannot repeat a pending final insert',
      (t) async {
    final first = Completer<void>();
    final done = start(send: (text) async {
      sent.add(text);
      await first.future;
    });
    await t.pump();
    await event(text: 'hi 👨');
    await t.pump();
    await event(text: 'hi 👨‍👧');
    final stopped = voice.finish();
    voice.finish();
    await event(text: 'hi 👨‍👧!');
    await event();
    await t.pump();
    expect(sent, ['hi 👨‍👧!']);
    voice.finish();
    await event();
    first.complete();
    expect(await stopped, DictationResult.sent);
    expect(await done, DictationResult.sent);
    expect(sent, ['hi 👨‍👧!']);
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
    await t.pump();
    voice.cancel();
    expect(await first, DictationResult.cancelled);
    final second = start();
    await t.pump();
    await event(text: '不能发给新会话', attempt: old);
    await event(attempt: old);
    await event(text: '新会话');
    voice.finish();
    await event();
    expect(await second, DictationResult.sent);
    expect(sent, ['新会话']);
  });

  testWidgets('a failed final write is not retried',
      (t) async {
    final done = start(send: (text) async {
      sent.add(text);
      throw StateError('session closed');
    });
    await t.pump();
    await event(text: '第一段第二');
    voice.finish();
    await event();
    await t.pump();
    expect(await done, DictationResult.failed);
    expect(sent, ['第一段第二']);
  });

  testWidgets('silence and revisions wait for release before sending',
      (t) async {
    final done = start();
    await t.pump();
    await event(text: '请现在');
    await t.pump();
    await event(text: '请先在这里');
    await t.pump();
    await event();
    expect(voice.ended, isTrue);
    expect(sent, isEmpty);
    voice.finish();
    expect(await done, DictationResult.sent);
    expect(sent, ['请先在这里']);
  });

  testWidgets('permission loss drops pending text and stale callbacks',
      (t) async {
    final done = start();
    await t.pump();
    await event(text: '上一段', attempt: id - 1);
    allowed = false;
    await event(text: '还没确认');
    expect(await done, DictationResult.cancelled);
    allowed = true;
    await event(text: '迟到的文字');
    await event();
    expect(sent, isEmpty);
  });

  testWidgets(
      'background cancellation cannot backspace or submit pending edits',
      (t) async {
    final done = start();
    await t.pump();
    await event(text: '已经输入');
    await t.pump();
    voice.finish();
    voice.cancel();
    await event(text: '不能发送');
    await event();
    await t.pump(const Duration(seconds: 2));
    expect(await done, DictationResult.cancelled);
    expect(sent, isEmpty);
  });

  testWidgets('an interrupted recognizer does not invent a rollback',
      (t) async {
    final done = start();
    await t.pump();
    await event(text: '未完成');
    await event(error: true);
    voice.finish();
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
    expect(sent, isEmpty);
    expect(calls.last, 'stopListening');
  });
}
