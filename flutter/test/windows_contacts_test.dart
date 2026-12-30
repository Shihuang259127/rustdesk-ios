import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/mobile/widgets/windows_contacts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final events = <(int, int, Offset)>[];
  final zoom = <double>[];
  Widget surface(int display) => WindowsContacts(
        key: ValueKey(display),
        onZoom: (scale, _, __) => zoom.add(scale),
        toDesktop: (p) => p.dx < 20 ? null : p * 2 - const Offset(1920, 10),
        send: (id, phase, p) => events.add((id, phase, p)),
        child: const SizedBox.expand(),
      );
  setUp(() {
    events.clear();
    zoom.clear();
  });

  testWidgets('pinch cancels Windows contacts before moving and stays local',
      (t) async {
    await t.pumpWidget(surface(1));
    final a = await t.startGesture(const Offset(40, 30));
    final b = await t.startGesture(const Offset(80, 30));
    await a.moveBy(const Offset(-6, 0));
    await b.moveBy(const Offset(6, 0));
    await b.moveBy(const Offset(-12, 0));
    await a.up();
    await b.moveBy(const Offset(12, 0));
    await b.up();
    expect(zoom, [52 / 40, 40 / 52]);
    expect(events.map((e) => e.$2), [1, 1, 0]);
  });

  testWidgets('independent contacts keep IDs and signed desktop coordinates',
      (t) async {
    await t.pumpWidget(surface(1));
    await t.tapAt(const Offset(10, 30));
    expect(events, isEmpty);
    final a = await t.startGesture(const Offset(40, 30));
    final b = await t.startGesture(const Offset(80, 30));
    await a.moveBy(const Offset(0, 10));
    await b.moveBy(const Offset(0, 10));
    await a.up();
    await b.moveBy(const Offset(10, 0));
    await b.up();
    expect(events, [
      (1, 1, const Offset(-1840, 50)),
      (2, 1, const Offset(-1760, 50)),
      (1, 2, const Offset(-1840, 70)),
      (2, 2, const Offset(-1760, 70)),
      (1, 3, const Offset(-1840, 70)),
      (2, 2, const Offset(-1740, 70)),
      (2, 3, const Offset(-1740, 70)),
    ]);
  });

  testWidgets('cancel, leaving the desktop and changing displays release all',
      (t) async {
    await t.pumpWidget(surface(1));
    for (var i = 0; i < 3; i++) {
      events.clear();
      final a = await t.startGesture(const Offset(50, 30));
      final b = await t.startGesture(const Offset(90, 30));
      if (i == 0) {
        await a.cancel();
      } else if (i == 1) {
        await a.moveTo(const Offset(10, 30));
        await a.up();
      } else {
        await t.pumpWidget(surface(2));
        await a.up();
      }
      await b.up();
      expect(events.map((e) => e.$2), [1, 1, 0]);
    }
  });
}
