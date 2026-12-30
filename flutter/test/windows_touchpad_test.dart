import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/windows_touchpad.dart';
import 'package:flutter_hbb/mobile/widgets/session_actions.dart';

void main() {
  testWidgets('pointer gain follows swipe speed and resets between gestures',
      (t) async {
    final moves = <Offset>[];
    await t.pumpWidget(WindowsTouchpad(
      onMove: moves.add,
      onScroll: (_) => fail('unexpected scroll'),
      onClick: (_) => fail('unexpected click'),
      onDrag: (_) => fail('unexpected drag'),
      onChord: (_) => fail('unexpected chord'),
      child: const SizedBox.expand(),
    ));
    for (final ms in [10, 50, 250, 0]) {
      final finger = await t.startGesture(const Offset(120, 150));
      await finger.moveBy(const Offset(20, 0),
          timeStamp: Duration(milliseconds: ms));
      await finger.up();
    }
    expect(moves.map((d) => d.dx), [34, 20, 11, 20]);
  });

  testWidgets(
      'touch scrolls at contact, holds for right click or drag, pans with two fingers',
      (t) async {
    final events = <String>[];
    const p = Offset(120, 150);
    await t.pumpWidget(MaterialApp(
      home: WindowsTouchpad(
        pointAt: (position) {
          if (position.dx < 50) return false;
          events.add('point ${position.dx}');
          return true;
        },
        onMove: (_) => events.add('pan'),
        onZoom: (scale, _, __) => events.add('zoom $scale'),
        onScroll: (delta) => events.add('scroll ${delta.dx} ${delta.dy}'),
        onClick: (right) => events.add(right ? 'right' : 'left'),
        onDrag: (down) => events.add(down ? 'down' : 'up'),
        onChord: events.add,
        child: const SizedBox.expand(),
      ),
    ));
    await t.tapAt(const Offset(20, 150));
    await t.tapAt(p);
    await t.tapAt(p);
    final pan = await t.startGesture(p);
    await pan.moveBy(const Offset(24, 0));
    await pan.up();
    expect(events, [
      'point 120.0', 'left', 'point 120.0', 'left',
      'point 120.0', 'scroll 24.0 0.0',
    ]);
    events.clear();
    final hold = await t.startGesture(p);
    await t.pump(const Duration(milliseconds: 500));
    await hold.up();
    expect(events, ['point 120.0', 'right']);
    events.clear();
    await t.dragFrom(const Offset(15, 150), const Offset(0, 80));
    expect(events, isEmpty);
    events.clear();
    final drag = await t.startGesture(p);
    await t.pump(const Duration(milliseconds: 500));
    await drag.moveBy(const Offset(30, 0));
    await drag.cancel();
    expect(events, ['point 120.0', 'down', 'point 150.0', 'up']);

    Future<void> pair(Offset a, Offset b) async {
      events.clear();
      final first = await t.startGesture(p);
      final second = await t.startGesture(p + const Offset(60, 0));
      await first.moveBy(a);
      await second.moveBy(b);
      await first.up();
      await second.up();
    }

    await pair(Offset.zero, Offset.zero);
    expect(events, ['point 150.0', 'right']);
    await pair(const Offset(-15, 0), const Offset(15, 0));
    expect(events, ['zoom 1.5']);
    for (final d in [const Offset(24, 0), const Offset(0, -24)]) {
      await pair(d, d);
      expect(events, ['pan']);
    }
  });

  testWidgets('controller separates clicks, drag, scroll, pinch and swipes',
      (t) async {
    final events = <String>[];
    await t.pumpWidget(MaterialApp(
        home: WindowsTouchpad(
      onMove: (_) => events.add('move'),
      onScroll: (d) => events.add('scroll ${d.dx} ${d.dy}'),
      onClick: (r) => events.add(r ? 'right' : 'click'),
      onDrag: (down) => events.add(down ? 'down' : 'up'),
      onChord: events.add,
      child: const SizedBox.expand(),
    )));
    const p = Offset(140, 150);
    await t.tapAt(p);
    await t.tapAt(p);
    expect(events, ['click', 'click']);
    events.clear();
    await t.tapAt(p);
    final drag = await t.startGesture(p);
    await drag.moveBy(const Offset(20, 0));
    await drag.cancel();
    expect(events, ['click', 'down', 'move', 'up']);
    events.clear();
    Future<List<TestGesture>> start(int count) async => [
          for (var i = 0; i < count; i++)
            await t.startGesture(p + Offset(60.0 * i, 0))
        ];
    Future<void> finish(List<TestGesture> fingers) async {
      for (final finger in fingers) {
        await finger.up();
      }
    }

    await finish(await start(2));
    expect(events, ['right']);
    events.clear();
    final two = await start(2);
    for (final finger in two) {
      await finger.moveBy(const Offset(0, 16));
    }
    await two.first.up();
    await two.last.moveBy(const Offset(50, 0));
    await two.last.up();
    expect(events, ['scroll 0.0 16.0']);
    events.clear();
    final fast = await start(2);
    await fast.first.moveBy(const Offset(-40, 0));
    expect(events, isEmpty);
    await fast.last.moveBy(const Offset(-40, 0));
    await finish(fast);
    expect(events, ['scroll -40.0 0.0']);
    events.clear();
    final pinch = await start(2);
    await pinch.first.moveBy(const Offset(-12, 0));
    await pinch.last.moveBy(const Offset(12, 0));
    await pinch.first.moveBy(const Offset(22, 0));
    await finish(pinch);
    expect(events, isEmpty);
    for (final (count, delta, chord) in [
      (3, const Offset(0, -70), 'Win+Tab'),
      (3, const Offset(0, 70), 'Win+D'),
      (3, const Offset(-70, 0), 'Alt+Tab'),
      (3, const Offset(70, 0), 'Alt+Shift+Tab'),
      (4, const Offset(-70, 0), 'Win+Ctrl+Right'),
      (4, const Offset(70, 0), 'Win+Ctrl+Left'),
    ]) {
      events.clear();
      final fingers = await start(count);
      for (var i = 0; i < 2; i++) {
        for (final finger in fingers) {
          await finger.moveBy(delta);
        }
      }
      await finish(fingers);
      expect(events, [chord]);
      expect(Chord.parse(chord), isNotNull);
    }
    events.clear();
    await t.tapAt(p);
    final hold = await t.startGesture(p);
    await hold.moveBy(const Offset(15, 0));
    await t.pumpWidget(const SizedBox.shrink());
    expect(events, ['click', 'down', 'move', 'up']);
    await hold.up();
  });
}
