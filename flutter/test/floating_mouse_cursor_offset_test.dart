import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_hbb/mobile/pages/remote_page.dart' as remote;
import 'package:flutter_hbb/common.dart' show isMobile;
import 'package:flutter_hbb/common/widgets/remote_input.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _FfiModel extends Fake implements FfiModel {
  @override
  bool get touchMode => false;

  @override
  bool get viewOnly => false;

  @override
  bool get keyboard => true;

  @override
  late VirtualMouseMode virtualMouseMode = VirtualMouseMode(this);

  @override
  bool get isPeerAndroid => false;

  @override
  Rect? displaysRect() => null;
}

class _Canvas extends Fake implements CanvasModel {
  @override
  bool get locked => false;

  @override
  double scale = 1;

  @override
  double get x => 10;

  @override
  double get y => 5;

  @override
  double getAdjustY() => 0;
}

class _Input extends Fake implements InputModel {
  final mouseOffsets = <Offset>[];
  final clicks = <(String, MouseButtons)>[];

  @override
  bool get keyboardPerm => true;

  @override
  bool get isViewCamera => false;

  @override
  Future<void> sendMouse(String type, MouseButtons button) async =>
      clicks.add((type, button));

  @override
  Map<String, dynamic>? handleMouse(
    Map<String, dynamic> evt,
    Offset offset, {
    bool onExit = false,
    bool moveCanvas = true,
    bool edgeScroll = false,
  }) {
    mouseOffsets.add(offset);
    return null;
  }
}

class _Cursor extends Fake implements CursorModel {
  @override
  bool isInRemoteRect(Offset offset) => false;

  @override
  Future<bool> move(double x, double y) async => false;

  @override
  set blockEvents(bool v) {}

  @override
  addBlockedRect(Rect rect) {}

  @override
  removeBlockedRect(Rect rect) {}

  @override
  double get hotx => 0;

  @override
  double get hoty => 0;

  @override
  ui.Image? image;

  @override
  double x = 60;

  @override
  double get y => 40;
}

class _Ffi extends Fake implements FFI {
  @override
  final ffiModel = _FfiModel();

  @override
  final canvasModel = _Canvas();

  @override
  InputModel get inputModel => input;

  final input = _Input();

  @override
  final cursorModel = _Cursor();
}

void main() {
  // The cursor model is a ChangeNotifier in production, but a fake here, so the
  // provider check that asks for ChangeNotifierProvider would reject it.
  Provider.debugCheckInvalidValueType = null;

  testWidgets('iOS keeps the stationary cursor across desktop frame updates',
      (tester) async {
    final wasMobile = isMobile;
    addTearDown(() => isMobile = wasMobile);
    isMobile = true;
    final model = _Cursor();
    final canvas = _Canvas();
    final peer = _FfiModel();
    final arrow =
        (await tester.runAsync(() => createTestImage(width: 24, height: 24)))!;
    final beam =
        (await tester.runAsync(() => createTestImage(width: 16, height: 20)))!;
    addTearDown(arrow.dispose);
    addTearDown(beam.dispose);
    model.image = arrow;
    var taps = 0;
    Future<void> frame(Color color, {bool monitor = false}) =>
        tester.pumpWidget(MultiProvider(
          providers: [
            Provider<FfiModel>.value(value: peer),
            Provider<CanvasModel>.value(value: canvas),
            Provider<CursorModel>.value(value: model),
          ],
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Stack(children: [
              Positioned.fill(
                  child: GestureDetector(
                onTap: () => taps++,
                child: ColoredBox(color: color),
              )),
              remote.CursorPaint('peer', monitor: monitor),
            ]),
          ),
        ));
    await frame(Colors.white);
    final cursor = find.byType(RawImage);
    expect(tester.getTopLeft(cursor), const Offset(70, 45));
    expect(tester.getSize(cursor), const Size.square(24));
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.descendant(
        of: find.byType(remote.CursorPaint),
        matching: find.byType(RepaintBoundary)));
    boundary.debugResetMetrics();
    for (var i = 0; i < 12; i++) {
      await frame(i.isEven ? Colors.black : Colors.white);
    }
    expect(boundary.debugSymmetricPaintCount, 0);
    expect(boundary.debugAsymmetricPaintCount, greaterThan(0));
    await tester.tapAt(tester.getCenter(cursor));
    expect(taps, 1);
    model.x = 80;
    canvas.scale = 2;
    model.image = beam;
    await frame(Colors.black);
    expect(tester.getTopLeft(cursor), const Offset(170, 84));
    expect(tester.getSize(cursor), const Size(32, 40));
    expect(tester.widget<RawImage>(cursor).image, same(beam));

    // In monitor mode the same FittedBox scales the desktop and pointer.
    await frame(Colors.black, monitor: true);
    expect(tester.getTopLeft(cursor), const Offset(80, 40));
    model.x = 230;
    await frame(Colors.black, monitor: true);
    expect(tester.getTopLeft(cursor), const Offset(230, 40));
    expect(tester.getSize(cursor), const Size(16, 20));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('cancelling a double-tap hold releases left', (tester) async {
    final wasMobile = isMobile;
    addTearDown(() => isMobile = wasMobile);
    isMobile = true;
    final ffi = _Ffi();
    await tester.pumpWidget(RawTouchGestureDetectorRegion(
        ffi: ffi, child: const ColoredBox(color: Colors.black)));

    await tester.tapAt(Offset.zero);
    await tester.pump(kDoubleTapMinTime);
    final finger = await tester.startGesture(Offset.zero);
    await tester.pump(kDoubleTapTimeout);
    const down = ('down', MouseButtons.left);
    expect(ffi.input.clicks, [down]);
    await finger.cancel();
    await tester.pump();
    expect(ffi.input.clicks, [down, ('up', MouseButtons.left)]);
  });

  // The handle draws its own arrow, and the canvas draws the peer cursor from
  // the offsets this widget reports. The two only line up while the reported
  // point is the handle position inside the canvas instead of the window.
  testWidgets('virtual mouse reports the handle in canvas coordinates',
      (tester) async {
    const safeArea = Offset(20, 40);
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(left: 20, top: 40);
    addTearDown(tester.view.reset);

    final ffi = _Ffi();
    ffi.ffiModel.virtualMouseMode.setShowVirtualMouse(true);
    await tester.pumpWidget(MaterialApp(
      home: Provider<CursorModel>.value(
        value: ffi.cursorModel,
        child: Padding(
          padding: EdgeInsets.only(left: safeArea.dx, top: safeArea.dy),
          child: Stack(children: [FloatingMouse(ffi: ffi)]),
        ),
      ),
    ));
    await tester.pump();

    final handle = find.byType(CursorPaint);
    expect(handle, findsOneWidget);
    final handleTopLeft = tester.getTopLeft(handle);

    final gesture = await tester
        .startGesture(tester.getCenter(find.byIcon(Icons.drag_indicator)));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();

    final reported = ffi.input.mouseOffsets.single;
    expect(reported.dx, moreOrLessEquals(handleTopLeft.dx - safeArea.dx));
    expect(reported.dy, moreOrLessEquals(handleTopLeft.dy - safeArea.dy));

    await gesture.up();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
