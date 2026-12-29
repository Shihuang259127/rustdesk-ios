import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/mobile/ios_diagnostics.dart';

/// Keep Flutter's focus, keyboard and selection handling, but ask iOS for
/// the actual edit ranges instead of guessing whether a clear was a deletion.
class IosRemoteEditor extends EditableText {
  IosRemoteEditor({
    super.key,
    required IosRemoteTextController controller,
    required super.focusNode,
  }) : super(
          controller: controller,
          style: const TextStyle(color: Color(0)),
          cursorColor: const Color(0),
          backgroundCursorColor: const Color(0),
          showCursor: false,
          enableInteractiveSelection: false,
          autocorrect: false,
          smartDashesType: SmartDashesType.disabled,
          smartQuotesType: SmartQuotesType.disabled,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          maxLines: null,
        );

  @override
  EditableTextState createState() => _IosRemoteEditorState();
}

class _IosRemoteEditorState extends EditableTextState with DeltaTextInputClient {
  @override
  TextInputConfiguration get textInputConfiguration =>
      super.textInputConfiguration.copyWith(enableDeltaModel: true);

  @override
  void updateEditingValueWithDeltas(List<TextEditingDelta> deltas) {
    if (!widget.focusNode.hasPrimaryFocus || deltas.isEmpty) return;
    final editor = widget.controller as IosRemoteTextController;
    var next = editor.value;
    String? shortened;
    for (final delta in deltas) {
      // UIKit can queue an insertion before it receives our empty marker.
      // Never reapply an older editor's range to a new document.
      if (delta.oldText != next.text &&
          !(delta.oldText.isEmpty && next.text == IosRemoteTextController._marker)) {
        return;
      }
      if (delta is TextEditingDeltaReplacement &&
          delta.replacedRange.end == next.text.length) {
        shortened = next.text.substring(0, delta.replacedRange.start);
      }
      next = delta.apply(next);
      if (delta is TextEditingDeltaDeletion) shortened = next.text;
    }
    // Keep the deletion evidence even when UIKit delivered the refill
    // in the same batch. Do not send intermediate deletes to the peer.
    if (shortened != null && shortened != next.text &&
        next.text.startsWith(shortened)) {
      editor._rememberDeletion(IosRemoteTextController._withoutMarker(shortened));
    }
    editor._applyingDelta = true;
    try {
      super.updateEditingValue(next);
    } finally {
      editor._applyingDelta = false;
    }
  }
}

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
  String _deletedDraft = '';
  String _draftPrefix = '';
  Timer? _replacementTimer;
  bool _wasComposing = false;
  bool _hadMarker = true;
  bool _applyingDelta = false;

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
    _deletedDraft = '';
    _draftPrefix = '';
  }

  @override
  void dispose() {
    _forgetReplacement();
    super.dispose();
  }

  static String _withoutMarker(String text) =>
      text.startsWith(_marker) ? text.substring(1) : text;

  void _rememberDeletion(String prefix) {
    if (prefix == _sent || !_sent.startsWith(prefix)) return;
    final removed = _sent.substring(prefix.length);
    final draft = _draftPrefix == _sent ? removed + _deletedDraft : removed;
    _forgetReplacement();
    if (draft.length <= 256 && !draft.contains(RegExp(r'[\r\n\t]'))) {
      _draftPrefix = prefix;
      _deletedDraft = draft;
      _replacementTimer =
          Timer(const Duration(milliseconds: 750), _forgetReplacement);
    }
  }

  void _sync() {
    final editing = value;
    final wasComposing = _wasComposing;
    final hadMarker = _hadMarker;
    _hadMarker = editing.text.startsWith(_marker);
    _wasComposing =
        editing.isComposingRangeValid && !editing.composing.isCollapsed;
    if (wasComposing != _wasComposing) {
      IosDiagnostics.current
          ?.record(DiagnosticEvent.composing, _wasComposing ? 1 : 0);
    }
    final prefix = _wasComposing
        ? editing.text.substring(0, editing.composing.start)
        : editing.text;
    final current = _withoutMarker(prefix);
    if (_applyingDelta && editing.text.isEmpty) {
      if (_sent.isEmpty) {
        _resetBuffer();
        if (!wasComposing && hadMarker) onEdit(1, '');
      } else {
        _rememberDeletion('');
        _publish('');
        // Restore the backspace marker without losing a pending refill.
        _hadMarker = true;
        value = _initial;
      }
      return;
    }
    // Snapshot-only clients cannot distinguish a buffer reset from a delete.
    // The first marked update arrived in time. Its final commit can take
    // longer than the idle clear timeout, even with an empty committed prefix.
    if (_beforeClear.isNotEmpty && _wasComposing) {
      _replacementTimer?.cancel();
      _replacementTimer = null;
      return;
    }
    if (_beforeClear.isNotEmpty && current.isEmpty &&
        (wasComposing || editing.text.isEmpty)) {
      _forgetReplacement();
      // A second clear cancels a provisional refill, not a remote backspace.
      if (editing.text.isEmpty) _resetBuffer();
      return;
    }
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
      final old = _beforeClear;
      // Some keyboards rebuild a sentence in several unmarked insertions.
      // A strict prefix is ambiguous until it diverges, catches up or stops.
      if (current.length < old.length && old.startsWith(current) &&
          !current.contains(RegExp(r'[\r\n\t]'))) {
        _replacementTimer?.cancel();
        _replacementTimer = Timer(const Duration(milliseconds: 750), () {
          _forgetReplacement();
          _sync();
        });
        return;
      }
      _forgetReplacement();
      IosDiagnostics.current
          ?.record(DiagnosticEvent.repeat, old.length, current.length);
      if (current.startsWith(old)) {
        _sent = old;
      } else {
        // Only revise a short tail with a substantial unchanged context.
        // Never backspace across a submitted line or a focus change.
        final prefixLength = _commonPrefix(old, current);
        final tail = old.substring(prefixLength);
        if ((old.substring(0, prefixLength).characters.length >= 6 ||
                _correctsRepetition(old, current, prefixLength)) &&
            tail.characters.length <= 16 &&
            !tail.contains(RegExp(r'[\r\n\t]'))) {
          _sent = old;
        }
      }
    }
    if (_sent == current) return;
    // A keyboard can restore a deleted draft and append its revision.
    if (!_wasComposing && _sent.startsWith(current)) {
      _rememberDeletion(current);
    } else if (!_wasComposing && _deletedDraft.isNotEmpty) {
      final restored = _draftPrefix + _deletedDraft;
      // Some IMEs restore the old phrase in chunks before appending the
      // final transcript. Keep tracking only while the prefix still matches.
      if (!restored.startsWith(current) || !current.startsWith(_draftPrefix)) {
        final draft = _deletedDraft;
        final before = _draftPrefix;
        _forgetReplacement();
        if (current.startsWith(restored) &&
            restored.startsWith(_sent) &&
            _correctsRepetition(draft, current.substring(restored.length))) {
          final revised = current.substring(restored.length);
          IosDiagnostics.current?.record(
              DiagnosticEvent.repeat, draft.length, revised.length);
          final corrected = (_hadMarker ? _marker : '') + before + revised;
          value = TextEditingValue(
              text: corrected,
              selection: TextSelection.collapsed(offset: corrected.length));
          return;
        }
      }
    }
    _publish(current);
  }

  void _publish(String current) {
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
    // The remote caret cannot safely backspace across submitted input.
    if (_sent.substring(common).contains(RegExp(r'[\r\n\t]'))) {
      _resetBuffer();
      return;
    }
    _sent = current;
    onEdit(count, current.substring(common));
  }

  static bool _correctsRepetition(String old, String revised, [int? prefix]) {
    final common = prefix ?? _commonPrefix(old, revised);
    final shared = old.substring(0, common).characters;
    final tail = old.substring(common);
    final following = tail.characters.skip(1).take(2);
    return shared.length >= 3 &&
        tail.startsWith(shared.last) &&
        following.length == 2 &&
        revised.substring(common).startsWith(following.toString());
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
