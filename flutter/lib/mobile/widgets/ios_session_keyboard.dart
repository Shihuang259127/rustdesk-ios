import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common.dart';
import '../../models/input_model.dart';
import 'mobile_surface.dart';
import 'ios_voice_panel.dart';
import 'ios_shortcuts.dart';
import 'session_actions.dart';

enum KeyboardPanel { system, computer, shortcuts }

/// Only the presentation changes. Text composition stays in RemotePage's
/// native text field and individual keys use the session's InputModel.
class IosSessionKeyboard extends StatefulWidget {
  const IosSessionKeyboard({
    super.key,
    required this.panel,
    this.onRight = false,
    required this.onPanel,
    required this.canSend,
    required this.input,
    required this.onPrompt,
    required this.onChord,
    this.onSecureAttention,
    this.beforeShortcut,
    this.localEditing = false,
    required this.peerPlatform,
    required this.isMac,
    required this.extended,
    required this.shortcuts,
    required this.onAction,
    this.voice,
    required this.pinned,
    required this.onPin,
  });

  final KeyboardPanel? panel;
  final bool onRight;
  final VoiceHold? voice;
  final ValueChanged<KeyboardPanel?> onPanel;
  final bool Function() canSend;
  final InputModel input;
  final ValueChanged<String> onPrompt, onChord;
  final VoidCallback? onSecureAttention, beforeShortcut;
  final String peerPlatform;
  final bool isMac, extended, pinned, localEditing;
  final VoidCallback onPin;
  final IosShortcuts shortcuts;
  final void Function(QuickAction action, int index) onAction;

  @override
  State<IosSessionKeyboard> createState() => _IosSessionKeyboardState();
}

class _IosSessionKeyboardState extends State<IosSessionKeyboard> {
  static const _toolbarHeight = iosToolbarHeight;
  static const _bottomGap = iosKeyGap;
  var section = 0;
  bool functions = false;
  final _pages = PageController(keepPage: false);
  int _page = 0;

  // Remember only docked keyboard heights, keyed by width and orientation.
  // During the reverse switch Flutter paints the last custom panel underneath
  // UIKit until its keyboard has covered it. Hardware keyboards may never dock.
  final _heights = <(int, Orientation), double>{};
  KeyboardPanel? _underlay;
  Timer? _fallback;

