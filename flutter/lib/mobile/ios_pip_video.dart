import 'dart:async';

import 'package:flutter/foundation.dart';

import '../common.dart';
import '../consts.dart';
import '../models/model.dart';
import '../models/platform_model.dart';

/// The mobile session ID is reused. Bind native PiP callbacks and queued
/// display changes to a single connection, including across reconnects.
class IosPipVideo {
  static int _nextToken = 0;
  int _token = ++_nextToken;
  int get token => _token;
  bool _hidden = false;
  bool _controller = false;
  bool get controller => _controller;
  bool get paused => _hidden || _controller;
  int? _pausedDisplay;
  Future<void> _pending = Future.value();
  Timer? _frameCheck;

  // A static desktop can legitimately stay unchanged. Probe only after input
  // that could change the page, never on every pointer move or while idle.
  void checkAfterInput(FFI ffi, bool Function() active) {
    if (paused || _frameCheck?.isActive == true) return;
    final frame = ffi.imageModel.image;
    final display = ffi.ffiModel.pi.currentDisplay;
    if (frame == null) return;
    _frameCheck = Timer(const Duration(milliseconds: 1200), () async {
      if (paused ||
          ffi.closed ||
          !active() ||
          display != ffi.ffiModel.pi.currentDisplay ||
          !identical(frame, ffi.imageModel.image)) return;
      _frameCheck = Timer(const Duration(seconds: 5), () {});
      // Switching displays also moves the cursor on some peers.
      try {
        await sessionRefreshVideo(ffi.sessionId, ffi.ffiModel.pi);
      } catch (error) {
        debugPrint('iOS frame refresh: $error');
      }
    });
  }

  void reset() {
    _frameCheck?.cancel();
    _token = ++_nextToken;
    _hidden = false;
    _controller = false;
    _pausedDisplay = null;
    _pending = Future.value();
  }

  // A delayed background callback must never pause an already restored session.
  Future<void> handlePlayback(FFI ffi, String event,
      {required bool foreground}) async {
    if (event == 'pipHidden' || event == 'pipPause') {
      if (!foreground) await setHidden(ffi, true);
    } else if (event == 'pipPlay') {
      await setHidden(ffi, false);
    } else if (event == 'pipRefresh' && !paused) {
      await sessionRefreshVideo(ffi.sessionId, ffi.ffiModel.pi);
    }
  }

  Future<void> setHidden(FFI ffi, bool hidden) {
    final wasPaused = paused;
    _hidden = hidden;
    return wasPaused == paused ? _pending : _sync(ffi);
  }

  Future<void> setController(FFI ffi, bool enabled) {
    final wasPaused = paused;
    _controller = enabled;
    return wasPaused == paused ? _pending : _sync(ffi);
  }

  // Selecting a different monitor also subscribes to it in the native client.
  void onDisplayChanged(FFI ffi) {
    if (paused && _pausedDisplay != ffi.ffiModel.pi.currentDisplay) {
      _sync(ffi);
    }
  }

  Future<void> _sync(FFI ffi) {
    final suspend = paused;
    _pausedDisplay = suspend ? ffi.ffiModel.pi.currentDisplay : null;
    final current = token;
    final id = ffi.sessionId;
    bool active() =>
        current == token &&
        !ffi.closed &&
        ffi.sessionId == id &&
        !ffi.ffiModel.waitForFirstImage.value;

    // A quick return must not let the unsubscribe finish after the restore.
    _pending = _pending.then((_) async {
      if (!active() || suspend != paused) return;
      final pi = ffi.ffiModel.pi;
      if (pi.isSupportMultiUiSession && pi.displays.isNotEmpty) {
        // CaptureDisplays with an empty set drops only this connection's
        // video subscriptions. Leave the selected display and canvas alone.
        final display = pi.currentDisplay;
        final displays = suspend
            ? Int32List(0)
            : display == kAllDisplayValue
                ? Int32List.fromList(
                    List.generate(pi.displays.length, (i) => i))
                : Int32List.fromList([display]);
        await bind.sessionSwitchDisplay(
            isDesktop: false, sessionId: id, value: displays);
      }
      if (!suspend && !paused && active()) {
        await sessionRefreshVideo(id, pi);
      }
    }).catchError((Object error) {
      debugPrint('iOS display subscription: $error');
    });
    return _pending;
  }
}
