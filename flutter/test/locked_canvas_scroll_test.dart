import 'dart:convert';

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

class _Session extends Fake implements FFI {
  @override
  final SessionID sessionId = const Uuid().v4obj();
  @override
  String get id => 'computer';
  @override
  ConnType connType = ConnType.defaultConn;
  @override
  late final ffiModel = FfiModel(WeakReference(this));
  @override
  late final canvasModel = CanvasModel(WeakReference(this));
  @override
  late final imageModel = ImageModel(WeakReference(this));
  @override
  late final cursorModel = CursorModel(WeakReference(this));
  @override
  late final inputModel = InputModel(WeakReference(this));
}

void main() {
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
    session.cursorModel.blockEvents = false;
    session.ffiModel.setPermissions({'keyboard': false});
    await swipe(const Offset(0, 14));
    session.ffiModel.setPermissions({'keyboard': true});
    session.ffiModel.setViewOnly(session.id, true);
    await swipe(const Offset(14, 0));
    expect(api.events, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