  @override
  void didUpdateWidget(IosSessionKeyboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.panel != widget.panel) {
      _fallback?.cancel();
      _underlay = null;
      // Only a bottom panel can be covered by the incoming iOS keyboard.
      if (!oldWidget.onRight &&
          widget.panel == KeyboardPanel.system &&
          (oldWidget.panel == KeyboardPanel.computer ||
              oldWidget.panel == KeyboardPanel.shortcuts)) {
        _underlay = oldWidget.panel;
        _fallback = Timer(const Duration(milliseconds: 450), () {
          if (mounted && _underlay != null) setState(() => _underlay = null);
        });
      } else if (widget.panel != KeyboardPanel.shortcuts) {
        _page = 0;
      }
    }
    if (oldWidget.extended != widget.extended) _page = 0;
  }

  @override
  void dispose() {
    _fallback?.cancel();
    _pages.dispose();
    super.dispose();
  }

  void _send(String name) {
    if (widget.canSend()) widget.input.inputKey(name);
  }

  bool get _zh => Localizations.localeOf(context).languageCode == 'zh';
  bool get _windows => widget.peerPlatform == 'Windows';
  bool get _linux => widget.peerPlatform == 'Linux';
  Color get _ink => iosInk(context);
  Color get _muted => iosSecondary(context);

  Widget _key(String label, VoidCallback? tap,
      {bool selected = false,
      bool shortcut = false,
      String? hint,
      IconData? icon,
      bool functionKey = false,
      String? symbol}) {
    final tile = shortcut || hint != null;
    final special = functionKey || icon != null;
    final color = selected
        ? iosPrimary(context)
        : tile
            ? iosBadge(context)
            : special
                ? iosSpecialKey(context)
                : iosCharacterKey(context);
    return Padding(
      padding: EdgeInsets.all(tile ? 3 : 2.5),
      child: DecoratedBox(
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(iosKeyRadius),
            boxShadow: tile
                ? null
                : const [
                    BoxShadow(color: Color(0x46000000), offset: Offset(0, 1.2))
                  ]),
        child: Material(
          color: color,
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(iosKeyRadius),
          child: InkWell(
            splashFactory: NoSplash.splashFactory,
            highlightColor: _ink.withOpacity(.12),
            onTap: tap == null
                ? null
                : () {
                    if (!widget.canSend()) return;
                    if (tile && isIOS) HapticFeedback.lightImpact();
                    tap();
                  },
            child: Center(
                child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (symbol != null)
                      Text(symbol,
                          style: TextStyle(fontSize: 11, color: _muted)),
                    if (icon != null)
                      Icon(icon,
                          semanticLabel: label,
                          size: 22,
                          color: selected ? Colors.white : _ink)
                    else
                      Text(label,
                          style: TextStyle(
                              color: selected ? Colors.white : _ink,
                              fontWeight: FontWeight.w400,
                              fontSize: tile
                                  ? 15
                                  : label.length > 1
                                      ? 15
                                      : 21)),
                    if (hint != null)
                      ExcludeSemantics(
                          excluding: hint == label,
                          child: Text(hint,
                              style: TextStyle(
                                  fontSize: 11,
                                  height: 1.6,
                                  color: selected ? Colors.white70 : _muted))),
                  ])),
            )),
          ),
        ),
      ),
    );
  }

  List<Widget> _modifiers() {
    final input = widget.input;
    Widget modifier(String label, bool active, VoidCallback change) => _key(
          label,
          () => setState(change),
          functionKey: true,
          selected: active,
          icon: label == 'Shift' ? Icons.arrow_upward_rounded : null,
        );
    return [
      modifier('Ctrl', input.ctrl, () => input.ctrl = !input.ctrl),
      if (_windows) _key('Win', () => _send('Meta'), functionKey: true),
      modifier(
          _windows
              ? 'Win+'
              : widget.isMac
                  ? 'Cmd'
                  : _linux
                      ? 'Super'
                      : 'Win',
          input.command,
          () => input.command = !input.command),
      modifier(widget.isMac ? 'Option' : 'Alt', input.alt,
          () => input.alt = !input.alt),
      modifier('Shift', input.shift, () => input.shift = !input.shift),
    ];
  }

  void _execute(IosShortcut item) {
    if (!widget.canSend()) return;
    widget.beforeShortcut?.call();
    item.execute(
      onKey: widget.input.inputKey,
      onPrompt: widget.onPrompt,
      onChord: widget.onChord,
      onSecureAttention: widget.onSecureAttention,
    );
  }

  Widget _row(List<Widget> items, {required double height}) => SizedBox(
      height: height,
      child: Row(children: [for (final key in items) Expanded(child: key)]));

  Widget _computerTab(String label, bool isFunctions) {
    final selected = functions == isFunctions;
    return Expanded(
        child: Semantics(
            selected: selected,
            button: true,
            child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (!selected) setState(() => functions = isFunctions);
                },
                child: Container(
                    alignment: Alignment.center,
                    margin:
                        const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                    decoration: BoxDecoration(
                        color: selected ? iosSpecialKey(context) : null,
                        borderRadius: BorderRadius.circular(6)),
                    child: Text(label,
                        style: TextStyle(
                            fontSize: 14,
                            color: _ink,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w400))))));
  }

  Widget _computer(double height) {
    final mods = _modifiers();
    final compact = !widget.onRight &&
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final rows = functions && !compact ? 6 : 5;
    final rowHeight = (height / rows).clamp(compact ? 22.0 : 29.0, 62.0);
    Widget special(String label, String code) =>
        _key(label, () => _send(code), functionKey: true);
    Widget backspace() => _key('Backspace', () => _send('VK_BACK'),
        icon: Icons.backspace_outlined);
    const punctuation = {
      '`': '~',
      '-': '_',
      '=': '+',
      '[': '{',
      ']': '}',
      r'\': '|',
      ';': ':',
      "'": '"',
      ',': '<',
      '.': '>',
      '/': '?',
    };
    const symbols = ['!', '@', '#', r'$', '%', '^', '&', '*', '(', ')'];
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
          height: iosToolbarHeight,
          child: Row(children: [
            _computerTab(_zh ? '字母数字' : 'ABC  123', false),
            _computerTab(_zh ? '符号功能' : 'Fn', true),
          ])),
      if (functions) ...[
        _row([
          for (final e in punctuation.entries)
            _key(e.key, () => _send(e.key), symbol: e.value),
        ], height: rowHeight),
        for (var start = 1; start <= 12; start += compact ? 12 : 6)
          _row([
            for (var n = start; n < start + (compact ? 12 : 6); n++)
              _key('F$n', () => _send('VK_F$n')),
            if (widget.extended && start == 1) ...[
              special('PrtScr', 'VK_SNAPSHOT'),
              special('ScrLk', 'VK_SCROLL'),
            ],
            if (widget.extended && (compact || start == 7)) ...[
              special('Pause', 'VK_PAUSE'),
              special('Menu', 'Apps'),
            ],
          ], height: rowHeight),
        _row([
          special('Esc', 'VK_ESCAPE'),
          special('Tab', 'VK_TAB'),
          _key('Caps', () => _send('VK_CAPITAL')),
          _key('Ins', () => _send('VK_INSERT')),
          _key('Del', () => _send('VK_DELETE')),
          _key('Home', () => _send('VK_HOME')),
          _key('End', () => _send('VK_END')),
        ], height: rowHeight),
        _row([
          mods.last,
          for (final key in ['Left', 'Up', 'Down', 'Right'])
            _key(shortcutLabel(key, widget.peerPlatform),
                () => _send(Chord.special[key.toLowerCase()]!)),
          _key('PgUp', () => _send('VK_PRIOR')),
          _key('PgDn', () => _send('VK_NEXT')),
          backspace(),
        ], height: rowHeight),
      ] else ...[
        _row([
          for (final (i, char) in '1234567890'.split('').indexed)
            _key(char, () => _send(char), symbol: symbols[i])
        ], height: rowHeight),
        for (final row in ['qwertyuiop', 'asdfghjkl', 'zxcvbnm'])
          _row([
            if (row == 'zxcvbnm') mods.last,
            for (final char in row.split(''))
              _key(char.toUpperCase(), () => _send(char)),
            if (row == 'zxcvbnm') backspace(),
          ], height: rowHeight),
      ],
      SizedBox(
          height: rowHeight,
          child: Row(children: [
            for (final key in mods.take(mods.length - 1))
              Expanded(flex: 5, child: key),
            Expanded(
                flex: 13,
                child: _key(_zh ? '空格' : 'Space', () => _send('VK_SPACE'))),
            Expanded(
                flex: 7,
                child: _key(_zh ? '回车' : 'Enter', () => _send('VK_RETURN'),
                    functionKey: true)),
          ])),
    ]);
  }

  Widget _shortcuts(double height, List<IosShortcut> items) {
    final local = MaterialLocalizations.of(context);
    final labels = _zh
        ? const ['常用', '按键', '系统', '我的']
        : const ['Common', 'Keys', 'System', 'My shortcuts'];
    // Leave the same room for every category so the desktop doesn't jump.
    const footerHeight = 44.0;
    final rowHeight = (height - footerHeight) / 2;
    final keys = [
      for (final item in items.where((item) =>
          item.group == section ||
          (section == 2 &&
              !_windows &&
              !_linux &&
              !widget.isMac &&
              item.group == 1 &&
              item.id.startsWith('F'))))
        _key(item.name, () => _execute(item),
            hint: item.hint(widget.peerPlatform)),
      if (section == 3) ...[
        _key(translate(widget.pinned ? 'Unpin Toolbar' : 'Pin Toolbar'),
            widget.onPin,
            shortcut: true, selected: widget.pinned),
        if (widget.voice case final voice?)
          voice.wrap(_key(_zh ? '按住说话' : 'Hold to talk', null, shortcut: true),
              allowed: widget.canSend),
      ],
    ];
    const pageSize = 6;
    final count = (keys.length / pageSize).ceil();
    if (!_pages.hasClients || _page >= count) _page = 0;
    void move(int delta) {
      _pages.animateToPage(_page + delta,
          duration: const Duration(milliseconds: 210),
          curve: Curves.easeOutCubic);
    }

    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: SessionSegments(
            labels: labels,
            selected: section,
            onChange: (i) {
              if (i == section) return;
              setState(() {
                section = i;
                _page = 0;
              });
            }),
      ),
      SizedBox(
        height: rowHeight * 2,
        child: PageView.builder(
          key: ValueKey((section, widget.extended, count)),
          controller: _pages,
          itemCount: count,
          onPageChanged: (i) => setState(() => _page = i),
          itemBuilder: (_, i) {
            final items = keys.skip(i * pageSize).take(pageSize).toList();
            return Column(children: [
              for (var row = 0; row < 2; row++)
                _row([
                  for (var col = 0; col < 3; col++)
                    if (row * 3 + col < items.length)
                      items[row * 3 + col]
                    else
                      const SizedBox.shrink()
                ], height: rowHeight),
            ]);
          },
        ),
      ),
      SizedBox(
        height: footerHeight,
        child: Row(children: [
          if (count > 1) ...[
            IconButton(
              tooltip: local.previousPageTooltip,
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
              color: _ink,
              onPressed: _page == 0 ? null : () => move(-1),
            ),
            Text('${_page + 1} / $count',
                style: TextStyle(fontSize: 13, color: _ink)),
            IconButton(
              tooltip: local.nextPageTooltip,
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.arrow_forward_ios_rounded, size: 18),
              color: _ink,
              onPressed: _page == count - 1 ? null : () => move(1),
            ),
          ] else
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Text(widget.isMac ? 'macOS' : widget.peerPlatform,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: _muted, fontSize: 13)),
              ),
            ),
          Expanded(
            flex: 2,
            child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                    style: TextButton.styleFrom(
                        foregroundColor: _ink,
                        padding: const EdgeInsets.symmetric(horizontal: 3)),
                    onPressed: () => widget.onAction(QuickAction.settings, 0),
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                            _zh
                                ? '管理与自定义'
                                : translate('Configure shortcuts...'),
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w500))))),
          ),
        ]),
      ),
    ]);
  }

  Widget _toolbar(BuildContext context, double width, List<IosShortcut> items) {
    final local = MaterialLocalizations.of(context);
    final system = widget.panel == KeyboardPanel.system || widget.panel == null;
    final shortcuts = widget.panel == KeyboardPanel.shortcuts;
    final title = system
        ? (_zh ? '电脑键盘' : 'PC keyboard')
        : (_zh ? '系统键盘' : 'System keyboard');
    void more() => widget
        .onPanel(shortcuts ? KeyboardPanel.system : KeyboardPanel.shortcuts);
    final byId = {for (final item in items) item.id: item};
    final buttons = <String>{
      ...widget.shortcuts.pins(widget.peerPlatform),
      if (widget.localEditing) ...widget.shortcuts.desktop(widget.peerPlatform),
    }
        .map((id) => byId[id])
        .whereType<IosShortcut>();
    if (widget.onRight) {
      final close = IconButton(
        tooltip: local.closeButtonTooltip,
        icon: const Icon(Icons.keyboard_hide_outlined),
        onPressed: () => widget.onPanel(null),
      );
      if (widget.panel == null) {
        // With the toolbar pinned, keep only the user's selected keys visible.
        return Column(children: [
          IconButton(
            tooltip: title,
            icon: const Icon(Icons.keyboard_outlined),
            onPressed: () => widget.onPanel(KeyboardPanel.computer),
          ),
          Expanded(
              child: ListView(padding: EdgeInsets.zero, children: [
            for (final item in buttons)
              TextButton(
                onPressed: () => _execute(item),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(item.name)),
              ),
          ])),
          IconButton(
            tooltip: translate('Keyboard shortcuts'),
            icon: const Icon(Icons.more_horiz_rounded),
            onPressed: more,
          ),
          close,
        ]);
      }
      Widget switchTo(String label, KeyboardPanel target) => Expanded(
            child: TextButton(
              style: TextButton.styleFrom(
                  foregroundColor: _ink,
                  padding: const EdgeInsets.symmetric(horizontal: 4)),
              onPressed: () => widget.onPanel(target),
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
            ),
          );
      return SizedBox(
          height: _toolbarHeight,
          child: Row(children: [
            switchTo(title, KeyboardPanel.system),
            if (shortcuts)
              switchTo(_zh ? '电脑键盘' : 'PC keyboard', KeyboardPanel.computer)
            else
              switchTo(_zh ? '快捷键' : 'Shortcuts', KeyboardPanel.shortcuts),
            IconButton(
              tooltip: 'Tab',
              icon: const Icon(Icons.keyboard_tab_rounded, size: 21),
              onPressed: () => _send('VK_TAB'),
            ),
            if (widget.voice case final voice?)
              voice.wrap(
                  Tooltip(
                    triggerMode: TooltipTriggerMode.manual,
                    message: _zh ? '按住说话' : 'Hold to talk',
                    child: SizedBox.square(
                        dimension: 44,
                        child: Icon(Icons.mic_none_rounded,
                            color: iosAccent(context))),
                  ),
                  allowed: widget.canSend),
            close,
          ]));
    }
    return SizedBox(
        height: _toolbarHeight,
        child: Row(children: [
          SizedBox(
              width: _zh
                  ? 88
                  : width < 355
                      ? 84
                      : 98,
              child: TextButton(
                  style: TextButton.styleFrom(
                      foregroundColor: _ink,
                      padding: const EdgeInsets.symmetric(horizontal: 7)),
                  onPressed: () => widget.onPanel(
                      system ? KeyboardPanel.computer : KeyboardPanel.system),
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(title,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w500))))),
          if (system)
            Expanded(
                child: RemoteShortcutStrip(
                    buttons: buttons, ink: _ink, execute: _execute))
          else
            Expanded(
                child: Center(
                    child: Text(shortcuts ? (_zh ? '快捷键' : 'Shortcuts') : '',
                        style: TextStyle(fontSize: 15, color: _muted)))),
          IconButton(
              tooltip: translate(
                  shortcuts ? 'System keyboard' : 'Keyboard shortcuts'),
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              padding: EdgeInsets.zero,
              icon: Icon(Icons.more_horiz_rounded, size: 24, color: _ink),
              onPressed: more),
          IconButton(
              tooltip: local.closeButtonTooltip,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              padding: EdgeInsets.zero,
              icon: Icon(Icons.keyboard_hide_outlined, size: 26, color: _ink),
              onPressed: () => widget.onPanel(null)),
        ]));
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final view = View.of(context);
    final safe = view.viewPadding.bottom / view.devicePixelRatio;
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final orientation = MediaQuery.orientationOf(context);
    final geometry = (size.width.round(), orientation);
    final native = widget.panel == KeyboardPanel.system;
    final docked = inset > 100;
    final remembered = _heights[geometry];
    final fallback =
        (orientation == Orientation.landscape ? 161.0 : 300.0) + safe;
    if (native &&
        _underlay != null &&
        docked &&
        inset >= (remembered ?? fallback) - 1) {
      _underlay = null;
      _fallback?.cancel();
    }
    if (native && _underlay == null && docked) _heights[geometry] = inset;
    final surface = _underlay ?? widget.panel;
    final expanded =
        surface == KeyboardPanel.computer || surface == KeyboardPanel.shortcuts;
    final items = widget.shortcuts.items(context, widget.peerPlatform,
        sas: widget.onSecureAttention != null);
    return Material(
      color: iosKeyboard(context),
      child: SafeArea(
          left: !widget.onRight,
          top: widget.onRight,
          bottom: false,
          child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: LayoutBuilder(builder: (context, bounds) {
                  // Own the entire dock, including the area behind the native IME.
                  // Reserving both a Scaffold inset and a keybed moves the canvas twice.
                  if (widget.onRight && widget.panel == null) {
                    return Padding(
                      padding: EdgeInsets.only(bottom: safe),
                      child: _toolbar(context, bounds.maxWidth, items),
                    );
                  }
                  final room = (bounds.maxHeight - _toolbarHeight)
                      .clamp(0.0, size.height);
                  final desired = widget.onRight
                      ? room.clamp(0.0, 410.0 + safe)
                      : expanded
                          ? (remembered ?? fallback)
                          : native
                              ? inset.clamp(safe, size.height)
                              : 0.0;
                  final body = desired.clamp(0.0, room);
                  final height =
                      (body - safe - SessionSegments.height - _bottomGap)
                          .clamp(88.0, 430.0);
                  return Column(mainAxisSize: MainAxisSize.min, children: [
                    _toolbar(context, bounds.maxWidth, items),
                    SizedBox(
                        height: body,
                        child: !expanded
                            ? null
                            : IgnorePointer(
                                ignoring: native,
                                child: SingleChildScrollView(
                                  key: ValueKey(surface),
                                  padding: EdgeInsets.fromLTRB(
                                      3, 0, 3, _bottomGap + safe),
                                  child: surface == KeyboardPanel.computer
                                      ? _computer(height)
                                      : _shortcuts(height, items),
                                ))),
                  ]);
                }),
              ))),
    );
  }
}

/// The editor keeps focus while explicit shortcut taps target the computer.
class RemoteShortcutStrip extends StatelessWidget {
  const RemoteShortcutStrip({
    super.key,
    required this.buttons,
    required this.ink,
    required this.execute,
  });

  final Iterable<IosShortcut> buttons;
  final Color ink;
  final ValueChanged<IosShortcut> execute;

  @override
  Widget build(BuildContext context) => TextFieldTapRegion(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final item in buttons)
              InkWell(
                canRequestFocus: false,
                onTap: () => execute(item),
                splashFactory: NoSplash.splashFactory,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Center(
                      child: Text(item.name,
                          style: TextStyle(color: ink, fontSize: 14)),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      );
}
