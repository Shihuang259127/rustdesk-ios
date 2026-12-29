import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'session_actions.dart';

enum DictationResult { sent, draft, discarded, cancelled, unavailable, failed }

/// One press, one recognition task and one remote connection.
class IosLiveDictation {
  IosLiveDictation({
    required this.canSend,
    required this.send,
    required this.backspace,
    required this.onChanged,
    required this.live,
  });

  final bool Function() canSend;
  final Future<void> Function(String) send;
  final Future<void> Function() backspace;
  final VoidCallback onChanged;
  final bool live;
  final level = ValueNotifier<double>(0);
  final transcript = ValueNotifier<String>('');

  static int _nextId = 0;
  final _id = ++_nextId;
  final _done = Completer<DictationResult>();
  Future<void> _pending = Future.value();
  Timer? _timeout;
  bool _qwen = false;
  String _last = '', _typed = '', _target = '';
  bool _started = false, _ended = false, _failed = false, _draining = false;
  DictationResult? _release;

  String get draft => _last;
  bool get started => _started;
  bool get ended => _ended;
  bool get finishing => _release != null;

  Future<DictationResult> start() {
    if (!canSend()) return Future.value(DictationResult.cancelled);
    remoteChannel.setMethodCallHandler(_event);
    // A permission prompt may stay open after the finger is lifted.
    unawaited(_listen());
    return _done.future;
  }

  Future<void> _listen() async {
    try {
      final ok = await remoteChannel.invokeMethod<bool>('listen', _id);
      if (_done.isCompleted || _draining) return;
      if (ok != true) {
        _close(DictationResult.unavailable);
      } else if (!canSend()) {
        cancel();
      } else {
        _started = true;
        onChanged();
      }
    } on PlatformException {
      _close(DictationResult.unavailable);
    } on MissingPluginException {
      _close(DictationResult.unavailable);
    }
  }

  Future<void> _event(MethodCall call) async {
    final args = call.arguments;
    if (_done.isCompleted ||
        _draining ||
        _ended ||
        args is! Map ||
        args['id'] != _id) return;
    if (!canSend()) return cancel();
    if (call.method == 'qwenStarted') {
      _qwen = true;
    } else if (call.method == 'liveLevel') {
      final value = args['level'];
      if (value is num && value.isFinite) {
        level.value = value.clamp(0.0, 1.0).toDouble();
      }
    } else if (call.method == 'livePartial' && args['text'] is String) {
      // Speech returns the whole phrase. Tab and Enter stay explicit actions.
      final next =
          (args['text'] as String).replaceAll(RegExp(r'[\r\n\t]+'), ' ');
      if (next.trim().isEmpty || next == _last) return;
      _last = next;
      transcript.value = next;
      if (live && _release != DictationResult.draft) _queue(next);
    } else if (call.method == 'liveFinished') {
      // Silence may finish recognition before the user has chosen a gesture.
      _ended = true;
      _failed = args['error'] == true;
      if (finishing) {
        _drain();
      } else {
        level.value = 0;
        onChanged();
      }
    }
  }

  // The peer only accepts text and key events. Serialize replacements and
  // track completed bridge calls, never the guessed length of pending speech.
  void _queue(String target) {
    if (_target == target) return;
    _target = target;
    _pending = _pending.then((_) async {
      if (_done.isCompleted || target != _target) return;
      try {
        final old = _typed.characters.iterator;
        final next = target.characters.iterator;
        var common = 0;
        while (
            old.moveNext() && next.moveNext() && old.current == next.current) {
          common += old.current.length;
        }
        // A single emoji or combining sequence is one editing operation.
        for (final char
            in _typed.substring(common).characters.toList().reversed) {
          if (_done.isCompleted || target != _target) return;
          if (!canSend()) return cancel();
          await backspace();
          _typed = _typed.substring(0, _typed.length - char.length);
        }
        if (_done.isCompleted || target != _target || target.length == common) {
          return;
        }
        if (!canSend()) return cancel();
        await send(target.substring(common));
        _typed = target;
      } catch (_) {
        _close(DictationResult.failed);
      }
    });
  }

  Future<DictationResult> finish({bool edit = false, bool discard = false}) {
    if (_done.isCompleted || finishing) return _done.future;
    if (!_started || !canSend()) {
      cancel();
      return _done.future;
    }
    _release = discard
        ? DictationResult.discarded
        : edit || !live
            ? DictationResult.draft
            : DictationResult.sent;
    onChanged();
    if (_release != DictationResult.sent) _queue('');
    if (discard || _ended) {
      _drain();
    } else {
      void interrupted() {
        if (_draining || _done.isCompleted) return;
        _failed = true;
        _drain();
      }

      _timeout = Timer(_qwen ? const Duration(seconds: 45) : const Duration(milliseconds: 1500), interrupted);
      remoteChannel.invokeMethod<bool>('finishListening').then((ok) {
        if (ok != true) interrupted();
      }, onError: (Object _) => interrupted());
    }
    return _done.future;
  }

  Future<void> _drain() async {
    if (_done.isCompleted || _draining) return;
    _draining = true;
    _timeout?.cancel();
    // Stop capturing immediately on discard even if undo takes multiple keys.
    _stop();
    await _pending;
    if (_done.isCompleted) return;
    if (!canSend()) return cancel();
    final result = _release!;
    _close(_failed && result == DictationResult.sent
        ? DictationResult.failed
        : result);
  }

  // Interruptions must never inject deletion into a different session.
  void cancel() => _close(DictationResult.cancelled);

  void _stop() {
    remoteChannel.setMethodCallHandler(null);
    remoteChannel.invokeMethod<void>('stopListening').catchError((Object _) {});
  }

  void _close(DictationResult result) {
    if (_done.isCompleted) return;
    _timeout?.cancel();
    if (!_draining) _stop();
    if (result != DictationResult.draft) _last = '';
    transcript.dispose();
    level.dispose();
    _done.complete(result);
  }
}
