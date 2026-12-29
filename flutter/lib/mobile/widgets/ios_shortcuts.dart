import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../common.dart';
import '../../consts.dart';
import 'mobile_surface.dart' show DockPosition;
import 'session_actions.dart';

const shortcutPlatforms = [
  kPeerPlatformWindows,
  kPeerPlatformMacOS,
  kPeerPlatformLinux
];

final shortcutKeys = [
  ...'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split(''),
  ...'0123456789'.split(''),
  for (var i = 1; i <= 12; i++) 'F$i',
  'Esc',
  'Tab',
  'Enter',
  'Space',
  'Backspace',
  'Delete',
  'Insert',
  'Home',
  'End',
  'PageUp',
  'PageDown',
  'Left',
  'Up',
  'Right',
  'Down',
];

String shortcutLabel(String key, String platform) {
  final mac = platform == kPeerPlatformMacOS;
  return switch (key) {
    'Win' => mac
        ? 'Cmd'
        : platform == kPeerPlatformLinux
            ? 'Super'
            : key,
    'Alt' when mac => 'Option',
    'Backspace' when mac => 'Delete ⌫',
    'Delete' when mac => 'Delete ⌦',
    'Left' => '←',
    'Up' => '↑',
    'Right' => '→',
    'Down' => '↓',
    _ => key,
  };
}

const modifierNames = ['Ctrl', 'Shift', 'Alt', 'Win'];

final _keyNames = {for (final key in shortcutKeys) Chord.parse(key)!.key: key};

String normalizedChord(Chord chord) => [
      for (final mod in modifierNames)
        if (chord.modifiers.contains(mod.toLowerCase())) mod,
      _keyNames[chord.key]!
    ].join(' + ');

class IosShortcut {
  final String id, name, chord;
  final int group;
  const IosShortcut(this.id, this.name, this.chord, this.group);

  String hint(String platform) =>
      chord.split(' + ').map((key) => shortcutLabel(key, platform)).join(' + ');

  bool get custom => group == 3;

  void execute({
    required ValueChanged<String> onKey,
    required ValueChanged<String> onPrompt,
    required ValueChanged<String> onChord,
    required VoidCallback? onSecureAttention,
  }) {
    if (id == 'sas') {
      onSecureAttention?.call();
    } else if (group == 1) {
      onKey(Chord.parse(chord)!.key);
    } else if (group == 0 && !id.startsWith('term-')) {
      onPrompt('VK_${chord.split(' + ').last}');
    } else {
      onChord(chord);
    }
  }
}

// Keep the iOS keyboard independent of the floating button's three bindings.
// Only identifiers, names and validated key combinations are persisted.
class IosShortcuts {
  static const option = 'ios-keyboard-shortcuts';
  static const defaultDock = ['@keyboard', 'Enter', '@voice', 'Tab', '@more'];
  static const maxDock = 6;
  // These belong to the local device, independent of the remote OS.
  bool collapsedVoice = false;
  final collapsedPositions = <Orientation, DockPosition>{};
  final _dock = <String, List<String>>{};
  static const maxPins = 8;
  static const maxCustom = 16;
  static const _defaults = ['Esc', 'Tab', 'copy', 'paste', 'F1', 'F2'];
  final _layouts = <String, Map<String, Map<String, Offset>>>{};
  final _desktop = <String, Set<String>>{};
  final _pins = <String, List<String>>{};
  final _mine = <String, List<IosShortcut>>{};

