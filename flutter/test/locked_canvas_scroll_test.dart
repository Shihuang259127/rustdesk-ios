import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' show isDesktop, isMobile, SessionID;
import 'package:flutter_hbb/common/widgets/remote_input.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _MouseBinding extends Fake implements RustdeskImpl {
  final events = <Map<String, dynamic>>[];

  @override
  Future<void> sessionSetViewStyle(
      {required SessionID sessionId,
      required String value,
      dynamic hint}) async {
    expect(value, kRemoteViewStyleAdaptive);
  }

  @override
  int versionToNumber({required String v, dynamic hint}) => 1;

  @override
  Future<void> sessionSendPointer(
      {required SessionID sessionId,
      required String msg,
      dynamic hint}) async {}

  @override
  Future<void> sessionSendMouse(
      {required SessionID sessionId, required String msg, dynamic hint}) async {
    events.add(jsonDecode(msg));
  }
}

class _Desktop extends FfiModel {
  _Desktop(super.parent);
  @override
  Rect get rect => const Rect.fromLTWH(0, 0, 1920, 1080);
}

class _Frame extends ImageModel {
  _Frame(super.parent, this.image);
  @override
  final ui.Image image;
}

class _Session extends Fake implements FFI {
  @override
  final SessionID sessionId = const Uuid().v4obj();
  @override
  String get id => 'computer';
  @override
  ConnType connType = ConnType.defaultConn;
  @override
  late final ffiModel = _Desktop(WeakReference(this));
  @override
  late final canvasModel = CanvasModel(WeakReference(this));
  @override
  late ImageModel imageModel = ImageModel(WeakReference(this));
  @override
  late final cursorModel = CursorModel(WeakReference(this));
  @override
  late final inputModel = InputModel(WeakReference(this));
}

