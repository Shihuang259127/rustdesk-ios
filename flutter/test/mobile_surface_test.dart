import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/mobile_surface.dart';
import 'package:flutter_hbb/mobile/widgets/ios_shortcuts.dart';
import 'package:flutter_hbb/mobile/widgets/session_actions.dart';

void main() {
  testWidgets(
      'viewer isolates taps, separates scrolling from pinch and exits locally',
      (t) async {
    var taps = 0, exits = 0, zooms = 0;
    var scroll = Offset.zero;
    Widget viewer(bool browse) => MaterialApp(
            home: Scaffold(
                body: SessionViewer(
          onExit: () => exits++,
          onScroll: browse ? (d) => scroll += d : null,
          onZoom: browse ? (scale, focus, delta) => zooms++ : null,
          child: GestureDetector(
              onTap: () => taps++,
              child: const ColoredBox(color: Colors.black)),
        )));
    await t.pumpWidget(viewer(true));
    await t.dragFrom(const Offset(150, 150), const Offset(0, 100));
    expect(scroll.dy, greaterThan(0));
    final moved = scroll;
    final a = await t.startGesture(const Offset(150, 200));
    final b = await t.startGesture(const Offset(250, 200));
    await b.moveBy(const Offset(60, 0));
    await b.moveBy(const Offset(40, 0));
    await b.up();
    await a.up();
    expect(zooms, greaterThan(0));
    expect(scroll, moved);
    await t.pumpWidget(viewer(false));
    await t.dragFrom(const Offset(150, 150), const Offset(0, 100));
    expect(scroll, moved);
    await t.tapAt(const Offset(100, 100));
    await t.pump();
    expect(taps, 0);
    await t.tap(find.text('Exit mode'));
    expect(exits, 1);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('desktop uses saved position and ignores long drags', (t) async {
    var taps = 0;
    await t.pumpWidget(MaterialApp(
        home: CanvasQuickButtons(
            label: 'Lock',
            locked: false,
            onLock: () => taps++,
            positions: const {'@lock': Offset(1, .2)})));
    final lock = find.bySemanticsLabel('Lock');
    final before = t.getCenter(lock);
    expect(before.dx, greaterThan(400));
    final gesture = await t.startGesture(before);
    await t.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(-500, 120));
    await gesture.up();
    await t.pumpAndSettle();
    expect(t.getCenter(lock), before);
    expect(taps, 0);
    await t.tap(lock);
    expect(taps, 1);
  });

  testWidgets('hold to sort, snap and restore buttons without sending a tap',
      (t) async {
    var book = IosShortcuts()..showOnDesktop('Windows', 'copy', true);
    var taps = 0;
    var orientation = Orientation.landscape;
    late StateSetter refresh;
    await t.pumpWidget(MaterialApp(
        home: Center(
            child: SizedBox(
                width: 500,
                height: 300,
                child: StatefulBuilder(builder: (_, update) {
                  refresh = update;
                  return CanvasQuickButtons(
                      label: 'Lock',
                      locked: true,
                      onLock: () => taps++,
                      onFit: () => taps++,
                      positions: book.layout('Windows', orientation),
                      onMove: (value) => update(
                          () => book.setLayout('Windows', orientation, value)),
                      shortcuts: [
                        (
                          id: 'copy',
                          name: 'C',
                          hint: 'Copy',
                          onTap: () => taps++
                        )
                      ]);
                })))));
    final lock = find.bySemanticsLabel('Lock');
    final fit = find.bySemanticsLabel('Fit window');
    final copy = find.bySemanticsLabel('Copy');
    final original = t.getCenter(lock);
    Future<void> move(Finder finder, Offset target) async {
      final press = await t.startGesture(t.getCenter(finder));
      await t.pump(const Duration(milliseconds: 600));
      await press.moveTo(target);
      await t.pump();
      await press.up();
      await t.pumpAndSettle();
    }

    await move(copy, original);
    expect(t.getCenter(copy).dy, lessThan(t.getCenter(lock).dy));
    expect(t.getRect(copy).overlaps(t.getRect(lock)), isFalse);
    await move(lock, original + const Offset(410, -80));
    final right = t.getCenter(lock);
    expect(right.dx - original.dx, 440);
    expect(right.dy, lessThan(original.dy));
    await move(fit, right);
    expect(t.getCenter(fit).dx, right.dx);
    expect(t.getRect(fit).overlaps(t.getRect(lock)), isFalse);
    expect(taps, 0);
    final saved = t.getCenter(lock);
    refresh(() {
      book = IosShortcuts(book.encode());
      orientation = Orientation.portrait;
    });
    await t.pump();
    expect(t.getCenter(lock), original);
    expect(book.layout('Mac OS', Orientation.landscape), isEmpty);
    refresh(() => orientation = Orientation.landscape);
    await t.pump();
    expect(t.getCenter(lock), saved);
    await t.tap(lock);
    expect(taps, 1);
    refresh(() => book.resetLayout('Windows'));
    await t.pump();
    expect(t.getCenter(lock), original);
    expect(book.desktop('Windows'), {'copy'});
  });

  testWidgets('left desktop shortcuts scroll in a short locked canvas',
      (t) async {
    final pressed = <int>[];
    await t.pumpWidget(MaterialApp(
        home: Center(
            child: SizedBox(
                height: 144,
                width: 320,
                child: CanvasQuickButtons(
                    label: 'Lock',
                    locked: true,
                    onLock: () {},
                    onFit: () {},
                    shortcuts: [
                      for (var i = 0; i < 5; i++)
                        (
                          id: 'F$i',
                          name: 'F$i',
                          hint: 'Key $i',
                          onTap: () => pressed.add(i)
                        )
                    ])))));
    expect(t.getCenter(find.text('F0')).dx,
        t.getCenter(find.bySemanticsLabel('Lock')).dx);
    await t.tap(find.text('F0'));
    await t.drag(find.text('F0'), const Offset(0, -230));
    await t.pumpAndSettle();
    await t.tap(find.text('F4'));
    expect(pressed, [0, 4]);
  });

  testWidgets('Dock tint is independent of icons, orientation and collapse',
      (tester) async {
    for (final vertical in [false, true]) {
      for (final collapsed in [false, true]) {
        for (final percent in [0, 40, 80]) {
          await tester.pumpWidget(MaterialApp(
            theme: vertical ? ThemeData.dark() : ThemeData.light(),
            home: Scaffold(
              body: SessionDock(
                backgroundTransparency: percent,
                vertical: vertical,
                collapsed: collapsed,
                actions: [
                  (icon: Icons.keyboard, label: 'Keyboard', onTap: () {})
                ],
              ),
            ),
          ));
          await tester.pumpAndSettle();
          final blur =
              tester.widget<BackdropFilter>(find.byType(BackdropFilter));
          final tint = (blur.child as DecoratedBox).decoration as BoxDecoration;
          final colors = (tint.gradient as LinearGradient).colors;
          expect(colors.map((color) => color.alpha),
              everyElement((255 * (1 - percent / 100)).round()));
          final icon =
              find.byIcon(collapsed ? Icons.home_rounded : Icons.keyboard);
          expect(tester.widget<Icon>(icon).color!.alpha, 255);
          expect(tester.takeException(), isNull);
        }
      }
    }
  });

  testWidgets(
      'canvas lock intercepts its own taps only and stays inside the safe area',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(844, 390);
    tester.view.padding = const FakeViewPadding(left: 44, bottom: 20);
    addTearDown(tester.view.reset);
    var taps = 0;
    var locked = false;
    await tester.pumpWidget(MaterialApp(
      home: Stack(fit: StackFit.expand, children: [
        GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => taps++),
        StatefulBuilder(
            builder: (_, refresh) => CanvasQuickButtons(
                label: 'Lock canvas',
                locked: locked,
                onLock: () => refresh(() => locked = !locked))),
      ]),
    ));
    final button = find.bySemanticsLabel('Lock canvas');
    final rect = tester.getRect(button);
    expect(rect.left, greaterThanOrEqualTo(44));
    expect(rect.shortestSide, greaterThanOrEqualTo(44));
    await tester.tapAt(rect.topLeft + const Offset(2, 2));
    await tester.pumpAndSettle();
    final lockedIcon = find.byIcon(Icons.lock_outlined);
    expect(lockedIcon, findsOneWidget);
    final glyph = tester.widget<Icon>(lockedIcon);
    expect(glyph.color!.opacity, lessThan(1));
    expect(tester.getRect(button), rect);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.lock_open_outlined), findsOneWidget);
    expect(taps, 0);
    await tester.tapAt(rect.centerRight + const Offset(4, 0));
    expect(taps, 1);
  });

  testWidgets('fit and lock buttons have separate touch targets',
      (tester) async {
    final pressed = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 660,
          height: 150,
          child: CanvasQuickButtons(
            label: 'Lock',
            locked: true,
            onLock: () => pressed.add('lock'),
            onFit: () => pressed.add('fit'),
          ),
        ),
      ),
    ));
    final lock = find.bySemanticsLabel('Lock');
    final fit = find.bySemanticsLabel('Fit window');
    final lockRect = tester.getRect(lock);
    final fitRect = tester.getRect(fit);
    expect(lockRect.size, const Size.square(48));
    expect(fitRect.size, lockRect.size);
    expect(fitRect.center.dx, lockRect.center.dx);
    expect(fitRect.overlaps(lockRect), isFalse);
    expect(
        find.descendant(
            of: find.byType(CanvasQuickButtons),
            matching: find.byType(DecoratedBox)),
        findsNothing);
    await tester.tap(fit);
    await tester.tap(lock);
    expect(pressed, ['fit', 'lock']);
  });

  testWidgets(
      'fit can be shown alone in a short viewport without a hidden lock target',
      (tester) async {
    var fits = 0;
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 320,
          height: 64,
          child: CanvasQuickButtons(
            label: 'Lock',
            locked: true,
            onFit: () => fits++,
          ),
        ),
      ),
    ));
    expect(find.bySemanticsLabel('Lock'), findsNothing);
    final fit = find.bySemanticsLabel('Fit window');
    expect(tester.getSize(fit), const Size.square(48));
    expect(tester.getCenter(fit).dy,
        tester.getCenter(find.byType(CanvasQuickButtons)).dy);
    await tester.tap(fit);
    expect(fits, 1);
  });

  testWidgets('controller can be left without touching the peer',
      (tester) async {
    var exits = 0, taps = 0;
    for (final size in const [Size(390, 730), Size(800, 360), Size(265, 120)]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
          width: size.width,
          height: size.height,
          child: SessionTouchpad(
            peer: 'Demo',
            landscape: size.width > size.height,
            showDock: size.height > 180,
            onExit: () => exits++,
            gestures: (pad) => GestureDetector(onTap: () => taps++, child: pad),
          ),
        )),
      ));
      await tester.tap(find.text('Show desktop'));
      expect(taps, 0);
      expect(tester.takeException(), isNull);
    }
    expect(exits, 3);
  });

  testWidgets(
      'Floating button editor keeps saved chords and rejects malformed combinations',
      (tester) async {
    final saved = SessionActions()..actions[0] = QuickAction.shortcut;
    SessionActions? next;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () async {
                  next = await editSessionActions(context, saved);
                },
                child: const Text('edit')))));
    await tester.tap(find.text('edit'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<QuickAction>), findsNWidgets(3));
    await tester.enterText(find.byType(TextFormField).first, 'Ctrl +');
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(next, isNull);
    await tester.enterText(
        find.byType(TextFormField).first, 'Ctrl + Shift + S');
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(next!.keys.first, 'Ctrl + Shift + S');
    expect(next!.keys.skip(1), saved.keys.skip(1));
    expect(saved.keys.first, 'Ctrl + C');
  });

  testWidgets(
      'connection status shares the title row and can wrap on small screens',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    var closed = false;
    Future<void> show(String? status) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SessionPanel(
                  title: '显示设置',
                  titleTrailing: status == null
                      ? null
                      : Text(status, style: const TextStyle(fontSize: 12)),
                  onClose: () => closed = true,
                  child: const Text('锁定画布')))));
      await tester.pumpAndSettle();
    }

    await show(null);
    final title = find.text('显示设置');
    final first = find.text('锁定画布');
    final gap = tester.getCenter(first).dy - tester.getCenter(title).dy;
    const direct = '加密直连 (UDP)';
    await show(direct);
    final status = find.text(direct);
    expect(tester.getCenter(status).dy, closeTo(tester.getCenter(title).dy, 1));
    expect(
        tester.getRect(status).left, greaterThan(tester.getRect(title).right));
    expect(tester.getCenter(first).dy - tester.getCenter(title).dy, gap);

    const longStatus = 'Relayed and unencrypted connection (TCP)';
    await show(longStatus);
    expect(tester.getRect(find.text(longStatus)).top,
        greaterThanOrEqualTo(tester.getRect(title).bottom));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(Icons.expand_more_rounded));
    expect(closed, isTrue);
  });

  testWidgets(
      'session panel scrolls on a short display and supports back and close',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(568, 320);
    addTearDown(tester.view.reset);
    var closed = false;
    var backed = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SessionPanel(
                title: 'Session',
                onClose: () => closed = true,
                onBack: () => backed = true,
                child: Column(children: [
                  for (var i = 0; i < 12; i++) ListTile(title: Text('Item $i'))
                ])))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Item 11'));
    await tester.pumpAndSettle();
    expect(find.text('Item 11').hitTestable(), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    expect(backed, isTrue);
    expect(closed, isFalse);
    await tester.drag(find.text('Session'), const Offset(0, 80));
    expect(closed, isTrue);
    closed = false;
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(closed, isTrue);
  });

  for (final size in [
    const Size(320, 568),
    const Size(844, 390),
    const Size(820, 1180)
  ]) {
    testWidgets('connection controls and session actions at $size',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      int connected = 0, tapped = -1;
      final input = TextEditingController();
      addTearDown(input.dispose);
      await tester.pumpWidget(MaterialApp(
          theme: ThemeData.dark(useMaterial3: false),
          home: Scaffold(
            body: ValueListenableBuilder(
                valueListenable: input,
                builder: (_, value, __) => ConnectionPanel(
                    title: 'Control remote desktop',
                    connectLabel: 'Connect',
                    field: TextField(controller: input),
                    clear: value.text.isEmpty
                        ? const SizedBox.shrink()
                        : IconButton(
                            icon: const Icon(Icons.cancel),
                            onPressed: input.clear),
                    onConnect: value.text.isEmpty ? null : () => connected++)),
            bottomNavigationBar: SessionDock(
                actions: List.generate(
                    5,
                    (i) => (
                          icon: Icons.keyboard,
                          label: 'Tool $i',
                          onTap: () {
                            tapped = i;
                          }
                        ))),
          )));
      expect(find.text('Control remote desktop'),
          size.height < 500 ? findsNothing : findsOneWidget);
      final button = find.byTooltip('Connect');
      await tester.tap(button);
      expect(connected, 0);
      await tester.enterText(find.byType(TextField), '123456789');
      await tester.pump();
      await tester.tap(button);
      expect(connected, 1);
      await tester.tap(find.byIcon(Icons.cancel));
      await tester.pump();
      expect(input.text, isEmpty);
      await tester.ensureVisible(find.byTooltip('Tool 4'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tool 4'));
      expect(tapped, 4);
      expect(tester.takeException(), isNull);
    });
  }
}
