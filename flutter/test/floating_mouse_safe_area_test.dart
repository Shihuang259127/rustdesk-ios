import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' show isMobile;
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/widgets/gesture_help.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse_widgets.dart';
import 'package:flutter_hbb/mobile/widgets/ios_mouse_bar.dart';
import 'package:flutter_hbb/mobile/widgets/mobile_surface.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Input extends Fake implements InputModel {
  final events = <String>[];

  @override
  Future<void> moveMouse(double x, double y) async {}

  @override
  Future<void> tapDown(MouseButtons button) async =>
      events.add('down ${button.name}');
  @override
  Future<void> tapUp(MouseButtons button) async =>
      events.add('up ${button.name}');
  @override
  Future<void> tap(MouseButtons button) async =>
      events.add('tap ${button.name}');
  @override
  Future<void> scroll(int y) async => events.add('wheel $y');
}

class _FFI extends Fake implements FFI {
  @override
  final _Input inputModel = _Input();
  @override
  final ffiModel = _Model();
  @override
  late final cursorModel = CursorModel(WeakReference(this));
}

class _Model extends Fake implements FfiModel {
  @override
  bool get isPeerAndroid => false;
  @override
  late final virtualMouseMode = VirtualMouseMode(this)
    ..setShowVirtualMouse(true);
}

class _Binding extends Fake implements RustdeskImpl {
  final options = <String, String>{};

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;

  @override
  String getLocalFlutterOption({required String k, dynamic hint}) =>
      options[k] ?? '';

  @override
  Future<void> setLocalFlutterOption(
      {required String k, required String v, dynamic hint}) async {
    options[k] = v;
  }
}

