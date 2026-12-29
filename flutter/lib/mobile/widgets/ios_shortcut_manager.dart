import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';

import '../../consts.dart';
import 'mobile_surface.dart';
import 'ios_voice_panel.dart';
import 'ios_shortcuts.dart';

class IosShortcutManager extends StatefulWidget {
  const IosShortcutManager(
      {super.key,
      required this.book,
      required this.platform,
      required this.sas});
  final IosShortcuts book;
  final String platform;
  final bool sas;
  @override
  State<IosShortcutManager> createState() => _ManagerState();
}

bool _chinese(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'zh';

Widget _header(BuildContext context, String title, String left, String right,
    VoidCallback action) {
  Widget button(String text, VoidCallback callback) => TextButton(
      onPressed: callback,
      style: TextButton.styleFrom(
          foregroundColor: iosAccent(context),
          backgroundColor: iosCard(context),
          minimumSize: const Size(60, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: const StadiumBorder(),
          textStyle:
              const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      child: Text(text));
  return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 18),
      child: Row(children: [
        button(left, () => Navigator.pop(context)),
        Expanded(
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(title,
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: iosInk(context)))))),
        button(right, action)
      ]));
}

Widget _group(BuildContext context, List<Widget> rows, {String? title}) =>
    Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (title != null)
            Padding(
                padding: const EdgeInsetsDirectional.only(start: 18, bottom: 9),
                child: Text(title,
                    style: TextStyle(
                        color: iosSecondary(context),
                        fontSize: 16,
                        fontWeight: FontWeight.w600))),
          Material(
              color: iosCard(context),
              borderRadius: BorderRadius.circular(24),
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                for (final (i, row) in rows.indexed) ...[
                  if (i > 0)
                    Divider(
                        height: .5,
                        thickness: .5,
                        indent: 18,
                        endIndent: 18,
                        color: iosSeparator(context)),
                  Padding(
                      padding:
                          const EdgeInsetsDirectional.only(start: 18, end: 10),
                      child: row)
                ]
              ]))
        ]));

Widget _notice(BuildContext context) => Container(
    alignment: AlignmentDirectional.centerStart,
    padding: const EdgeInsets.symmetric(vertical: 17),
    child: Text(
        _chinese(context)
            ? '本地编辑，输入不会发送到远端'
            : 'Edited locally. Input stays on this device.',
        style: TextStyle(color: iosSecondary(context), fontSize: 13)));

class _ManagerState extends State<IosShortcutManager> {
  IosShortcuts get book => widget.book;
  String get platform => widget.platform;

