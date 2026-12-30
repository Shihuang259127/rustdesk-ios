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
    required this.onChanged,
    required this.review,
  });

  final bool Function() canSend;
  final Future<void> Function(String) send;
  final VoidCallback onChanged;
  final bool review;
  final level = ValueNotifier<double>(0);
  final transcript = ValueNotifier<String>('');

  static int _nextId = 0;
  final _id = ++_nextId;
  final _done = Completer<DictationResult>();
  Timer? _timeout;
  bool _offline = false;
  String _last = '';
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
    if (call.method == 'offlineStarted') {
      _offline = true;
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
    } else if (call.method == 'liveFinished') {
      // Silence may finish recognition before the user has chosen a gesture.
      _ended = true;
      _failed = args['error'] == true;
      if (_offline) {
        // Apple previews never authorize a write. The offline engine delivers the final
        // transcript and completion together, including an empty result.
        final text = args['text'];
        final finalText = text is String
            ? text.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim()
            : '';
        if (_failed || finalText.isEmpty) {
          _failed = true;
        } else {
          _last = finalText;
          transcript.value = finalText;
        }
      }
      if (finishing) {
        _drain();
      } else {
        level.value = 0;
        onChanged();
      }
    }
  }

  Future<DictationResult> finish({bool edit = false, bool discard = false}) {
    if (_done.isCompleted || finishing) return _done.future;
    if (!_started || !canSend()) {
      cancel();
      return _done.future;
    }
    _release = discard
        ? DictationResult.discarded
        : edit || review
            ? DictationResult.draft
            : DictationResult.sent;
    onChanged();
    if (discard || _ended) {
      _drain();
    } else {
      void interrupted() {
        if (_draining || _done.isCompleted) return;
        _failed = true;
        _drain();
      }

      _timeout = Timer(
          _offline
              ? const Duration(seconds: 45)
              : const Duration(milliseconds: 1500),
          interrupted);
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
    _stop();
    if (!canSend()) return cancel();
    final result = _release!;
    if (result != DictationResult.sent) {
      _close(result);
      return;
    }
    // Only a successful final event and a release authorize one remote write.
    if (_failed) {
      _close(DictationResult.failed);
      return;
    }
    if (_last.isEmpty) {
      _close(DictationResult.draft);
      return;
    }
    try {
      await send(_last);
      _close(DictationResult.sent);
    } catch (_) {
      _close(DictationResult.failed);
    }
  }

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
