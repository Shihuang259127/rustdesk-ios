import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'session_actions.dart';

enum DictationResult { sent, cancelled, unavailable, revised, failed }

/// One recognition attempt, bound to a single remote connection.
class IosLiveDictation {
  IosLiveDictation({
    required this.canSend,
    required this.send,
    required this.onChanged,
  });

  final bool Function() canSend;
  final Future<void> Function(String) send;
  final VoidCallback onChanged;

  static int _nextId = 0;
  final int _id = ++_nextId;
  final _done = Completer<DictationResult>();
  Future<void> _pending = Future.value();
  Timer? _pause, _timeout;
  String _last = '', _queued = '';
  bool _started = false, _finishing = false, _draining = false;

  bool get started => _started;
  bool get finishing => _finishing || _draining;

  Future<DictationResult> start() {
    if (!canSend()) return Future.value(DictationResult.cancelled);
    remoteChannel.setMethodCallHandler(_event);
    // A permission prompt may stay open after this attempt is cancelled.
    unawaited(_listen());
    return _done.future;
  }

  Future<void> _listen() async {
    try {
      final ok = await remoteChannel.invokeMethod<bool>('listen', _id);
      if (!_done.isCompleted && !_draining) {
        if (ok != true) {
          _close(DictationResult.unavailable);
        } else if (!canSend()) {
          cancel();
        } else {
          _started = true;
          onChanged();
        }
      }
    } on PlatformException {
      _close(DictationResult.unavailable);
    } on MissingPluginException {
      _close(DictationResult.unavailable);
    }
  }

  Future<void> _event(MethodCall call) async {
    final args = call.arguments;
    if (_done.isCompleted || _draining || args is! Map || args['id'] != _id) {
      return;
    }
    if (!canSend()) return cancel();
    if (call.method == 'liveFinished') {
      if (args['error'] == true) {
        _close(DictationResult.failed);
      } else {
        _flush(DictationResult.sent);
      }
    } else if (call.method == 'livePartial' && args['text'] is String) {
      // Tab and Enter are explicit actions, including when using dictation.
      final next =
          (args['text'] as String).replaceAll(RegExp(r'[\r\n\t]+'), ' ');
      if (next == _last) return;
      _pause?.cancel();
      final previous = _last.characters.iterator;
      final current = next.characters.iterator;
      var end = 0;
      while (previous.moveNext() &&
          current.moveNext() &&
          previous.current == current.current) {
        end += current.current.length;
      }
      _last = next;
      // Speech returns the entire hypothesis, often rewriting its tail.
      // Only append text shared by consecutive results or stable over a pause.
      if (end > _queued.length && next.startsWith(_queued)) {
        _append(next.substring(0, end));
      }
      if (!_finishing) {
        _pause = Timer(const Duration(milliseconds: 650), () => _append(_last));
      }
    }
  }

  void _append(String text) {
    if (_done.isCompleted || !canSend()) return cancel();
    if (!text.startsWith(_queued)) {
      // No reliable remote selection or undo range. Never backspace user text.
      _close(DictationResult.revised);
      return;
    }
    if (_queued == text) return;
    final delta = text.substring(_queued.length);
    _queued = text;
    _pending = _pending.then((_) async {
      if (_done.isCompleted || !canSend()) return cancel();
      try {
        await send(delta);
      } catch (_) {
        _close(DictationResult.failed);
      }
    });
  }

  Future<DictationResult> finish() {
    if (!_done.isCompleted && !finishing) {
      if (!_started || !canSend()) {
        cancel();
      } else {
        _finishing = true;
        _pause?.cancel();
        onChanged();
        // Keep the best available text on timeout but never submit an
        // incomplete phrase with a queued Enter or Tab.
        void interrupted() => _flush(DictationResult.failed);
        _timeout = Timer(const Duration(milliseconds: 1500), interrupted);
        remoteChannel.invokeMethod<bool>('finishListening').then((ok) {
          if (ok != true) interrupted();
        }, onError: (Object _) => interrupted());
      }
    }
    return _done.future;
  }

  Future<void> _flush(DictationResult result) async {
    if (_done.isCompleted || _draining) return;
    _draining = true;
    _pause?.cancel();
    _timeout?.cancel();
    _append(_last);
    await _pending;
    _close(result);
  }

  void cancel() => _close(DictationResult.cancelled);

  void _close(DictationResult result) {
    if (_done.isCompleted) return;
    _pause?.cancel();
    _timeout?.cancel();
    remoteChannel.setMethodCallHandler(null);
    remoteChannel.invokeMethod<void>('stopListening').catchError((Object _) {});
    _done.complete(result);
  }
}