  Future<void> _edit([IosShortcut? item]) async {
    final saved = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: iosPaper(context),
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
        builder: (_) => _Editor(book: book, platform: platform, item: item));
    if (mounted && saved == true) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final zh = _chinese(context);
    final items = book.items(context, platform, sas: widget.sas);
    final byId = {for (final i in items) i.id: i};
    final desktop = book.desktop(platform);
    final pins = book.pins(platform).where(byId.containsKey).toList();
    void updatePins() => setState(() => book.setPins(platform, pins));
    Widget row(IosShortcut item, {int? position}) {
      final color = iosAccent(context);
      Widget icon(IconData data, String label, VoidCallback? pressed,
              {Color? tint}) =>
          IconButton(
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: pressed,
              tooltip: label,
              padding: EdgeInsets.zero,
              icon: Icon(data, size: 20),
              color: tint ?? color);
      return ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Row(children: [
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                  Text(item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 17, color: iosInk(context))),
                  const SizedBox(height: 3),
                  Text(item.hint(platform),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 12, color: iosSecondary(context)))
                ])),
            icon(
              desktop.contains(item.id)
                  ? Icons.desktop_windows
                  : Icons.desktop_windows_outlined,
              desktop.contains(item.id)
                  ? (zh ? '从桌面移除' : 'Hide on desktop')
                  : (zh ? '显示到桌面' : 'Show on desktop'),
              () => setState(() => book.showOnDesktop(
                  platform, item.id, !desktop.contains(item.id))),
              tint: desktop.contains(item.id) ? color : iosSecondary(context),
            ),
            if (position != null) ...[
              icon(
                  Icons.arrow_upward_rounded,
                  zh ? '向上移动' : 'Move up',
                  position == 0
                      ? null
                      : () {
                          pins.insert(position - 1, pins.removeAt(position));
                          updatePins();
                        }),
              TextButton(
                  onPressed: () {
                    pins.removeAt(position);
                    updatePins();
                  },
                  style: TextButton.styleFrom(
                      foregroundColor: color, minimumSize: const Size(48, 44)),
                  child: Text(zh ? '移除' : 'Remove',
                      style: const TextStyle(fontSize: 16)))
            ] else ...[
              if (!pins.contains(item.id))
                icon(Icons.add_rounded, zh ? '添加到常用栏' : 'Add to toolbar', () {
                  if (pins.length >= IosShortcuts.maxPins) {
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(SnackBar(
                          content: Text(zh
                              ? '最多固定 8 个快捷键'
                              : 'Limit of 8 pinned shortcuts reached')));
                    return;
                  }
                  pins.add(item.id);
                  updatePins();
                }),
              if (item.custom) ...[
                TextButton(
                    onPressed: () => _edit(item),
                    style: TextButton.styleFrom(
                        foregroundColor: color,
                        minimumSize: const Size(44, 44)),
                    child: Text(zh ? '编辑' : 'Edit')),
                icon(Icons.delete_outline_rounded, zh ? '删除' : 'Delete',
                    () => setState(() => book.remove(platform, item.id)),
                    tint: Colors.red),
              ]
            ]
          ]));
    }

    return Scaffold(
        backgroundColor: iosPaper(context),
        body: SafeArea(
            child: Column(children: [
          _header(context, zh ? '管理快捷键' : 'Manage shortcuts',
              zh ? '完成' : 'Done', zh ? '新建' : 'New', _edit),
          Expanded(
              child: ListView(
                  padding: const EdgeInsets.only(bottom: 32),
                  children: [
                _group(context, [_notice(context)]),
                _group(
                    context,
                    [
                      if (pins.isEmpty)
                        Container(
                            alignment: AlignmentDirectional.centerStart,
                            height: 58,
                            child: Text(zh ? '从下方添加快捷键' : 'Add shortcuts below',
                                style:
                                    TextStyle(color: iosSecondary(context)))),
                      for (final (i, id) in pins.indexed)
                        row(byId[id]!, position: i),
                    ],
                    title: zh ? '键盘上方常用栏' : 'Keyboard toolbar'),
                _group(context, [for (final item in items) row(item)],
                    title: zh
                        ? '全部快捷键 · 点屏幕图标显示到桌面'
                        : 'All shortcuts · Tap monitor to show on desktop')
              ]))
        ])));
  }
}

class _Editor extends StatefulWidget {
  const _Editor({required this.book, required this.platform, this.item});
  final IosShortcuts book;
  final String platform;
  final IosShortcut? item;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late String platform = widget.platform;
  late String name = widget.item?.name ?? '';
  late final initial = widget.item?.chord.split(' + ');
  late String keyName = initial?.last ?? 'S';
  late final Set<String> mods = initial == null
      ? {widget.platform == kPeerPlatformMacOS ? 'Win' : 'Ctrl'}
      : initial!.take(initial!.length - 1).toSet();
  late bool pin = widget.item == null
      ? widget.book.pins(platform).length < IosShortcuts.maxPins
      : widget.book.pins(platform).contains(widget.item!.id);
  late bool showDesktop =
      widget.book.desktop(platform).contains(widget.item?.id);
  String? error;
  List<String> get combination =>
      [...modifierNames.where(mods.contains), keyName];