void main() {
  testWidgets(
      'iOS scroll bar only handles wheel input and releases a held middle button',
      (tester) async {
    final input = _Input();
    bool allowed = true;
    await tester.pumpWidget(MaterialApp(
        home:
            Scaffold(body: IosMouseBar(input: input, canSend: () => allowed))));
    expect(find.byType(IosMouseKey), findsNothing);
    final wheel = find.bySemanticsLabel('Scroll wheel');
    final scroll = await tester.startGesture(tester.getCenter(wheel));
    await scroll.moveBy(const Offset(0, 21));
    await scroll.up();
    await tester.tap(wheel);
    expect(input.events, ['wheel -1', 'wheel -1', 'tap wheel']);
    allowed = false;
    await tester.tap(wheel);
    expect(input.events.length, 3);
    allowed = true;
    await tester.startGesture(tester.getCenter(wheel));
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(input.events.skip(3), ['down wheel', 'up wheel']);
  });

  testWidgets('right mouse controls clear the Dock, cutouts and keyboard',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final binding = _Binding()
      ..options['rp-mouse-btn-pos'] = '{"x":220.0,"y":845.0}';
    platformFFI.setBindingForTesting(binding);
    final ffi = _FFI();
    final mode = ffi.ffiModel.virtualMouseMode;
    Future<void> show(Size size,
        {double keyboard = 0, bool collapsed = false}) async {
      tester.view.physicalSize = size;
      final vertical = size.width > size.height;
      final dock = keyboard == 0;
      final insets = vertical
          ? const FakeViewPadding(left: 44, right: 44, bottom: 21)
          : const FakeViewPadding(top: 52, bottom: 34);
      tester.view.viewPadding = insets;
      tester.view.padding = insets;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Padding(
                  padding: EdgeInsets.only(bottom: keyboard),
                  child: Stack(fit: StackFit.expand, children: [
                    SafeArea(
                        child: FloatingMouseWidgets(ffi: ffi, iosDock: dock)),
                    SafeArea(
                        child: IosMouseBar(
                            input: ffi.inputModel,
                            canSend: () => true,
                            dock: dock)),
                    if (dock)
                      Positioned(
                          left: vertical ? null : 0,
                          right: 0,
                          top: vertical ? 0 : null,
                          bottom: insets.bottom,
                          child: SessionDock(
                              vertical: vertical,
                              collapsed: collapsed,
                              atEnd: true,
                              actions: [
                                for (int i = 0; i < 5; i++)
                                  (
                                    icon: Icons.keyboard_outlined,
                                    label: 'Key $i',
                                    onTap: () {}
                                  )
                              ])),
                  ])))));
      await tester.pumpAndSettle();
      expect(find.byType(FloatingWheel), findsNothing);
      expect(find.byType(IosMouseKey), findsNWidgets(mode.showButtons ? 2 : 0));
      expect(find.byType(FloatingLeftRightButton),
          findsNWidgets(mode.showButtons ? 2 : 0));
      for (final name in ['Left click', 'Right click']) {
        expect(find.bySemanticsLabel(name),
            mode.showButtons ? findsOneWidget : findsNothing);
      }
      final targets = [
        ...tester
            .widgetList<IosMouseKey>(find.byType(IosMouseKey))
            .map((key) => tester.getRect(find.byWidget(key))),
        for (final label in ['Scroll up', 'Scroll wheel', 'Scroll down'])
          tester.getRect(find.bySemanticsLabel(label)),
      ];
      for (final (i, rect) in targets.indexed) {
        expect(rect.size, const Size.square(44));
        expect(rect.left, greaterThan(size.width / 2));
        expect(rect.top, greaterThanOrEqualTo(insets.top));
        expect(rect.bottom, lessThanOrEqualTo(size.height - keyboard));
        expect(rect.right, lessThanOrEqualTo(size.width - insets.right));
        for (final other in targets.skip(i + 1)) {
          expect(rect.overlaps(other), isFalse);
        }
        if (dock) {
          expect(
              rect.overlaps(tester.getRect(find.byType(SessionDock))), isFalse);
        }
      }
    }

    expect(mode.showButtons, isFalse);
    await show(const Size(400, 900));
    await show(const Size(400, 900), keyboard: 530);
    mode.setShowButtons(true);
    await show(const Size(400, 900));
    final left = find.byType(IosMouseKey).first;
    await tester.tap(left);
    await tester.pump(const Duration(milliseconds: 60));
    expect(ffi.inputModel.events, ['down left', 'up left']);
    final held = await tester.startGesture(tester.getCenter(left));
    await tester.pump(const Duration(milliseconds: 210));
    expect(ffi.inputModel.events.last, 'down left');
    mode.setShowButtons(false);
    await tester.pump();
    expect(ffi.inputModel.events.last, 'up left');
    await held.up();
    expect(find.byType(IosMouseKey), findsNothing);
    expect(_Model().virtualMouseMode.showButtons, isFalse);
    await tester.tap(find.bySemanticsLabel('Scroll down'));
    expect(ffi.inputModel.events.last, 'wheel -1');
    mode.setShowButtons(true);
    await tester.pump();
    expect(find.byType(IosMouseKey), findsNWidgets(2));
    expect(_Model().virtualMouseMode.showButtons, isTrue);
    await show(const Size(900, 400), collapsed: true);
    await show(const Size(900, 400));
    await show(const Size(900, 400), keyboard: 282);
    await show(const Size(400, 900));
    final leftState = tester.state(find.byType(FloatingLeftRightButton).first);
    await show(const Size(400, 900), keyboard: 530);
    expect(tester.state(find.byType(FloatingLeftRightButton).first),
        same(leftState));
    await tester.tap(find.bySemanticsLabel('Right click'));
    await tester.pump(const Duration(milliseconds: 60));
    expect(ffi.inputModel.events.sublist(ffi.inputModel.events.length - 2),
        ['down right', 'up right']);
    await show(const Size(400, 900));
    expect(tester.state(find.byType(FloatingLeftRightButton).first),
        same(leftState));
    expect(binding.options['rp-mouse-btn-pos'], '{"x":220.0,"y":845.0}');
    expect(binding.options.containsKey('lp-mouse-btn-pos'), isFalse);
  });

  testWidgets('wheel repeat and middle hold stop on cancel or permission loss',
      (tester) async {
    final input = _Input();
    bool allowed = true;
    await tester.pumpWidget(
        MaterialApp(home: IosMouseBar(input: input, canSend: () => allowed)));
    expect(find.byType(IosMouseKey), findsNothing);
    final up = await tester
        .startGesture(tester.getCenter(find.bySemanticsLabel('Scroll up')));
    await tester.pump(const Duration(milliseconds: 210));
    await up.cancel();
    await tester.pump(const Duration(milliseconds: 200));
    expect(input.events, ['wheel 1', 'wheel 1', 'wheel 1']);
    final middle = await tester
        .startGesture(tester.getCenter(find.bySemanticsLabel('Scroll wheel')));
    await tester.pump(const Duration(milliseconds: 260));
    await middle.cancel();
    expect(input.events.skip(3), ['down wheel', 'up wheel']);
    final down = await tester
        .startGesture(tester.getCenter(find.bySemanticsLabel('Scroll down')));
    allowed = false;
    await tester.pump(const Duration(milliseconds: 220));
    await down.up();
    expect(input.events.skip(5), ['wheel -1']);
  });

  testWidgets('the iOS mouse switch only hides the left and right buttons',
      (tester) async {
    final original = isMobile;
    addTearDown(() => isMobile = original);
    isMobile = true;
    platformFFI.setBindingForTesting(_Binding());
    final mode = _Model().virtualMouseMode;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: SingleChildScrollView(
          child: GestureHelp(
        touchMode: false,
        scrollWithTwoFingers: true,
        onTouchModeChange: (_) {},
        virtualMouseMode: mode,
      )),
    )));
    expect(find.text('Touch mode'), findsOneWidget);
    expect(find.text('Mouse mode'), findsOneWidget);
    expect(find.text('Move pointer'), findsOneWidget);
    expect(mode.showButtons, isFalse);
    await tester.tap(find.text('Show mouse buttons'));
    await tester.pumpAndSettle();
    expect(mode.showButtons, isTrue);
    expect(_Model().virtualMouseMode.showButtons, isTrue);
    await tester.tap(find.text('Show mouse buttons'));
    await tester.pumpAndSettle();
    expect(mode.showVirtualMouse, isTrue);
    expect(mode.showButtons, isFalse);
    expect(_Model().virtualMouseMode.showButtons, isFalse);
    await tester.tap(find.text('Touch mode'));
    await tester.pumpAndSettle();
    expect(find.text('Scroll page'), findsOneWidget);
    expect(find.text('Move pointer'), findsNothing);
    await tester.tap(find.text('Mouse mode'));
    await tester.pumpAndSettle();
    expect(find.text('Move pointer'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  // https://github.com/rustdesk/rustdesk/issues/17517
  testWidgets('the wheel stays on screen beside a landscape cutout',
      (tester) async {
    tester.view.physicalSize = const Size(900, 400);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(left: 44);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: SafeArea(
        child: Stack(children: [
          FloatingWheel(
              inputModel: _Input(),
              cursorModel: CursorModel(WeakReference(_FFI()))),
        ]),
      ),
    ));
    await tester.pump();
    expect(tester.getRect(find.byType(FloatingWheel)),
        const Rect.fromLTWH(900 - 25 - 50, (400 - 162) / 2, 50, 162));
  });

  testWidgets('a button saved below a portrait cutout comes back on screen',
      (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 52);
    addTearDown(tester.view.reset);
    // The default position 1.5.0 to 1.5.5 saved on Android 15+: laid out
    // against the full view height, so it sits 52 px low and 3 px of it shows.
    platformFFI.setBindingForTesting(
        _Binding()..options['rp-mouse-btn-pos'] = '{"x":220.0,"y":845.0}');
    await tester.pumpWidget(MaterialApp(
      home: SafeArea(
        child: Stack(children: [
          FloatingLeftRightButton(
              isLeft: false,
              inputModel: _Input(),
              cursorModel: CursorModel(WeakReference(_FFI()))),
        ]),
      ),
    ));
    await tester.pump();
    expect(tester.getRect(find.byType(FloatingLeftRightButton)),
        const Rect.fromLTWH(220, 900 - 15 - 40, 55, 40));
  });
}
