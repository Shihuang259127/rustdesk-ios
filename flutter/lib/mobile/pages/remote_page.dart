import 'dart:async';
import 'dart:convert' show jsonEncode;
import 'dart:math' show min;

import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/setting_widgets.dart' show isOtherDefaultSettingReadOnly;
import 'package:flutter_hbb/common/widgets/toolbar.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse_widgets.dart';
import 'package:flutter_hbb/mobile/widgets/gesture_help.dart';
import 'package:flutter_hbb/models/chat_model.dart';
import 'package:flutter_keyboard_visibility/flutter_keyboard_visibility.dart';
import 'package:flutter_svg/svg.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

import '../../common.dart';
import '../widgets/ios_monitor_switch.dart';
import '../widgets/ios_unlock.dart';
import '../../common/widgets/overlay.dart';
import '../../common/widgets/dialog.dart';
import '../../common/widgets/remote_input.dart';
import '../../models/input_model.dart';
import '../../models/model.dart';
import '../../models/platform_model.dart';
import '../../models/shortcut_model.dart';
import '../../utils/image.dart';
import '../ios_pip_video.dart';
import '../widgets/dialog.dart';
import '../widgets/custom_scale_widget.dart';
import '../widgets/session_actions.dart';
import '../widgets/mobile_surface.dart';
import '../widgets/windows_touchpad.dart';
import '../widgets/windows_contacts.dart';
import '../widgets/ios_live_dictation.dart';
import '../widgets/ios_voice_panel.dart';
import '../widgets/ios_session_keyboard.dart';
import '../widgets/ios_shortcut_manager.dart';
import '../widgets/ios_shortcuts.dart';
import '../widgets/ios_mouse_bar.dart';
import 'package:flutter_hbb/mobile/ios_diagnostics.dart';
import '../widgets/ios_remote_text.dart';

final initText = '1' * 1024;

// Workaround for Android (default input method, Microsoft SwiftKey keyboard) when using physical keyboard.
// When connecting a physical keyboard, `KeyEvent.physicalKey.usbHidUsage` are wrong is using Microsoft SwiftKey keyboard.
// https://github.com/flutter/flutter/issues/159384
// https://github.com/flutter/flutter/issues/159383
void _disableAndroidSoftKeyboard({bool? isKeyboardVisible}) {
  if (isAndroid) {
    if (isKeyboardVisible != true) {
      // `enable_soft_keyboard` will be set to `true` when clicking the keyboard icon, in `openKeyboard()`.
      gFFI.invokeMethod("enable_soft_keyboard", false);
    }
  }
}

bool handleMobileLocalKeyEvent(KeyEvent event,
    {required bool remoteFocused, required InputModel inputModel}) {
  if (event is KeyUpEvent && inputModel.isViewOnly) {
    // View-only skips normal modifier cleanup; stale physical keys would
    // otherwise look like touch selections in the input helper.
    inputModel.handleKeyUpEventModifiers(event);
  }
  if (!remoteFocused &&
      event is KeyUpEvent &&
      const [
        PhysicalKeyboardKey.controlLeft,
        PhysicalKeyboardKey.controlRight,
        PhysicalKeyboardKey.altLeft,
        PhysicalKeyboardKey.altRight,
        PhysicalKeyboardKey.shiftLeft,
        PhysicalKeyboardKey.shiftRight,
        PhysicalKeyboardKey.metaLeft,
        PhysicalKeyboardKey.metaRight,
      ].contains(event.physicalKey)) {
    // Local UI may consume key-ups while the remote input path still owns
    // the modifiers pressed before focus moved.
    inputModel.handleKeyEvent(event);
  }
  return false;
}



class RemotePage extends StatefulWidget {
  RemotePage(
      {Key? key,
      required this.id,
      this.loginMethod = '',
      this.password,
      this.isSharedPassword,
      this.forceRelay})
      : super(key: key);

  final String id;
  final String loginMethod;
  final String? password;
  final bool? isSharedPassword;
  final bool? forceRelay;

  @override
  State<RemotePage> createState() => _RemotePageState(id);
}

class _RemotePageState extends State<RemotePage> with WidgetsBindingObserver {
  Timer? _timer;
  static const _pipEvents = MethodChannel('rustdesk/pip-events');
  late final _pipVideo = IosPipVideo();
  static const _floatingLockOption = 'ios-show-floating-canvas-lock';
  static const _floatingFitOption = 'ios-show-floating-fit-window';
  late bool _showFloatingLock =
      bind.mainGetLocalOption(key: _floatingLockOption) == 'Y';
  // Older versions showed both buttons whenever the lock was visible.
  late bool _showFloatingFit =
      switch (bind.mainGetLocalOption(key: _floatingFitOption)) {
    'Y' => true,
    'N' => false,
    _ => _showFloatingLock,
  };
  late SessionActions _actions =
      SessionActions(bind.mainGetLocalOption(key: SessionActions.option));
  late final _shortcuts = IosShortcuts(
      bind.mainGetLocalOption(key: IosShortcuts.option),
      bind.mainGetLocalOption(key: SessionActions.option).isEmpty
          ? const []
          : _actions.keys);

  bool get _allowSecureAttention =>
      gFFI.connType == ConnType.defaultConn &&
      gFFI.ffiModel.pi.platform == kPeerPlatformWindows &&
      gFFI.ffiModel.pi.sasEnabled;

  bool _editingAction = false;
  bool get _controllerMode => _pipVideo.controller;
  bool _watching = false;
  bool _ownsWatchRequest = false;

  bool get _canUnlock =>
      _canSend &&
      gFFI.connType == ConnType.defaultConn &&
      gFFI.ffiModel.pi.platform == kPeerPlatformWindows &&
      !gFFI.ffiModel.agentControl &&
      bind.mainGetBuildinOption(key: kOptionHideToolbarOsPassword) != 'Y';

  bool _checkedUnlock = false;
  final _unlockCheck = IosUnlockCheck();
  late final IosUnlockStatus _unlockStatus;
  String _lockTicket = '';

  void _onWindowsLock(String ticket, bool initial) {
    if (!mounted || ticket == _lockTicket) return;
    _unlockCheck.cancel();
    _lockTicket = ticket;
    if (ticket.isNotEmpty && _ready && (!initial || _connectionEpoch == 0)) {
      _scheduleUnlock();
    }
  }

  void _scheduleUnlock() {
    final active = sessionId;
    final epoch = _connectionEpoch;
    final ticket = _lockTicket;
    _unlockStatus.message = '正在检查连接与锁屏状态';
    String? blocked() {
      if (!mounted || active != sessionId || _connectionEpoch != epoch ||
          ticket != _lockTicket) return '连接或锁屏状态已改变';
      if (!_canSend) return '当前会话没有键鼠控制权限或正在恢复连接';
      if (!_canUnlock) return '当前连接模式或电脑策略不允许自动解锁';
      if (gFFI.ffiModel.secure != true) return '未确认连接已加密';
      if (versionCmp(gFFI.ffiModel.pi.version, '1.5.1') < 0) return '电脑端版本过低';
      if (FingerprintState.find(widget.id).value.isEmpty) return '未收到电脑身份指纹';
      if (ModalRoute.of(context)?.isCurrent != true ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return '远程画面未处于前台';
      }
      return null;
    }

    bool ready() => blocked() == null;
    _unlockCheck.schedule(ready, () {
      final fingerprint = FingerprintState.find(widget.id).value;
      if (ticket.isEmpty) {
        _unlockStatus.message = switch (gFFI.ffiModel.pi.platformAdditions['windows_locked']) {
          false => '电脑报告已解锁',
          true => '电脑报告锁屏，但未收到有效解锁凭证',
          _ => '电脑未返回锁屏状态',
        };
      }
      unawaited(iosUnlockOnConnect(
        widget.id,
        fingerprint,
        () => ready() && FingerprintState.find(widget.id).value == fingerprint,
        (password) => bind.sessionSetCommon(
            sessionId: active,
            key: 'ios-os-login:$ticket:$fingerprint',
            value: password),
        windowsLocked: ticket.isNotEmpty,
        status: _unlockStatus,
      ));
    }, onTimeout: () {
      _unlockStatus.message = blocked() ?? '检查超时';
    });
  }

