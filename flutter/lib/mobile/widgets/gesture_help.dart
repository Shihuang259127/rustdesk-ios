import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:get/get.dart';
import 'package:toggle_switch/toggle_switch.dart';
import 'mobile_surface.dart';

class GestureIcons {
  static const String _family = 'gestureicons';

  GestureIcons._();

  static const IconData iconMouse = IconData(0xe65c, fontFamily: _family);
  static const IconData iconTabletTouch = IconData(0xe9ce, fontFamily: _family);
  static const IconData iconGestureFDrag =
      IconData(0xe686, fontFamily: _family);
  static const IconData iconMobileTouch = IconData(0xe9cd, fontFamily: _family);
  static const IconData iconGesturePress =
      IconData(0xe66c, fontFamily: _family);
  static const IconData iconGestureTap = IconData(0xe66f, fontFamily: _family);
  static const IconData iconGesturePinch =
      IconData(0xe66a, fontFamily: _family);
  static const IconData iconGesturePressHold =
      IconData(0xe66b, fontFamily: _family);
  static const IconData iconGestureFDragUpDown_ =
      IconData(0xe685, fontFamily: _family);
  static const IconData iconGestureFTap_ =
      IconData(0xe68e, fontFamily: _family);
  static const IconData iconGestureFSwipeRight =
      IconData(0xe68f, fontFamily: _family);
  static const IconData iconGestureFdoubleTap =
      IconData(0xe691, fontFamily: _family);
  static const IconData iconGestureFThreeFingers =
      IconData(0xe687, fontFamily: _family);
}

typedef OnTouchModeChange = void Function(bool);

class GestureHelp extends StatefulWidget {
  GestureHelp(
      {Key? key,
      required this.touchMode,
      required this.scrollWithTwoFingers,
      this.forceTrackpad = false,
      this.localPinch = false,
      this.nativeTouch = false,
      required this.onTouchModeChange,
      required this.virtualMouseMode,
      this.inputModel})
      : super(key: key);
  final bool touchMode;
  final bool scrollWithTwoFingers;
  final bool forceTrackpad;
  final bool localPinch;
  final bool nativeTouch;
  final OnTouchModeChange onTouchModeChange;
  final VirtualMouseMode virtualMouseMode;
  final InputModel? inputModel;

  @override
  State<StatefulWidget> createState() =>
      _GestureHelpState(touchMode, virtualMouseMode);
}

class _GestureHelpState extends State<GestureHelp> {
  late int _selectedIndex;
  late bool _touchMode;
  final VirtualMouseMode _virtualMouseMode;

  _GestureHelpState(bool touchMode, VirtualMouseMode virtualMouseMode)
      : _virtualMouseMode = virtualMouseMode {
    _touchMode = touchMode;
    _selectedIndex = _touchMode ? 1 : 0;
  }

