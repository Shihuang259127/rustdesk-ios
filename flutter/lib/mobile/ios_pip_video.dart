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
  Future<void> _pending = Future.value();

  void reset() {
    _token = ++_nextToken;
    _hidden = false;
    _pending = Future.value();
  }

  Future<void> setHidden(FFI ffi, bool hidden) {
    if (hidden == _hidden) return _pending;
    _hidden = hidden;
    final current = token;
    final id = ffi.sessionId;
    bool active() =>
        current == token &&
        !ffi.closed &&
        ffi.sessionId == id &&
        !ffi.ffiModel.waitForFirstImage.value;

    // A quick return must not let the unsubscribe finish after the restore.
    _pending = _pending.then((_) async {
      if (!active() || hidden != _hidden) return;
      final pi = ffi.ffiModel.pi;
      if (pi.isSupportMultiUiSession && pi.displays.isNotEmpty) {
        // CaptureDisplays with an empty set drops only this connection's
        // video subscriptions. Leave the selected display and canvas alone.
        final display = pi.currentDisplay;
        final displays = hidden
            ? Int32List(0)
            : display == kAllDisplayValue
                ? Int32List.fromList(
                    List.generate(pi.displays.length, (i) => i))
                : Int32List.fromList([display]);
        await bind.sessionSwitchDisplay(
            isDesktop: false, sessionId: id, value: displays);
      }
      if (!hidden && !_hidden && active()) {
        await sessionRefreshVideo(id, pi);
      }
    }).catchError((Object error) {
      debugPrint('PiP display subscription: $error');
    });
    return _pending;
  }
}