  Future<void> _unlock() async {
    if (!_canUnlock || _composing || _editingAction || _dictation != null)
      return;
    final epoch = _connectionEpoch;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    // RustDesk types the stored password into the focused window.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(zh ? '解锁电脑' : 'Unlock PC'),
        content: Text(zh
            ? '请确认电脑正在显示 Windows 登录界面，避免把密码输入其他窗口。'
            : 'Check that Windows is on the sign-in screen to avoid typing the password into another window.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: Text(translate('Cancel'))),
          TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(zh ? '解锁' : 'Unlock')),
        ],
      ),
    );
    if (confirmed == true && _canUnlock && epoch == _connectionEpoch) {
      await handleOsPasswordAction(sessionId, gFFI.dialogManager);
    }
  }

  void _setWatching(bool enabled) {
    if (!_ready || !mounted || _controllerMode || _watching == enabled) return;
    if (enabled) {
      _selectKeyboard(null);
      inputModel.releaseHeldKeys();
    }
    if (enabled ? !inputModel.isViewOnly : _ownsWatchRequest) {
      _ownsWatchRequest = enabled;
      unawaited(bind.sessionToggleOption(
          sessionId: sessionId,
          value: enabled ? 'ios-watch-start' : 'ios-watch-stop'));
    }
    setState(() {
      _watching = enabled;
      _showBar = true;
    });
    if (!enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_watching) _physicalFocusNode.requestFocus();
      });
    } else {
      _iosKeyboardWorkaroundTimer?.cancel();
      _physicalFocusNode.unfocus();
      final zh = Localizations.localeOf(context).languageCode == 'zh';
      showToast(zh ? '轻点画面显示退出按钮' : 'Tap to show the exit button');
    }
  }

  bool _ready = false;
  bool _restoreController = false;
  Worker? _connectionWorker;
  int _connectionEpoch = 0;

  bool get _canSend =>
      mounted &&
      !_watching &&
      gFFI.ffiModel.networkRecovery?.recovering != true &&
      _ready &&
      !gFFI.ffiModel.waitForFirstImage.value &&
      _hasInput &&
      inputModel.keyboardInputAllowed;

  bool get _autoPip => _actions.autoPip && !bind.isDisableSettings();

  void _setControllerMode(bool enabled, {bool startPip = false}) {
    if (!mounted || !_ready || (enabled && !_canSend)) return;
    if (_controllerMode != enabled) {
      setState(() {
        unawaited(_pipVideo.setController(gFFI, enabled));
        if (enabled) _showBar = true;
      });
      // A suspended video stream cannot supply a live PiP preview.
      if (enabled) {
        unawaited(_pip('endPip'));
      } else if (_autoPip && !startPip) {
        unawaited(_pip('configurePip'));
      }
    }
    if (startPip) unawaited(_pip('startPip'));
  }

  Future<void> _pip(String method) async {
    if (!isIOS || !_ready) return;
    final active = sessionId;
    final epoch = _connectionEpoch;
    try {
      final ok = await remoteChannel.invokeMethod<bool>(method, {
        'session': active.toString(),
        'token': _pipVideo.token,
        'auto': _autoPip,
      });
      if (!mounted ||
          !_ready ||
          active != sessionId ||
          epoch != _connectionEpoch ||
          method == 'endPip') return;
      if (_pipVideo.paused) return;
      if (ok == true) {
        // A static desktop may otherwise send no new frame after subscribing.
        await sessionRefreshVideo(active, gFFI.ffiModel.pi);
      } else if (method == 'startPip') {
        showToast('当前设备暂时无法使用画中画');
      }
    } on PlatformException catch (e) {
      if (mounted) showToast(e.message ?? '小窗不可用');
    } on MissingPluginException {
      if (mounted) showToast('未安装小窗组件');
    }
  }

  void _saveActions() {
    bind.mainSetLocalOption(
        key: SessionActions.option, value: _actions.encode());
  }

  Future<void> _sendChord(String text, {BuildContext? editor}) async {
    final chord = Chord.parse(text);
    if (chord == null ||
        !_canSend ||
        (_editingAction && editor == null) ||
        ModalRoute.of(editor ?? context)?.isCurrent != true) return;
    await bind.sessionInputKey(
        sessionId: sessionId,
        name: chord.key,
        down: false,
        press: true,
        alt: chord.modifiers.contains('alt'),
        ctrl: chord.modifiers.contains('ctrl'),
        shift: chord.modifiers.contains('shift'),
        command: chord.modifiers.contains('win'));
  }

  IosLiveDictation? _dictation;

  VoiceSlide _voiceSlide = VoiceSlide.listen;

  void _slideVoice(LongPressMoveUpdateDetails details) {
    final voice = _dictation;
    if (voice == null || voice.finishing) return;
    final slide = VoiceSlide.fromDrag(details, MediaQuery.sizeOf(context),
        dockEdge: _voiceDockEdge,
        leftInset: MediaQuery.paddingOf(context).left,
        rightInset: MediaQuery.paddingOf(context).right);
    if (slide != _voiceSlide) setState(() => _voiceSlide = slide);
  }

  AxisDirection? _voiceDockEdge;

  VoiceHold _voiceHold({AxisDirection? dockEdge, bool collapsed = false}) =>
      VoiceHold(
        onTap: collapsed ? null : _openInputPanel,
        start: () {
          if (_dictation != null) return;
          _voiceDockEdge = dockEdge;
          if (collapsed) HapticFeedback.selectionClick();
          _startDictation();
        },
        move: _slideVoice,
        cancel: () => _dictation?.cancel(),
        release: () => _dictation?.finish(
            edit: _voiceSlide == VoiceSlide.edit,
            discard: _voiceSlide == VoiceSlide.discard),
      );

  void _openInputPanel() {
    if (!mounted || !_ready || !_hasInput || _dictation != null ||
        ModalRoute.of(context)?.isCurrent != true) return;
    _selectKeyboard(KeyboardPanel.system);
  }

  Future<void> _openVoiceDraft(String? draft) async {
    if (!_canSend || _editingAction || _dictation != null ||
        ModalRoute.of(context)?.isCurrent != true) return;
    if (_composing) {
      showToast(Localizations.localeOf(context).languageCode == 'zh'
          ? '请先确认输入法候选词' : 'Finish composing text first');
      return;
    }
    _closeTool();
    _clearTouchModifiers();
    if (_panel != null || _pinned) {
      _pinned = false;
      _selectKeyboard(null);
    }
    await _editAction(QuickAction.voice, draft: draft);
  }

  Future<void> _startDictation() async {
    if (_dictation != null || _editingAction || !_canSend || _composing) return;
    _closeTool();
    _clearTouchModifiers();
    final active = sessionId;
    final epoch = _connectionEpoch;
    final route = ModalRoute.of(context);
    bool valid() =>
        _canSend &&
        !_editingAction &&
        !_composing &&
        !HardwareKeyboard.instance.isControlPressed &&
        !HardwareKeyboard.instance.isAltPressed &&
        !HardwareKeyboard.instance.isMetaPressed &&
        !HardwareKeyboard.instance.isShiftPressed &&
        epoch == _connectionEpoch &&
        active == sessionId &&
        route?.isCurrent == true &&
        gFFI.chatModel.chatWindowOverlayEntry == null &&
        !gFFI.chatModel.inputNode.hasFocus;
    if (!valid()) return;
    if (_showEdit && iosLayout) _iosEditor.reset();
    final attempt = IosLiveDictation(
      canSend: valid,
      review: _actions.editLocally,
      send: (value) {
        IosDiagnostics.current?.record(DiagnosticEvent.edit, 0, value.length);
        return bind.sessionInputString(sessionId: active, value: value);
      },
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    setState(() {
      _voiceSlide = VoiceSlide.listen;
      _dictation = attempt;
    });
    IosDiagnostics.current?.record(DiagnosticEvent.dictationStart);
    final result = await attempt.start();
    IosDiagnostics.current?.record(DiagnosticEvent.dictationEnd, result.index);
    if (!mounted || _dictation != attempt) return;
    setState(() => _dictation = null);
    if (!valid()) return;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    if (result == DictationResult.draft) {
      if (attempt.draft.trim().isEmpty) {
        showToast(zh ? '没听清，请按住再说一次' : 'No speech detected. Try again.');
      } else {
        await _openVoiceDraft(attempt.draft);
      }
      return;
    }
    switch (result) {
      case DictationResult.unavailable:
        showToast(zh
            ? '本机听写不可用，请检查麦克风和语音识别权限'
            : 'Check microphone and on-device speech recognition access');
        break;
      case DictationResult.failed:
        showToast(zh
            ? '听写中断，请核对电脑上的文字'
            : 'Dictation interrupted. Check the remote text.');
        break;
      default:
        break;
    }
  }

  // Do not move remote focus while the user is preparing a local draft.
  void _afterDictation(VoidCallback action) {
    if (_dictation == null && !_editingAction) action();
  }

  Future<void> _runAction(QuickAction action, [int slot = 0]) async {
    if (!_ready ||
        _editingAction ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent != true) return;
    if (action == QuickAction.none) return;
    if (action == QuickAction.lock) {
      final canvas = gFFI.canvasModel;
      canvas.setLocked(!canvas.locked);
      if (!iosLayout) showToast(canvas.locked ? '画面已锁定' : '画面已解锁');
      return;
    }
    if (action != QuickAction.settings && !_canSend) {
      showToast('当前会话不允许键盘输入');
      return;
    }
    if (action == QuickAction.keyboard) {
      openKeyboard();
      return;
    }
    if (action == QuickAction.shortcut) {
      await _sendChord(_actions.keys[slot]);
      return;
    }
    await _editAction(action);
  }

  Future<void> _editAction(QuickAction action,
      {String? draft, bool layoutOnly = false, bool dockLayout = false}) async {
    final active = sessionId;
    final epoch = _connectionEpoch;
    _editingAction = true;
    _timer?.cancel();
    _iosKeyboardWorkaroundTimer?.cancel();
    _physicalFocusNode.unfocus();
    _mobileFocusNode.unfocus();
    setState(() => _showEdit = false);
    try {
      if (isAndroid) await gFFI.invokeMethod('enable_soft_keyboard', true);
      if (!mounted || sessionId != active) return;
      if (action == QuickAction.settings) {
        if (iosLayout) {
          final before = _shortcuts.encode();
          final platform = gFFI.ffiModel.pi.platform;
          final sas = _allowSecureAttention;
          await Navigator.of(context).push(CupertinoPageRoute<void>(
            fullscreenDialog: true,
            builder: (_) => dockLayout
                ? DockLayoutSettings(book: _shortcuts, platform: platform)
                : layoutOnly
                    ? CanvasLayoutSettings(
                        book: _shortcuts,
                        platform: platform,
                        sas: sas,
                        showLock: _showFloatingLock,
                        showFit: _showFloatingFit)
                    : IosShortcutManager(
                        book: _shortcuts, platform: platform, sas: sas),
          ));
          final after = _shortcuts.encode();
          if (after != before) {
            await bind.mainSetLocalOption(
                key: IosShortcuts.option, value: after);
          }
          return;
        }
        final next = await editSessionActions(context, _actions);
        if (!mounted || next == null || sessionId != active) return;
        setState(() => _actions = next);
        _saveActions();
      } else {
        final submission = await showModalBottomSheet<DraftSubmission>(
            context: context,
            isScrollControlled: true,
            useSafeArea: !iosLayout,
            showDragHandle: iosLayout ? false : null,
            shape: iosLayout ? const RoundedRectangleBorder() : null,
            backgroundColor: iosLayout ? Colors.transparent : null,
            constraints: iosLayout ? const BoxConstraints(maxWidth: double.infinity) : null,
            barrierColor: iosLayout ? Colors.transparent : null,
            elevation: iosLayout ? 0 : null,
            builder: (editor) {
              final peer = gFFI.ffiModel.pi.platform;
              final ids = {..._shortcuts.pins(peer), ..._shortcuts.desktop(peer)};
              final items = {
                if (iosLayout)
                  for (final item in _shortcuts.items(editor, peer,
                      sas: _allowSecureAttention))
                    item.id: item,
              };
              final buttons = ids.map((id) => items[id]).whereType<IosShortcut>();
              return DictationSheet(
                ios: isIOS,
                initialDraft: draft,
                focusKeyboard: iosLayout && draft == null,
                remoteKeys: buttons.isEmpty ? null : RemoteShortcutStrip(
                  buttons: buttons,
                  ink: Colors.white,
                  execute: (item) {
                    if (!mounted || active != sessionId || epoch != _connectionEpoch) return;
                    _executeShortcut(peer, item, editor: editor);
                  },
                ),
              );
            });
        if (submission == null) return;
        await _deliverDraft(submission, active, epoch);
      }
    } finally {
      _editingAction = false;
      if (iosLayout && mounted) {
        setState(() {});
        // The remote focus scope is excluded until the local editor closes.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              sessionId == active &&
              epoch == _connectionEpoch &&
              !_editingAction &&
              !_showEdit &&
              ModalRoute.of(context)?.isCurrent == true) {
            _physicalFocusNode.requestFocus();
          }
        });
      } else if (mounted && sessionId == active && epoch == _connectionEpoch) {
        _disableAndroidSoftKeyboard();
        _physicalFocusNode.requestFocus();
      }
    }
  }

  bool _showBar = !isWebDesktop;
  bool _dockToolOpen = false;
  final _dockEnds = <bool, bool>{};
  final _dockPositions = <bool, DockPosition?>{};

  String _dockKey(bool landscape) =>
      landscape ? 'ios-dock-landscape' : 'ios-dock-portrait';

  DockPosition? _dockPosition(bool landscape) {
    if (!_showBar) {
      final orientation = landscape ? Orientation.landscape : Orientation.portrait;
      final fixed = _shortcuts.collapsedPositions[orientation];
      if (fixed != null) return fixed;
    }
    return _dockPositions.putIfAbsent(
        landscape,
        () => DockPosition.decode(
            bind.mainGetLocalOption(key: _dockKey(landscape))));
  }

  void _saveDock(bool landscape, DockPosition position) {
    setState(() => _dockPositions[landscape] = position);
    bind.mainSetLocalOption(key: _dockKey(landscape), value: position.encode());
  }

  EdgeInsets _dockInset(bool landscape) =>
      _dockPosition(landscape)?.inset ??
      (landscape
          ? const EdgeInsets.only(right: 68)
          : const EdgeInsets.only(bottom: 68));

  String _dockPositionKey(bool vertical) =>
      vertical ? 'ios-dock-bottom' : 'ios-dock-right';

  bool _dockAtEnd(bool vertical) => _dockEnds.putIfAbsent(vertical,
      () => bind.mainGetLocalOption(key: _dockPositionKey(vertical)) == 'Y');

  void _collapseDock(bool vertical, bool atEnd) {
    if (!_showBar || _dockToolOpen || _editingAction) return;
    _afterDictation(() {
      if (!mounted || _panel != null || _pinned) return;
      if (_dockAtEnd(vertical) != atEnd) {
        _dockEnds[vertical] = atEnd;
        bind.mainSetLocalOption(
            key: _dockPositionKey(vertical), value: atEnd ? 'Y' : '');
      }
      setState(() => _showBar = false);
    });
  }

  bool _showGestureHelp = false;
  String _value = '';
  Orientation? _currentOrientation;
  Size? _lastViewport;
  Orientation? _viewportOrientation;
  Timer? _viewportTimer;

  void _measureViewport(Size size) {
    final orientation = MediaQuery.orientationOf(context);
    final rotated =
        _viewportOrientation != null && _viewportOrientation != orientation;
    if (size.isEmpty || (_lastViewport == size && !rotated)) return;
    _lastViewport = size;
    _viewportTimer?.cancel();
    if (gFFI.canvasModel.locked) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _lastViewport != size) return;
        // UIKit may still be shrinking the keyboard after the panel closes.
        final typing = _canSend &&
            (_panel != null ||
                _pinned ||
                View.of(context).viewInsets.bottom > 0);
        _viewportOrientation = orientation;
        gFFI.canvasModel
            .setMobileViewport(size, typing: typing, rotated: rotated);
        gFFI.cursorModel.keyHelpToolsVisibilityChanged(null, typing);
      });
      return;
    }
    // Debounce cursor centering for unlocked canvases during IME animation.
    _viewportTimer = Timer(const Duration(milliseconds: 100), () {
      if (!mounted) return;
      final canvas = gFFI.canvasModel;
      final typing = _panel != null && _canSend;
      _viewportOrientation = orientation;
      canvas.setMobileViewport(size, typing: typing);
      gFFI.cursorModel.keyHelpToolsVisibilityChanged(null, typing);
      if (typing) {
        if (!canvas.isMobileCanvasChanged) canvas.mobileFocusCanvasCursor();
      } else if (gFFI.ffiModel.pi.isSet.isTrue) {
        canvas.updateViewStyle();
      }
    });
  }

  final _uniqueKey = UniqueKey();
  Timer? _iosKeyboardWorkaroundTimer;

  final _blockableOverlayState = BlockableOverlayState();

  final keyboardVisibilityController = KeyboardVisibilityController();
  late final StreamSubscription<bool> keyboardSubscription;
  final FocusNode _mobileFocusNode = FocusNode();
  final _iosEditorKey = GlobalKey<EditableTextState>();
  final FocusNode _physicalFocusNode = FocusNode();
  var _showEdit = false; // use soft keyboard
  KeyboardPanel? _panel;
  bool _pinned = false;
  int _toolRequest = 0;
  static const _toolTag = 'ios-remote-tool';

  void _closeTool() {
    _toolRequest++;
    if (_dockToolOpen && mounted) setState(() => _dockToolOpen = false);
    gFFI.dialogManager.dismissByTag(_toolTag);
  }

  void _clearTouchModifiers() {
    final physical = HardwareKeyboard.instance;
    if (!physical.isControlPressed) inputModel.ctrl = false;
    if (!physical.isAltPressed) inputModel.alt = false;
    if (!physical.isShiftPressed) inputModel.shift = false;
    if (!physical.isMetaPressed) inputModel.command = false;
  }

  bool get _hasInput =>
      inputModel.keyboardPerm &&
      !inputModel.isViewOnly &&
      !inputModel.isViewCamera;

  void _onInputPermissionChanged() {
    if (!_hasInput) _localDraft.clear();
    if (!_canSend) {
      _dictation?.cancel();
      if (_controllerMode) {
        if (gFFI.ffiModel.networkRecovery?.recovering == true) {
          _restoreController = true;
        }
        _setControllerMode(false);
      }
    }
    if (_pipVideo.paused) _pipVideo.onDisplayChanged(gFFI);
    if (_hasInput || (_panel == null && !_pinned && !_showEdit)) {
      return;
    }
    _pinned = false;
    _selectKeyboard(null);
  }

  final _localDraft = TextEditingController();
  final _draftFocus = FocusNode();
  bool get _localEditing =>
      iosLayout && _panel == KeyboardPanel.system && _actions.editLocally;

  Future<bool> _deliverDraft(
      DraftSubmission submission, SessionID active, int epoch) async {
    bool valid() => _canSend &&
        epoch == _connectionEpoch &&
        active == sessionId &&
        ModalRoute.of(context)?.isCurrent == true &&
        gFFI.chatModel.chatWindowOverlayEntry == null &&
        !gFFI.chatModel.inputNode.hasFocus;
    if (!valid()) {
      if (mounted) showToast('连接或输入权限已变化，未发送');
      return false;
    }
    try {
      await submission.deliver(
        canSend: valid,
        input: (value) => bind.sessionInputString(sessionId: active, value: value),
        pressEnter: () => bind.sessionInputKey(
            sessionId: active, name: 'VK_RETURN', down: false,
            press: true, ctrl: false, shift: false, alt: false, command: false),
      );
      return true;
    } catch (_) {
      if (mounted) showToast('发送中断，请检查电脑输入框');
      return false;
    }
  }

  Future<void> _submitLocalDraft(DraftSubmission submission) async {
    if (!_localEditing || _composing) return;
    final epoch = _connectionEpoch;
    final sent = await _deliverDraft(submission, sessionId, epoch);
    if (sent && mounted && epoch == _connectionEpoch &&
        _localDraft.text == submission.text) {
      _localDraft.clear();
    }
  }

  bool get _composing {
    final editing = _localEditing ? _localDraft.value : _textController.value;
    return (_showEdit || _localEditing) &&
        editing.isComposingRangeValid &&
        !editing.composing.isCollapsed;
  }

  void _selectKeyboard(KeyboardPanel? next) {
    if (next != null && (!_hasInput || _editingAction)) return;
    if (next != null && _composing) {
      showToast(Localizations.localeOf(context).languageCode == 'zh'
          ? '请先确认输入法候选词'
          : 'Finish composing text first');
      return;
    }
    _closeTool();
    _iosKeyboardWorkaroundTimer?.cancel();
    if (next != _panel || next == null) _clearTouchModifiers();
    if (next == KeyboardPanel.system) {
      openKeyboard();
      return;
    }
    _timer?.cancel();
    final dismissIme = _panel == KeyboardPanel.system || _showEdit;
    final replaceIme = dismissIme && next != null;
    if (_localEditing) _draftFocus.unfocus();
    setState(() {
      _showEdit = false;
      if (next == null && _panel == null) _pinned = false;
      _panel = next;
    });
    void releaseIme() {
      if (!mounted ||
          _showEdit ||
          _editingAction ||
          _panel != next ||
          gFFI.chatModel.inputNode.hasFocus) return;
      _mobileFocusNode.unfocus();
      if (iosLayout && dismissIme && ModalRoute.of(context)?.isCurrent == true) {
        unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.hide'));
      }
      _physicalFocusNode.requestFocus();
    }

    // Paint the replacement under UIKit before allowing the IME to dismiss.
    if (replaceIme) {
      WidgetsBinding.instance.addPostFrameCallback((_) => releaseIme());
    } else {
      releaseIme();
    }
  }

  Widget _draftEditor() => DictationSheet(
        ios: true,
        focusKeyboard: true,
        controller: _localDraft,
        focusNode: _draftFocus,
        onCollapse: () => _selectKeyboard(null),
        onSubmit: _submitLocalDraft,
      );

  Widget _iosKeyboard({required bool onRight}) {
    final peer = gFFI.ffiModel.pi.platform;
    return IosSessionKeyboard(
        onRight: onRight,
        panel: _panel,
        input: inputModel,
        onPanel: _selectKeyboard,
        voice: _voiceHold(),
        localEditing: _localEditing,
        canSend: () =>
            _canSend &&
            (_localEditing || !_composing) &&
            _dictation == null &&
            !_editingAction &&
            ModalRoute.of(context)?.isCurrent == true,
        peerPlatform: peer,
        isMac: peer == kPeerPlatformMacOS,
        extended: peer == kPeerPlatformWindows || peer == kPeerPlatformLinux,
        beforeShortcut: _localEditing ? null : _iosEditor.reset,
        onChord: _sendChord,
        onSecureAttention: _allowSecureAttention ? _secureAttention : null,
        onPrompt: (key) => sendPrompt(peer == kPeerPlatformMacOS, key),
        shortcuts: _shortcuts,
        pinned: _pinned,
        onPin: () => setState(() => _pinned = !_pinned),
        onAction: (action, index) {
          if (action == QuickAction.settings) _clearTouchModifiers();
          _runAction(action, index);
        });
  }

  Worker? _waylandKeyboardGateWorker;
  bool _waylandKeyboardGateInitialized = false;

  InputModel get inputModel => gFFI.inputModel;
  SessionID get sessionId => gFFI.sessionId;

  late final TextEditingController _textController = iosLayout
      ? IosRemoteTextController(_sendIosEdit)
      : TextEditingController(text: initText);

  _RemotePageState(String id) {
    initSharedStates(id);
    gFFI.chatModel.voiceCallStatus.value = VoiceCallStatus.notStarted;
    gFFI.dialogManager.loadMobileActionsOverlayVisible();
  }

  @override
  void initState() {
    super.initState();
    if (isIOS) {
      _pipEvents.setMethodCallHandler((call) async {
        if (!mounted ||
            !_ready ||
            _controllerMode ||
            call.arguments != _pipVideo.token) {
          return;
        }
        if (call.method == 'pipFailed') {
          showToast('小窗启动失败，请检查系统画中画设置');
        } else {
          await _pipVideo.handlePlayback(gFFI, call.method,
              foreground: WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed);
        }
      });
    }
    if (isIOS) {
      _unlockStatus = IosUnlockStatus(widget.id);
      gFFI.ffiModel.onWindowsLock = _onWindowsLock;
    }
    if (iosLayout) {
      gFFI.ffiModel.addListener(_onInputPermissionChanged);
      gFFI.ffiModel.startNetworkRecovery(() =>
          mounted &&
          _ready &&
          gFFI.connType == ConnType.defaultConn &&
          !gFFI.ffiModel.waitForFirstImage.value &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);
    }
    _connectionWorker = ever<bool>(gFFI.ffiModel.waitForFirstImage, (waiting) {
      if (!waiting || !_ready) return;
      _connectionEpoch++;
      if (isIOS) _unlockStatus.message = '连接已重建，按设置不重复验证';
      _unlockCheck.cancel();
      _lockTicket = '';
      _localDraft.clear();
      final recovering = gFFI.ffiModel.networkRecovery?.recovering == true;
      _restoreController = recovering && (_restoreController || _controllerMode);
      if (!recovering && _ownsWatchRequest) {
        unawaited(bind.sessionToggleOption(
            sessionId: sessionId, value: 'ios-watch-stop'));
        _ownsWatchRequest = false;
      }
      if (!recovering) _watching = false;
      _dictation?.cancel();
      if (isIOS) {
        unawaited(_pip('endPip'));
        _pipVideo.reset();
      }
      _ready = false;
      _lastViewport = null;
      _viewportOrientation = null;
      _viewportTimer?.cancel();
      _pinned = false;
      if (iosLayout) {
        _selectKeyboard(null);
        _iosEditor.reset();
      } else {
        _panel = null;
      }
    });
    IosDiagnostics.current?.record(DiagnosticEvent.connect);
    gFFI.ffiModel.updateEventListener(sessionId, widget.id);
    gFFI.start(
      widget.id,
      loginMethod: widget.loginMethod,
      password: widget.password,
      isSharedPassword: widget.isSharedPassword,
      forceRelay: widget.forceRelay,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: []);
      gFFI.dialogManager
          .showLoading(translate('Connecting...'), onCancel: closeConnection);
    });
    WakelockManager.enable(_uniqueKey);
    _physicalFocusNode.requestFocus();
    HardwareKeyboard.instance.addHandler(_handleLocalKeyEvent);
    gFFI.inputModel.listenToMouse(true);
    gFFI.qualityMonitorModel.checkShowQualityMonitor(sessionId);
    keyboardSubscription =
        keyboardVisibilityController.onChange.listen(onSoftKeyboardChanged);
    gFFI.chatModel
        .changeCurrentKey(MessageKey(widget.id, ChatModel.clientModeID));
    _blockableOverlayState.applyFfi(gFFI);
    gFFI.imageModel.addCallbackOnFirstImage((String peerId) {
      if (!mounted || peerId != widget.id) return;
      gFFI.recordingModel
          .updateStatus(bind.sessionGetIsRecording(sessionId: gFFI.sessionId));
      if (gFFI.recordingModel.start) {
        showToast(translate('Automatically record outgoing sessions'));
      }
      _disableAndroidSoftKeyboard(
          isKeyboardVisible: keyboardVisibilityController.isVisible);
      // Seed shortcut action callbacks once the session is ready, so that
      // global keyboard shortcuts work even if the user never opens the
      // toolbar menu. The returned list is intentionally discarded — the
      // side effect of registering callbacks (inside toolbarControls) is
      // what we want here.
      if (mounted) {
        IosDiagnostics.current?.record(DiagnosticEvent.firstFrame);
        _ready = true;
        if (isIOS && gFFI.connType == ConnType.defaultConn &&
            gFFI.ffiModel.pi.platform == kPeerPlatformWindows) {
          ShowRemoteCursorState.find(widget.id).value = true;
        }
        gFFI.ffiModel.networkRecovery?.firstFrame();
        if (isIOS && !_checkedUnlock) {
          _checkedUnlock = true;
          if (_connectionEpoch == 0) _scheduleUnlock();
        }
        if (_restoreController) {
          _restoreController = false;
          if (_canSend) _setControllerMode(true);
        }
        if (iosLayout) setState(() {});
        if (isIOS && _autoPip && !_controllerMode) {
          unawaited(_pip('configurePip'));
        }
        toolbarControls(context, widget.id, gFFI);
        // Mobile has no DesktopTabController, so tab-switch shortcuts will
        // log a no-handler debug line if a user binds one.
        registerSessionShortcutActions(gFFI);
        _registerMobileChatShortcut();
        registerToolbarShortcuts(context, widget.id, gFFI);
      }
    });
    WidgetsBinding.instance.addObserver(this);

    inputModel.keyboardInputAllowed = true;

    // Wayland sessions may use clipboard-based text input on the controlled side.
    // Require explicit user confirmation before allowing soft-keyboard and
    // clipboard-assisted text input. Physical keyboard events are not gated here.
    _waylandKeyboardGateWorker = ever(gFFI.ffiModel.pi.isSet, (bool isSet) {
      if (isSet) {
        _initWaylandKeyboardGateIfNeeded();
      }
    });
    if (gFFI.ffiModel.pi.isSet.value) {
      _initWaylandKeyboardGateIfNeeded();
    }
  }

  @override
  Future<void> dispose() async {
    _dictation?.cancel();
    _viewportTimer?.cancel();
    if (isIOS) {
      _pipEvents.setMethodCallHandler(null);
      if (_ready) unawaited(_pip('endPip'));
      _pipVideo.reset();
    }
    _ready = false;
    _unlockCheck.cancel();
    IosDiagnostics.current?.record(DiagnosticEvent.exit);
    _connectionWorker?.dispose();
    if (gFFI.ffiModel.onWindowsLock == _onWindowsLock) {
      gFFI.ffiModel.onWindowsLock = null;
    }
    if (iosLayout) gFFI.ffiModel.stopNetworkRecovery();
    if (iosLayout) gFFI.ffiModel.removeListener(_onInputPermissionChanged);
    HardwareKeyboard.instance.removeHandler(_handleLocalKeyEvent);
    WidgetsBinding.instance.removeObserver(this);
    // Mobile connections reuse a session ID. Close it exactly once on iOS,
    // before an await can allow the next connection to start.
    unawaited(bind.sessionClose(sessionId: sessionId));
    _timer?.cancel();
    _iosKeyboardWorkaroundTimer?.cancel();
    unawaited(keyboardSubscription.cancel());
    _mobileFocusNode.dispose();
    _draftFocus.dispose();
    _physicalFocusNode.dispose();
    _localDraft.dispose();
    _textController.dispose();
    if (isIOS) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
          overlays: SystemUiOverlay.values));
    }
    // The next route may reuse the same peer before close() completes.
    // State.widget is no longer available after unmount.
    removeSharedStates(widget.id);
    // https://github.com/flutter/flutter/issues/64935
    super.dispose();
    gFFI.dialogManager.hideMobileActionsOverlay(store: false);
    gFFI.inputModel.listenToMouse(false);
    gFFI.imageModel.disposeImage();
    gFFI.cursorModel.disposeImages();
    if (!isIOS) await gFFI.invokeMethod("enable_soft_keyboard", true);
    clearWaylandKeyboardPromptSuppressedForConnection(sessionId.toString());
    _waylandKeyboardGateWorker?.dispose();
    inputModel.keyboardInputAllowed = true;
    gFFI.dialogManager.dismissAll();
    await gFFI.close(closeSession: !isIOS);
    if (!isIOS) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
          overlays: SystemUiOverlay.values);
    }
    WakelockManager.disable(_uniqueKey);
    if (!gFFI.closed) return;
    // `on_voice_call_closed` should be called when the connection is ended.
    // The inner logic of `on_voice_call_closed` will check if the voice call is active.
    // Only one client is considered here for now.
    gFFI.chatModel.onVoiceCallClosed("End connection");
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _unlockCheck.cancel();
    }
    // Permission prompts also make the app inactive before recording starts.
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        (state == AppLifecycleState.inactive && _dictation?.started == true)) {
      _dictation?.cancel();
    }
    if (state == AppLifecycleState.resumed) {
      if (isIOS && mounted && _ready) {
        unawaited(_pipVideo.setHidden(gFFI, false));
      }
      if (iosLayout && mounted && ModalRoute.of(context)?.isCurrent == true) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: []);
        if (_showEdit && _panel == KeyboardPanel.system) _focusIosEditor();
      }
      trySyncClipboard();
    }
  }

  // For client side
  // When switching from other app to this app, try to sync clipboard.
  void trySyncClipboard() {
    gFFI.invokeMethod("try_sync_clipboard");
  }

  bool _shouldGateKeyboardForWayland() {
    if (!(isAndroid || isIOS)) return false;
    final pi = gFFI.ffiModel.pi;
    return pi.platform == kPeerPlatformLinux && pi.isWayland;
  }

  void _initWaylandKeyboardGateIfNeeded() {
    if (!mounted) return;
    if (_waylandKeyboardGateInitialized) return;
    if (!_shouldGateKeyboardForWayland()) return;

    _waylandKeyboardGateInitialized = true;

    final allowWaylandKeyboard =
        mainGetPeerBoolOptionSync(widget.id, kPeerOptionAllowWaylandKeyboard);
    if (!shouldShowWaylandKeyboardPrompt(
      connectionId: sessionId.toString(),
      isWaylandPeer: _shouldGateKeyboardForWayland(),
      allowWaylandKeyboardRemembered: allowWaylandKeyboard,
    )) {
      inputModel.keyboardInputAllowed = true;
      return;
    }

    inputModel.keyboardInputAllowed = false;

    // Ensure soft keyboard is not active before user confirms.
    _showEdit = false;
    gFFI.invokeMethod("enable_soft_keyboard", false);
    _mobileFocusNode.unfocus();
    _physicalFocusNode.requestFocus();
    setState(() {});
  }

  // to-do: It should be better to use transparent color instead of the bgColor.
  // But for now, the transparent color will cause the canvas to be white.
  // I'm sure that the white color is caused by the Overlay widget in BlockableOverlay.
  // But I don't know why and how to fix it.
  Widget emptyOverlay(Color bgColor) => BlockableOverlay(
        /// the Overlay key will be set with _blockableOverlayState in BlockableOverlay
        /// see override build() in [BlockableOverlay]
        state: _blockableOverlayState,
        underlying: Container(
          color: bgColor,
        ),
      );

  void onSoftKeyboardChanged(bool visible) {
    if (_editingAction || !mounted) return;
    // UIKeyboardWillHide is also sent during an input-method change. Only
    // explicit panel changes should tear down an active iOS editor.
    if (iosLayout && (_panel != null || visible)) {
      // Flutter can deliver the close and show events in the same frame.
      // Check focus after the old client has finished detaching.
      if (visible && _showEdit) _focusIosEditor(onlyIfDetached: true);
      return;
    }
    if (!visible) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: []);
      // [pi.version.isNotEmpty] -> check ready or not, avoid login without soft-keyboard
      if (gFFI.chatModel.chatWindowOverlayEntry == null &&
          gFFI.ffiModel.pi.version.isNotEmpty) {
        gFFI.invokeMethod("enable_soft_keyboard", false);
      }

      // Workaround for iOS: physical keyboard input fails after virtual keyboard is hidden
      // https://github.com/flutter/flutter/issues/39900
      // https://github.com/rustdesk/rustdesk/discussions/11843#discussioncomment-13499698 - Virtual keyboard issue
      if (isIOS) {
        _iosKeyboardWorkaroundTimer?.cancel();
        _iosKeyboardWorkaroundTimer = Timer(Duration(milliseconds: 100), () {
          if (!mounted ||
              _showEdit ||
              _editingAction ||
              gFFI.chatModel.inputNode.hasFocus) return;
          _physicalFocusNode.unfocus();
          _iosKeyboardWorkaroundTimer = Timer(Duration(milliseconds: 50), () {
            if (!mounted ||
                _showEdit ||
                _editingAction ||
                gFFI.chatModel.inputNode.hasFocus) return;
            _physicalFocusNode.requestFocus();
          });
        });
      }
    } else {
      _iosKeyboardWorkaroundTimer?.cancel();
      _iosKeyboardWorkaroundTimer = null;
      _timer?.cancel();
      _timer = Timer(kMobileDelaySoftKeyboardFocus, () {
        if (!mounted || (iosLayout && (!_showEdit || !_canSend))) return;
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
            overlays: SystemUiOverlay.values);
        _mobileFocusNode.requestFocus();
      });
    }
    // update for Scaffold
    setState(() {});
  }

  IosRemoteTextController get _iosEditor =>
      _textController as IosRemoteTextController;

  Future<void> _iosEditTail = Future<void>.value();

  void _sendIosEdit(int backspaces, String text) {
    final generation = _iosEditor.generation;
    bool valid() =>
        _canSend &&
        _showEdit &&
        _panel == KeyboardPanel.system &&
        !_editingAction &&
        _mobileFocusNode.hasPrimaryFocus &&
        ModalRoute.of(context)?.isCurrent == true &&
        generation == _iosEditor.generation;
    if (!valid()) return;

    IosDiagnostics.current?.record(DiagnosticEvent.edit, backspaces, text.length);
    final ctrl = inputModel.ctrl;
    final alt = inputModel.alt;
    final shift = inputModel.shift;
    final command = inputModel.command;
    final key = switch (text) {
      '\n' || '\r' => 'VK_RETURN',
      ' ' => 'VK_SPACE',
      '\t' => 'VK_TAB',
      _ when text.length == 1 &&
          text.codeUnitAt(0) < 128 &&
          (ctrl || alt || shift || command) => text,
      _ => null,
    };
    Future<void> press(String name, {bool correcting = false}) =>
        bind.sessionInputKey(
            sessionId: sessionId,
            name: name,
            down: false,
            press: true,
            alt: !correcting && alt,
            ctrl: !correcting && ctrl,
            shift: !correcting && shift,
            command: !correcting && command);

    // The bridge dispatches each call asynchronously. Finish the deletion
    // before inserting a revised transcript or processing the next edit.
    _iosEditTail = _iosEditTail.then((_) async {
      for (var i = 0; i < backspaces; i++) {
        if (!valid()) return;
        await press('VK_BACK', correcting: text.isNotEmpty || backspaces > 1);
      }
      if (!valid() || text.isEmpty) return;
      if (key != null) {
        await press(key);
      } else {
        await bind.sessionInputString(sessionId: sessionId, value: text);
      }
    }).catchError((Object error) {
      IosDiagnostics.current?.record(DiagnosticEvent.editFailed);
      if (valid()) _iosEditor.reset();
      debugPrint('iOS remote edit failed: ${error.runtimeType}');
    });
  }

  void _handleNonIOSSoftKeyboardInput(String newValue) {
    var oldValue = _value;
    _value = newValue;
    if (oldValue.isNotEmpty &&
        newValue.isNotEmpty &&
        oldValue[0] == '1' &&
        newValue[0] != '1') {
      // clipboard
      oldValue = '';
    }
    // This length-only diff assumes the IME appends at the end. If an IME
    // leaves the caret inside paired punctuation, later insertions can replay
    // the closing symbol: "()" -> "(a)" sends ")" instead of "a". This is a
    // client text-diff issue, independent of the host keyboard layout.
    if (newValue.length == oldValue.length) {
      // ?
    } else if (newValue.length < oldValue.length) {
      final char = 'VK_BACK';
      inputModel.inputKey(char);
    } else {
      final content = newValue.substring(oldValue.length);
      if (content.length > 1) {
        if (oldValue != '' &&
            content.length == 2 &&
            (content == '""' ||
                content == '()' ||
                content == '[]' ||
                content == '<>' ||
                content == "{}" ||
                content == '”“' ||
                content == '《》' ||
                content == '（）' ||
                content == '【】')) {
          // can not only input content[0], because when input ], [ are also auo insert, which cause ] never be input
          bind.sessionInputString(sessionId: sessionId, value: content);
          _openKeyboardUnlocked();
          return;
        }
        bind.sessionInputString(sessionId: sessionId, value: content);
      } else {
        inputChar(content);
      }
    }
  }

  void inputChar(String char) {
    if (!inputModel.keyboardInputAllowed) {
      return;
    }
    if (char == '\n') {
      char = 'VK_RETURN';
    } else if (char == ' ') {
      char = 'VK_SPACE';
    }
    inputModel.inputKey(char);
  }

  void openKeyboard() {
    _dictation?.cancel();
    final allowWaylandKeyboard =
        mainGetPeerBoolOptionSync(widget.id, kPeerOptionAllowWaylandKeyboard);
    if (shouldShowWaylandKeyboardPrompt(
      connectionId: sessionId.toString(),
      isWaylandPeer: _shouldGateKeyboardForWayland(),
      allowWaylandKeyboardRemembered: allowWaylandKeyboard,
    )) {
      inputModel.keyboardInputAllowed = false;
      showWaylandKeyboardInputWarningDialog(
        id: widget.id,
        connectionId: sessionId.toString(),
        ffi: gFFI,
        onEnable: () async {
          _openKeyboardUnlocked();
        },
      );
      return;
    }
    _openKeyboardUnlocked();
  }

  void _focusIosEditor({bool onlyIfDetached = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_canSend ||
          !_showEdit ||
          _editingAction ||
          _panel != KeyboardPanel.system ||
          gFFI.chatModel.inputNode.hasFocus ||
          ModalRoute.of(context)?.isCurrent != true) return;
      if (!_mobileFocusNode.hasPrimaryFocus) {
        // Losing focus clears the marked range. Never reuse the old IME's
        // unconfirmed text as a committed prefix in the new client.
        _iosEditor.reset();
      } else if (onlyIfDetached) {
        return;
      }
      _iosEditorKey.currentState?.requestKeyboard();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _openKeyboardUnlocked() {
    if (!mounted || (iosLayout && !_hasInput)) return;
    inputModel.keyboardInputAllowed = true;
    gFFI.invokeMethod("enable_soft_keyboard", true);
    if (iosLayout) {
      if (!_canSend || _editingAction) return;
      _timer?.cancel();
      _iosKeyboardWorkaroundTimer?.cancel();
      if (!_showEdit) _iosEditor.reset();
      setState(() {
        _panel = KeyboardPanel.system;
        _showEdit = !_localEditing;
      });
      if (_showEdit) _focusIosEditor();
      return;
    }
    // destroy first, so that our _value trick can work
    _value = initText;
    _textController.text = _value;
    setState(() => _showEdit = false);
    _timer?.cancel();
    _timer = Timer(kMobileDelaySoftKeyboard, () {
      if (!mounted) return;
      // show now, and sleep a while to requestFocus to
      // make sure edit ready, so that keyboard won't show/hide/show/hide happen
      setState(() {
        _showEdit = true;
      });
      _timer?.cancel();
      _timer = Timer(kMobileDelaySoftKeyboardFocus, () {
        if (!mounted || (iosLayout && (!_showEdit || !_canSend))) return;
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
            overlays: SystemUiOverlay.values);
        _mobileFocusNode.requestFocus();
      });
    });
  }

  Widget _bottomWidget() => _showGestureHelp
      ? getGestureHelp()
      : (_showBar && gFFI.ffiModel.pi.displays.isNotEmpty
          ? getBottomAppBar()
          : Offstage());

  @override
  Widget build(BuildContext context) {
    // Read above Scaffold: it consumes the native inset when the panel closes.
    final keyboardIsVisible = iosLayout
        ? MediaQuery.viewInsetsOf(context).bottom > 0
        : keyboardVisibilityController.isVisible && _showEdit;
    final showIosKeyboard = iosLayout &&
        (_panel != null || _pinned) &&
        _canSend &&
        gFFI.chatModel.chatWindowOverlayEntry == null;
    final showActionButton =
        !iosLayout && (!_showBar || keyboardIsVisible || _showGestureHelp);
    final landscape =
        iosLayout && MediaQuery.orientationOf(context) == Orientation.landscape;
    final sideKeyboard =
        showIosKeyboard && landscape && _panel != KeyboardPanel.system;

    return WillPopScope(
      onWillPop: () async {
        clientClose(sessionId, gFFI);
        return false;
      },
      child: Scaffold(
          resizeToAvoidBottomInset: showIosKeyboard ? false : null,
          // workaround for https://github.com/rustdesk/rustdesk/issues/3131
          floatingActionButtonLocation: keyboardIsVisible
              ? FABLocation(FloatingActionButtonLocation.endFloat, 0, -35)
              : null,
          floatingActionButton: !showActionButton
              ? null
              : FloatingActionButton(
                  mini: !keyboardIsVisible,
                  child: Icon(
                    (keyboardIsVisible || _showGestureHelp)
                        ? Icons.expand_more
                        : Icons.expand_less,
                    color: Colors.white,
                  ),
                  backgroundColor: MyTheme.accent,
                  onPressed: () {
                    setState(() {
                      if (keyboardIsVisible) {
                        _showEdit = false;
                        gFFI.invokeMethod("enable_soft_keyboard", false);
                        _mobileFocusNode.unfocus();
                        _physicalFocusNode.requestFocus();
                      } else if (_showGestureHelp) {
                        _showGestureHelp = false;
                      } else {
                        _showBar = !_showBar;
                      }
                    });
                  }),
          bottomNavigationBar: Obx(() => Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  gFFI.ffiModel.pi.isSet.isTrue &&
                          gFFI.ffiModel.waitForFirstImage.isTrue
                      ? emptyOverlay(MyTheme.canvasColor)
                      : () {
                          gFFI.ffiModel.tryShowAndroidActionsOverlay();
                          return Offstage();
                        }(),
                  if (!iosLayout) _bottomWidget(),
                  gFFI.ffiModel.pi.isSet.isFalse
                      ? emptyOverlay(MyTheme.canvasColor)
                      : Offstage(),
                ],
              )),
          body: iosLayout
              ? Stack(fit: StackFit.expand, children: [
                  Flex(
                      direction: sideKeyboard ? Axis.horizontal : Axis.vertical,
                      textDirection: TextDirection.ltr,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                            // Only the side panel touches the right screen edge.
                            child: Builder(
                                builder: (region) => MediaQuery.removePadding(
                                    context: region,
                                    removeRight: sideKeyboard,
                                    child: _iosCanvas(keyboardIsVisible,
                                        showIosKeyboard, landscape)))),
                        if (showIosKeyboard)
                          ConstrainedBox(
                              constraints: sideKeyboard
                                  ? BoxConstraints.tightFor(
                                      width: _sideKeyboardWidth(context))
                                  : BoxConstraints(
                                      maxHeight:
                                          MediaQuery.sizeOf(context).height *
                                              .80),
                              child: _iosKeyboard(onRight: sideKeyboard)),
                      ]),
                  if (_dictation case final voice?)
                    IosVoicePanel(
                        slide: _voiceSlide,
                        dockEdge: _voiceDockEdge,
                        level: voice.level,
                        transcript: voice.transcript,
                        started: voice.started,
                        ended: voice.ended,
                        live: !voice.review,
                        finishing: voice.finishing),
                ])
              : _canvasBody(keyboardIsVisible)),
    );
  }

  void _secureAttention() {
    if (_canSend && _allowSecureAttention) {
      bind.sessionCtrlAltDel(sessionId: sessionId);
    }
  }

  void _executeShortcut(String peer, IosShortcut item, {BuildContext? editor}) {
    if (!_canSend ||
        (editor == null && (_editingAction || (!_localEditing && _composing))) ||
        _dictation != null ||
        peer != gFFI.ffiModel.pi.platform ||
        ModalRoute.of(editor ?? context)?.isCurrent != true) return;
    if (_showEdit && !_localEditing && editor == null) _iosEditor.reset();
    item.execute(
      onKey: inputModel.inputKey,
      onPrompt: (key) => sendPrompt(peer == kPeerPlatformMacOS, key),
      onChord: (chord) => _sendChord(chord, editor: editor),
      onSecureAttention: _secureAttention,
    );
  }

  Widget _canvasButtons(bool landscape, bool keyboard) {
    final peer = gFFI.ffiModel.pi.platform;
    final ids = _shortcuts.desktop(peer);
    final orientation = MediaQuery.orientationOf(context);
    final items = <String, IosShortcut>{
      if (ids.isNotEmpty && _canSend)
        for (final item
            in _shortcuts.items(context, peer, sas: _allowSecureAttention))
          item.id: item,
    };
    if (!_showFloatingLock && !_showFloatingFit && items.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: keyboard ? EdgeInsets.zero : _dockInset(landscape),
      child: Selector<CanvasModel, bool>(
        selector: (_, canvas) => canvas.locked,
        builder: (_, locked, __) => CanvasQuickButtons(
          key: ValueKey((peer, orientation, keyboard)),
          positions: _shortcuts.layout(peer, orientation),
          label: translate('Lock canvas'),
          locked: locked,
          onLock: _showFloatingLock ? () => _runAction(QuickAction.lock) : null,
          onFit: _showFloatingFit ? gFFI.canvasModel.fitMobileWindow : null,
          shortcuts: [
            for (final id in ids)
              if (items[id] case final item?)
                (
                  id: item.id,
                  name: item.name,
                  hint: '${item.name} · ${item.hint(peer)}',
                  onTap: () => _executeShortcut(peer, item)
                ),
          ],
        ),
      ),
    );
  }

  Widget _viewerCanvas() {
    final canvas = gFFI.canvasModel;
    return ColoredBox(
      color: kColorCanvas,
      child: SafeArea(child: LayoutBuilder(builder: (context, bounds) {
        _measureViewport(bounds.biggest);
        return Obx(() => SessionViewer(
          display: CurrentDisplayState.find(widget.id).value,
          onExit: () => _setWatching(false),
          child: Consumer2<FfiModel, ImageModel>(builder: (_, ffi, frame, __) {
            final rect = ffi.rect;
            if (rect == null || rect.isEmpty) {
              return const SizedBox.shrink();
            }
            return FittedBox(
              child: SizedBox(
                width: rect.width,
                height: rect.height,
                child: Stack(fit: StackFit.expand, children: [
                  RawImage(image: frame.image, fit: BoxFit.fill),
                  if (!canvas.cursorEmbedded) CursorPaint(widget.id, monitor: true),
                ]),
              ),
            );
          }),
        ));
      })),
    );
  }

  Widget _iosCanvas(
          bool keyboardIsVisible, bool showIosKeyboard, bool landscape) {
    final typing = keyboardIsVisible || (showIosKeyboard && _panel != null);
    return SessionViewport(
      draft: showIosKeyboard && _localEditing ? _draftEditor() : null,
      child: Stack(fit: StackFit.expand, children: [
        if (_watching)
          _viewerCanvas()
        else
          Listener(
            onPointerDown: (_) {
              if (_showEdit && !_composing) _iosEditor.reset();
            },
            child: _iosCanvasStack(typing, showIosKeyboard, landscape),
          ),
        if (!typing && _ready && !_controllerMode && !_editingAction && _dictation == null &&
            bind.mainGetBuildinOption(key: kOptionHideToolbarDisplaySettings) != 'Y')
          Positioned(
            top: MediaQuery.viewPaddingOf(context).top + 6 +
                (_dockPosition(landscape)?.inset.top ?? 0),
            left: 48,
            right: 48,
            child: Center(child: Obx(() {
              final pi = gFFI.ffiModel.pi;
              final current = CurrentDisplayState.find(widget.id).value;
              final privacy = PrivacyModeState.find(widget.id);
              bool allowed() => pi.currentDisplay != kAllDisplayValue &&
                  (privacy.isEmpty || allowDisplaySwitchInPrivacyMode(pi, privacy.value));
              if (!allowed()) return const SizedBox.shrink();
              return IosMonitorSwitch(
                count: pi.displays.length,
                current: current,
                color: iosPrimary(context),
                onSelect: (i) {
                  if (_ready && allowed() && i < pi.displays.length && i != pi.currentDisplay) {
                    openMonitorInTheSameTab(i, gFFI, pi,
                        updateCursorPos: _canSend);
                  }
                },
              );
            })),
          ),
      ]),
    );
  }

  bool get _touchControls => gFFI.ffiModel.touchMode &&
      (!iosLayout || (!gFFI.canvasModel.locked && !_controllerMode));

  bool get _nativeTouch => isIOS &&
      gFFI.ffiModel.pi.platform == kPeerPlatformWindows &&
      gFFI.ffiModel.pi.platformAdditions['native_touch_v1'] == true &&
      gFFI.ffiModel.pi.currentDisplay >= 0;

  // The asynchronous bridge may run concurrent calls on different workers.
  Future<void> _touchQueue = Future.value();

  Widget _controllerGestures(Widget pad, {bool? lockedCanvas}) {
    final direct = lockedCanvas == false && gFFI.ffiModel.touchMode;
    if (!direct && gFFI.ffiModel.pi.platform != kPeerPlatformWindows) {
      return RawTouchGestureDetectorRegion(
          ffi: gFFI, trackpadOnly: true, child: pad);
    }
    final epoch = _connectionEpoch;
    bool active() => mounted && _canSend &&
        (lockedCanvas != null
            ? !_controllerMode && gFFI.canvasModel.locked == lockedCanvas
            : _controllerMode) &&
        epoch == _connectionEpoch && !_editingAction &&
        _dictation == null && ModalRoute.of(context)?.isCurrent == true;
    void checkFrame() {
      if (lockedCanvas == true && isIOS) {
        _pipVideo.checkAfterInput(gFFI, () => active() &&
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);
      }
    }
    final canvas = gFFI.canvasModel;
    void zoomLocal(double scale, Offset center, Offset movement) {
      if (active()) {
        canvas.zoomMobileCanvas(scale, center, movement, freePan: !direct);
      }
    }

    if (direct && _nativeTouch) {
      final display = CurrentDisplayState.find(widget.id).value;
      final session = sessionId;
      final cursor = gFFI.cursorModel;
      return WindowsContacts(
        key: ValueKey((epoch, display, gFFI.ffiModel.rect)),
        onZoom: zoomLocal,
        toDesktop: (point) {
          if (!active() ||
              !_touchControls ||
              display != gFFI.ffiModel.pi.currentDisplay ||
              cursor.shouldBlock(point.dx, point.dy)) {
            return null;
          }
          return cursor.getRemotePosInRect(point);
        },
        send: (id, phase, position) {
          _touchQueue = _touchQueue.then((_) async {
            if (!mounted || epoch != _connectionEpoch || session != sessionId) {
              return;
            }
            // An overlay can open between DOWN and the queued UP. Release
            // the device rather than dropping the final contact silently.
            final cancel = phase == 0 ||
                !active() ||
                !_touchControls ||
                display != gFFI.ffiModel.pi.currentDisplay;
            final message = PointerEventToRust(
                kPointerEventKindTouch,
                'native',
                cancel
                    ? [0, 0, 0, 0, display]
                    : [id, phase, position.dx.floor(), position.dy.floor(), display]);
            await bind.sessionSendPointer(
                sessionId: session, msg: jsonEncode(message.toJson()));
          }).catchError((Object e) {
            debugPrint('Touch input failed: ${e.runtimeType}');
          });
        },
        child: pad,
      );
    }
    return WindowsTouchpad(
      key: ValueKey((epoch, lockedCanvas, direct)),
      pointAt: direct ? (point) {
        final cursor = gFFI.cursorModel;
        if (!active() ||
            cursor.shouldBlock(point.dx, point.dy) ||
            !cursor.isInRemoteRect(point)) {
          return false;
        }
        cursor.move(point.dx, point.dy);
        return true;
      } : null,
      onZoom: lockedCanvas == false ? zoomLocal : null,
      onMove: (delta) {
        if (!active()) return;
        if (direct) {
          canvas.panMobileCanvas(delta);
        } else {
          gFFI.cursorModel.updatePan(delta, Offset.zero, false,
              fullDisplay: true,
              visibleCanvas: lockedCanvas != null,
              pointerSpeed: _actions.pointerSpeed);
        }
      },
      onScroll: (delta) {
        if (active()) {
          final gain = _actions.scrollSpeed / 100;
          inputModel.scrollLockedCanvas(delta * (direct || _actions.naturalScroll ? gain : -gain));
          checkFrame();
        }
      },
      onClick: (right) {
        if (!active()) return;
        inputModel.tap(right ? MouseButtons.right : MouseButtons.left);
        checkFrame();
      },
      onDrag: (down) {
        if (down ? active() : mounted && _ready && epoch == _connectionEpoch) {
          inputModel.sendMouse(down ? 'down' : 'up', MouseButtons.left);
          if (!down) checkFrame();
        }
      },
      onChord: (chord) {
        if (!active()) return;
        _sendChord(chord);
        checkFrame();
      },
      child: pad,
    );
  }

  Widget _iosCanvasStack(
          bool typing, bool showIosKeyboard, bool landscape) =>
      Stack(fit: StackFit.expand, children: [
        ExcludeFocus(
            excluding: _editingAction || _dictation != null || _localEditing,
            child: _canvasBody(typing)),
        if (_controllerMode && _canSend)
          SessionTouchpad(
            peer: widget.id,
            landscape: landscape && !showIosKeyboard,
            showDock: !typing && !showIosKeyboard,
            dockInset: _dockPosition(landscape)?.inset,
            onExit: () => _afterDictation(() {
              _setControllerMode(false);
            }),
            gestures: _controllerGestures,
          )
        else if (!typing && _canSend && !_editingAction)
          ListenableBuilder(
            listenable: Listenable.merge(
                [gFFI.ffiModel, gFFI.ffiModel.virtualMouseMode, gFFI.canvasModel]),
            builder: (context, _) {
              final model = gFFI.ffiModel;
              if (_touchControls || !model.virtualMouseMode.showVirtualMouse) {
                return const SizedBox.shrink();
              }
              return SafeArea(
                  child: IosMouseBar(
                input: inputModel,
                dock: !showIosKeyboard,
                dockInset: _dockPosition(landscape)?.inset,
                canSend: () =>
                    _canSend &&
                    !_editingAction &&
                    ModalRoute.of(context)?.isCurrent == true,
              ));
            },
          ),
        if (!typing && !showIosKeyboard && !_editingAction)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            // The Scaffold removes the body's bottom safe inset.
            bottom: MediaQuery.viewPaddingOf(context).bottom,
            child: Obx(() => !gFFI.ffiModel.pi.isSet.value ||
                    gFFI.ffiModel.waitForFirstImage.value ||
                    gFFI.ffiModel.pi.displays.isEmpty
                ? const SizedBox.shrink()
                : getBottomAppBar(vertical: landscape)),
          ),
        if (_ready && !_editingAction && !_controllerMode)
          if (showIosKeyboard && _localEditing)
            Positioned.fill(
              child: LayoutBuilder(builder: (_, bounds) => Padding(
                padding: EdgeInsets.only(bottom: SessionViewport.draftHeight(bounds)),
                child: _canvasButtons(landscape, true),
              )),
            )
          else if (!typing)
            _canvasButtons(landscape, showIosKeyboard),
      ]);

  double _sideKeyboardWidth(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context);
    final available = MediaQuery.sizeOf(context).width - safe.horizontal;
    // Reserve a usable canvas even in a small landscape window.
    final panel = _panel == null
        ? 60.0
        : min(
            available * .55, (available * .46).clamp(300.0, 420.0).toDouble());
    return panel + safe.right;
  }

  Widget _canvasBody(bool keyboardIsVisible) =>
      Stack(fit: StackFit.expand, children: [
        Obx(
          () => getRawPointerAndKeyBody(Overlay(
            initialEntries: [
              OverlayEntry(builder: (context) {
                return Container(
                  color: kColorCanvas,
                  child: isWebDesktop
                      ? getBodyForDesktopWithListener()
                      : SafeArea(
                          child: LayoutBuilder(builder: (ctx, bounds) {
                            final orientation =
                                bounds.maxWidth > bounds.maxHeight
                                    ? Orientation.landscape
                                    : Orientation.portrait;
                            if (iosLayout) _measureViewport(bounds.biggest);
                            if (_currentOrientation != orientation) {
                              _currentOrientation = orientation;
                              Timer(const Duration(milliseconds: 200), () {
                                if (!mounted ||
                                    _currentOrientation != orientation) return;
                                gFFI.dialogManager
                                    .resetMobileActionsOverlay(ffi: gFFI);
                                if (!iosLayout) {
                                  gFFI.canvasModel.updateViewStyle();
                                }
                              });
                            }
                            return Container(
                              color: MyTheme.canvasColor,
                              child: iosLayout
                                  ? Selector2<CanvasModel, FfiModel, (bool, bool)>(
                                      selector: (_, canvas, model) =>
                                          (canvas.locked, model.touchMode),
                                      builder: (_, mode, __) => withKeyHelpTools(
                                          Obx(() => _mobileGestures(mode.$1))),
                                    )
                                  : withKeyHelpTools(_mobileGestures(false)),
                            );
                          }),
                        ),
                );
              })
            ],
          )),
        ),
        if (isMobile && !iosLayout && !keyboardIsVisible && !_showGestureHelp)
          Obx(() => gFFI.ffiModel.pi.isSet.value &&
                  !gFFI.ffiModel.waitForFirstImage.value
              ? SafeArea(
                  child: SessionButton(
                      config: _actions,
                      save: _saveActions,
                      execute: (i) => _runAction(_actions.actions[i], i)))
              : const SizedBox.shrink()),
      ]);

  bool _handleLocalKeyEvent(KeyEvent event) => handleMobileLocalKeyEvent(event,
      remoteFocused: !_watching &&
          !_localEditing &&
          !_editingAction &&
          _dictation == null &&
          _physicalFocusNode.hasPrimaryFocus,
      inputModel: inputModel);

  Widget getRawPointerAndKeyBody(Widget child) {
    final ffiModel = Provider.of<FfiModel>(context);
    // Overlay.initialEntries is only read at mount. Keep the iOS editor
    // in the same key focus scope, but rebuild it with the keyboard panel.
    if (iosLayout) {
      child = Stack(children: [
        Positioned.fill(child: child),
        if (_panel != null && !_localEditing) _keyboardInput(),
      ]);
    }
    return RawPointerMouseRegion(
      cursor: ffiModel.keyboard ? SystemMouseCursors.none : MouseCursor.defer,
      inputModel: inputModel,
      // Disable RawKeyFocusScope before the connecting is established.
      // The "Delete" key on the soft keyboard may be grabbed when inputting the password dialog.
      child: gFFI.ffiModel.pi.isSet.isTrue
          ? RawKeyFocusScope(
              focusNode: _physicalFocusNode,
              inputModel: inputModel,
              child: child)
          : child,
    );
  }

  Widget getBottomAppBar({bool vertical = false}) {
    final ffiModel = Provider.of<FfiModel>(context);
    if (iosLayout) {
      final input = _hasInput;
      final zh = Localizations.localeOf(context).languageCode == 'zh';
      final live = _dictation;
      final canSend = _canSend;
      final peer = ffiModel.pi.platform;
      final items = dockItems(context, _shortcuts, peer,
          keyboard: input,
          canSend: canSend,
          sas: _allowSecureAttention,
          allowUnlock: _canUnlock);
      final slots = _shortcuts.dock(peer).where(items.containsKey).toList();
      void run(String id) {
        if (id == '@keyboard') {
          _openInputPanel();
        } else if (id == '@unlock') {
          _unlock();
        } else if (id == '@more') {
          setState(() => _showEdit = false);
          showActions(widget.id);
        } else if (id == 'Enter' || id == 'Tab') {
          _sendChord(id);
        } else if (items[id]?.shortcut case final shortcut?) {
          _executeShortcut(peer, shortcut);
        }
      }

      return SessionDock(
          autoHideSeconds: _actions.dockAutoHide ? _actions.dockSeconds : 0,
          backgroundTransparency: _actions.dockTransparency,
          vertical: vertical,
          position: _dockPosition(vertical),
          onPositionChanged: (position) => _saveDock(vertical, position),
          collapsed: !_showBar,
          atEnd: _dockAtEnd(vertical),
          paused: _dockToolOpen ||
              _editingAction ||
              gFFI.chatModel.chatWindowOverlayEntry != null,
          onShow: () => setState(() => _showBar = true),
          beforeTap: _closeTool,
          collapsedMicrophone: _shortcuts.collapsedVoice && canSend
              ? _voiceHold(
                  dockEdge: _dockPosition(vertical)?.edge, collapsed: true)
              : null,
          microphoneIndex: slots.indexOf('@voice'),
          microphone: slots.contains('@voice')
              ? _voiceHold(dockEdge: _dockPosition(vertical)?.edge)
              : null,
          listeningStatus: live == null
              ? null
              : live.finishing
                  ? (zh ? '正在完成听写' : 'Finishing dictation')
                  : live.started
                      ? (zh ? '正在听写' : 'Dictating')
                      : (zh ? '正在启动听写' : 'Starting dictation'),
          onHide: (atEnd) => _collapseDock(vertical, atEnd),
          actions: [
            for (final id in slots)
              if (id != '@voice')
                (
                  icon: items[id]!.icon,
                  label: items[id]!.name,
                  onTap: () => _afterDictation(() => run(id))
                ),
          ]);
    }
    return BottomAppBar(
      elevation: 10,
      color: MyTheme.accent,
      child: Row(
        mainAxisSize: MainAxisSize.max,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Row(
              children: <Widget>[
                    IconButton(
                      color: Colors.white,
                      icon: Icon(Icons.clear),
                      onPressed: () {
                        clientClose(sessionId, gFFI);
                      },
                    ),
                    if (bind.mainGetBuildinOption(
                            key: kOptionHideToolbarDisplaySettings) !=
                        'Y')
                      IconButton(
                        color: Colors.white,
                        icon: Icon(Icons.tv),
                        onPressed: () {
                          setState(() => _showEdit = false);
                          showOptions(context, widget.id, gFFI.dialogManager);
                        },
                      )
                  ] +
                  (isWebDesktop || ffiModel.viewOnly || !ffiModel.keyboard
                      ? []
                      : gFFI.ffiModel.isPeerAndroid
                          ? [
                              IconButton(
                                  color: Colors.white,
                                  icon: Icon(Icons.keyboard),
                                  onPressed: openKeyboard),
                              IconButton(
                                color: Colors.white,
                                icon: const Icon(Icons.build),
                                onPressed: () => gFFI.dialogManager
                                    .toggleMobileActionsOverlay(ffi: gFFI),
                              )
                            ]
                          : [
                              IconButton(
                                  color: Colors.white,
                                  icon: Icon(Icons.keyboard),
                                  onPressed: openKeyboard),
                              if (bind.mainGetBuildinOption(
                                      key:
                                          kOptionHideToolbarKeyboardSettings) !=
                                  'Y')
                                IconButton(
                                  color: Colors.white,
                                  icon: Icon(gFFI.ffiModel.touchMode
                                      ? Icons.touch_app
                                      : Icons.mouse),
                                  onPressed: () => setState(() =>
                                      _showGestureHelp = !_showGestureHelp),
                                ),
                            ]) +
                  (isWeb
                      ? []
                      : <Widget>[
                          futureBuilder(
                              future: gFFI.invokeMethod(
                                  "get_value", "KEY_IS_SUPPORT_VOICE_CALL"),
                              hasData: (isSupportVoiceCall) => IconButton(
                                    color: Colors.white,
                                    icon: isAndroid && isSupportVoiceCall
                                        ? SvgPicture.asset('assets/chat.svg',
                                            colorFilter: ColorFilter.mode(
                                                Colors.white, BlendMode.srcIn))
                                        : Icon(Icons.message),
                                    onPressed: () =>
                                        isAndroid && isSupportVoiceCall
                                            ? showChatOptions(widget.id)
                                            : onPressedTextChat(widget.id),
                                  ))
                        ]) +
                  [
                    IconButton(
                      color: Colors.white,
                      icon: Icon(Icons.more_vert),
                      onPressed: () {
                        setState(() => _showEdit = false);
                        showActions(widget.id);
                      },
                    ),
                  ]),
          Obx(() => IconButton(
                color: Colors.white,
                icon: Icon(Icons.expand_more),
                onPressed: gFFI.ffiModel.waitForFirstImage.isTrue
                    ? null
                    : () {
                        setState(() => _showBar = !_showBar);
                      },
              )),
        ],
      ),
    );
  }

  bool get showCursorPaint =>
      !gFFI.ffiModel.isPeerAndroid &&
      !gFFI.canvasModel.cursorEmbedded &&
      !gFFI.inputModel.relativeMouseMode.value;

  // The key bar sits above the canvas, outside its gesture region: a touch on the bar must not
  // also reach the canvas recognizers, which would send it to the remote as a mouse event.
  // The cursor and the touch-mode virtual mouse stay above the bar, as they were inside the canvas
  // stack. The mouse-mode virtual mouse stays inside the region: see getBodyForMobile.
  Widget withKeyHelpTools(Widget body) => Stack(children: [
        Positioned.fill(child: body),
        if (!iosLayout)
          Obx(() {
            final chatKeyboardRequested =
                gFFI.chatModel.softKeyboardRequested.value;
            return KeyHelpTools(
                keyboardIsVisible: keyboardVisibilityController.isVisible &&
                    (_showEdit || chatKeyboardRequested),
                showGestureHelp: _showGestureHelp);
          }),
        if (showCursorPaint) CursorPaint(widget.id),
        if (_touchControls)
          FloatingMouse(
            ffi: gFFI,
          ),
      ]);

  Widget _keyboardInput() {
    if (iosLayout) {
      return SizedBox.shrink(
        child: IosRemoteEditor(
          key: _iosEditorKey,
          controller: _iosEditor,
          focusNode: _mobileFocusNode,
        ),
      );
    }
    return SizedBox(
      width: 0,
      height: 0,
      child: !_showEdit
          ? Container()
          : TextFormField(
              textInputAction: TextInputAction.newline,
              autocorrect: false,
              // Flutter 3.16.9 Android.
              // `enableSuggestions` causes secure keyboard to be shown.
              // https://github.com/flutter/flutter/issues/139143
              // https://github.com/flutter/flutter/issues/146540
              // enableSuggestions: false,
              autofocus: true,
              focusNode: _mobileFocusNode,
              maxLines: null,
              controller: _textController,
              // trick way to make backspace work always
              keyboardType: TextInputType.multiline,
              // `onChanged` may be called depending on the input method if this widget is wrapped in
              // `Focus(onKeyEvent: ..., child: ...)`
              // For `Backspace` button in the soft keyboard:
              // en/fr input method:
              //      1. The button will not trigger `onKeyEvent` if the text field is not empty.
              //      2. The button will trigger `onKeyEvent` if the text field is empty.
              // ko/zh/ja input method: the button will trigger `onKeyEvent`
              //                     and the event will not popup if `KeyEventResult.handled` is returned.
              onChanged: (text) {
                if (inputModel.keyboardInputAllowed) {
                  _handleNonIOSSoftKeyboardInput(text);
                }
              },
            ).workaroundFreezeLinuxMint(),
    );
  }

  Widget _mobileGestures(bool locked) {
    if (inputModel.isPhysicalMouse.value) return getBodyForMobile();
    if (locked || (iosLayout && !gFFI.ffiModel.isPeerAndroid &&
        !inputModel.isViewCamera)) {
      // Recreate the pad after reconnect so a gesture cannot span sessions.
      return getBodyForMobile(
          touchpad: gFFI.ffiModel.waitForFirstImage.value
              ? null
              : _controllerGestures(const ColoredBox(color: Colors.transparent),
                  lockedCanvas: locked));
    }
    return RawTouchGestureDetectorRegion(ffi: gFFI, child: getBodyForMobile());
  }

  Widget getBodyForMobile({Widget? touchpad}) {
    return Container(
        color: MyTheme.canvasColor,
        child: Stack(children: () {
          final paints = [
            Positioned.fill(child: ImagePaint(ffiModel: gFFI.ffiModel)),
            Positioned(
              top: 10,
              right: 10,
              child: QualityMonitor(gFFI.qualityMonitorModel),
            ),
            if (!iosLayout) _keyboardInput(),
            // Keep virtual mouse controls outside the touchpad's hit region.
            if (touchpad != null) Positioned.fill(child: touchpad),
          ];
          // Holding a virtual button while another finger drags needs both pointers in the canvas
          // recognizers (isSpecialHoldDragActive), so these stay inside the gesture region.
          if (!_touchControls) {
            final mouse = FloatingMouseWidgets(
              ffi: gFFI,
              iosDock: iosLayout ? _panel == null && !_pinned : null,
              dockInset: iosLayout
                  ? _dockPosition(MediaQuery.orientationOf(context) == Orientation.landscape)?.inset
                  : null,
            );
            paints.add(iosLayout
                ? ListenableBuilder(
                    listenable: gFFI.ffiModel,
                    builder: (_, child) =>
                        _hasInput ? child! : const SizedBox.shrink(),
                    child: mouse,
                  )
                : mouse);
          }
          return paints;
        }()));
  }

  Widget getBodyForDesktopWithListener() {
    final ffiModel = Provider.of<FfiModel>(context);
    var paints = <Widget>[ImagePaint(ffiModel: ffiModel)];
    if (showCursorPaint) {
      final cursor = bind.sessionGetToggleOptionSync(
          sessionId: sessionId, arg: 'show-remote-cursor');
      if (ffiModel.keyboard || cursor) {
        paints.add(CursorPaint(widget.id));
      }
    }
    return Container(
        color: MyTheme.canvasColor, child: Stack(children: paints));
  }

  List<TTextMenu> _getMobileActionMenus() {
    if (gFFI.ffiModel.pi.platform != kPeerPlatformAndroid ||
        !gFFI.ffiModel.keyboard) {
      return [];
    }
    final enabled = versionCmp(gFFI.ffiModel.pi.version, '1.2.7') >= 0;
    if (!enabled) return [];
    return [
      TTextMenu(
        child: Text(translate('Back')),
        onPressed: () => gFFI.inputModel.onMobileBack(),
      ),
      TTextMenu(
        child: Text(translate('Home')),
        onPressed: () => gFFI.inputModel.onMobileHome(),
      ),
      TTextMenu(
        child: Text(translate('Apps')),
        onPressed: () => gFFI.inputModel.onMobileApps(),
      ),
      TTextMenu(
        child: Text(translate('Volume up')),
        onPressed: () => gFFI.inputModel.onMobileVolumeUp(),
      ),
      TTextMenu(
        child: Text(translate('Volume down')),
        onPressed: () => gFFI.inputModel.onMobileVolumeDown(),
      ),
      TTextMenu(
        child: Text(translate('Power')),
        onPressed: () => gFFI.inputModel.onMobilePower(),
      ),
    ];
  }

  bool get _canLeaveViewOnly =>
      gFFI.connType == ConnType.defaultConn &&
      gFFI.ffiModel.viewOnly &&
      !gFFI.ffiModel.agentControl &&
      versionCmp(gFFI.ffiModel.pi.version, '1.2.0') >= 0 &&
      !isOtherDefaultSettingReadOnly(kOptionViewOnly) &&
      bind.mainGetBuildinOption(key: kOptionHideToolbarDisplaySettings) != 'Y' &&
      bind.mainGetBuildinOption(key: kOptionHideToolbarKeyboardSettings) != 'Y';

  Future<void> _leaveViewOnly() async {
    if (!mounted || !_ready || !_canLeaveViewOnly) return;
    final active = sessionId;
    final epoch = _connectionEpoch;
    bool viewOnly() => bind.sessionGetToggleOptionSync(
        sessionId: active, arg: kOptionToggleViewOnly);
    // The option is a toggle. Never invert a setting already changed elsewhere.
    if (viewOnly()) {
      await bind.sessionToggleOption(
          sessionId: active, value: kOptionToggleViewOnly);
    }
    if (!mounted || !_ready || active != sessionId || epoch != _connectionEpoch) {
      return;
    }
    gFFI.ffiModel.setViewOnly(widget.id, viewOnly());
  }

  void showActions(String id, {PageStorageBucket? history}) async {
    // Restore only the menu dependency, without resetting other session state.
    if (iosLayout) PrivacyModeState.init(id);
    final size = MediaQuery.of(context).size;
    final x = 120.0;
    final y = size.height;
    final mobileActionMenus = _getMobileActionMenus();
    final menus = toolbarControls(context, id, gFFI);

    if (iosLayout) {
      await _showSessionActions(
          mobileActionMenus, menus, history ?? PageStorageBucket());
      return;
    }
    final List<PopupMenuEntry<int>> more = [
      if (isMobile) ...[
        const PopupMenuItem(value: -1, child: Text('快捷按钮设置')),
        PopupMenuItem(
            value: -2, child: Text(gFFI.canvasModel.locked ? '解锁画面' : '锁定画面')),
        if (isIOS) const PopupMenuItem(value: -3, child: Text('进入小窗')),
      ],
      ...mobileActionMenus
          .asMap()
          .entries
          .map((e) =>
              PopupMenuItem<int>(child: e.value.getChild(), value: e.key))
          .toList(),
      if (mobileActionMenus.isNotEmpty) PopupMenuDivider(),
      ...menus
          .asMap()
          .entries
          .map((e) => PopupMenuItem<int>(
              child: e.value.getChild(),
              value: e.key + mobileActionMenus.length))
          .toList(),
    ];
    () async {
      var index = await showMenu(
        context: context,
        position: RelativeRect.fromLTRB(x, y, x, y),
        items: more,
        elevation: 8,
      );
      if (index != null) {
        if (!mounted) return;
        if (index == -1) {
          await _runAction(QuickAction.settings);
          return;
        }
        if (index == -2) {
          await _runAction(QuickAction.lock);
          return;
        }
        if (index == -3) {
          await _pip('startPip');
          return;
        }
        if (index < mobileActionMenus.length) {
          mobileActionMenus[index].onPressed?.call();
        } else if (index < mobileActionMenus.length + more.length) {
          menus[index - mobileActionMenus.length].onPressed?.call();
        }
      }
    }();
  }

  Future<void> _withDockTool(Future<void> Function() open) async {
    final request = _toolRequest;
    setState(() => _dockToolOpen = true);
    try {
      await open();
    } finally {
      if (mounted && request == _toolRequest) {
        setState(() => _dockToolOpen = false);
      }
    }
  }

  bool get _canOpenMouseSettings =>
      _hasInput &&
      !gFFI.ffiModel.isPeerAndroid &&
      bind.mainGetBuildinOption(key: kOptionHideToolbarKeyboardSettings) != 'Y';

  Future<void> _showDockDisplay(VoidCallback onBack) async {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    setState(() => _showEdit = false);
    final request = _toolRequest;
    await showOptions(context, widget.id, gFFI.dialogManager,
        tag: _toolTag,
        onBack: onBack,
        includeCursor: !_canOpenMouseSettings,
        stillSelected: () => _toolRequest == request,
        editButtons: () => _editAction(QuickAction.settings, layoutOnly: true),
        floatingLock: TToggleMenu(
          child: Text(zh ? '显示悬浮锁' : 'Show floating lock button'),
          value: _showFloatingLock,
          onChanged: (value) {
            if (!mounted || value == null) return;
            // Freeze the old shared preference before changing the lock.
            if (bind.mainGetLocalOption(key: _floatingFitOption).isEmpty) {
              bind.mainSetLocalOption(
                  key: _floatingFitOption, value: _showFloatingFit ? 'Y' : 'N');
            }
            setState(() => _showFloatingLock = value);
            bind.mainSetLocalOption(
                key: _floatingLockOption, value: value ? 'Y' : '');
          },
        ),
        floatingFit: TToggleMenu(
          child: Text(zh ? '显示适应窗口按钮' : 'Show fit window button'),
          value: _showFloatingFit,
          onChanged: (value) {
            if (!mounted || value == null) return;
            setState(() => _showFloatingFit = value);
            bind.mainSetLocalOption(
                key: _floatingFitOption, value: value ? 'Y' : 'N');
          },
        ));
  }

  Future<void> _showDockMouse(VoidCallback onBack) async {
    if (!_canOpenMouseSettings) return;
    final request = _toolRequest;
    final epoch = _connectionEpoch;
    final cursor =
        bind.mainGetBuildinOption(key: kOptionHideToolbarDisplaySettings) == 'Y'
            ? <TToggleMenu>[]
            : await toolbarCursor(context, widget.id, gFFI);
    if (!mounted ||
        request != _toolRequest ||
        epoch != _connectionEpoch ||
        !_canOpenMouseSettings) return;
    await gFFI.dialogManager.show(
        (_, close, ctx) => SessionPanel(
            title: Localizations.localeOf(ctx).languageCode == 'zh'
                ? '鼠标与手势'
                : translate('Mouse mode'),
            onBack: () {
              onBack();
              close();
            },
            onClose: close,
            child: SessionGroup(children: [
              ListenableBuilder(
                listenable: gFFI.canvasModel,
                builder: (_, __) => SwitchListTile.adaptive(
                  title: Text(translate('Lock canvas')),
                  value: gFFI.canvasModel.locked,
                  onChanged: (value) => gFFI.canvasModel.setLocked(value),
                ),
              ),
              ...cursor.map(_sessionToggle),
              ListenableBuilder(
                listenable: gFFI.canvasModel,
                builder: (_, __) => _gestureHelp(),
              ),
            ])),
        tag: _toolTag,
        clickMaskDismiss: true,
        backDismiss: true);
  }

  Future<void> _showSessionActions(List<TTextMenu> android,
      List<TTextMenu> menus, PageStorageBucket history) async {
    final active = sessionId;
    final epoch = _connectionEpoch;
    final hadInput = _hasInput;
    final displayHidden =
        bind.mainGetBuildinOption(key: kOptionHideToolbarDisplaySettings) ==
            'Y';
    final privacy = PrivacyModeState.find(widget.id);
    final controls =
        menus.where((m) => !m.sessionAction && !_isCanvasAction(m));
    final session = menus
        .where((m) => m.sessionAction || (displayHidden && _isCanvasAction(m)));
    // Use a route here. The original OS password edit button pops the menu
    // route itself before showing its dialog.
    final action = await showModalBottomSheet<VoidCallback>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (sheet) {
          void finish([VoidCallback? action]) => Navigator.pop(sheet, action);
          Widget menuTile(TTextMenu menu) => menu.divider
              ? const Divider()
              : ListTile(
                  leading:
                      menu.sessionIcon == null ? null : Icon(menu.sessionIcon),
                  title: menu.getChild(),
                  enabled: menu.onPressed != null || menu.trailingIcon != null,
                  onTap: menu.onPressed == null
                      ? null
                      : () => finish(() {
                            if (menu.sessionAction || !hadInput || _hasInput) {
                              menu.onPressed!();
                            }
                          }));
          final zh = Localizations.localeOf(sheet).languageCode == 'zh';
          void openSettings(Future<void> Function(VoidCallback) open) {
            finish(() async {
              final request = _toolRequest;
              var back = false;
              await _withDockTool(() => open(() => back = true));
              if (back &&
                  mounted &&
                  request == _toolRequest &&
                  active == sessionId &&
                  epoch == _connectionEpoch) {
                showActions(widget.id, history: history);
              }
            });
          }

          final panel = SessionMorePanel(
            inputBlocked: !hadInput,
            viewOnly: inputModel.isViewOnly,
            onLeaveViewOnly: _canLeaveViewOnly
                ? () => finish(_leaveViewOnly)
                : null,
            onClose: finish,
            onDisplay:
                displayHidden ? null : () => openSettings(_showDockDisplay),
            unlock: _canUnlock
                ? ListTile(
                    leading: const Icon(Icons.lock_open_rounded),
                    title: Text(zh ? '解锁电脑' : 'Unlock PC'),
                    onTap: () => finish(_unlock),
                    trailing: IconButton(
                      tooltip: translate('OS Password'),
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => finish(() {
                        if (_canUnlock)
                          handleOsPasswordEditIcon(
                              sessionId, gFFI.dialogManager);
                      }),
                    ),
                  )
                : null,
            onWatch: !_controllerMode && gFFI.connType == ConnType.defaultConn
                ? () => finish(() => _setWatching(true))
                : null,
            controller: _controllerMode,
            onController: !_canSend ||
                    gFFI.ffiModel.isPeerAndroid ||
                    gFFI.connType != ConnType.defaultConn
                ? null
                : () => finish(() => _setControllerMode(!_controllerMode)),
            onMouse: _canOpenMouseSettings
                ? () => openSettings(_showDockMouse)
                : null,
            mobileActions: android.isNotEmpty && !gFFI.ffiModel.viewOnly
                ? ExpansionTile(
                    title: Text(translate('Mobile Actions')),
                    leading: const Icon(Icons.phone_android),
                    children: android.map(menuTile).toList())
                : null,
            controls: controls.map(menuTile).toList(),
            tools: [
              if (!bind.isDisableSettings())
                ListTile(
                  leading: const Icon(Icons.view_week_outlined),
                  title: Text(zh ? 'Dock 布局' : 'Dock layout'),
                  onTap: () => finish(() =>
                      _editAction(QuickAction.settings, dockLayout: true)),
                ),
              if (hadInput && gFFI.ffiModel.isPeerAndroid)
                ListTile(
                    leading: const Icon(Icons.phone_android),
                    title: Text(zh ? '悬浮导航键' : 'Floating navigation buttons'),
                    onTap: () => finish(() {
                          if (_hasInput) {
                            gFFI.dialogManager
                                .toggleMobileActionsOverlay(ffi: gFFI);
                          }
                        })),
              ListTile(
                  leading: const Icon(Icons.chat_bubble_outline_rounded),
                  title: Text(translate('Chat')),
                  onTap: () => finish(() => onPressedTextChat(widget.id))),
              if (!displayHidden &&
                  _privacyOptions(privacy, context, widget.id).isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.visibility_off_outlined),
                  title: Text(translate('Privacy mode')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => finish(() {
                    final options =
                        _privacyOptions(privacy, context, widget.id);
                    if (options.isNotEmpty) {
                      setPrivacyModeDialog(
                          gFFI.dialogManager, options, privacy);
                    }
                  }),
                ),
              ...session.map(menuTile),
            ],
            autoPip: _autoPip,
            onPip: () =>
                finish(() => _setControllerMode(false, startPip: true)),
            onHideToolbar: () => finish(() => setState(() => _showBar = false)),
            onDisconnect: () => finish(() => clientClose(active, gFFI)),
          );
          return PageStorage(bucket: history, child: panel);
        });
    if (mounted && active == sessionId && epoch == _connectionEpoch) {
      action?.call();
    }
  }

  void _registerMobileChatShortcut() {
    if (!isMobile) return;
    gFFI.shortcutModel.register(kShortcutActionToggleChat,
        () => onPressedTextChat(widget.id, requestSoftKeyboard: false));
  }

  onPressedTextChat(String id, {bool requestSoftKeyboard = true}) {
    _dictation?.cancel();
    if (gFFI.chatModel.chatWindowOverlayEntry == null) {
      if (iosLayout) {
        _timer?.cancel();
        _clearTouchModifiers();
        _mobileFocusNode.unfocus();
      }
      setState(() {
        _showEdit = false;
        _panel = null;
        _pinned = false;
      });
    }
    gFFI.chatModel.changeCurrentKey(MessageKey(id, ChatModel.clientModeID));
    gFFI.chatModel.toggleChatOverlay(requestSoftKeyboard: requestSoftKeyboard);
  }

  showChatOptions(String id) async {
    onPressVoiceCall() => bind.sessionRequestVoiceCall(sessionId: sessionId);
    onPressEndVoiceCall() => bind.sessionCloseVoiceCall(sessionId: sessionId);

    makeTextMenu(String label, Widget icon, VoidCallback onPressed,
            {TextStyle? labelStyle}) =>
        TTextMenu(
          child: Text(translate(label), style: labelStyle),
          trailingIcon: Transform.scale(
            scale: (isDesktop || isWebDesktop) ? 0.8 : 1,
            child: IgnorePointer(
              child: IconButton(
                onPressed: null,
                icon: icon,
              ),
            ),
          ),
          onPressed: onPressed,
        );

    final isInVoice = [
      VoiceCallStatus.waitingForResponse,
      VoiceCallStatus.connected
    ].contains(gFFI.chatModel.voiceCallStatus.value);
    if (!isInVoice &&
        bind.mainGetBuildinOption(key: kOptionHideToolbarVoiceCall) == 'Y') {
      onPressedTextChat(id);
      return;
    }
    final menus = [
      makeTextMenu('Text chat', Icon(Icons.message, color: MyTheme.accent),
          () => onPressedTextChat(widget.id)),
      isInVoice
          ? makeTextMenu(
              'End voice call',
              SvgPicture.asset(
                'assets/call_wait.svg',
                colorFilter:
                    ColorFilter.mode(Colors.redAccent, BlendMode.srcIn),
              ),
              onPressEndVoiceCall,
              labelStyle: TextStyle(color: Colors.redAccent))
          : makeTextMenu(
              'Voice call',
              SvgPicture.asset(
                'assets/call_wait.svg',
                colorFilter: ColorFilter.mode(MyTheme.accent, BlendMode.srcIn),
              ),
              onPressVoiceCall),
    ];

    final menuItems = menus
        .asMap()
        .entries
        .map((e) => PopupMenuItem<int>(child: e.value.getChild(), value: e.key))
        .toList();
    Future.delayed(Duration.zero, () async {
      final size = MediaQuery.of(context).size;
      final x = 120.0;
      final y = size.height;
      var index = await showMenu(
        context: context,
        position: RelativeRect.fromLTRB(x, y, x, y),
        items: menuItems,
        elevation: 8,
      );
      if (index != null && index < menus.length) {
        menus[index].onPressed?.call();
      }
    });
  }

  /// aka changeTouchMode
  BottomAppBar getGestureHelp() {
    return BottomAppBar(
        child: SingleChildScrollView(
            controller: ScrollController(),
            padding: EdgeInsets.symmetric(vertical: 10),
            child: _gestureHelp()));
  }

  Widget _gestureHelp() => GestureHelp(
        scrollWithTwoFingers: iosLayout && !gFFI.ffiModel.isPeerAndroid,
        forceTrackpad: iosLayout && (_controllerMode || gFFI.canvasModel.locked),
        localPinch: iosLayout && !_controllerMode && !gFFI.canvasModel.locked &&
            gFFI.ffiModel.pi.platform == kPeerPlatformWindows,
        nativeTouch: _nativeTouch,
        touchMode: gFFI.ffiModel.touchMode,
        onTouchModeChange: (t) {
          gFFI.ffiModel.toggleTouchMode();
          final v = gFFI.ffiModel.touchMode ? 'Y' : 'N';
          bind.mainSetLocalOption(key: kOptionTouchMode, value: v);
        },
        virtualMouseMode: gFFI.ffiModel.virtualMouseMode,
        inputModel: gFFI.inputModel,
      );

  // * Currently mobile does not enable map mode
  // void changePhysicalKeyboardInputMode() async {
  //   var current = await bind.sessionGetKeyboardMode(id: widget.id) ?? "legacy";
  //   gFFI.dialogManager.show((setState, close) {
  //     void setMode(String? v) async {
  //       await bind.sessionSetKeyboardMode(id: widget.id, value: v ?? "");
  //       setState(() => current = v ?? '');
  //       Future.delayed(Duration(milliseconds: 300), close);
  //     }
  //
  //     return CustomAlertDialog(
  //         title: Text(translate('Physical Keyboard Input Mode')),
  //         content: Column(mainAxisSize: MainAxisSize.min, children: [
  //           getRadio('Legacy mode', 'legacy', current, setMode),
  //           getRadio('Map mode', 'map', current, setMode),
  //         ]));
  //   }, clickMaskDismiss: true);
  // }
}