  /// Helper to exit relative mouse mode when certain conditions are met.
  /// This reduces code duplication across multiple UI callbacks.
  void _exitRelativeMouseModeIf(bool condition) {
    if (condition) {
      widget.inputModel?.setRelativeMouseMode(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    void changeMode(int? index) {
      setState(() {
        if (_selectedIndex != index) {
          _selectedIndex = index ?? 0;
          _touchMode = index == 0 ? false : true;
          widget.onTouchModeChange(_touchMode);
          // Exit relative mouse mode when switching to touch mode
          _exitRelativeMouseModeIf(_touchMode);
        }
      });
    }

    Future<void> toggleMouse() async {
      await _virtualMouseMode.toggleVirtualMouse();
      if (!mounted) return;
      _exitRelativeMouseModeIf(!_virtualMouseMode.showVirtualMouse);
      setState(() {});
    }

    final size = MediaQuery.of(context).size;
    final space = 12.0;
    final direct = iosLayout && _touchMode && !widget.forceTrackpad;
    final scroll = widget.scrollWithTwoFingers && !direct;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    var width = size.width - 2 * space;
    final minWidth = 90;
    if (size.width > minWidth + 2 * space) {
      final n = (size.width / (minWidth + 2 * space)).floor();
      width = size.width / n - 2 * space;
    }
    final canvasGestures = [
      GestureInfo(
          width,
          GestureIcons.iconGestureFDrag,
          direct ? (zh ? '双指滑动' : 'Two-finger swipe')
              : scroll && zh ? '双指上下左右滑动' : translate("Two-Finger Move"),
          scroll
              ? (zh ? '滚动页面' : translate("Mouse Wheel"))
              : direct ? (zh ? '平移远程画面' : 'Pan canvas') : translate("Canvas Move")),
      if (widget.localPinch)
        GestureInfo(width, GestureIcons.iconGesturePinch,
            zh ? '双指捏合' : 'Pinch', zh ? '仅缩放本机画面' : 'Zoom local view')
      else if (!scroll)
        GestureInfo(width, GestureIcons.iconGesturePinch,
            translate("Pinch to Zoom"), translate("Canvas Zoom")),
    ];
    return Center(
        child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Center(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (iosLayout && widget.forceTrackpad)
                        Text(zh ? '当前使用触控板手势' : 'Trackpad gestures active')
                      else
                        ToggleSwitch(
                          initialLabelIndex: _selectedIndex,
                          activeFgColor: Colors.white,
                          inactiveFgColor: Colors.white60,
                          activeBgColor: [MyTheme.accent],
                          inactiveBgColor: Theme.of(context).hintColor,
                          totalSwitches: 2,
                          minWidth: iosLayout ? 110 : 150,
                          fontSize: 15,
                          iconSize: 18,
                          labels: [
                            translate("Mouse mode"),
                            translate("Touch mode")
                          ],
                          icons: [Icons.mouse, Icons.touch_app],
                          onToggle: changeMode,
                        ),
                      if (iosLayout)
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: _virtualMouseMode.showVirtualMouse,
                          title: Text(translate('Show virtual mouse')),
                          onChanged: (_) => toggleMouse(),
                        )
                      else
                        Transform.translate(
                          offset: const Offset(-10.0, 0.0),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Checkbox(
                                value: _virtualMouseMode.showVirtualMouse,
                                onChanged: (v) {
                                  if (v != null) toggleMouse();
                                }),
                            InkWell(
                                onTap: toggleMouse,
                                child: Text(translate('Show virtual mouse'))),
                          ]),
                        ),
                      if (_touchMode && !widget.forceTrackpad && _virtualMouseMode.showVirtualMouse)
                        Padding(
                          // Indent "Virtual mouse size"
                          padding: const EdgeInsets.only(left: 24.0),
                          child: SizedBox(
                            width: 260,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(
                                      top: 0.0, bottom: 0),
                                  child: Text(translate('Virtual mouse size')),
                                ),
                                Transform.translate(
                                  offset: Offset(-0.0, -6.0),
                                  child: Row(
                                    children: [
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(left: 0.0),
                                        child: Text(translate('Small')),
                                      ),
                                      Expanded(
                                        child: Slider(
                                          value: _virtualMouseMode
                                              .virtualMouseScale,
                                          min: 0.8,
                                          max: 1.8,
                                          divisions: 10,
                                          onChanged: (value) {
                                            _virtualMouseMode
                                                .setVirtualMouseScale(value);
                                            setState(() {});
                                          },
                                        ),
                                      ),
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(right: 16.0),
                                        child: Text(translate('Large')),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (iosLayout &&
                          !direct &&
                          _virtualMouseMode.showVirtualMouse)
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: _virtualMouseMode.showButtons,
                          title: Text(zh ? '显示鼠标左右键' : 'Show mouse buttons'),
                          onChanged: (value) {
                            _virtualMouseMode.setShowButtons(value);
                            setState(() {});
                          },
                        ),
                      if ((!_touchMode || widget.forceTrackpad) && _virtualMouseMode.showVirtualMouse)
                        Transform.translate(
                          offset: const Offset(-10.0, -12.0),
                          child: Padding(
                              // Indent "Show virtual joystick"
                              padding: const EdgeInsets.only(left: 24.0),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Checkbox(
                                    value:
                                        _virtualMouseMode.showVirtualJoystick,
                                    onChanged: (value) async {
                                      if (value == null) return;
                                      await _virtualMouseMode
                                          .toggleVirtualJoystick();
                                      // Exit relative mouse mode when joystick is hidden
                                      _exitRelativeMouseModeIf(
                                          !_virtualMouseMode
                                              .showVirtualJoystick);
                                      setState(() {});
                                    },
                                  ),
                                  InkWell(
                                    onTap: () async {
                                      await _virtualMouseMode
                                          .toggleVirtualJoystick();
                                      // Exit relative mouse mode when joystick is hidden
                                      _exitRelativeMouseModeIf(
                                          !_virtualMouseMode
                                              .showVirtualJoystick);
                                      setState(() {});
                                    },
                                    child: Text(
                                        translate("Show virtual joystick")),
                                  ),
                                ],
                              )),
                        ),
                      // Relative mouse mode option - only visible when joystick is shown
                      if (!_touchMode &&
                          _virtualMouseMode.showVirtualMouse &&
                          _virtualMouseMode.showVirtualJoystick &&
                          widget.inputModel != null)
                        Obx(() => Transform.translate(
                              offset: const Offset(-10.0, -24.0),
                              child: Padding(
                                  // Indent further for 'Relative mouse mode'
                                  padding: const EdgeInsets.only(left: 48.0),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Checkbox(
                                        value: widget.inputModel!
                                            .relativeMouseMode.value,
                                        onChanged: (value) {
                                          if (value == null) return;
                                          widget.inputModel!
                                              .setRelativeMouseMode(value);
                                        },
                                      ),
                                      InkWell(
                                        onTap: () {
                                          widget.inputModel!
                                              .toggleRelativeMouseMode();
                                        },
                                        child: Text(
                                            translate('Relative mouse mode')),
                                      ),
                                    ],
                                  )),
                            )),
                    ],
                  ),
                ),
                Container(
                    child: Wrap(
                  spacing: space,
                  runSpacing: iosLayout ? 0 : 2 * space,
                  children: direct && widget.nativeTouch
                      ? [
                          GestureInfo(width, GestureIcons.iconMobileTouch,
                              zh ? 'Windows 原生触控' : 'Windows touch',
                              zh ? '轻点、长按、拖动' : 'Tap, hold or drag'),
                          GestureInfo(width, GestureIcons.iconGestureFSwipeRight,
                              zh ? '单指滑动' : 'Swipe',
                              zh ? '滚动页面' : 'Scroll page'),
                          GestureInfo(width, GestureIcons.iconGesturePinch,
                              zh ? '双指捏合' : 'Pinch',
                              zh ? '仅缩放本机画面' : 'Zoom local view'),
                        ]
                      : iosLayout
                      ? [
                          GestureInfo(width, GestureIcons.iconMobileTouch,
                              zh ? '单指轻点 / 双击' : 'Tap / Double tap',
                              direct
                                  ? (zh ? '点击触摸位置' : 'Click where you touch')
                                  : (zh ? '点击鼠标位置' : 'Click at pointer')),
                          GestureInfo(width, GestureIcons.iconGestureFSwipeRight,
                              zh ? '单指滑动' : 'Swipe',
                              direct
                                  ? (zh ? '滚动页面' : 'Scroll page')
                                  : (zh ? '移动鼠标' : 'Move pointer')),
                          GestureInfo(width, GestureIcons.iconGesturePressHold,
                              direct
                                  ? (zh ? '长按后拖动' : 'Hold and drag')
                                  : (zh ? '双击后拖动' : 'Double tap and drag'),
                              zh ? '鼠标左键拖拽' : 'Left drag'),
                          GestureInfo(width, GestureIcons.iconGestureFDrag,
                              direct ? (zh ? '长按松开' : 'Press and hold')
                                  : (zh ? '双指轻点' : 'Two-finger tap'),
                              zh ? '鼠标右键' : 'Right click'),
                          ...canvasGestures,
                        ]
                      : _touchMode
                      ? [
                          GestureInfo(
                              width,
                              GestureIcons.iconMobileTouch,
                              translate("One-Finger Tap"),
                              translate("Left Mouse")),
                          GestureInfo(
                              width,
                              GestureIcons.iconGesturePressHold,
                              translate("One-Long Tap"),
                              translate("Right Mouse")),
                          GestureInfo(
                              width,
                              GestureIcons.iconGestureFSwipeRight,
                              translate("One-Finger Move"),
                              translate("Mouse Drag")),
                          GestureInfo(
                              width,
                              GestureIcons.iconGestureFThreeFingers,
                              translate("Three-Finger vertically"),
                              translate("Mouse Wheel")),
                          ...canvasGestures,
                        ]
                      : [
                          GestureInfo(
                              width,
                              GestureIcons.iconMobileTouch,
                              translate("One-Finger Tap"),
                              translate("Left Mouse")),
                          GestureInfo(
                              width,
                              GestureIcons.iconGesturePressHold,
                              translate("One-Long Tap"),
                              translate("Right Mouse")),
                          GestureInfo(
                              width,
                              GestureIcons.iconGestureFSwipeRight,
                              translate("Double Tap & Move"),
                              translate("Mouse Drag")),
                          GestureInfo(
                              width,
                              GestureIcons.iconGestureFThreeFingers,
                              translate("Three-Finger vertically"),
                              translate("Mouse Wheel")),
                          ...canvasGestures,
                        ],
                )),
              ],
            )));
  }
}

class GestureInfo extends StatelessWidget {
  const GestureInfo(this.width, this.icon, this.fromText, this.toText,
      {Key? key})
      : super(key: key);

  final String fromText;
  final String toText;
  final IconData icon;
  final double width;

  final iconSize = 35.0;
  final iconColor = MyTheme.accent;

  @override
  Widget build(BuildContext context) {
    if (iosLayout) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        const Divider(height: 1, thickness: .5),
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(children: [
              Expanded(
                  child: Text(fromText, style: const TextStyle(fontSize: 14))),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(toText,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                          fontSize: 14,
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withOpacity(.65)))),
            ])),
      ]);
    }
    return Container(
        width: width,
        child: Column(
          children: [
            Icon(
              icon,
              size: iconSize,
              color: iconColor,
            ),
            SizedBox(height: 6),
            Text(fromText,
                textAlign: TextAlign.center,
                style:
                    TextStyle(fontSize: 9, color: Theme.of(context).hintColor)),
            SizedBox(height: 3),
            Text(toText,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).textTheme.bodySmall?.color))
          ],
        ));
  }
}