  void _save() {
    final message = widget.book.save(
        from: widget.platform,
        platform: platform,
        id: widget.item?.id,
        name: name,
        chord: combination.join(' + '),
        pin: pin,
        showDesktop: showDesktop,
        zh: _chinese(context));
    if (message != null) {
      setState(() => error = message);
      return;
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final zh = _chinese(context);
    final text = TextStyle(fontSize: 16, color: iosInk(context));
    Widget picker(String title, String value, List<String> options,
            ValueChanged<String> change) =>
        SizedBox(
            height: 56,
            child: Row(children: [
              Expanded(child: Text(title, style: text)),
              DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                      value: value,
                      menuMaxHeight: 320,
                      borderRadius: BorderRadius.circular(16),
                      dropdownColor: iosCard(context),
                      style: text.copyWith(color: iosAccent(context)),
                      items: [
                        for (final v in options)
                          DropdownMenuItem(
                              value: v,
                              child: Text(v == kPeerPlatformMacOS
                                  ? 'macOS'
                                  : shortcutLabel(v, platform)))
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => change(v));
                      }))
            ]));
    return Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _header(
              context,
              widget.item == null
                  ? (zh ? '新建快捷键' : 'New shortcut')
                  : (zh ? '编辑快捷键' : 'Edit shortcut'),
              zh ? '取消' : 'Cancel',
              zh ? '保存' : 'Save',
              _save),
          if (error != null)
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(error!, style: const TextStyle(color: Colors.red))),
          Flexible(
              child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 28),
                  children: [
                _group(context, [
                  _notice(context),
                  TextFormField(
                      initialValue: name,
                      maxLength: 64,
                      style: text,
                      decoration: InputDecoration(
                          counterText: '',
                          hintText: zh ? '名称' : 'Name',
                          border: InputBorder.none),
                      onChanged: (s) => name = s),
                  picker(
                      zh ? '适用远端' : 'Remote OS',
                      platform,
                      {...shortcutPlatforms, widget.platform}.toList(),
                      (v) => platform = v),
                  picker(zh ? '主按键' : 'Main key', keyName, shortcutKeys,
                      (v) => keyName = v),
                ]),
                _group(
                    context,
                    [
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(children: [
                            for (final mod in modifierNames)
                              Expanded(
                                  child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 3),
                                      child: Semantics(
                                          selected: mods.contains(mod),
                                          child: TextButton(
                                              style: TextButton.styleFrom(
                                                  padding: EdgeInsets.zero,
                                                  minimumSize:
                                                      const Size(0, 44),
                                                  shape: RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              7)),
                                                  foregroundColor:
                                                      mods.contains(mod)
                                                          ? iosAccent(context)
                                                          : iosInk(context),
                                                  backgroundColor:
                                                      mods.contains(mod)
                                                          ? iosAccent(context)
                                                              .withOpacity(.15)
                                                          : iosField(context)),
                                              onPressed: () => setState(() {
                                                    if (!mods.add(mod)) {
                                                      mods.remove(mod);
                                                    }
                                                  }),
                                              child: Text(shortcutLabel(
                                                  mod, platform)))))),
                          ]))
                    ],
                    title: zh ? '修饰键' : 'Modifiers'),
                _group(
                    context,
                    [
                      Container(
                          alignment: AlignmentDirectional.centerStart,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                              combination
                                  .map((m) => shortcutLabel(m, platform))
                                  .join(' + '),
                              style: text))
                    ],
                    title: zh ? '发送组合' : 'Key combination'),
                _group(context, [
                  SizedBox(
                      height: 58,
                      child: Row(children: [
                        Expanded(
                            child: Text(zh ? '固定到键盘上方' : 'Pin to toolbar',
                                style: text)),
                        CupertinoSwitch(
                            value: pin,
                            onChanged: (v) => setState(() => pin = v)),
                      ])),
                  SizedBox(
                      height: 58,
                      child: Row(children: [
                        Expanded(
                            child: Text(zh ? '显示到桌面' : 'Show on desktop',
                                style: text)),
                        CupertinoSwitch(
                            value: showDesktop,
                            onChanged: (v) => setState(() => showDesktop = v)),
                      ]))
                ])
              ]))
        ]));
  }
}

class CanvasLayoutSettings extends StatefulWidget {
  const CanvasLayoutSettings(
      {super.key,
      required this.book,
      required this.platform,
      required this.sas,
      required this.showLock,
      required this.showFit});
  final IosShortcuts book;
  final String platform;
  final bool sas, showLock, showFit;

