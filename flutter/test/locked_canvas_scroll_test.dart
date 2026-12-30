import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' show isDesktop, isMobile, SessionID;
import 'package:flutter_hbb/common/widgets/remote_input.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/widgets/windows_touchpad.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _MouseBinding extends Fake implements RustdeskImpl {
  final events = <Map<String, dynamic>>[];

  @override
  Future<void> sessionSetSize(
      {required SessionID sessionId,
      required int display,
      required int width,
      required int height,
      dynamic hint}) async {}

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
  Rect get rect => super.rect ?? const Rect.fromLTWH(0, 0, 1920, 1080);
}

class _Frame extends ImageModel {
  _Frame(super.parent, this.image);
  @override
  final ui.Image image;
  // The test frame bypasses ImageModel's private decoded image buffer.
  @override
  double get minScale => .1;
  @override
  double get maxScale => 2;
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
      'shared host cursor updates both devices without echo or canvas movement',
      (tester) async {
    final api = _MouseBinding();
    platformFFI.setBindingForTesting(api);
    final phone = _Session();
    final tablet = _Session();
    final frame = (await tester
        .runAsync(() => createTestImage(width: 20, height: 10, cache: false)))!;
    addTearDown(frame.dispose);
    for (final device in [phone, tablet]) {
      device.ffiModel.pi
        ..platform = kPeerPlatformWindows
        ..version = '1.5.5';
      device.imageModel = _Frame(WeakReference(device), frame);
      device.canvasModel.setMobileViewport(const Size(800, 600));
    }
    phone.canvasModel.setLocked(true);
    tablet.canvasModel.update(-40, -20, 2);
    tablet.ffiModel.setViewOnly(tablet.id, true);
    for (final device in [phone, tablet]) {
      await device.cursorModel
          .updateCursorPosition({'x': '300', 'y': '200'}, device.id);
      expect(device.cursorModel.offset, const Offset(300, 200));
    }
    expect(api.events, isEmpty);
    await phone.cursorModel
        .updatePan(const Offset(12, -8), Offset.zero, false, fullDisplay: true);
    final move = api.events.single;
    expect((move['x'], move['y']), ('324', '184'));
    await tablet.cursorModel.updateCursorPosition(move, tablet.id);
    expect(tablet.cursorModel.offset, phone.cursorModel.offset);
    expect(api.events, hasLength(1));
    expect(
        (tablet.canvasModel.x, tablet.canvasModel.y, tablet.canvasModel.scale),
        (-40, -20, 2));
    expect(tablet.ffiModel.viewOnly, isTrue);
    expect(phone.canvasModel.locked, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('mouse follows viewport edges only on an unlocked visible canvas',
      (t) async {
    platformFFI.setBindingForTesting(_MouseBinding());
    final session = _Session();
    session.ffiModel.pi
      ..platform = kPeerPlatformWindows
      ..version = '1.5.5';
    final frame = (await t.runAsync(() => createTestImage(cache: false)))!;
    addTearDown(frame.dispose);
    session.imageModel = _Frame(WeakReference(session), frame);
    final canvas = session.canvasModel;
    final cursor = session.cursorModel;
    canvas.setMobileViewport(const Size(400, 600));
    canvas.update(0, 0, 2);
    await cursor.updateCursorPosition({'x': '100', 'y': '150'}, session.id);
    Future<void> move(double dx, double dy) async {
      final zoom = canvas.scale / (400 / 1920);
      await cursor.updatePan(Offset(dx, dy) * zoom, Offset.zero, false,
          fullDisplay: true, visibleCanvas: true);
    }

    await move(10, 10);
    expect((canvas.x, canvas.y), (0, 0));
    await move(40, 80);
    expect((canvas.x, canvas.y, canvas.scale), (-32, -92, 2));
    canvas.setLocked(true);
    await move(100, 100);
    expect((canvas.x, canvas.y, canvas.scale), (-32, -92, 2));
    expect(cursor.offset.dx, closeTo(400, .001));
    expect(cursor.offset.dy, closeTo(530, .001));
    canvas.setLocked(false);
    await move(1, 1);
    expect(canvas.x + cursor.x * canvas.scale, 368);
    expect(canvas.y + cursor.y * canvas.scale, 568);
    await move(-200, -265);
    expect((canvas.x, canvas.y), (0, 0));
    await cursor.updatePan(const Offset(150, 150), Offset.zero, false,
        fullDisplay: true);
    expect((canvas.x, canvas.y), (0, 0));
  });

  testWidgets('visible pointer travel stays constant when zoomed and locked',
      (t) async {
    platformFFI.setBindingForTesting(_MouseBinding());
    final session = _Session();
    session.ffiModel.pi.platform = kPeerPlatformWindows;
    final frame = (await t.runAsync(() => createTestImage(cache: false)))!;
    addTearDown(frame.dispose);
    session.imageModel = _Frame(WeakReference(session), frame);
    final canvas = session.canvasModel;
    final cursor = session.cursorModel;
    canvas.setMobileViewport(const Size(480, 800));
    for (final locked in [false, true]) {
      canvas.setLocked(locked);
      for (final scale in [.25, .5, 1.0]) {
        canvas.update(240 - 960 * scale, 400 - 540 * scale, scale);
        await cursor.updateCursorPosition({'x': '960', 'y': '540'}, session.id);
        await cursor.updatePan(const Offset(40, 20), Offset.zero, false,
            fullDisplay: true, visibleCanvas: true, pointerSpeed: 125);
        expect(canvas.x + cursor.x * scale, closeTo(240 + 39, .001));
        expect(canvas.y + cursor.y * scale, closeTo(400 + 19.5, .001));
      }
    }
  });

  testWidgets('high pointer speed scales with display size, not canvas zoom',
      (t) async {
    platformFFI.setBindingForTesting(_MouseBinding());
    final session = _Session();
    final frame = (await t.runAsync(() => createTestImage(cache: false)))!;
    addTearDown(frame.dispose);
    session.imageModel = _Frame(WeakReference(session), frame);
    session.ffiModel.pi.platform = kPeerPlatformWindows;
    final cursor = session.cursorModel;
    await cursor.updatePan(const Offset(100, 0), Offset.zero, false,
        fullDisplay: true);
    // With no initial pointer position, movement starts at display center.
    expect(cursor.offset.dx, closeTo(960 + 200, .01));
    session.canvasModel.update(0, 0, 4);
    await cursor.updatePan(const Offset(-100, 0), Offset.zero, false,
        fullDisplay: true, pointerSpeed: 200);
    expect(cursor.offset.dx, closeTo(200, .01));
  });

  for (final locked in [false, true]) {
    testWidgets('trackpad pinch respects canvas lock (locked: $locked)',
        (t) async {
      final bridge = _MouseBinding();
      platformFFI.setBindingForTesting(bridge);
      final session = _Session();
      final frame = (await t.runAsync(() => createTestImage(cache: false)))!;
      addTearDown(frame.dispose);
      session.imageModel = _Frame(WeakReference(session), frame);
      final canvas = session.canvasModel;
      canvas.setMobileViewport(const Size(400, 400));
      canvas.update(0, 0, 1);
      canvas.setLocked(locked);
      final events = <String>[];
      await t.pumpWidget(WindowsTouchpad(
        onMove: (_) => events.add('move'),
        onScroll: (_) => events.add('scroll'),
        onClick: (_) => events.add('click'),
        onDrag: (_) => events.add('drag'),
        onChord: events.add,
        onZoom: locked ? null : (scale, center, delta) =>
            canvas.zoomMobileCanvas(scale, center, delta, freePan: true),
        child: const SizedBox.expand(),
      ));
      final a = await t.startGesture(const Offset(100, 150));
      final b = await t.startGesture(const Offset(160, 150));
      await a.moveBy(const Offset(-15, 0));
      await b.moveBy(const Offset(15, 0));
      expect((canvas.x, canvas.y, canvas.scale),
          locked ? (0, 0, 1) : (-65, -75, 1.5));
      await a.moveBy(const Offset(10, 0));
      await b.moveBy(const Offset(10, 0));
      expect(canvas.x, closeTo(locked ? 0 : -55, .001));
      await a.moveBy(const Offset(15, 0));
      await b.moveBy(const Offset(-15, 0));
      await a.up();
      await b.up();
      expect(canvas.scale, closeTo(1, .001));
      expect(canvas.locked, locked);
      expect(events, isEmpty);
      expect(bridge.events, isEmpty);
      canvas.update(0, 88, .2);
      final c = await t.startGesture(const Offset(100, 150));
      final d = await t.startGesture(const Offset(160, 150));
      await c.moveBy(const Offset(0, 20));
      await d.moveBy(const Offset(0, 20));
      if (!locked) {
        expect((canvas.x, canvas.y, canvas.scale), (0, 108, .2));
        for (var i = 1; i <= 20; i++) {
          await c.moveBy(const Offset(1, -4));
          await d.moveBy(const Offset(1, -4));
          expect((canvas.x, canvas.y, canvas.scale), (i, 108 - 4 * i, .2));
        }
      }
      await c.up();
      await d.moveBy(const Offset(0, 10));
      await d.up();
      expect(events, locked ? ['scroll'] : isEmpty);
      expect((canvas.x, canvas.y), locked ? (0, 88) : (20, 28));
      if (locked) {
        canvas.update(-80, -40, 1.3);
        canvas.zoomMobileCanvas(1.2, const Offset(100, 100), const Offset(8, 5));
        expect((canvas.x, canvas.y, canvas.scale), (-80, -40, 1.3));
      }
    });
  }

  testWidgets('direct panning keeps the desktop visible and respects lock',
      (tester) async {
    platformFFI.setBindingForTesting(_MouseBinding());
    final session = _Session();
    final canvas = session.canvasModel;
    canvas.setMobileViewport(const Size(400, 800));
    canvas.update(8, 292, .2);
    canvas.panMobileCanvas(const Offset(100, -100));
    expect((canvas.x, canvas.y), (8, 292));
    canvas.update(0, 130, .5);
    canvas.panMobileCanvas(const Offset(-2000, 2000));
    expect((canvas.x, canvas.y), (-560, 130));
    canvas.panMobileCanvas(const Offset(2000, -2000));
    expect((canvas.x, canvas.y), (0, 130));
    canvas.setLocked(true);
    canvas.panMobileCanvas(const Offset(-100, 100));
    expect((canvas.x, canvas.y), (0, 130));
  });

  testWidgets(
      'manual monitor switches restore cursor, passive switches never move it',
      (tester) async {
    final api = _MouseBinding();
    platformFFI.setBindingForTesting(api);
    final session = _Session();
    final model = session.ffiModel;
    model.pi.displays.addAll([
      Display()
        ..width = 1600
        ..height = 900,
      Display()
        ..x = -900
        ..width = 900
        ..height = 1600,
    ]);
    session.canvasModel.setMobileViewport(const Size(400, 800));
    Future<void> select(int index, {bool move = true}) async {
      model.switchToNewDisplay(index, session.sessionId, session.id,
          updateCursorPos: move);
      await tester.pump();
    }

    await select(1, move: false);
    await select(0, move: false);
    await initializeCursorAndCanvas(session);
    expect(api.events, isEmpty);
    await session.cursorModel
        .updateCursorPosition({'x': '400', 'y': '225'}, session.id);
    await select(1);
    expect(session.cursorModel.offset, const Offset(-450, 800));
    expect(api.events.single['x'], '-450');
    await session.cursorModel
        .updateCursorPosition({'x': '-300', 'y': '400'}, session.id);
    model.pi.displays[0].width = 800;
    await select(0);
    expect(session.cursorModel.offset, const Offset(200, 225));
    await select(1);
    expect(session.cursorModel.offset, const Offset(-300, 400));
    await initializeCursorAndCanvas(session);
    expect(session.cursorModel.offset, const Offset(-300, 400));
    model.setViewOnly(session.id, true);
    await select(0);
    model.setViewOnly(session.id, false);
    model.setPermissions({'keyboard': false});
    await select(1);
    expect(api.events, hasLength(3));
  });

  testWidgets('switching monitors refits the mobile canvas without unlocking',
      (tester) async {
    platformFFI.setBindingForTesting(_MouseBinding());
    final session = _Session();
    final model = session.ffiModel;
    final canvas = session.canvasModel;
    final wide = Display()
      ..width = 1600
      ..height = 900;
    model.pi.displays.addAll([
      wide,
      Display()
        ..x = 1600
        ..width = 900
        ..height = 1600,
    ]);
    canvas.setMobileViewport(const Size(400, 800));
    canvas.update(-120, -40, 2);
    canvas.setLocked(true);
    model.switchToNewDisplay(1, session.sessionId, session.id);
    await tester.pump();
    expect(canvas.scale, closeTo(400 / 900, .001));
    expect(canvas.x, closeTo(0, .001));
    expect(canvas.y, closeTo((800 - 1600 * 400 / 900) / 2, .001));
    expect(canvas.locked, isTrue);
    model.switchToNewDisplay(0, session.sessionId, session.id);
    await tester.pump();
    expect((canvas.x, canvas.y, canvas.scale), (0, 287.5, .25));
    model.pi.displays[1] = wide;
    canvas.setLocked(false);
    canvas.update(-120, -40, 2);
    model.switchToNewDisplay(1, session.sessionId, session.id);
    await tester.pump();
    expect((canvas.x, canvas.y, canvas.scale), (0, 287.5, .25));
    expect(canvas.locked, isFalse);
  });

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
