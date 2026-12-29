import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/mobile_surface.dart';
import 'package:flutter_hbb/mobile/widgets/ios_voice_panel.dart';

void main() {
  testWidgets('collapsed mic expands on tap and holds to speak without moving',
      (t) async {
    var starts = 0, releases = 0, moves = 0, expanded = 0, relocated = 0;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SessionDock(
      collapsed: true,
      position: const DockPosition(AxisDirection.left, .25),
      onPositionChanged: (_) => relocated++,
      onShow: () => expanded++,
      collapsedMicrophone: VoiceHold(
        start: () => starts++,
        move: (_) => moves++,
        cancel: () {},
        release: () => releases++,
      ),
      actions: [(icon: Icons.more_horiz, label: 'More', onTap: () {})],
    ))));
    final mic = find.byIcon(Icons.mic_none_rounded);
    expect(find.byIcon(Icons.home_rounded), findsNothing);
    final origin = t.getCenter(mic);
    final finger = await t.startGesture(origin);
    await t.pump(const Duration(milliseconds: 600));
    await finger.moveBy(const Offset(110, 0));
    await finger.up();
    await t.pumpAndSettle();
    expect([starts, releases, expanded, relocated], [1, 1, 0, 0]);
    expect(moves, greaterThan(0));
    expect(t.getCenter(mic), origin);
    await t.tap(mic);
    expect([expanded, starts], [1, 1]);
  });

  test('voice slides inward from each relocated edge', () {
    VoiceSlide slide(AxisDirection edge, Offset delta, double x) =>
        VoiceSlide.fromDrag(
            LongPressMoveUpdateDetails(
                globalPosition: Offset(x, 200), offsetFromOrigin: delta),
            const Size(800, 600),
            dockEdge: edge);
    expect(slide(AxisDirection.left, const Offset(80, 0), 120),
        VoiceSlide.discard);
    expect(
        slide(AxisDirection.left, const Offset(200, 0), 240), VoiceSlide.edit);
    expect(slide(AxisDirection.up, const Offset(0, 80), 600), VoiceSlide.edit);
    expect(slide(AxisDirection.down, const Offset(0, -80), 200),
        VoiceSlide.discard);
    expect(
        slide(AxisDirection.right, const Offset(-90, 0), 670), VoiceSlide.edit);
    expect(
        slide(AxisDirection.up, const Offset(80, 0), 500), VoiceSlide.listen);
  });

  test('Dock storage rejects invalid positions', () {
    for (final value in ['', 'up:NaN', 'left:-1', 'right:1.1', 'bad:0']) {
      expect(DockPosition.decode(value), isNull);
    }
    for (final edge in AxisDirection.values) {
      final saved = DockPosition.decode(DockPosition(edge, .27).encode())!;
      expect(saved.edge, edge);
      expect(saved.fraction, .27);
    }
  });

  testWidgets(
      'Dock moves between edges, keeps voice, taps and collapse separate',
      (t) async {
    DockPosition? saved;
    int taps = 0, voice = 0, canvas = 0;
    bool collapsed = false;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
      builder: (_, update) => Stack(fit: StackFit.expand, children: [
        GestureDetector(
            onTap: () => canvas++, behavior: HitTestBehavior.opaque),
        SessionDock(
          vertical: true,
          position: saved,
          onPositionChanged: (p) => update(() => saved = p),
          collapsed: collapsed,
          onHide: (_) => update(() => collapsed = true),
          onShow: () => update(() => collapsed = false),
          autoHideSeconds: 0,
          microphone: VoiceHold(
              start: () => voice++,
              move: (_) {},
              cancel: () {},
              release: () {}),
          microphoneIndex: 1,
          actions: [
            (
              icon: Icons.keyboard,
              label: 'keyboard',
              onTap: () {
                taps++;
              }
            ),
            (
              icon: Icons.more_horiz,
              label: 'more',
              onTap: () {
                taps++;
              }
            ),
          ],
        ),
      ]),
    ))));
    final key = find.byIcon(Icons.keyboard);
    Future<void> move(Finder item, Offset target, {bool cancel = false}) async {
      final finger = await t.startGesture(t.getCenter(item));
      await t.pump(const Duration(milliseconds: 600));
      await finger.moveTo(target);
      await t.pump();
      if (cancel) {
        await finger.cancel();
      } else {
        await finger.up();
      }
      await t.pumpAndSettle();
    }

    await move(key, const Offset(10, 400));
    expect(saved?.edge, AxisDirection.left);
    expect(t.getCenter(key).dx, lessThan(70));
    expect(t.getCenter(key).dy, closeTo(400, 2));
    expect(taps, 0);
    await t.tapAt(const Offset(35, 100));
    await t.pump();
    expect(canvas, 1);
    await move(find.byIcon(Icons.mic_none_rounded), const Offset(200, 5));
    expect(voice, 1);
    expect(saved?.edge, AxisDirection.left);
    await move(key, const Offset(300, 5));
    expect(saved?.edge, AxisDirection.up);
    expect(t.getCenter(key).dy, lessThan(70));
    await move(key, const Offset(750, 599), cancel: true);
    expect(t.getCenter(key).dy, lessThan(70));
    await t.tap(key);
    await t.pumpAndSettle();
    expect(taps, 1);
    await t.drag(key, const Offset(100, 0));
    await t.pumpAndSettle();
    final home = find.byIcon(Icons.home_rounded);
    await move(home, const Offset(610, 599));
    expect(saved?.edge, AxisDirection.up);
    expect(t.getCenter(home).dy, lessThan(70));
    await t.tap(home);
    await t.pumpAndSettle();
    expect(t.getCenter(key).dy, lessThan(70));
    await move(key, const Offset(798, 160));
    expect(saved?.edge, AxisDirection.right);
    expect(t.getCenter(key).dx, greaterThan(720));
  });
}
