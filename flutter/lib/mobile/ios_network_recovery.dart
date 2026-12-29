import 'dart:async';

import 'package:flutter/foundation.dart';

import 'ios_diagnostics.dart';

/// Observes only established iOS desktop sessions. The transport still owns
/// normal timeout detection, relay selection and retry eligibility.
class IosNetworkRecovery {
  IosNetworkRecovery(this.path,
      {required this.refresh,
      required this.retry,
      required this.waitOffline,
      required this.canProbe})
      : _last = path.value {
    path.addListener(_changed);
  }

  final ValueListenable<DiagnosticEvent?> path;
  final VoidCallback refresh, retry, waitOffline;
  final bool Function() canProbe;
  DiagnosticEvent? _last;
  Timer? _settle, _expiry, _gap, _minimum;
  bool _elapsed = false;
  int _silent = 0;
  bool _established = false, _live = false, _pending = false;
  bool get offline => path.value == DiagnosticEvent.offline;
  bool get recovering => _established && !_live;

  void receivedFrame() {
    if (_expiry != null) _cancelChecks();
  }

  void firstFrame() {
    _cancelChecks();
    _established = _live = true;
    _pending = false;
  }

  void stop() {
    _cancelChecks();
    _established = _live = _pending = false;
  }

  void dispose() {
    path.removeListener(_changed);
    stop();
  }

  // A retryable error supersedes any checks for the old connection.
  // Online, leave the original backoff in charge unless the path changes.
  bool pendingRetry() {
    if (!_established) return false;
    _cancelChecks();
    _live = false;
    _pending = true;
    if (offline) waitOffline();
    return offline;
  }

  void connecting() {
    _cancelChecks();
    _live = _pending = false;
  }

  void _changed() {
    final previous = _last;
    _last = path.value;
    _cancelChecks();
    if (!_established) return;
    if (offline) {
      if (_pending) waitOffline();
      return;
    }
    if (previous == null) return;
    _settle = Timer(const Duration(milliseconds: 750), () {
      if (_pending) {
        connecting();
        retry();
      } else if (_live) {
        // Start measuring silence from the first complete reporting interval.
        _silent = -1;
        _expiry = Timer(const Duration(seconds: 18), _cancelChecks);
      }
    });
  }

  void _cancelChecks() {
    _settle?.cancel();
    _expiry?.cancel();
    _expiry = null;
    _gap?.cancel();
    _minimum?.cancel();
    _elapsed = false;
    _silent = 0;
  }

  // Rust publishes received bytes every second, including heartbeat traffic.
  // Zero video FPS or missing reports alone must never drop a connection.
  void quality(Map<String, dynamic> event) {
    if (_expiry == null) return;
    if (!canProbe() || (event['delay'] ?? '') != '') {
      _cancelChecks();
      return;
    }
    final speed = event['speed'];
    if (speed == null || speed == '') return;
    if (speed != '0.00kB/s') {
      _cancelChecks();
      return;
    }
    if (_silent < 0) {
      // Queued status events can arrive together after iOS resumes the app.
      _minimum = Timer(const Duration(seconds: 9), () => _elapsed = true);
      _silent = 0;
      return;
    }
    _gap?.cancel();
    _gap = Timer(const Duration(seconds: 3), _cancelChecks);
    _silent++;
    if (_silent == 3) refresh();
    if (_silent >= 10 && _elapsed) {
      connecting();
      retry();
    }
  }
}