  @override
  State<CanvasLayoutSettings> createState() => _CanvasLayoutSettingsState();
}

class _CanvasLayoutSettingsState extends State<CanvasLayoutSettings> {
  Orientation? _selected;

  @override
  Widget build(BuildContext context) {
    final zh = _chinese(context);
    final orientation = _selected ?? MediaQuery.orientationOf(context);
    final book = widget.book;
    final platform = widget.platform;
    final items = {
      for (final item in book.items(context, platform, sas: widget.sas))
        item.id: item
    };
    // The preview never receives a remote input callback.
    void previewOnly() {}
    final shortcuts = [
      for (final id in book.desktop(platform))
        if (items[id] case final item?)
          (
            id: id,
            name: item.name,
            hint: item.hint(platform),
            onTap: previewOnly
          )
    ];
    final empty = !widget.showLock && !widget.showFit && shortcuts.isEmpty;
    return Scaffold(
      backgroundColor: iosPaper(context),
      body: SafeArea(
          child: Column(children: [
        _header(
            context,
            zh ? '悬浮按钮布局' : 'Button layout',
            zh ? '完成' : 'Done',
            zh ? '恢复默认' : 'Reset',
            () => setState(() => book.resetLayout(platform))),
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: SessionSegments(
                labels: zh ? ['竖屏', '横屏'] : ['Portrait', 'Landscape'],
                selected: orientation == Orientation.portrait ? 0 : 1,
                onChange: (index) => setState(() => _selected = index == 0
                    ? Orientation.portrait
                    : Orientation.landscape))),
        Expanded(
            child: Padding(
                padding:
                    const EdgeInsets.symmetric(vertical: 10, horizontal: 18),
                child: Center(
                    child: AspectRatio(
                        aspectRatio:
                            orientation == Orientation.portrait ? .64 : 1.85,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                              color: iosField(context),
                              border: Border.all(color: iosSeparator(context)),
                              borderRadius: BorderRadius.circular(22),
                              gradient: const LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    Color(0xff456184),
                                    Color(0xff19283b)
                                  ])),
                          child: empty
                              ? Center(
                                  child: Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Text(
                                          zh
                                              ? '请先开启悬浮按钮或选择显示到桌面的快捷键'
                                              : 'Enable a floating button or show a shortcut on the desktop first.',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                              color: Colors.white))))
                              : CanvasQuickButtons(
                                  key: ValueKey(orientation),
                                  label: zh ? '锁定画面' : 'Lock canvas',
                                  locked: false,
                                  onLock: widget.showLock ? previewOnly : null,
                                  onFit: widget.showFit ? previewOnly : null,
                                  shortcuts: shortcuts,
                                  positions: book.layout(platform, orientation),
                                  onMove: (positions) => setState(() =>
                                      book.setLayout(
                                          platform, orientation, positions))),
                        ))))),
        Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Text(
                zh
                    ? '长按拖动调整位置和顺序，松手贴边。恢复默认会重置横竖屏布局。'
                    : 'Hold and drag to reorder or switch sides. Reset restores both layouts.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: iosSecondary(context)))),
      ])),
    );
  }
}

typedef DockItem = ({IconData? icon, String name, IosShortcut? shortcut});

Map<String, DockItem> dockItems(
    BuildContext context, IosShortcuts book, String platform,
    {required bool keyboard,
    required bool canSend,
    required bool sas,
    bool allowUnlock = true}) {
  final zh = _chinese(context);
  return {
    if (keyboard)
      '@keyboard': (
        icon: Icons.keyboard_outlined,
        name: zh ? '键盘' : 'Keyboard',
        shortcut: null
      ),
    if (canSend) ...{
      if (platform == kPeerPlatformWindows && allowUnlock)
        '@unlock': (
          icon: Icons.lock_open_rounded,
          name: zh ? '解锁电脑' : 'Unlock PC',
          shortcut: null
        ),
      '@voice': (
        icon: Icons.mic_none_rounded,
        name: zh ? '语音输入' : 'Voice input',
        shortcut: null
      ),
      for (final item in book.items(context, platform, sas: sas))
        item.id: (
          icon: switch (item.id) {
            'Enter' => Icons.keyboard_return_rounded,
            'Tab' => Icons.keyboard_tab_rounded,
            'copy' => Icons.copy_rounded,
            'paste' => Icons.paste_rounded,
            'undo' => Icons.undo_rounded,
            'cut' => Icons.cut_rounded,
            _ => null,
          },
          name: item.name,
          shortcut: item
        ),
    },
    '@more': (
      icon: Icons.more_horiz_rounded,
      name: zh ? '更多' : 'More',
      shortcut: null
    ),
  };
}