class KeyHelpTools extends StatefulWidget {
  final bool keyboardIsVisible;
  final bool showGestureHelp;

  /// need to show by external request, etc [keyboardIsVisible] or [changeTouchMode]
  bool get requestShow => keyboardIsVisible || showGestureHelp;

  KeyHelpTools(
      {required this.keyboardIsVisible, required this.showGestureHelp});

  @override
  State<KeyHelpTools> createState() => _KeyHelpToolsState();
}

class _KeyHelpToolsState extends State<KeyHelpTools> {
  var _more = true;
  var _fn = false;
  var _pin = false;
  final _keyboardVisibilityController = KeyboardVisibilityController();
  final _key = GlobalKey();

  InputModel get inputModel => gFFI.inputModel;

  Widget wrap(String text, void Function() onPressed,
      {bool? active, IconData? icon}) {
    return TextButton(
        style: TextButton.styleFrom(
          minimumSize: Size(0, 0),
          padding: EdgeInsets.symmetric(vertical: 10, horizontal: 9.75),
          //adds padding inside the button
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          //limits the touch area to the button area
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(5.0),
          ),
          backgroundColor: active == true ? MyTheme.accent80 : null,
        ),
        child: icon != null
            ? Icon(icon, size: 14, color: Colors.white)
            : Text(translate(text),
                style: TextStyle(color: Colors.white, fontSize: 11)),
        onPressed: onPressed);
  }

  _updateRect() {
    RenderObject? renderObject = _key.currentContext?.findRenderObject();
    if (renderObject == null) {
      return;
    }
    if (renderObject is RenderBox) {
      final size = renderObject.size;
      Offset pos = renderObject.localToGlobal(Offset.zero);
      gFFI.cursorModel.keyHelpToolsVisibilityChanged(
          Rect.fromLTWH(pos.dx, pos.dy, size.width, size.height),
          widget.keyboardIsVisible);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = HardwareKeyboard.instance;
    // Keep touch selections visible without physical modifiers opening the bar.
    final hasTouchModifier = (inputModel.ctrl && !keyboard.isControlPressed) ||
        (inputModel.alt && !keyboard.isAltPressed) ||
        (inputModel.shift && !keyboard.isShiftPressed) ||
        (inputModel.command && !keyboard.isMetaPressed);
    if (!_pin && !hasTouchModifier && !widget.requestShow) {
      gFFI.cursorModel
          .keyHelpToolsVisibilityChanged(null, widget.keyboardIsVisible);
      return Offstage();
    }
    final size = MediaQuery.of(context).size;

    final pi = gFFI.ffiModel.pi;
    final isMac = pi.platform == kPeerPlatformMacOS;
    final isWin = pi.platform == kPeerPlatformWindows;
    final isLinux = pi.platform == kPeerPlatformLinux;
    final modifiers = <Widget>[
      wrap('Ctrl ', () {
        setState(() => inputModel.ctrl = !inputModel.ctrl);
      }, active: inputModel.ctrl),
      wrap(' Alt ', () {
        setState(() => inputModel.alt = !inputModel.alt);
      }, active: inputModel.alt),
      wrap('Shift', () {
        setState(() => inputModel.shift = !inputModel.shift);
      }, active: inputModel.shift),
      wrap(isMac ? ' Cmd ' : ' Win ', () {
        setState(() => inputModel.command = !inputModel.command);
      }, active: inputModel.command),
    ];
    final keys = <Widget>[
      wrap(
          ' Fn ',
          () => setState(
                () {
                  _fn = !_fn;
                  if (_fn) {
                    _more = false;
                  }
                },
              ),
          active: _fn),
      wrap(
          '',
          () => setState(
                () => _pin = !_pin,
              ),
          active: _pin,
          icon: Icons.push_pin),
      wrap(
          ' ... ',
          () => setState(
                () {
                  _more = !_more;
                  if (_more) {
                    _fn = false;
                  }
                },
              ),
          active: _more),
    ];
    final fn = <Widget>[
      SizedBox(width: 9999),
    ];
    for (var i = 1; i <= 12; ++i) {
      final name = 'F$i';
      fn.add(wrap(name, () {
        inputModel.inputKey('VK_$name');
      }));
    }
    final more = <Widget>[
      SizedBox(width: 9999),
      wrap('Esc', () {
        inputModel.inputKey('VK_ESCAPE');
      }),
      wrap('Tab', () {
        inputModel.inputKey('VK_TAB');
      }),
      wrap('Home', () {
        inputModel.inputKey('VK_HOME');
      }),
      wrap('End', () {
        inputModel.inputKey('VK_END');
      }),
      wrap('Ins', () {
        inputModel.inputKey('VK_INSERT');
      }),
      wrap('Del', () {
        inputModel.inputKey('VK_DELETE');
      }),
      wrap('PgUp', () {
        inputModel.inputKey('VK_PRIOR');
      }),
      wrap('PgDn', () {
        inputModel.inputKey('VK_NEXT');
      }),
      // to-do: support PrtScr on Mac
      if (isWin || isLinux)
        wrap('PrtScr', () {
          inputModel.inputKey('VK_SNAPSHOT');
        }),
      if (isWin || isLinux)
        wrap('ScrollLock', () {
          inputModel.inputKey('VK_SCROLL');
        }),
      if (isWin || isLinux)
        wrap('Pause', () {
          inputModel.inputKey('VK_PAUSE');
        }),
      if (isWin || isLinux)
        // Maybe it's better to call it "Menu"
        // https://en.wikipedia.org/wiki/Menu_key
        wrap('Menu', () {
          inputModel.inputKey('Apps');
        }),
      wrap('Enter', () {
        inputModel.inputKey('VK_ENTER');
      }),
      SizedBox(width: 9999),
      wrap('', () {
        inputModel.inputKey('VK_LEFT');
      }, icon: Icons.keyboard_arrow_left),
      wrap('', () {
        inputModel.inputKey('VK_UP');
      }, icon: Icons.keyboard_arrow_up),
      wrap('', () {
        inputModel.inputKey('VK_DOWN');
      }, icon: Icons.keyboard_arrow_down),
      wrap('', () {
        inputModel.inputKey('VK_RIGHT');
      }, icon: Icons.keyboard_arrow_right),
      wrap(isMac ? 'Cmd+C' : 'Ctrl+C', () {
        sendPrompt(isMac, 'VK_C');
      }),
      wrap(isMac ? 'Cmd+V' : 'Ctrl+V', () {
        sendPrompt(isMac, 'VK_V');
      }),
      wrap(isMac ? 'Cmd+S' : 'Ctrl+S', () {
        sendPrompt(isMac, 'VK_S');
      }),
    ];
    final space = size.width > 320 ? 4.0 : 2.0;
    // 500 ms is long enough for this widget to be built!
    Future.delayed(Duration(milliseconds: 500), () {
      _updateRect();
    });
    return Container(
        key: _key,
        color: Color(0xAA000000),
        padding: EdgeInsets.only(
            top: _keyboardVisibilityController.isVisible ? 24 : 4, bottom: 8),
        child: Wrap(
          spacing: space,
          runSpacing: space,
          children: <Widget>[SizedBox(width: 9999)] +
              modifiers +
              keys +
              (_fn ? fn : []) +
              (_more ? more : []),
        ));
  }
}

