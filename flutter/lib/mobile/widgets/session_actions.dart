import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'mobile_surface.dart';

enum QuickAction {
  voice('语音输入', Icons.mic),
  lock('锁定 / 解锁画面', Icons.lock_outline),
  shortcut('自定义快捷键', Icons.keyboard_command_key),
  keyboard('打开键盘', Icons.keyboard),
  settings('快捷按钮设置', Icons.tune),
  none('不执行', Icons.remove);

  const QuickAction(this.title, this.icon);
  final String title;
  final IconData icon;
}

class Chord {
  final Set<String> modifiers;
  final String key;
  Chord(this.modifiers, this.key);
  static const special = {
    'tab': 'VK_TAB',
    'esc': 'VK_ESCAPE',
    'enter': 'VK_RETURN',
    'space': 'VK_SPACE',
    'delete': 'VK_DELETE',
    'backspace': 'VK_BACK',
    'left': 'VK_LEFT',
    'right': 'VK_RIGHT',
    'up': 'VK_UP',
    'down': 'VK_DOWN',
    'home': 'VK_HOME',
    'end': 'VK_END'
  };
  static Chord? parse(String text) {
    final parts = text.toLowerCase().split('+').map((e) => e.trim()).toList();
    final k = parts.removeLast();
    if (!parts.every(const {'ctrl', 'shift', 'alt', 'win', 'cmd'}.contains)) {
      return null;
    }
    final mods = parts.map((e) => e == 'cmd' ? 'win' : e).toSet();
    if (mods.length != parts.length) return null;
    final key = special[k] ??
        (RegExp(r'^f([1-9]|1[0-2])$').hasMatch(k)
            ? 'VK_${k.toUpperCase()}'
            : RegExp(r'^[a-z0-9]$').hasMatch(k)
                ? k
                : null);
    return key == null ? null : Chord(mods, key);
  }
}

class SessionActions {
  static const option = 'mobile-session-actions';
  final actions = [QuickAction.voice, QuickAction.lock, QuickAction.settings];
  final keys = ['Ctrl + C', 'Ctrl + V', 'Ctrl + S'];
  bool dock = false, autoPip = false;
  Offset position = const Offset(.97, .62);
  SessionActions([String raw = '']) {
    if (raw.isEmpty) {
      autoPip = iosLayout;
      return;
    }
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return;
      dock = data['dock'] == true;
      autoPip = data.containsKey('auto') ? data['auto'] == true : iosLayout;
      for (var i = 0; i < 3; i++) {
        final v = data['a$i'];
        actions[i] = QuickAction.values
            .firstWhere((a) => a.name == v, orElse: () => actions[i]);
        final k = data['k$i'];
        if (k is String && Chord.parse(k) != null) keys[i] = k;
      }
      if (data['x'] is num && data['y'] is num) {
        position = Offset((data['x'] as num).clamp(0, 1).toDouble(),
            (data['y'] as num).clamp(0, 1).toDouble());
      }
    } on FormatException {
      return;
    }
  }
  String encode() => jsonEncode({
        'auto': autoPip,
        'dock': dock,
        'x': position.dx,
        'y': position.dy,
        for (var i = 0; i < 3; i++) 'a$i': actions[i].name,
        for (var i = 0; i < 3; i++) 'k$i': keys[i]
      });
}

class SessionButton extends StatefulWidget {
  final SessionActions config;
  final ValueChanged<int> execute;
  final VoidCallback save;
  const SessionButton(
      {super.key,
      required this.config,
      required this.execute,
      required this.save});
  @override
  State<SessionButton> createState() => _ButtonState();
}

class _ButtonState extends State<SessionButton> {
  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, bounds) {
        final c = widget.config;
        final w = (bounds.maxWidth - 48).clamp(1, double.infinity).toDouble();
        final h = (bounds.maxHeight - 48).clamp(1, double.infinity).toDouble();
        return Stack(children: [
          Positioned(
              left: c.dock ? w + 22 : w * c.position.dx,
              top: h * c.position.dy,
              child: GestureDetector(
                  onTap: () {
                    if (c.dock) {
                      setState(() => c.dock = false);
                      widget.save();
                    } else {
                      widget.execute(0);
                    }
                  },
                  onDoubleTap: c.dock || c.actions[1] == QuickAction.none
                      ? null
                      : () => widget.execute(1),
                  onLongPress: c.dock ? null : () => widget.execute(2),
                  onPanUpdate: c.dock
                      ? null
                      : (d) => setState(() => c.position = Offset(
                          (c.position.dx + d.delta.dx / w)
                              .clamp(0, 1)
                              .toDouble(),
                          (c.position.dy + d.delta.dy / h)
                              .clamp(0, 1)
                              .toDouble())),
                  onPanEnd: c.dock
                      ? null
                      : (_) {
                          setState(() => c.dock = c.position.dx >= .999);
                          widget.save();
                        },
                  child: Semantics(
                      button: true,
                      label: c.dock ? '展开快捷按钮' : c.actions.first.title,
                      child: Material(
                          color: const Color(0xe5455bef),
                          elevation: 4,
                          borderRadius: BorderRadius.horizontal(
                              left: const Radius.circular(24),
                              right: Radius.circular(c.dock ? 0 : 24)),
                          child: SizedBox(
                              width: c.dock ? 26 : 48,
                              height: 48,
                              child: Icon(
                                  c.dock
                                      ? Icons.chevron_left
                                      : c.actions.first.icon,
                                  color: Colors.white))))))
        ]);
      });
}