class DockLayoutSettings extends StatefulWidget {
  const DockLayoutSettings({super.key, required this.book, this.platform});
  final IosShortcuts book;
  final String? platform;
  @override
  State<DockLayoutSettings> createState() => _DockLayoutSettingsState();
}

class _DockLayoutSettingsState extends State<DockLayoutSettings> {
  late String platform = widget.platform ?? shortcutPlatforms.first;

  Widget _collapsedSettings(bool zh) {
    final book = widget.book;
    final edges = [
      zh ? '跟随 Dock' : 'Follow Dock',
      zh ? '顶部' : 'Top',
      zh ? '右侧' : 'Right',
      zh ? '底部' : 'Bottom',
      zh ? '左侧' : 'Left',
    ];
    Widget position(Orientation orientation) {
      final saved = book.collapsedPositions[orientation];
      final portrait = orientation == Orientation.portrait;
      return Column(children: [
        ListTile(
          title: Text(
              portrait ? (zh ? '竖屏' : 'Portrait') : (zh ? '横屏' : 'Landscape')),
          trailing: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
            value: saved == null ? 0 : saved.edge.index + 1,
            items: [
              for (final (i, label) in edges.indexed)
                DropdownMenuItem(value: i, child: Text(label)),
            ],
            onChanged: (i) => setState(() {
              if (i == null || i == 0) {
                book.collapsedPositions.remove(orientation);
              } else {
                book.collapsedPositions[orientation] = DockPosition(
                    AxisDirection.values[i - 1], saved?.fraction ?? .5);
              }
            }),
          )),
        ),
        if (saved != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Text(saved.vertical ? (zh ? '上' : 'Top') : (zh ? '左' : 'Left')),
              Expanded(
                  child: Slider(
                value: saved.fraction,
                onChanged: (v) => setState(() =>
                    book.collapsedPositions[orientation] =
                        DockPosition(saved.edge, v)),
              )),
              Text(saved.vertical
                  ? (zh ? '下' : 'Bottom')
                  : (zh ? '右' : 'Right')),
            ]),
          ),
      ]);
    }

    return Material(
      color: iosCard(context),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
          child: Row(children: [
            Expanded(child: Text(zh ? '收起后显示' : 'Collapsed button')),
            SizedBox(
                width: 150,
                child: SessionSegments(
                  labels: ['Home', zh ? '语音' : 'Voice'],
                  selected: book.collapsedVoice ? 1 : 0,
                  onChange: (i) => setState(() => book.collapsedVoice = i == 1),
                )),
          ]),
        ),
        const Divider(height: 1, indent: 16),
        ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          title: Text(zh ? '收起后的位置' : 'Collapsed position'),
          children: [
            position(Orientation.portrait),
            position(Orientation.landscape)
          ],
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final zh = _chinese(context);
    final book = widget.book;
    final items = dockItems(context, book, platform,
        keyboard: true, canSend: true, sas: true);
    final slots = book.dock(platform).where(items.containsKey).toList();
    void save() => setState(() => book.setDock(platform, slots));
    void noop() {}
    final available = items.keys.where((id) => !slots.contains(id)).toList();
    available.sort((a, b) => (items[b]!.shortcut?.custom == true ? 1 : 0)
        .compareTo(items[a]!.shortcut?.custom == true ? 1 : 0));
    Widget row(String id, {required bool selected}) {
      final item = items[id]!;
      final hint = item.shortcut?.hint(platform);
      return Material(
          key: ValueKey(id),
          color: iosCard(context),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            leading: id == '@more'
                ? const SizedBox(
                    width: 48,
                    child: Icon(Icons.lock_outline_rounded, size: 19))
                : IconButton(
                    tooltip:
                        selected ? (zh ? '移除' : 'Remove') : (zh ? '添加' : 'Add'),
                    icon: Icon(
                        selected ? Icons.remove_circle : Icons.add_circle,
                        color: selected ? Colors.red : Colors.green),
                    onPressed: !selected && slots.length >= IosShortcuts.maxDock
                        ? null
                        : () {
                            if (selected) {
                              slots.remove(id);
                            } else {
                              slots.insert(slots.indexOf('@more'), id);
                            }
                            save();
                          }),
            title:
                Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: hint != null && hint != item.name
                ? Text(hint, maxLines: 1, overflow: TextOverflow.ellipsis)
                : null,
            trailing: selected
                ? ReorderableDragStartListener(
                    index: slots.indexOf(id),
                    child: const SizedBox.square(
                        dimension: 44,
                        child: Icon(Icons.drag_handle_rounded,
                            color: Colors.grey)))
                : Icon(item.icon ?? Icons.keyboard_alt_outlined,
                    color: iosSecondary(context)),
          ));
    }

    return Scaffold(
        backgroundColor: iosPaper(context),
        body: SafeArea(
            child: Column(children: [
          _header(
              context,
              zh ? 'Dock 布局' : 'Dock layout',
              zh ? '完成' : 'Done',
              zh ? '恢复默认' : 'Reset',
              () => setState(() {
                    book.setDock(platform, IosShortcuts.defaultDock);
                    book.collapsedVoice = false;
                    book.collapsedPositions.clear();
                  })),
          Expanded(
              child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                  children: [
                _collapsedSettings(zh),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 16),
                  child: Text(
                      book.collapsedVoice
                          ? (zh
                              ? '轻点展开 Dock，按住说话。'
                              : 'Tap to expand the Dock. Hold to dictate.')
                          : (zh ? '轻点展开 Dock。' : 'Tap to expand the Dock.'),
                      style: TextStyle(
                          color: iosSecondary(context), fontSize: 13)),
                ),
                if (widget.platform == null)
                  SessionSegments(
                      labels: shortcutPlatforms,
                      selected: shortcutPlatforms.indexOf(platform),
                      onChange: (index) =>
                          setState(() => platform = shortcutPlatforms[index])),
                const SizedBox(height: 12),
                IgnorePointer(
                    child: ExcludeSemantics(
                        child: SessionDock(
                  autoHideSeconds: 0,
                  microphoneIndex: slots.indexOf('@voice'),
                  microphone: slots.contains('@voice')
                      ? VoiceHold(
                          start: noop,
                          move: (_) {},
                          cancel: noop,
                          release: noop)
                      : null,
                  actions: [
                    for (final id in slots)
                      if (id != '@voice')
                        (
                          icon: items[id]!.icon,
                          label: items[id]!.name,
                          onTap: noop
                        )
                  ],
                ))),
                Padding(
                    padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
                    child: Text(
                        zh
                            ? '拖动右侧把手排序，最多 6 项。更多始终保留。'
                            : 'Drag to reorder up to 6 items. More stays available.',
                        style: TextStyle(
                            color: iosSecondary(context), fontSize: 13))),
                ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: ReorderableListView(
                        shrinkWrap: true,
                        primary: false,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        onReorder: (old, next) {
                          if (next > old) next--;
                          slots.insert(next, slots.removeAt(old));
                          save();
                        },
                        children: [
                          for (final id in slots) row(id, selected: true)
                        ])),
                Padding(
                    padding: const EdgeInsets.fromLTRB(10, 22, 10, 10),
                    child: Text(
                        slots.length >= IosShortcuts.maxDock
                            ? (zh
                                ? '已满，移除一项后可添加'
                                : 'Remove an item to add another')
                            : (zh
                                ? '可添加的操作和快捷键'
                                : 'Available actions and shortcuts'),
                        style: TextStyle(
                            color: iosSecondary(context), fontSize: 14))),
                ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Column(children: [
                      for (final id in available) row(id, selected: false)
                    ])),
              ]))
        ])));
  }
}