class ImagePaint extends StatelessWidget {
  final FfiModel ffiModel;
  ImagePaint({Key? key, required this.ffiModel}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final m = Provider.of<ImageModel>(context);
    final c = Provider.of<CanvasModel>(context);
    var s = c.scale;
    if (ffiModel.isPeerLinux) {
      final displays = ffiModel.pi.getCurDisplays();
      if (displays.isNotEmpty) {
        s = s / displays[0].scale;
      }
    }
    final adjust = c.getAdjustY();
    return CustomPaint(
      painter: ImagePainter(
          image: m.image, x: c.x / s, y: (c.y + adjust) / s, scale: s),
    );
  }
}

class CursorPaint extends StatelessWidget {
  late final String id;
  final bool monitor;
  CursorPaint(this.id, {this.monitor = false});

  @override
  Widget build(BuildContext context) {
    final m = Provider.of<CursorModel>(context);
    final c = Provider.of<CanvasModel>(context);
    final ffiModel = Provider.of<FfiModel>(context);
    final s = monitor ? 1.0 : c.scale;
    double hotx = m.hotx;
    double hoty = m.hoty;
    var image = m.image;
    if (image == null) {
      if (preDefaultCursor.image != null) {
        image = preDefaultCursor.image;
        hotx = preDefaultCursor.image!.width / 2;
        hoty = preDefaultCursor.image!.height / 2;
      }
    }
    if (!monitor &&
        preForbiddenCursor.image != null &&
        !ffiModel.viewOnly &&
        !ffiModel.keyboard &&
        !ShowRemoteCursorState.find(id).value) {
      image = preForbiddenCursor.image;
      hotx = preForbiddenCursor.image!.width / 2;
      hoty = preForbiddenCursor.image!.height / 2;
    }
    if (image == null) {
      return Offstage();
    }

    final minSize = 12.0;
    double mins =
        minSize / (image.width > image.height ? image.width : image.height);
    double factor = 1.0;
    if (s < mins) {
      factor = s / mins;
    }
    final s2 = s < mins ? mins : s;
    final adjust = c.getAdjustY();
    final x = (m.x - hotx) * factor + (monitor ? 0 : c.x / s2);
    final y = (m.y - hoty) * factor + (monitor ? 0 : (c.y + adjust) / s2);
    if (iosLayout) {
      // Give the cursor its own bounded layer. Desktop frames can then
      // repaint underneath it without rasterizing a stationary cursor.
      if (!x.isFinite || !y.isFinite || !s2.isFinite) {
        return const SizedBox.shrink();
      }
      return Positioned(
        left: x.truncateToDouble() * s2,
        top: y.truncateToDouble() * s2,
        width: image.width * s2,
        height: image.height * s2,
        child: IgnorePointer(
          child: RepaintBoundary(
            child: RawImage(
              image: image,
              fit: BoxFit.fill,
              filterQuality: (s2 - 1).abs() <= .001
                  ? FilterQuality.none
                  : s2 > 10
                      ? FilterQuality.high
                      : FilterQuality.medium,
            ),
          ),
        ),
      );
    }
    return CustomPaint(
      painter: ImagePainter(image: image, x: x, y: y, scale: s2),
    );
  }
}