  IosShortcuts([String raw = '', List<String> legacy = const []]) {
    if (raw.isEmpty) {
      for (final platform in [
        ...shortcutPlatforms,
        kPeerPlatformAndroid,
        kPeerPlatformWebDesktop
      ]) {
        for (final (index, text) in legacy.indexed) {
          final parsed = Chord.parse(text);
          if (parsed == null || _reserved(platform, parsed)) continue;
          final chord = normalizedChord(parsed);
          (_mine[platform] ??= [])
              .add(IosShortcut('legacy-$platform-$index', text, chord, 3));
        }
      }
      return;
    }
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return;
      collapsedVoice = data['collapsedVoice'] == true;
      for (final orientation in Orientation.values) {
        final encoded = data['collapsed-${orientation.name}'];
        if (encoded is String) {
          final position = DockPosition.decode(encoded);
          if (position != null) collapsedPositions[orientation] = position;
        }
      }
      for (final entry in data.entries) {
        final platform = entry.key;
        if (platform is! String || entry.value is! Map) continue;
        final dock = entry.value['dock'];
        if (dock is List) setDock(platform, dock.whereType<String>());
        final pins = entry.value['pins'];
        if (pins is List) {
          _pins[platform] =
              pins.whereType<String>().toSet().take(maxPins).toList();
        }
        final desktop = entry.value['desktop'];
        if (desktop is List) {
          _desktop[platform] = desktop.whereType<String>().toSet();
        }
        for (final orientation in Orientation.values) {
          final saved = entry.value[orientation.name];
          if (saved is! Map) continue;
          final positions = <String, Offset>{};
          for (final e in saved.entries) {
            final pair = e.value;
            if (e.key is! String ||
                pair is! List ||
                pair.length != 2 ||
                (pair[0] != 0 && pair[0] != 1) ||
                pair[1] is! num ||
                pair[1] < 0 ||
                pair[1] > 1) continue;
            positions[e.key] = Offset(pair[0].toDouble(), pair[1].toDouble());
          }
          setLayout(platform, orientation, positions);
        }
        final custom = entry.value['mine'];
        if (custom is! List) continue;
        final list = _mine[platform] = [];
        for (final row in custom.whereType<Map>().take(maxCustom)) {
          final id = row['id'], name = row['name'], chord = row['chord'];
          if (id is! String ||
              !(id.startsWith('custom-') || id.startsWith('legacy-')) ||
              name is! String ||
              name.trim().isEmpty ||
              name.characters.length > 64 ||
              chord is! String ||
              list.any((item) => item.id == id)) continue;
          final parsed = Chord.parse(chord);
          if (parsed == null || _reserved(platform, parsed)) continue;
          list.add(IosShortcut(id, name, normalizedChord(parsed), 3));
        }
      }
    } on FormatException {
      return;
    }
  }

  String encode() => jsonEncode({
        if (collapsedVoice) 'collapsedVoice': true,
        for (final entry in collapsedPositions.entries)
          'collapsed-${entry.key.name}': entry.value.encode(),
        for (final platform in {
          ..._mine.keys,
          ..._pins.keys,
          ..._desktop.keys,
          ..._dock.keys,
          ..._layouts.keys
        })
          platform: {
            if (_dock.containsKey(platform)) 'dock': _dock[platform],
            'pins': pins(platform),
            if (desktop(platform).isNotEmpty)
              'desktop': desktop(platform).toList(),
            if (_layouts[platform] case final layouts?)
              for (final layout in layouts.entries)
                layout.key: {
                  for (final e in layout.value.entries)
                    e.key: [e.value.dx, e.value.dy]
                },
            'mine': [
              for (final item in _mine[platform] ?? const <IosShortcut>[])
                {'id': item.id, 'name': item.name, 'chord': item.chord}
            ],
          }
      });

  List<String> dock(String platform) =>
      List.unmodifiable(_dock[platform] ?? defaultDock);

  void setDock(String platform, Iterable<String> ids) {
    final slots = ids.toSet().take(maxDock).toList();
    if (!slots.contains('@more')) {
      if (slots.length == maxDock) slots.removeLast();
      slots.add('@more');
    }
    _dock[platform] = slots;
  }

  Map<String, Offset> layout(String platform, Orientation orientation) =>
      _layouts[platform]?[orientation.name] ?? const {};

  void setLayout(
      String platform, Orientation orientation, Map<String, Offset> positions) {
    (_layouts[platform] ??= {})[orientation.name] = Map.of(positions);
  }

  void resetLayout(String platform) => _layouts.remove(platform);

  List<String> pins(String platform) =>
      List.unmodifiable(_pins[platform] ?? _defaults);

  Set<String> desktop(String platform) =>
      Set.unmodifiable(_desktop[platform] ?? const <String>{});

  void showOnDesktop(String platform, String id, bool show) {
    if (show) {
      (_desktop[platform] ??= {}).add(id);
    } else {
      _desktop[platform]?.remove(id);
    }
  }

  void setPins(String platform, Iterable<String> ids) {
    _pins[platform] = ids.toSet().take(maxPins).toList();
  }

  static bool _reserved(String platform, Chord chord) =>
      platform == kPeerPlatformWindows &&
      chord.key == 'VK_DELETE' &&
      chord.modifiers.containsAll(['ctrl', 'alt']);

  void remove(String platform, String id) {
    _dock[platform]?.remove(id);
    showOnDesktop(platform, id, false);
    _layouts[platform]?.forEach((_, positions) => positions.remove(id));
    _mine[platform]?.removeWhere((item) => item.id == id);
    setPins(platform, pins(platform).where((value) => value != id));
  }

  String? save(
      {required String from,
      required String platform,
      String? id,
      required String name,
      required String chord,
      required bool pin,
      bool? showDesktop,
      required bool zh}) {
    final parsed = Chord.parse(chord);
    if (name.trim().isEmpty ||
        name.trim().characters.length > 64 ||
        parsed == null) {
      return zh ? '请输入有效的快捷键名称和组合' : 'Enter a valid name and key combination';
    }
    if (_reserved(platform, parsed)) {
      return zh ? '请使用系统预设中的安全选项' : 'Use the built-in security shortcut';
    }
    final value = normalizedChord(parsed);
    final list = _mine[platform] ??= [];
    if (list.any((item) => item.id != id && item.chord == value)) {
      return zh ? '已有相同组合的快捷键' : 'This combination already exists';
    }
    final idx =
        from == platform ? list.indexWhere((item) => item.id == id) : -1;
    if (idx < 0 && list.length >= maxCustom) {
      return zh ? '最多保存 16 个自定义快捷键' : 'Limit of 16 custom shortcuts reached';
    }
    final selected = pins(platform).toList();
    if (pin && !selected.contains(id) && selected.length >= maxPins) {
      return zh ? '最多固定 8 个快捷键' : 'Limit of 8 pinned shortcuts reached';
    }
    if (id != null && from != platform) {
      remove(from, id);
      id = null;
    }
    final item =
        IosShortcut(id ?? 'custom-${const Uuid().v4()}', name.trim(), value, 3);
    if (idx >= 0) {
      list[idx] = item;
    } else {
      list.add(item);
    }
    if (pin) {
      if (!selected.contains(item.id)) selected.add(item.id);
    } else {
      selected.remove(item.id);
    }
    setPins(platform, selected);
    if (showDesktop != null) showOnDesktop(platform, item.id, showDesktop);
    return null;
  }

  // The toolbar, the paged grid and the manager share the same catalog.
  List<IosShortcut> items(BuildContext context, String platform,
      {required bool sas}) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final local = MaterialLocalizations.of(context);
    final mac = platform == kPeerPlatformMacOS;
    final primary = mac ? 'Cmd' : 'Ctrl';
    return [
      IosShortcut('copy', local.copyButtonLabel, '$primary + C', 0),
      IosShortcut('paste', local.pasteButtonLabel, '$primary + V', 0),
      IosShortcut('cut', local.cutButtonLabel, '$primary + X', 0),
      IosShortcut('all', local.selectAllButtonLabel, '$primary + A', 0),
      IosShortcut('undo', zh ? '撤销' : 'Undo', '$primary + Z', 0),
      IosShortcut('save', translate('Save'), '$primary + S', 0),
      if (platform == kPeerPlatformLinux) ...[
        IosShortcut(
            'term-copy', zh ? '终端复制' : 'Terminal copy', 'Ctrl + Shift + C', 0),
        IosShortcut('term-paste', zh ? '终端粘贴' : 'Terminal paste',
            'Ctrl + Shift + V', 0),
      ],
      for (final key in [
        'Esc',
        'Tab',
        'Enter',
        'Backspace',
        'Delete',
        'Home',
        'End',
        'PageUp',
        'PageDown',
        'Left',
        'Up',
        'Right',
        'Down',
        for (var i = 1; i <= 12; i++) 'F$i'
      ])
        IosShortcut(key, shortcutLabel(key, platform), key, 1),
      if (mac) ...[
        IosShortcut('switch', zh ? '切换应用' : 'Switch apps', 'Cmd + Tab', 2),
        IosShortcut('search', zh ? '聚焦搜索' : 'Spotlight', 'Cmd + Space', 2),
        IosShortcut('quit', zh ? '强制退出面板' : 'Force Quit', 'Cmd + Alt + Esc', 2),
      ] else if (platform == kPeerPlatformWindows) ...[
        IosShortcut('switch', zh ? '切换窗口' : 'Switch windows', 'Alt + Tab', 2),
        IosShortcut('desktop', zh ? '显示桌面' : 'Show desktop', 'Win + D', 2),
        IosShortcut(
            'task', zh ? '任务管理器' : 'Task Manager', 'Ctrl + Shift + Esc', 2),
        if (sas)
          IosShortcut(
              'sas', zh ? '安全选项' : 'Security options', 'Ctrl + Alt + Del', 2),
      ] else if (platform == kPeerPlatformLinux) ...[
        IosShortcut('switch', zh ? '切换窗口' : 'Switch windows', 'Alt + Tab', 2),
        IosShortcut('run', zh ? '运行窗口' : 'Run', 'Alt + F2', 2),
      ],
      ...?_mine[platform],
    ];
  }
}
