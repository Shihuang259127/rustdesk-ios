import 'package:flutter/material.dart';

import '../../models/input_model.dart';
import 'ios_design.dart';

/// One grip and three 44 pt hit targets, outside the canvas gesture region.
class IosMouseBar extends StatefulWidget {
  const IosMouseBar(
      {super.key,
      required this.input,
      required this.canSend,
      required this.onMove});
  final InputModel input;
  final bool Function() canSend;
  final ValueChanged<Offset> onMove;

  @override
  State<IosMouseBar> createState() => _IosMouseBarState();
}

class _IosMouseBarState extends State<IosMouseBar> {
  Offset? _origin;
  final _pressed = <MouseButtons, int>{};
  double _remainder = 0;
  bool _swiped = false;
  bool _dragging = false;

  void _releaseAll() {
    for (final button in _pressed.keys) {
      if (button != MouseButtons.wheel) widget.input.tapUp(button);
    }
    _pressed.clear();
  }

  @override
  void dispose() {
    _releaseAll();
    super.dispose();
  }

  void _move(MouseButtons button, PointerMoveEvent event) {
    if (_pressed[button] != event.pointer || !widget.canSend()) return;
    if (button != MouseButtons.wheel) {
      widget.onMove(event.delta);
      return;
    }
    _remainder += event.delta.dy;
    final ticks = _remainder ~/ 10;
    if (ticks == 0) return;
    _swiped = true;
    _remainder -= ticks * 10;
    for (int i = 0; i < ticks.abs().clamp(0, 32); i++) {
      widget.input.scroll(-ticks.sign);
    }
  }

  void _end(MouseButtons button, int pointer, {bool cancel = false}) {
    if (_pressed[button] != pointer) return;
    setState(() => _pressed.remove(button));
    if (button != MouseButtons.wheel) {
      widget.input.tapUp(button);
    } else if (!cancel && !_swiped && widget.canSend()) {
      widget.input.tap(button);
    }
  }

  Widget _button(MouseButtons button, String label) {
    final wheel = button == MouseButtons.wheel;
    final left = button == MouseButtons.left;
    final held = _pressed.containsKey(button);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      label: label,
      button: true,
      onTap: () {
        if (widget.canSend()) widget.input.tap(button);
      },
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          if (!widget.canSend() || _pressed.containsKey(button)) return;
          setState(() => _pressed[button] = event.pointer);
          if (wheel) {
            _remainder = 0;
            _swiped = false;
          } else {
            widget.input.tapDown(button);
          }
        },
        onPointerMove: (event) => _move(button, event),
        onPointerUp: (event) => _end(button, event.pointer),
        onPointerCancel: (event) => _end(button, event.pointer, cancel: true),
        child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: Container(
                width: wheel ? 18 : 42,
                height: wheel ? 30 : 40,
                decoration: BoxDecoration(
                    color: held
                        ? iosPrimary(context)
                        : wheel
                            ? iosCard(context)
                            : dark
                                ? const Color(0xff727272)
                                : const Color(0xffc2c2c2),
                    borderRadius: BorderRadius.horizontal(
                        left: Radius.circular(left ? 14 : 6),
                        right: Radius.circular(!left ? 14 : 6))),
                child: !wheel
                    ? null
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                            for (var n = 0; n < 5; n++)
                              Container(
                                  width: 12,
                                  height: 1.5,
                                  margin: const EdgeInsets.symmetric(
                                      vertical: 1.75),
                                  color: held || dark
                                      ? Colors.white
                                      : const Color(0xff303640))
                          ]),
              ),
            )),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, bounds) {
        final width = bounds.maxWidth - 140;
        final height = bounds.maxHeight - 68;
        if (width < 0 || height < 0) return const SizedBox.shrink();
        final position = _origin ?? Offset(width / 2, height * .32);
        final x = position.dx.clamp(0.0, width);
        final y = position.dy.clamp(0.0, height);
        final zh = Localizations.localeOf(context).languageCode == 'zh';
        return Stack(children: [
          Positioned(
              left: x,
              top: y,
              child: Opacity(
                opacity: _dragging || _pressed.isNotEmpty ? .85 : .55,
                child: Container(
                  width: 140,
                  height: 68,
                  decoration: BoxDecoration(
                      color: iosCard(context),
                      borderRadius: BorderRadius.circular(18),
                      border:
                          Border.all(color: iosSeparator(context), width: .5)),
                  child: Column(children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (_) => setState(() {
                        _origin = Offset(x, y);
                        _dragging = true;
                      }),
                      onPanUpdate: (event) => setState(() {
                        final next = (_origin ?? Offset(x, y)) + event.delta;
                        _origin = Offset(
                            next.dx.clamp(0, width), next.dy.clamp(0, height));
                      }),
                      onPanEnd: (_) => setState(() => _dragging = false),
                      onPanCancel: () => setState(() => _dragging = false),
                      child: SizedBox(
                          height: 21,
                          width: double.infinity,
                          child: Center(
                              child: Container(
                                  width: 28,
                                  height: 3,
                                  decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(2),
                                      color: iosInk(context))))),
                    ),
                    Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        textDirection: TextDirection.ltr,
                        children: [
                          _button(
                              MouseButtons.left, zh ? '鼠标左键' : 'Left click'),
                          _button(
                              MouseButtons.wheel, zh ? '鼠标滚轮' : 'Scroll wheel'),
                          _button(
                              MouseButtons.right, zh ? '鼠标右键' : 'Right click'),
                        ]),
                  ]),
                ),
              ))
        ]);
      });
}