bool _isCanvasAction(TTextMenu menu) =>
    menu.actionId == kShortcutActionResetCanvas ||
    menu.actionId == kShortcutActionRefresh;

Widget? _connectionStatus(BuildContext context) {
  final model = gFFI.ffiModel;
  final secure = model.secure;
  final direct = model.direct;
  if (secure == null || direct == null) return null;
  final theme = Theme.of(context);
  final color = !secure
      ? theme.colorScheme.error
      : theme.brightness == Brightness.dark
          ? const Color(0xff66db9c)
          : const Color(0xff187445);
  return Row(mainAxisSize: MainAxisSize.min, children: [
    Icon(secure ? Icons.lock_outline_rounded : Icons.warning_amber_rounded,
        size: 14, color: color),
    const SizedBox(width: 4),
    Flexible(
        child: Text(
      getConnectionText(secure, direct, model.cachedPeerData.streamType),
      style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w500),
    )),
  ]);
}

List<TToggleMenu> _privacyOptions(
    RxString state, BuildContext context, String id) {
  if ((gFFI.ffiModel.pi.features.privacyMode && gFFI.ffiModel.keyboard) ||
      state.isNotEmpty) {
    return toolbarPrivacyMode(state, context, id, gFFI);
  }
  return [];
}

Widget _sessionToggle(TToggleMenu menu) {
  final value = menu.value.obs;
  void change(bool? v) {
    menu.onChanged?.call(v);
    if (v != null) value.value = v;
  }

  return Obx(() => iosLayout
      ? SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: menu.child,
          value: value.value,
          onChanged: menu.onChanged == null ? null : change)
      : CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          title: menu.child,
          value: value.value,
          onChanged: menu.onChanged == null ? null : change));
}

