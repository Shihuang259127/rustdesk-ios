import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/mobile_surface.dart';
import 'package:flutter_hbb/mobile/widgets/session_actions.dart';

void main() {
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
            builder: (_, refresh) => CanvasLockButton(
                label: 'Lock canvas',
                locked: locked,
                onPressed: () => refresh(() => locked = !locked))),
      ]),
    ));
    final button = find.bySemanticsLabel('Lock canvas');
    final rect = tester.getRect(button);
    expect(rect.left, greaterThanOrEqualTo(44));
    expect(rect.shortestSide, greaterThanOrEqualTo(44));
    await tester.tapAt(rect.topLeft + const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.lock_open_rounded), findsOneWidget);
    expect(taps, 0);
    await tester.tapAt(rect.centerRight + const Offset(4, 0));
    expect(taps, 1);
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

  testWidgets('connection status shares the title row and can wrap on small screens',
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
    expect(tester.getRect(status).left, greaterThan(tester.getRect(title).right));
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
