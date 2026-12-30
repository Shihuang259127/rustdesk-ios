import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_hbb/common.dart' show SessionID;
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/ios_pip_video.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _Frames extends Fake implements ImageModel {
  @override
  ui.Image? image;
}

class _Session extends Fake implements FFI {
  @override
  final _Frames imageModel = _Frames();
  @override
  final SessionID sessionId = const Uuid().v4obj();
  @override
  bool closed = false;
  @override
  late final ffiModel = FfiModel(WeakReference(this));
}

class _VideoBridge extends Fake implements RustdeskImpl {
  final calls = <String>[];
  Completer<void>? hold;

  @override
  Future<void> sessionSwitchDisplay({
    required bool isDesktop,
    required SessionID sessionId,
    required Int32List value,
    dynamic hint,
  }) async {
    expect(isDesktop, isFalse);
    calls.add('subscribe $value');
    if (hold != null) await hold!.future;
  }

  @override
  Future<void> sessionRefresh({
    required SessionID sessionId,
    required int display,
    dynamic hint,
  }) async {
    calls.add('refresh $display');
  }
}

void main() {
  late _Session session;
  late _VideoBridge bridge;
  late IosPipVideo video;
  setUp(() {
    bridge = _VideoBridge();
    platformFFI.setBindingForTesting(bridge);
    session = _Session();
    session.ffiModel.waitForFirstImage.value = false;
    session.ffiModel.pi
      ..isSupportMultiUiSession = true
      ..displays.addAll([Display(), Display()])
      ..currentDisplay = 1;
    video = IosPipVideo();
  });

  testWidgets('locked input only restores a stalled active display', (t) async {
    final first = (await t.runAsync(() => createTestImage()))!;
    final second = first.clone();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    session.imageModel.image = first;
    video.checkAfterInput(session, () => true);
    session.imageModel.image = second;
    await t.pump(const Duration(seconds: 2));
    video.checkAfterInput(session, () => false);
    await t.pump(const Duration(seconds: 2));
    expect(bridge.calls, isEmpty);
    video.checkAfterInput(session, () => true);
    await t.pump(const Duration(seconds: 2));
    video.checkAfterInput(session, () => true);
    await t.pump(const Duration(seconds: 2));
    expect(bridge.calls, ['refresh 1']);
    video.reset();
    video.checkAfterInput(session, () => true);
    video.reset();
    await t.pump(const Duration(seconds: 2));
    expect(bridge.calls, hasLength(1));
  });

  test('controller keeps video paused across background and resume', () async {
    await video.setController(session, true);
    await video.setHidden(session, true);
    await video.setHidden(session, false);
    await video.setController(session, true);
    expect(video.controller, isTrue);
    expect(bridge.calls, ['subscribe []']);
    await video.setController(session, false);
    expect(bridge.calls, ['subscribe []', 'subscribe [1]', 'refresh 1']);
  });

  test('controller exit cannot resume a hidden session', () async {
    await video.setController(session, true);
    await video.setHidden(session, true);
    await video.setController(session, false);
    expect(bridge.calls, ['subscribe []']);
    await video.setHidden(session, false);
    expect(bridge.calls, ['subscribe []', 'subscribe [1]', 'refresh 1']);
  });

  test('rapid controller exit waits for pause before restoring the desktop',
      () async {
    bridge.hold = Completer<void>();
    final pause = video.setController(session, true);
    await Future<void>.delayed(Duration.zero);
    final resume = video.setController(session, false);
    expect(bridge.calls, ['subscribe []']);
    bridge.hold!.complete();
    await Future.wait([pause, resume]);
    expect(bridge.calls, ['subscribe []', 'subscribe [1]', 'refresh 1']);
  });

  test('controller on a legacy peer does not request an empty display list',
      () async {
    session.ffiModel.pi.isSupportMultiUiSession = false;
    await video.setController(session, true);
    expect(video.controller, isTrue);
    expect(bridge.calls, isEmpty);
    await video.setController(session, false);
    expect(bridge.calls, ['refresh 1']);
  });

  test('controller pauses a switched monitor and restores that selection',
      () async {
    await video.setController(session, true);
    video.onDisplayChanged(session);
    session.ffiModel.pi.currentDisplay = 0;
    video.onDisplayChanged(session);
    await video.setController(session, true);
    expect(bridge.calls, ['subscribe []', 'subscribe []']);
    await video.setController(session, false);
    expect(bridge.calls.skip(2), ['subscribe [0]', 'refresh 0']);
  });

  test('reconnect clears controller mode and cancels queued changes', () async {
    final pause = video.setController(session, true);
    video.reset();
    await pause;
    expect(video.controller, isFalse);
    expect(video.paused, isFalse);
    expect(bridge.calls, isEmpty);
  });

  test('PiP pause stops only video until play or foreground restoration',
      () async {
    Future<void> event(String name, {bool foreground = false}) =>
        video.handlePlayback(session, name, foreground: foreground);
    await event('pipPause');
    await event('pipRefresh');
    expect(bridge.calls, ['subscribe []']);
    expect(session.closed, isFalse);
    await event('pipPlay');
    expect(bridge.calls, ['subscribe []', 'subscribe [1]', 'refresh 1']);
    bridge.calls.clear();
    await event('pipPause');
    await event('pipHidden');
    await video.setHidden(session, false);
    await event('pipPause', foreground: true);
    expect(bridge.calls, ['subscribe []', 'subscribe [1]', 'refresh 1']);
  });

  test('background dismissal drops the video subscription', () async {
    await video.setHidden(session, false);
    expect(bridge.calls, isEmpty);
    await video.setHidden(session, true);
    await video.setHidden(session, true);
    expect(session.ffiModel.pi.currentDisplay, 1);
    expect(bridge.calls, ['subscribe []']);
    await video.setHidden(session, false);
    await video.setHidden(session, false);
    expect(bridge.calls, ['subscribe []', 'subscribe [1]', 'refresh 1']);
  });

  test('rapid foreground waits for a pending pause and restores live displays',
      () async {
    bridge.hold = Completer<void>();
    final pause = video.setHidden(session, true);
    await Future<void>.delayed(Duration.zero);
    session.ffiModel.pi.currentDisplay = kAllDisplayValue;
    final resume = video.setHidden(session, false);
    expect(bridge.calls, ['subscribe []']);
    bridge.hold!.complete();
    await Future.wait([pause, resume]);
    expect(bridge.calls,
        ['subscribe []', 'subscribe [0, 1]', 'refresh 0', 'refresh 1']);
  });

  test('reconnect invalidates queued work even when the mobile ID is reused',
      () async {
    final oldToken = video.token;
    final pause = video.setHidden(session, true);
    video.reset();
    await pause;
    expect(video.token, isNot(oldToken));
    await video.setHidden(session, false);
    expect(bridge.calls, isEmpty);
    await video.setHidden(session, true);
    session.closed = true;
    await video.setHidden(session, false);
    expect(bridge.calls, ['subscribe []']);
  });

  test('older peers keep streaming and only need a refresh', () async {
    session.ffiModel.pi.isSupportMultiUiSession = false;
    await video.setHidden(session, true);
    expect(bridge.calls, isEmpty);
    await video.setHidden(session, false);
    expect(bridge.calls, ['refresh 1']);
  });
}