void main() {
  testWidgets(
      'locked canvas only shifts for an obscured cursor and fits on rotation',
      (tester) async {
    platformFFI.setBindingForTesting(_MouseBinding());
    final session = _Session();
    final canvas = session.canvasModel;
    const portrait = Size(440, 928);
    const narrow = Size(440, 195);
    const landscape = Size(832, 390);
    void checkFit(Size area) {
      final width = canvas.getDisplayWidth() * canvas.scale;
      final height = canvas.getDisplayHeight() * canvas.scale;
      expect(canvas.locked, isTrue);
      expect(canvas.x, greaterThanOrEqualTo(-0.001));
      expect(canvas.y, greaterThanOrEqualTo(-0.001));
      expect(canvas.x * 2 + width, closeTo(area.width, .001));
      expect(canvas.y * 2 + height, closeTo(area.height, .001));
      expect(canvas.x.abs() < .001 || canvas.y.abs() < .001, isTrue);
    }

    canvas.setMobileViewport(portrait);
    canvas.update(-87, -23, 1.25);
    canvas.setLocked(true);
    final before = (canvas.x, canvas.y, canvas.scale);
    canvas.setMobileViewport(const Size(440, 600), typing: true);
    expect((canvas.x, canvas.y, canvas.scale), before);
    await session.cursorModel
        .updateCursorPosition({'x': '300', 'y': '400'}, session.id);
    canvas.setMobileViewport(narrow, typing: true);
    expect(canvas.scale, before.$3);
    expect(canvas.x, before.$1);
    expect(canvas.y + 400 * canvas.scale, narrow.height - 24);
    canvas.setMobileViewport(const Size(440, 700), typing: true);
    expect((canvas.x, canvas.y, canvas.scale), before);
    canvas.setMobileViewport(portrait);
    expect((canvas.x, canvas.y, canvas.scale), before);
    canvas.setMobileViewport(const Size(240, 928), typing: true);
    expect(canvas.x + 300 * canvas.scale, 216);
    expect(canvas.y, before.$2);
    canvas.setMobileViewport(portrait);
    canvas.setMobileViewport(narrow, typing: true);
    canvas.setMobileViewport(landscape, typing: true, rotated: true);
    checkFit(landscape);
    canvas.setMobileViewport(portrait);
    checkFit(portrait);
    canvas.update(-50, -40, 2);
    await canvas.fitMobileWindow();
    checkFit(portrait);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets(
      'phone touchpad moves beyond the hidden zoomed viewport and clicks',
      (tester) async {
    final wasMobile = isMobile;
    addTearDown(() => isMobile = wasMobile);
    isMobile = true;
    final api = _MouseBinding();
    platformFFI.setBindingForTesting(api);
    final session = _Session();
    session.ffiModel.pi
      ..platform = kPeerPlatformWindows
      ..version = '1.5.5';
    final frame = (await tester
        .runAsync(() => createTestImage(width: 20, height: 10, cache: false)))!;
    addTearDown(frame.dispose);
    session.imageModel = _Frame(WeakReference(session), frame);
    final canvas = session.canvasModel;
    canvas.setMobileViewport(const Size(390, 800));
    canvas.update(0, 0, 4);
    await tester.pumpWidget(RawTouchGestureDetectorRegion(
        ffi: session,
        trackpadOnly: true,
        child: const ColoredBox(color: Colors.white)));
    await tester.timedDragFrom(const Offset(120, 120), const Offset(180, 100),
        const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 400));
    expect(session.cursorModel.offset.dx, greaterThan(390 / 4));
    expect(
        api.events.last['x'], session.cursorModel.offset.dx.toInt().toString());
    expect((canvas.x, canvas.y, canvas.scale), (0, 0, 4));
    api.events.clear();
    await tester.tapAt(const Offset(200, 200));
    await tester.pump(const Duration(milliseconds: 400));
    expect(api.events.map((event) => event['type']), ['down', 'up']);
    expect(api.events.first['buttons'], 'left');
    api.events.clear();
    final first = await tester.startGesture(const Offset(200, 200));
    final second = await tester.startGesture(const Offset(245, 200));
    await tester.pump(const Duration(milliseconds: 40));
    await first.up();
    await second.up();
    await tester.pump(const Duration(milliseconds: 400));
    expect(api.events.map((event) => event['buttons']), ['right', 'right']);
    expect(api.events.map((event) => event['type']), ['down', 'up']);
    api.events.clear();
    // Sequential taps are still a double left click, not a two-finger tap.
    await tester.tapAt(const Offset(225, 200));
    await tester.pump(const Duration(milliseconds: 90));
    await tester.tapAt(const Offset(225, 200));
    await tester.pump(const Duration(milliseconds: 400));
    expect(api.events.map((event) => event['buttons']),
        ['left', 'left', 'left', 'left']);
    api.events.clear();
    session.ffiModel.setViewOnly(session.id, true);
    await tester.tapAt(const Offset(200, 200));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.dragFrom(const Offset(120, 120), const Offset(100, 100));
    await tester.pump(const Duration(milliseconds: 400));
    expect(api.events, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('locked iOS two-finger pans scroll the peer in both axes',
      (tester) async {
    final wasMobile = isMobile;
    addTearDown(() => isMobile = wasMobile);
    isMobile = true;
    final api = _MouseBinding();
    platformFFI.setBindingForTesting(api);
    final session = _Session();
    session.ffiModel.pi
      ..platform = kPeerPlatformWindows
      ..version = '1.5.5';
    session.canvasModel.setLocked(true);
    final canvas = session.canvasModel;
    final initial = (canvas.x, canvas.y, canvas.scale);
    await tester.pumpWidget(RawTouchGestureDetectorRegion(
        ffi: session, child: const ColoredBox(color: Colors.black)));

    Future<void> swipe(Offset step, {Offset? second}) async {
      final a = await tester.startGesture(const Offset(220, 230));
      final b = await tester.startGesture(const Offset(320, 230));
      for (var i = 0; i < 8; i++) {
        await a.moveBy(step);
        await b.moveBy(second ?? step);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await tester.pump(const Duration(milliseconds: 350));
    }

    for (final step in const [
      Offset(14, 1),
      Offset(-14, 0),
      Offset(1, 14),
      Offset(0, -14)
    ]) {
      await swipe(step);
      expect(api.events, isNotEmpty);
      for (final event in api.events) {
        expect(event['type'], 'trackpad');
        expect(
            int.parse(event['x']).sign, step.dx.abs() < 2 ? 0 : step.dx.sign);
        expect(
            int.parse(event['y']).sign, step.dy.abs() < 2 ? 0 : step.dy.sign);
      }
      api.events.clear();
    }

    expect((canvas.x, canvas.y, canvas.scale), initial);

    await swipe(const Offset(-10, 0), second: const Offset(10, 0));
    expect(api.events, isEmpty, reason: 'pinching must not scroll');

    session.canvasModel.setLocked(false);
    await swipe(const Offset(0, -14));
    expect(api.events.where((m) => m['type'] == 'trackpad'), isEmpty);
    if (!isDesktop) expect(canvas.y, lessThan(0));
    api.events.clear();
    session.canvasModel.setLocked(true);
    session.ffiModel.toggleTouchMode();
    await swipe(const Offset(-15, 15));
    expect(api.events, isNotEmpty);
    expect(
        api.events.every((m) => int.parse(m['x']) < 0 && int.parse(m['y']) > 0),
        isTrue);
    api.events.clear();

    session.cursorModel.blockEvents = true;
    await swipe(const Offset(0, 14));
    expect(api.events, isEmpty);
    session.cursorModel.blockEvents = false;
    // A controller is independent of both the saved touch mode and lock.
    session.canvasModel.setLocked(false);
    await tester.pumpWidget(RawTouchGestureDetectorRegion(
        ffi: session,
        trackpadOnly: true,
        child: const ColoredBox(color: Colors.grey)));
    await swipe(const Offset(14, -15));
    expect(api.events, isNotEmpty);
    expect(api.events.every((m) => m['type'] == 'trackpad'), isTrue);
    expect(session.canvasModel.locked, isFalse);
    api.events.clear();

    session.cursorModel.blockEvents = true;
    await swipe(const Offset(0, 14));
    session.cursorModel.blockEvents = false;
    session.ffiModel.setPermissions({'keyboard': false});
    await swipe(const Offset(0, 14));
    session.ffiModel.setPermissions({'keyboard': true});
    session.ffiModel.setViewOnly(session.id, true);
    await swipe(const Offset(14, 0));
    expect(api.events, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
