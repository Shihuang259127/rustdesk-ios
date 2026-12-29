import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/windows_touchpad.dart';
import 'package:flutter_hbb/mobile/widgets/session_actions.dart';

void main() {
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
    expect(events, ['Ctrl+Add', 'Ctrl+Subtract']);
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
