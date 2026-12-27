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
    'end': 'VK_END',
    'insert': 'VK_INSERT',
    'pageup': 'VK_PRIOR',
    'pagedown': 'VK_NEXT'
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
  bool liveDictation = true;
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
      liveDictation = data['liveDictation'] != false;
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
        if (!liveDictation) 'liveDictation': false,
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
    BuildContext context, SessionActions current) async {
  final draft = SessionActions(current.encode());
  final form = GlobalKey<FormState>();
  return showModalBottomSheet<SessionActions>(
      context: context,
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
                        Text('自定义快捷按钮',
                            style: Theme.of(ctx).textTheme.titleLarge),
                        for (var i = 0; i < 3; i++) ...[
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
                          if (draft.actions[i] == QuickAction.shortcut)
                            TextFormField(
                                key: ValueKey(i),
                                initialValue: draft.keys[i],
                                maxLength: 48,
                                decoration: const InputDecoration(
                                    hintText: 'Ctrl + Shift + S',
                                    helperText:
                                        'Ctrl / Shift / Alt / Win + 字母、数字或功能键'),
                                validator: (s) => Chord.parse(s ?? '') == null
                                    ? '请输入有效组合键'
                                    : null,
                                onChanged: (s) => draft.keys[i] = s),
                        ],
                        SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('收起到右侧'),
                            value: draft.dock,
                            onChanged: (v) => refresh(() => draft.dock = v)),
                        FilledButton(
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
      setState(() => hint = '本机听写不可用，请检查麦克风、语音识别权限和设备支持。');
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
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.ios)
            TextButton.icon(
                onPressed: listening ? stop : start,
                icon: Icon(listening ? Icons.stop_circle : Icons.mic),
                label: Text(listening ? '停止听写' : '开始听写'))
          else
            Text('语音输入', style: Theme.of(context).textTheme.titleLarge),
          TextField(
              controller: draft,
              autofocus: !widget.ios,
              canRequestFocus: !listening,
              readOnly: listening,
              minLines: 2,
              maxLines: 5,
              decoration: widget.ios
                  ? InputDecoration(
                      hintText: listening ? '听写文字会显示在这里' : '点「开始听写」继续',
                      filled: true,
                      fillColor: iosCard(context),
                      border: const OutlineInputBorder(
                          borderSide: BorderSide.none,
                          borderRadius: BorderRadius.all(
                              Radius.circular(iosControlRadius))))
                  : const InputDecoration(
                      hintText: '可用手机键盘的麦克风听写', border: OutlineInputBorder())),
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(hint ??
                  (widget.ios
                      ? '请先选中电脑输入框。发送文字后不会自动回车。'
                      : '请先选中电脑输入框。确认后只发送文字，不自动按回车。'))),
          FilledButton(
              style: widget.ios
                  ? FilledButton.styleFrom(
                      backgroundColor: iosPrimary(context),
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 48),
                      shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(iosControlRadius)))
                  : null,
              onPressed: () {
                if (draft.text.trim().isEmpty) return;
                stop();
                Navigator.pop(context, draft.text);
              },
              child: const Text('发送到电脑'))
        ]);
    if (widget.ios) {
      return Padding(
          padding: EdgeInsets.only(bottom: inset),
          child: SessionPanel(
              title: QuickAction.voice.title,
              onClose: () => Navigator.pop(context),
              child: content));
    }
    return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 24 + inset), child: content);
  }
}
