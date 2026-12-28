import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/mobile/ios_diagnostics.dart';

/// The hidden iOS editor holds only the text typed since the last focus change.
/// Listen to editing values, because accepting a candidate can change just the
/// marked range without changing any characters.
class IosRemoteTextController extends TextEditingController {
  // Keep backspace available at the beginning of an otherwise empty field.
  static const _marker = '\u200B';
  static const _initial = TextEditingValue(
      text: _marker, selection: TextSelection.collapsed(offset: 1));
  final void Function(int backspaces, String insertion) onEdit;
  int _generation = 0;
  int get generation => _generation;
  String _sent = '';
  String _beforeClear = '';
  Timer? _replacementTimer;
  bool _wasComposing = false;
  bool _hadMarker = true;

  IosRemoteTextController(this.onEdit) : super.fromValue(_initial) {
    addListener(_sync);
  }

  void reset() {
    IosDiagnostics.current?.record(DiagnosticEvent.editorReset);
    _generation++;
    _resetBuffer();
  }

  void _resetBuffer() {
    _forgetReplacement();
    _sent = '';
    _wasComposing = false;
    _hadMarker = true;
    value = _initial;
  }

  void _forgetReplacement() {
    _replacementTimer?.cancel();
    _replacementTimer = null;
    _beforeClear = '';
  }

  @override
  void dispose() {
    _forgetReplacement();
    super.dispose();
  }

  void _sync() {
    final editing = value;
    final wasComposing = _wasComposing;
    final hadMarker = _hadMarker;
    _hadMarker = editing.text.startsWith(_marker);
    _wasComposing =
        editing.isComposingRangeValid && !editing.composing.isCollapsed;
    if (wasComposing != _wasComposing) {
      IosDiagnostics.current?.record(DiagnosticEvent.composing, _wasComposing ? 1 : 0);
    }
    final prefix = _wasComposing
        ? editing.text.substring(0, editing.composing.start)
        : editing.text;
    final current = prefix.startsWith(_marker) ? prefix.substring(1) : prefix;
    // An IME can mark an already sent word for correction. Wait until it
    // commits before deleting anything from the remote document.
    if (_wasComposing && !current.startsWith(_sent)) return;
    if (editing.text.isEmpty && !_wasComposing) {
      // An IME replacement can discard the whole buffer including its marker.
      // That must never erase the previously committed text on the computer.
      final backspace = !wasComposing &&
          (_sent.isEmpty || (!hadMarker && _sent.characters.length == 1));
      final previous = _sent;
      _resetBuffer();
      // Some keyboards clear even the sentinel before restoring the entire
      // dictation buffer. Keep the previous committed value briefly.
      if (!backspace && previous.isNotEmpty) {
        _beforeClear = previous;
        _replacementTimer =
            Timer(const Duration(milliseconds: 750), _forgetReplacement);
      }
      if (backspace) onEdit(1, '');
      return;
    }
    if (_beforeClear.isNotEmpty && current.isNotEmpty) {
      // A partial marked replacement is not the final transcript.
      if (_wasComposing) return;
      final old = _beforeClear;
      _forgetReplacement();
      IosDiagnostics.current?.record(DiagnosticEvent.repeat, old.length, current.length);
      if (current.startsWith(old)) {
        _sent = old;
      } else {
        // Only revise a short tail with a substantial unchanged context.
        // Never backspace across a submitted line or a focus change.
        final prefixLength = _commonPrefix(old, current);
        final tail = old.substring(prefixLength);
        if (old.substring(0, prefixLength).characters.length >= 6 &&
            tail.characters.length <= 16 &&
            !tail.contains(RegExp(r'[\r\n\t]'))) {
          _sent = old;
        }
      }
    }
    if (_sent == current) return;
    if (current.startsWith(_sent)) {
      final addition = current.substring(_sent.length);
      _sent = current;
      onEdit(0, addition);
      return;
    }
    // Diff in graphemes. UTF-16 offsets can split an emoji or send two deletes.
    final common = _commonPrefix(_sent, current);
    final count = _sent.substring(common).characters.length;
    _sent = current;
    onEdit(count, current.substring(common));
  }

  static int _commonPrefix(String previous, String current) {
    final before = previous.characters.iterator;
    final after = current.characters.iterator;
    var common = 0;
    while (before.moveNext() &&
        after.moveNext() &&
        before.current == after.current) {
      common += before.current.length;
    }
    return common;
  }
}
