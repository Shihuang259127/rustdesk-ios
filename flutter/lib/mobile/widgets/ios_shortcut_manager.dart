import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';

import '../../consts.dart';
import 'ios_design.dart';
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
                    title: zh ? '添加到常用栏' : 'Add to toolbar')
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
                      ]))
                ])
              ]))
        ]));
  }
}
