import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common.dart';
import '../../models/input_model.dart';
import 'mobile_surface.dart';
import 'session_actions.dart';

enum KeyboardPanel { system, computer, shortcuts }

/// Only the presentation changes. Text composition stays in RemotePage's
/// native text field and individual keys use the session's InputModel.
class IosSessionKeyboard extends StatefulWidget {
  const IosSessionKeyboard({
    super.key,
    required this.panel,
    required this.onPanel,
    required this.canSend,
    required this.input,
    required this.onPrompt,
    required this.onChord,
    this.onSecureAttention,
    required this.peerPlatform,
    required this.isMac,
    required this.extended,
    required this.actions,
    required this.onAction,
    required this.pinned,
    required this.onPin,
  });

  final KeyboardPanel? panel;
  final ValueChanged<KeyboardPanel?> onPanel;
  final bool Function() canSend;
  final InputModel input;
  final ValueChanged<String> onPrompt, onChord;
  final VoidCallback? onSecureAttention;
  final String peerPlatform;
  final bool isMac, extended, pinned;
  final VoidCallback onPin;
  final SessionActions actions;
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

  @override
  void didUpdateWidget(IosSessionKeyboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.panel != widget.panel ||
        oldWidget.extended != widget.extended) {
      _page = 0;
    }
  }

  @override
  void dispose() {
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

  Widget _key(String label, VoidCallback tap,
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
            onTap: () {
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

  // CrossDesk RemoteShortcuts.swift order. The values are RustDesk key names.
  static const _standardKeys = {
    'Esc': 'VK_ESCAPE',
    'Tab': 'VK_TAB',
    'Enter': 'VK_RETURN',
    'Backspace': 'VK_BACK',
    'Delete': 'VK_DELETE',
    'Home': 'VK_HOME',
    'End': 'VK_END',
    'PageUp': 'VK_PRIOR',
    'PageDown': 'VK_NEXT',
    '←': 'VK_LEFT',
    '↑': 'VK_UP',
    '→': 'VK_RIGHT',
    '↓': 'VK_DOWN',
  };

  Widget _namedKey(String label, String code) {
    if (widget.isMac) {
      if (code == 'VK_BACK') label = 'Delete ⌫';
      if (code == 'VK_DELETE') label = 'Delete ⌦';
    }
    return _key(label, () => _send(code), hint: label);
  }

  List<Widget> _systemKeys() {
    Widget chord(String title, String keys, {String? label}) =>
        _key(title, () => widget.onChord(keys), hint: label ?? keys);
    if (widget.isMac) {
      return [
        chord(_zh ? '切换应用' : 'Switch apps', 'Cmd + Tab'),
        chord(_zh ? '聚焦搜索' : 'Spotlight', 'Cmd + Space'),
        chord(_zh ? '强制退出面板' : 'Force Quit', 'Cmd + Alt + Esc',
            label: 'Cmd + Option + Esc'),
      ];
    }
    if (_windows) {
      return [
        chord(_zh ? '切换窗口' : 'Switch windows', 'Alt + Tab'),
        chord(_zh ? '显示桌面' : 'Show desktop', 'Win + D'),
        chord(_zh ? '任务管理器' : 'Task Manager', 'Ctrl + Shift + Esc'),
        if (widget.onSecureAttention != null)
          _key(_zh ? '安全选项' : 'Security options', widget.onSecureAttention!,
              hint: 'Ctrl + Alt + Del'),
      ];
    }
    if (_linux) {
      return [
        chord(_zh ? '切换窗口' : 'Switch windows', 'Alt + Tab'),
        chord(_zh ? '运行窗口' : 'Run', 'Alt + F2'),
      ];
    }
    return [for (var n = 1; n <= 12; n++) _namedKey('F$n', 'VK_F$n')];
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
    final compact = MediaQuery.orientationOf(context) == Orientation.landscape;
    final rows = functions && !compact ? 6 : 5;
    final rowHeight = (height / rows).clamp(38.0, 58.0);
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
          for (final label in ['←', '↑', '↓', '→'])
            _key(label, () => _send(_standardKeys[label]!)),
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

  Widget _shortcuts(double height) {
    final local = MaterialLocalizations.of(context);
    final prefix = widget.isMac ? 'Cmd' : 'Ctrl';
    final labels = _zh
        ? const ['常用', '按键', '系统', '我的']
        : const ['Common', 'Keys', 'System', 'My shortcuts'];
    final commands = [
      (local.copyButtonLabel, 'C'),
      (local.pasteButtonLabel, 'V'),
      (local.cutButtonLabel, 'X'),
      (local.selectAllButtonLabel, 'A'),
      (_zh ? '撤销' : 'Undo', 'Z'),
      (translate('Save'), 'S'),
    ];
    // Leave the same room for every category so the desktop doesn't jump.
    const footerHeight = 44.0;
    final rowHeight = (height - footerHeight) / 2;
    final keys = switch (section) {
      0 => [
          for (final (label, code) in commands)
            _key(label, () => widget.onPrompt('VK_$code'),
                hint: '$prefix + $code'),
          if (_linux) ...[
            _key(_zh ? '终端复制' : 'Terminal copy',
                () => widget.onChord('Ctrl + Shift + C'),
                hint: 'Ctrl + Shift + C'),
            _key(_zh ? '终端粘贴' : 'Terminal paste',
                () => widget.onChord('Ctrl + Shift + V'),
                hint: 'Ctrl + Shift + V'),
          ],
        ],
      1 => [
          for (final key in _standardKeys.entries)
            _namedKey(key.key, key.value),
          for (var n = 1; n <= 12; n++) _namedKey('F$n', 'VK_F$n'),
        ],
      2 => _systemKeys(),
      _ => [
          for (final (i, chord) in widget.actions.keys.indexed)
            _key(chord, () => widget.onAction(QuickAction.shortcut, i),
                shortcut: true),
          _key(translate(widget.pinned ? 'Unpin Toolbar' : 'Pin Toolbar'),
              widget.onPin,
              shortcut: true, selected: widget.pinned),
          _key(QuickAction.voice.title,
              () => widget.onAction(QuickAction.voice, 0),
              shortcut: true),
        ],
    };
    const pageSize = 6;
    final count = (keys.length / pageSize).ceil();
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
          key: ValueKey((section, widget.extended)),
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
            Flexible(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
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
                        padding: const EdgeInsets.symmetric(horizontal: 5)),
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

  Widget _toolbar(BuildContext context, double width) {
    final local = MaterialLocalizations.of(context);
    final system = widget.panel == KeyboardPanel.system || widget.panel == null;
    final shortcuts = widget.panel == KeyboardPanel.shortcuts;
    final title = system
        ? (_zh ? '电脑键盘' : 'PC keyboard')
        : (_zh ? '系统键盘' : 'System keyboard');
    void more() => widget
        .onPanel(shortcuts ? KeyboardPanel.system : KeyboardPanel.shortcuts);
    final buttons = [
      ('Esc', () => _send('VK_ESCAPE')),
      ('Tab', () => _send('VK_TAB')),
      (
        local.copyButtonLabel,
        () {
          if (widget.canSend()) widget.onPrompt('VK_C');
        }
      ),
      (
        local.pasteButtonLabel,
        () {
          if (widget.canSend()) widget.onPrompt('VK_V');
        }
      ),
      for (var n = 1; n <= 2; n++) ('F$n', () => _send('VK_F$n')),
    ];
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
                child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (final (label, tap) in buttons)
                        InkWell(
                            onTap: tap,
                            splashFactory: NoSplash.splashFactory,
                            child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                    minWidth: 44, minHeight: 44),
                                child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6),
                                    child: Center(
                                        child: Text(label,
                                            style: TextStyle(
                                                color: _ink, fontSize: 14)))))),
                    ])))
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
    final expanded = widget.panel == KeyboardPanel.computer ||
        widget.panel == KeyboardPanel.shortcuts;
    // Scaffold removes bottom padding when its dock is mounted, even with
    // an empty dock. Use the view inset only when our panel owns that edge.
    final view = View.of(context);
    return Material(
      color: iosKeyboard(context),
      child: SafeArea(
        top: false,
        minimum: EdgeInsets.only(
            bottom: widget.panel == null
                ? 0
                : view.padding.bottom / view.devicePixelRatio),
        child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: LayoutBuilder(builder: (context, bounds) {
                final height = (bounds.maxHeight -
                        _toolbarHeight -
                        SessionSegments.height -
                        _bottomGap)
                    .clamp(148.0, 278.0);
                return Column(mainAxisSize: MainAxisSize.min, children: [
                  _toolbar(context, bounds.maxWidth),
                  if (expanded)
                    Flexible(
                        child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(3, 0, 3, _bottomGap),
                      child: widget.panel == KeyboardPanel.computer
                          ? _computer(height)
                          : _shortcuts(height),
                    )),
                ]);
              }),
            )),
      ),
    );
  }
}