Future<SessionActions?> editSessionActions(
    BuildContext context, SessionActions current,
    {required bool ios}) async {
  final draft = SessionActions(current.encode());
  final form = GlobalKey<FormState>();
  return showModalBottomSheet<SessionActions>(
      context: context,
      backgroundColor: ios ? iosPaper(context) : null,
      shape: ios
          ? const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)))
          : null,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
          builder: (ctx, refresh) => SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                  20, 18, 20, 24 + MediaQuery.viewInsetsOf(ctx).bottom),
              child: Form(
                  key: form,
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (ios) ...[
                          Row(children: [
                            const Expanded(
                                child: Text('管理与自定义',
                                    style: TextStyle(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w600))),
                            IconButton(
                                icon: const Icon(Icons.expand_more_rounded),
                                onPressed: () => Navigator.pop(ctx)),
                          ]),
                          const Text('Ctrl / Shift / Alt / Win + 字母、数字或功能键'),
                          const SizedBox(height: 16),
                        ] else
                          Text('自定义快捷按钮',
                              style: Theme.of(ctx).textTheme.titleLarge),
                        for (var i = 0; i < 3; i++) ...[
                          if (!ios)
                            DropdownButtonFormField<QuickAction>(
                                value: draft.actions[i],
                                decoration: InputDecoration(
                                    labelText: const ['单击', '双击', '长按'][i]),
                                items: [
                                  for (final a in QuickAction.values)
                                    DropdownMenuItem(
                                        value: a, child: Text(a.title))
                                ],
                                onChanged: (a) {
                                  if (a != null) {
                                    refresh(() => draft.actions[i] = a);
                                  }
                                }),
                          if (ios || draft.actions[i] == QuickAction.shortcut)
                            TextFormField(
                                key: ValueKey(i),
                                initialValue: draft.keys[i],
                                maxLength: 48,
                                decoration: ios
                                    ? InputDecoration(
                                        filled: true,
                                        fillColor: iosCard(ctx),
                                        counterText: '',
                                        prefixIcon: Icon(
                                            Icons.keyboard_command_key,
                                            color: iosAccent(ctx),
                                            size: 20),
                                        hintText: 'Ctrl + Shift + S',
                                        border: OutlineInputBorder(
                                            borderSide: BorderSide.none,
                                            borderRadius:
                                                BorderRadius.circular(14)))
                                    : const InputDecoration(
                                        hintText: 'Ctrl + Shift + S',
                                        helperText:
                                            'Ctrl / Shift / Alt / Win + 字母、数字或功能键'),
                                validator: (s) => Chord.parse(s ?? '') == null
                                    ? '请输入有效组合键'
                                    : null,
                                onChanged: (s) => draft.keys[i] = s),
                          if (ios) const SizedBox(height: 10),
                        ],
                        if (!ios)
                          SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('收起到右侧'),
                              value: draft.dock,
                              onChanged: (v) => refresh(() => draft.dock = v)),
                        FilledButton(
                            style: ios
                                ? FilledButton.styleFrom(
                                    backgroundColor: iosPrimary(ctx),
                                    minimumSize: const Size(0, 48),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(14)))
                                : null,
                            onPressed: () {
                              if (form.currentState!.validate()) {
                                Navigator.pop(ctx, draft);
                              }
                            },
                            child: const Text('保存'))
                      ])))));
}

const remoteChannel = MethodChannel('rustdesk/mobile-session');

class DictationSheet extends StatefulWidget {
  final bool ios;
  const DictationSheet({super.key, required this.ios});
  @override
  State<DictationSheet> createState() => _DictationState();
}

class _DictationState extends State<DictationSheet>
    with WidgetsBindingObserver {
  final draft = TextEditingController();
  bool listening = false;
  int generation = 0;
  String? hint;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.ios) start();
  }

  Future<void> start() async {
    setState(() {
      listening = true;
      hint = null;
    });
    final token = ++generation;
    final prefix = draft.text;
    remoteChannel.setMethodCallHandler((call) async {
      if (!mounted || !listening || token != generation) return;
      if (call.method == 'partial') {
        final text = prefix + (call.arguments as String);
        draft.value = TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length));
      } else if (call.method == 'finished') {
        if (call.arguments == true) {
          fallback();
        } else {
          stop();
        }
      }
    });
    try {
      if (await remoteChannel.invokeMethod<bool>('listen') != true &&
          token == generation) fallback();
    } on PlatformException {
      if (token == generation) fallback();
    } on MissingPluginException {
      if (token == generation) fallback();
    }
  }

  void fallback() {
    if (mounted) {
      stop();
      setState(() => hint = '设备听写不可用，请点文本框使用键盘麦克风。');
    }
  }

  void stop({bool rebuild = true}) {
    if (!listening) return;
    generation++;
    listening = false;
    remoteChannel.setMethodCallHandler(null);
    remoteChannel.invokeMethod<void>('stopListening').catchError((Object e) {
      debugPrint('Dictation stop: $e');
    });
    if (rebuild && mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    stop(rebuild: false);
    draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          20, 16, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('语音输入', style: Theme.of(context).textTheme.titleLarge),
            if (widget.ios)
              TextButton.icon(
                  onPressed: listening ? stop : start,
                  icon: Icon(listening ? Icons.stop_circle : Icons.mic),
                  label: Text(listening ? '停止听写' : '开始听写')),
            TextField(
                controller: draft,
                autofocus: !widget.ios,
                readOnly: listening,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                    hintText: '可用手机键盘的麦克风听写', border: OutlineInputBorder())),
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(hint ?? '请先选中电脑输入框。确认后只发送文字，不自动按回车。')),
            FilledButton(
                onPressed: () {
                  if (draft.text.trim().isEmpty) return;
                  stop();
                  Navigator.pop(context, draft.text);
                },
                child: const Text('发送到电脑'))
          ]));
}
