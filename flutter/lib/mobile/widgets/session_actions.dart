import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'mobile_surface.dart';
import 'ios_voice_panel.dart';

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
    'add': 'VK_ADD',
    'subtract': 'VK_SUBTRACT',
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
  static const dockDelays = [3, 5, 10, 15, 30];
  static const defaultPointerSpeed = 125;
  int pointerSpeed = defaultPointerSpeed, scrollSpeed = 100;
  bool naturalScroll = true;
  bool editLocally = false;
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
      int speed(Object? value, int fallback) =>
          value is int && value >= 25 && value <= 200 ? value : fallback;
      pointerSpeed = speed(data['pointerSpeed'], defaultPointerSpeed);
      scrollSpeed = speed(data['scrollSpeed'], 100);
      naturalScroll = data['naturalScroll'] != false;
      dock = data['dock'] == true;
      editLocally = data['editLocally'] == true;
      dockAutoHide = data['dockAutoHide'] != false;
      final seconds = data['dockSeconds'];
      if (seconds is int && dockDelays.contains(seconds)) dockSeconds = seconds;
      final transparency = data['dockTransparency'];
      if (transparency is int &&
          transparency >= 0 &&
          transparency <= SessionDock.maxTransparency) {
        dockTransparency = transparency;
      }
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
        if (pointerSpeed != defaultPointerSpeed) 'pointerSpeed': pointerSpeed,
        if (scrollSpeed != 100) 'scrollSpeed': scrollSpeed,
        if (!naturalScroll) 'naturalScroll': false,
        if (editLocally) 'editLocally': true,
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

class DraftSubmission {
  const DraftSubmission(this.text, {required this.enter});

  final String text;
  final bool enter;

  Future<void> deliver({
    required bool Function() canSend,
    required Future<void> Function(String) input,
    required Future<void> Function() pressEnter,
  }) async {
    if (text.trim().isEmpty || !canSend()) return;
    await input(text);
    if (enter && canSend()) await pressEnter();
  }
}

class DictationSheet extends StatefulWidget {
  final bool ios;
  final String? initialDraft;
  final bool focusKeyboard;
  final FocusNode? focusNode;
  final TextEditingController? controller;
  final Future<void> Function(DraftSubmission)? onSubmit;
  final VoidCallback? onCollapse;
  final Widget? remoteKeys;
  const DictationSheet(
      {super.key,
      required this.ios,
      this.initialDraft,
      this.controller,
      this.onSubmit,
      this.onCollapse,
      this.remoteKeys,
      this.focusNode,
      this.focusKeyboard = false});
  @override
  State<DictationSheet> createState() => _DictationState();
}

