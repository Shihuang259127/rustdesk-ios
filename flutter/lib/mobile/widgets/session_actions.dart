import 'dart:async';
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
  static const dockDelays = [3, 5, 10, 15, 30];
  bool dockAutoHide = true;
  int dockSeconds = 5;
  int dockTransparency = SessionDock.defaultTransparency;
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
      dockAutoHide = data['dockAutoHide'] != false;
      final seconds = data['dockSeconds'];
      if (seconds is int && dockDelays.contains(seconds)) dockSeconds = seconds;
      final transparency = data['dockTransparency'];
      if (transparency is int &&
          transparency >= 0 &&
          transparency <= SessionDock.maxTransparency) {
        dockTransparency = transparency;
      }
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
        if (!dockAutoHide) 'dockAutoHide': false,
        if (dockSeconds != 5) 'dockSeconds': dockSeconds,
        if (dockTransparency != SessionDock.defaultTransparency)
          'dockTransparency': dockTransparency,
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
  final String? initialDraft;
  const DictationSheet({super.key, required this.ios, this.initialDraft});
  @override
  State<DictationSheet> createState() => _DictationState();
}

class _DictationState extends State<DictationSheet>
    with WidgetsBindingObserver {
  final draft = TextEditingController();
  bool listening = false;
  bool _qwen = false;
  Timer? _finalizing;
  int generation = 0;
  String? hint;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final text = widget.initialDraft;
    if (text != null) {
      draft.value = TextEditingValue(
          text: text, selection: TextSelection.collapsed(offset: text.length));
    }
  }

  Future<void> start() async {
    if (listening) return;
    setState(() {
      listening = true;
      _qwen = false;
      hint = null;
    });
    final token = ++generation;
    final prefix = draft.text;
    remoteChannel.setMethodCallHandler((call) async {
      if (!mounted || !listening || token != generation) return;
      if (call.method == 'qwenStarted') {
        _qwen = true;
      } else if (call.method == 'partial') {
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

  // End the audio stream, but keep receiving the recognizer's final revision.
  // On timeout leave the draft for review instead of submitting a partial.
  Future<void> finish() async {
    if (!listening || _finalizing != null) return;
    final token = generation;
    void interrupted() {
      if (!mounted || generation != token) return;
      stop();
      setState(() => hint = '听写未完成，请核对文字后发送。');
    }

    setState(() {
      _finalizing = Timer(_qwen ? const Duration(seconds: 45) : const Duration(milliseconds: 1500), interrupted);
    });
    try {
      if (await remoteChannel.invokeMethod<bool>('finishListening') != true) {
        interrupted();
      }
    } on PlatformException {
      interrupted();
    } on MissingPluginException {
      interrupted();
    }
  }

  void stop({bool rebuild = true}) {
    if (!listening) return;
    generation++;
    _finalizing?.cancel();
    _finalizing = null;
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

  void _sendDraft() {
    if (!listening && draft.text.trim().isNotEmpty) {
      Navigator.pop(context, draft.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    if (!widget.ios) {
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 24 + inset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('语音输入', style: Theme.of(context).textTheme.titleLarge),
            TextField(
                controller: draft,
                autofocus: true,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                    hintText: '可用手机键盘的麦克风听写', border: OutlineInputBorder())),
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('请先选中电脑输入框。确认后只发送文字，不自动按回车。')),
            FilledButton(onPressed: _sendDraft, child: const Text('发送到电脑')),
          ],
        ),
      );
    }

    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = dark ? const Color(0xff50dca4) : _green;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(10, 0, 10, 8),
        child: LayoutBuilder(builder: (context, box) {
          final compact = box.maxHeight < 205 ||
              MediaQuery.orientationOf(context) == Orientation.landscape;
          return Container(
            padding:
                EdgeInsets.fromLTRB(12, compact ? 6 : 14, 12, compact ? 6 : 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: dark ? Colors.white12 : Colors.white70),
              gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomRight,
                  colors: dark
                      ? const [
                          Color(0xff24272c),
                          Color(0xff203331),
                          Color(0xff20292f)
                        ]
                      : const [
                          Color(0xfff7f8fa),
                          Color(0xffe4f6f0),
                          Color(0xffe5f0f8)
                        ]),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x18000000),
                    blurRadius: 22,
                    offset: Offset(0, 5))
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      child: ConstrainedBox(
                          constraints: BoxConstraints(
                              maxHeight: (box.maxHeight - (compact ? 66 : 88))
                                  .clamp(28.0, double.infinity)),
                          child: TextField(
                            controller: draft,
                            canRequestFocus: !listening,
                            readOnly: listening,
                            minLines: compact ? 1 : 2,
                            maxLines: compact ? 2 : 5,
                            cursorColor: accent,
                            style: TextStyle(
                                fontSize: 18,
                                height: 1.45,
                                color: iosInk(context)),
                            decoration: InputDecoration.collapsed(
                                hintText: listening ? '请说话…' : '输入或继续说话',
                                hintStyle:
                                    TextStyle(color: iosSecondary(context))),
                          )),
                    ),
                    if (hint != null)
                      Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 4),
                          child: Text(hint!,
                              style: TextStyle(
                                  fontSize: 13, color: iosSecondary(context)))),
                    SizedBox(height: compact ? 4 : 12),
                    ListenableBuilder(
                      listenable: draft,
                      builder: (context, _) => _voiceActions(context),
                    ),
                  ]),
            ),
          );
        }),
      ),
    );
  }

  static const _green = Color(0xff07ae73);

  Widget _voiceActions(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final busy = _finalizing != null;
    final accent = dark ? const Color(0xff50dca4) : _green;
    final fill = dark ? Colors.white12 : Colors.white.withOpacity(.87);
    final voiceButton = Listener(
      onPointerCancel: (_) => stop(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: start,
        onLongPressUp: finish,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration:
              ShapeDecoration(color: fill, shape: const StadiumBorder()),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.graphic_eq_rounded, color: accent, size: 22),
            const SizedBox(width: 6),
            Text(
                busy
                    ? '正在整理'
                    : listening
                        ? '松手完成'
                        : draft.text.isEmpty
                            ? '按住说话'
                            : '按住补充',
                style: TextStyle(
                    color: iosInk(context),
                    fontSize: 15,
                    fontWeight: FontWeight.w500)),
          ]),
        ),
      ),
    );

    return Row(children: [
      IconButton(
          tooltip: '取消',
          onPressed: () => Navigator.pop(context),
          style: IconButton.styleFrom(
              backgroundColor: fill,
              minimumSize: const Size(44, 44),
              shape: const CircleBorder()),
          icon: Icon(Icons.close_rounded,
              size: 21, color: iosSecondary(context))),
      const SizedBox(width: 8),
      Flexible(
          child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(fit: BoxFit.scaleDown, child: voiceButton))),
      const SizedBox(width: 8),
      Tooltip(
          message: '发送到电脑',
          child: FilledButton(
              onPressed:
                  listening || draft.text.trim().isEmpty ? null : _sendDraft,
              style: FilledButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(86, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  shape: const StadiumBorder()),
              child: const Text('发送',
                  style:
                      TextStyle(fontSize: 16, fontWeight: FontWeight.w600)))),
    ]);
  }
}