Future<void> showOptions(
    BuildContext context, String id, OverlayDialogManager dialogManager,
    {String? tag,
    bool Function()? stillSelected,
    VoidCallback? onBack,
    bool includeCursor = true,
    VoidCallback? editButtons,
    TToggleMenu? floatingLock,
    TToggleMenu? floatingFit}) async {
  final activeSession = gFFI.sessionId;
  var displays = <Widget>[];
  final pi = gFFI.ffiModel.pi;
  final image = iosLayout ? null : gFFI.ffiModel.getConnectionImageText();
  if (image != null) {
    displays.add(Padding(padding: const EdgeInsets.only(top: 8), child: image));
  }
  final privacyModeState = PrivacyModeState.find(id);
  if (pi.displays.length > 1 &&
      pi.currentDisplay != kAllDisplayValue &&
      (privacyModeState.isEmpty ||
          allowDisplaySwitchInPrivacyMode(pi, privacyModeState.value))) {
    final cur = pi.currentDisplay;
    final children = <Widget>[];
    final isDarkTheme = MyTheme.currentThemeMode() == ThemeMode.dark;
    final numColorSelected = Colors.white;
    final numColorUnselected = iosLayout
        ? Theme.of(context).colorScheme.onSurface
        : isDarkTheme
            ? Colors.grey
            : Colors.black87;
    // We can't use `Theme.of(context).primaryColor` here, the color is:
    // - light theme: 0xff2196f3 (Colors.blue)
    // - dark theme: 0xff212121 (the canvas color?)
    final numBgSelected = iosLayout
        ? iosPrimary(context)
        : Theme.of(context).colorScheme.primary.withOpacity(0.6);
    for (var i = 0; i < pi.displays.length; ++i) {
      children.add(InkWell(
          onTap: () {
            if (i == cur) return;
            openMonitorInTheSameTab(i, gFFI, pi);
            gFFI.dialogManager.dismissAll();
          },
          child: Ink(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                  border: Border.all(color: Theme.of(context).hintColor),
                  borderRadius: BorderRadius.circular(iosLayout ? 12 : 2),
                  color: i == cur ? numBgSelected : null),
              child: Center(
                  child: Text((i + 1).toString(),
                      style: TextStyle(
                          color:
                              i == cur ? numColorSelected : numColorUnselected,
                          fontWeight: FontWeight.bold))))));
    }
    displays.add(Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: children,
        )));
  }
  if (displays.isNotEmpty && !iosLayout) {
    displays.add(const Divider(color: MyTheme.border));
  }

  List<TRadioMenu<String>> viewStyleRadios =
      await toolbarViewStyle(context, id, gFFI);
  List<TRadioMenu<String>> imageQualityRadios =
      await toolbarImageQuality(context, id, gFFI);
  List<TRadioMenu<String>> codecRadios = await toolbarCodec(context, id, gFFI);
  final cursorToggles =
      includeCursor ? await toolbarCursor(context, id, gFFI) : <TToggleMenu>[];
  List<TToggleMenu> displayToggles =
      await toolbarDisplayToggle(context, id, gFFI);
  if (isMobile) {
    displayToggles.insert(
        0,
        TToggleMenu(
            child: Text(translate('Lock canvas')),
            value: gFFI.canvasModel.locked,
            onChanged: (value) => gFFI.canvasModel.setLocked(value == true)));
  }

  final privacyModeList = _privacyOptions(privacyModeState, context, id);
  if (privacyModeList.length == 1) {
    displayToggles.add(privacyModeList[0]);
  }

  if (!context.mounted ||
      activeSession != gFFI.sessionId ||
      stillSelected?.call() == false) return;
  final canvasActions = iosLayout
      ? toolbarControls(context, id, gFFI).where(_isCanvasAction)
      : const <TTextMenu>[];
  await dialogManager.show((setState, close, context) {
    var viewStyle =
        (viewStyleRadios.isNotEmpty ? viewStyleRadios[0].groupValue : '').obs;
    var imageQuality =
        (imageQualityRadios.isNotEmpty ? imageQualityRadios[0].groupValue : '')
            .obs;
    var codec = (codecRadios.isNotEmpty ? codecRadios[0].groupValue : '').obs;
    List<Widget> choices(List<TRadioMenu<String>> menus, RxString current) => [
          for (final menu in menus)
            Obx(() {
              void choose(String? v) {
                menu.onChanged!(v);
                if (v != null) current.value = v;
              }

              if (!iosLayout) {
                return getRadio<String>(menu.child, menu.value, current.value,
                    menu.onChanged == null ? null : choose);
              }
              final checked = menu.value == current.value;
              return ListTile(
                  selected: checked,
                  enabled: menu.onChanged != null,
                  title: menu.child,
                  trailing: checked
                      ? Icon(Icons.check_rounded, color: iosAccent(context))
                      : null,
                  onTap:
                      menu.onChanged == null ? null : () => choose(menu.value));
            }),
        ];

    final scaleControls = ListenableBuilder(
        listenable: gFFI.canvasModel,
        builder: (context, _) => AbsorbPointer(
            absorbing: gFFI.canvasModel.locked,
            child: Opacity(
                opacity: gFFI.canvasModel.locked ? .45 : 1,
                child: Column(children: [
                  ...choices(viewStyleRadios, viewStyle),
                  Obx(() => viewStyle.value == kRemoteViewStyleCustom
                      ? MobileCustomScaleControls(ffi: gFFI)
                      : const SizedBox.shrink()),
                ]))));

    Widget privacyModeWidget = Offstage();
    if (privacyModeList.length > 1) {
      privacyModeWidget = ListTile(
        contentPadding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        title: Text(translate('Privacy mode')),
        onTap: () => setPrivacyModeDialog(
            dialogManager, privacyModeList, privacyModeState),
      );
    }

    var popupDialogMenus = List<Widget>.empty(growable: true);
    final resolution = getResolutionMenu(gFFI, id);
    if (resolution != null) {
      popupDialogMenus.add(ListTile(
        contentPadding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        title: resolution.child,
        onTap: () {
          close();
          resolution.onPressed?.call();
        },
      ));
    }
    final virtualDisplayMenu = getVirtualDisplayMenu(gFFI, id);
    if (virtualDisplayMenu != null) {
      popupDialogMenus.add(ListTile(
        contentPadding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        title: virtualDisplayMenu.child,
        onTap: () {
          close();
          virtualDisplayMenu.onPressed?.call();
        },
      ));
    }
    if (popupDialogMenus.isNotEmpty && !iosLayout) {
      popupDialogMenus.add(const Divider(color: MyTheme.border));
    }

    if (iosLayout) {
      return SessionPanel(
          title: translate('Display Settings'),
          titleTrailing: _connectionStatus(context),
          onBack: onBack == null
              ? null
              : () {
                  onBack();
                  close();
                },
          onClose: close,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (displays.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(children: displays)),
            SessionGroup(children: [
              _sessionToggle(displayToggles.first),
              if (floatingLock != null) _sessionToggle(floatingLock),
              if (floatingFit != null) _sessionToggle(floatingFit),
              if (editButtons != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                      Localizations.localeOf(context).languageCode == 'zh'
                          ? '悬浮按钮布局'
                          : 'Floating button layout'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    close();
                    editButtons();
                  },
                ),
              if (viewStyleRadios.isNotEmpty) scaleControls,
            ]),
            if (imageQualityRadios.isNotEmpty ||
                codecRadios.isNotEmpty ||
                popupDialogMenus.isNotEmpty)
              SessionGroup(children: [
                if (imageQualityRadios.isNotEmpty)
                  ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(translate('Image Quality')),
                      children: choices(imageQualityRadios, imageQuality)),
                if (codecRadios.isNotEmpty)
                  ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(translate('Codec')),
                      children: choices(codecRadios, codec)),
                ...popupDialogMenus,
              ]),
            if (displayToggles.length > 1 ||
                privacyModeList.length > 1 ||
                cursorToggles.isNotEmpty)
              SessionGroup(children: [
                ...displayToggles.skip(1).map(_sessionToggle),
                if (privacyModeList.length > 1) privacyModeWidget,
                if (cursorToggles.isNotEmpty)
                  ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(translate('Mouse mode')),
                      children: cursorToggles.map(_sessionToggle).toList()),
              ]),
            if (canvasActions.isNotEmpty)
              SessionGroup(children: [
                for (final menu in canvasActions)
                  ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(menu.actionId == kShortcutActionRefresh
                          ? Icons.refresh
                          : Icons.fit_screen_outlined),
                      title: menu.getChild(),
                      onTap: () {
                        close();
                        if (activeSession == gFFI.sessionId) {
                          menu.onPressed?.call();
                        }
                      }),
              ]),
          ]));
    }
    return CustomAlertDialog(
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        ...displays,
        scaleControls,
        const Divider(color: MyTheme.border),
        ...choices(imageQualityRadios, imageQuality),
        const Divider(color: MyTheme.border),
        ...choices(codecRadios, codec),
        if (codecRadios.isNotEmpty) const Divider(color: MyTheme.border),
        ...popupDialogMenus,
        ...cursorToggles.map(_sessionToggle),
        if (cursorToggles.isNotEmpty) const Divider(color: MyTheme.border),
        ...displayToggles.map(_sessionToggle),
        privacyModeWidget,
      ]),
    );
  }, tag: tag, clickMaskDismiss: true, backDismiss: true).then((value) {
    _disableAndroidSoftKeyboard();
  });
}