class _DictationState extends State<DictationSheet>
    with WidgetsBindingObserver {
  late final draft = widget.controller ?? TextEditingController();
  double _dragOriginY = 0;
  bool listening = false;
  bool _offline = false;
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
      _offline = false;
      hint = null;
    });
    final token = ++generation;
    final prefix = draft.text;
    remoteChannel.setMethodCallHandler((call) async {
      if (!mounted || !listening || token != generation) return;
      if (call.method == 'offlineStarted') {
        _offline = true;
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
      _finalizing = Timer(
          _offline
              ? const Duration(seconds: 45)
              : const Duration(milliseconds: 1500),
          interrupted);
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
    if (widget.controller == null) draft.dispose();
    super.dispose();
  }

  bool _submitted = false;

  bool get _canSubmit =>
      !_submitted &&
      !listening &&
      draft.text.trim().isNotEmpty &&
      (!widget.ios ||
          !draft.value.isComposingRangeValid ||
          draft.value.composing.isCollapsed);

  Future<void> _sendDraft({bool enter = false}) async {
    if (!_canSubmit || ModalRoute.of(context)?.isCurrent != true) return;
    final submission = DraftSubmission(draft.text, enter: enter);
    final submit = widget.onSubmit;
    if (submit == null) {
      _submitted = true;
      Navigator.pop(context, submission);
      return;
    }
    setState(() => _submitted = true);
    try {
      await submit(submission);
    } finally {
      if (mounted) setState(() => _submitted = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // The embedded editor already sits above the system keyboard toolbar.
    final inset =
        widget.onSubmit == null ? MediaQuery.viewInsetsOf(context).bottom : 0.0;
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

    final editor = LayoutBuilder(builder: (context, box) {
        final landscapeIme = MediaQuery.orientationOf(context) ==
                Orientation.landscape &&
            MediaQuery.viewInsetsOf(context).bottom > 0;
        final inline = box.maxWidth >= 480 &&
            (landscapeIme || (widget.onSubmit != null && box.maxHeight < 110));
        final compact = inline || box.maxHeight < 205;
        final actionWidth = widget.onSubmit == null ? 306.0 : 212.0;
        final fade = inline
            ? 6.0
            : compact
                ? 14.0
                : 76.0;
        return VoiceFade(
          fade: fade,
          child: SafeArea(
            top: false,
            minimum: EdgeInsets.fromLTRB(16, 0, 16, compact ? 4 : 12),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: SingleChildScrollView(
                  child: Flex(
                    direction: inline ? Axis.horizontal : Axis.vertical,
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: inline
                        ? CrossAxisAlignment.center
                        : CrossAxisAlignment.stretch,
                    children: [
                      Flexible(
                        flex: inline ? 1 : 0,
                        fit: inline ? FlexFit.tight : FlexFit.loose,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: _draftField(context, compact, box.maxHeight,
                              inline: inline),
                        ),
                      ),
                      if (hint != null && !inline)
                        Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            child: Text(hint!,
                                style: const TextStyle(
                                    fontSize: 13, color: Colors.white70))),
                      SizedBox(height: compact ? 2 : 18),
                      SizedBox(
                        width: inline ? actionWidth : null,
                        child: ListenableBuilder(
                          listenable: draft,
                          builder: (context, _) => _voiceActions(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      });
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: widget.remoteKeys == null
          ? editor
          : LayoutBuilder(builder: (context, bounds) {
              return Column(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: editor),
                if (bounds.maxHeight >= 104)
                  ColoredBox(
                    color: const Color(0xf3080e16),
                    child: SafeArea(
                      top: false,
                      child: IgnorePointer(
                        ignoring: listening || _submitted,
                        child: SizedBox(
                          width: double.infinity,
                          height: 44,
                          child: widget.remoteKeys,
                        ),
                      ),
                    ),
                  ),
              ]);
            }),
    );
  }

  Widget _draftField(BuildContext context, bool compact, double height,
          {required bool inline}) =>
      TextField(
        controller: draft,
        autofocus: widget.focusKeyboard,
        focusNode: widget.focusNode,
        textInputAction: TextInputAction.newline,
        canRequestFocus: !listening,
        readOnly: listening || _submitted,
        minLines: 1,
        maxLines: height < (inline ? 110 : 205)
            ? 1
            : inline || height < 310
                ? 2
                : 5,
        cursorColor: Theme.of(context).colorScheme.primary,
        keyboardAppearance: Brightness.dark,
        style: voiceTextStyle.copyWith(fontSize: compact ? 18 : 21),
        decoration: InputDecoration(
            isCollapsed: true,
            border: InputBorder.none,
            errorText: inline ? hint : null,
            errorMaxLines: 2,
            hintText: listening ? '请说话…' : '用输入法说话，或在这里打字',
            hintStyle: const TextStyle(color: Colors.white70)),
      );

  Widget _voiceActions(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const ink = Colors.white;
    final busy = _finalizing != null;
    final voiceButton = Listener(
      onPointerCancel: (_) => stop(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: start,
        onLongPressUp: finish,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.graphic_eq_rounded, color: colors.primary, size: 22),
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
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w500)),
          ]),
        ),
      ),
    );

    final actions = Row(children: [
      IconButton(
          tooltip: widget.onSubmit == null ? '取消' : '清空草稿',
          onPressed: _submitted
              ? null
              : widget.onSubmit == null
                  ? () => Navigator.pop(context)
                  : draft.clear,
          style: IconButton.styleFrom(
              backgroundColor: Colors.white12,
              minimumSize: const Size(44, 44),
              shape: const CircleBorder()),
          icon: Icon(Icons.close_rounded, size: 21, color: ink)),
      const SizedBox(width: 8),
      if (widget.onSubmit != null) const Spacer(),
      if (widget.onSubmit == null)
        Flexible(
            child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(fit: BoxFit.scaleDown, child: voiceButton))),
      const SizedBox(width: 8),
      TextButton(
        onPressed: _canSubmit ? () => _sendDraft() : null,
        style: TextButton.styleFrom(
            foregroundColor: ink,
            disabledForegroundColor: ink.withOpacity(.38),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            minimumSize: const Size(56, 44)),
        child: const Text('仅输入'),
      ),
      const SizedBox(width: 4),
      Tooltip(
          message: '输入到电脑并按 Enter',
          child: FilledButton(
              onPressed: _canSubmit ? () => _sendDraft(enter: true) : null,
              style: FilledButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                  disabledBackgroundColor: ink.withOpacity(.12),
                  disabledForegroundColor: ink.withOpacity(.38),
                  minimumSize: const Size(70, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: const StadiumBorder()),
              child: const Text('发送',
                  style:
                      TextStyle(fontSize: 16, fontWeight: FontWeight.w600)))),
    ]);
    if (widget.onCollapse == null) return actions;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragDown: (d) => _dragOriginY = d.globalPosition.dy,
      onVerticalDragEnd: (d) {
        if (d.globalPosition.dy - _dragOriginY >= 32) {
          widget.onCollapse?.call();
        }
      },
      child: actions,
    );
  }
}