TTextMenu? getVirtualDisplayMenu(FFI ffi, String id) {
  if (!showVirtualDisplayMenu(ffi)) {
    return null;
  }
  return TTextMenu(
    child: Text(translate("Virtual display")),
    onPressed: () {
      ffi.dialogManager.show((setState, close, context) {
        final children = getVirtualDisplayMenuChildren(ffi, id, close);
        return CustomAlertDialog(
          title: Text(translate('Virtual display')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        );
      }, clickMaskDismiss: true, backDismiss: true).then((value) {
        _disableAndroidSoftKeyboard();
      });
    },
  );
}

TTextMenu? getResolutionMenu(FFI ffi, String id) {
  final ffiModel = ffi.ffiModel;
  final pi = ffiModel.pi;
  final resolutions = pi.resolutions;
  final display = pi.tryGetDisplayIfNotAllDisplay(display: pi.currentDisplay);

  final visible =
      ffiModel.keyboard && (resolutions.length > 1) && display != null;
  if (!visible) return null;

  return TTextMenu(
    child: Text(translate("Resolution")),
    onPressed: () {
      ffi.dialogManager.show((setState, close, context) {
        final children = resolutions
            .map((e) => getRadio<String>(
                  Text('${e.width}x${e.height}'),
                  '${e.width}x${e.height}',
                  '${display.width}x${display.height}',
                  (value) {
                    close();
                    bind.sessionChangeResolution(
                      sessionId: ffi.sessionId,
                      display: pi.currentDisplay,
                      width: e.width,
                      height: e.height,
                    );
                  },
                ))
            .toList();
        return CustomAlertDialog(
          title: Text(translate('Resolution')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        );
      }, clickMaskDismiss: true, backDismiss: true).then((value) {
        _disableAndroidSoftKeyboard();
      });
    },
  );
}

void sendPrompt(bool isMac, String key) {
  final old = isMac ? gFFI.inputModel.command : gFFI.inputModel.ctrl;
  if (isMac) {
    gFFI.inputModel.command = true;
  } else {
    gFFI.inputModel.ctrl = true;
  }
  gFFI.inputModel.inputKey(key);
  if (isMac) {
    gFFI.inputModel.command = old;
  } else {
    gFFI.inputModel.ctrl = old;
  }
}

class FABLocation extends FloatingActionButtonLocation {
  FloatingActionButtonLocation location;
  double offsetX;
  double offsetY;
  FABLocation(this.location, this.offsetX, this.offsetY);

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry scaffoldGeometry) {
    final offset = location.getOffset(scaffoldGeometry);
    return Offset(offset.dx + offsetX, offset.dy + offsetY);
  }
}
