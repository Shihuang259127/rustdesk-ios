import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../models/input_model.dart';
import 'ios_design.dart';

/// Both mouse layers use the same safe canvas coordinates. The keyboard
/// already reduces the canvas, while the Dock floats over it.
class IosMouseLayout {
  IosMouseLayout(BuildContext context, Size size,
      {required bool dock, EdgeInsets? dockInset}) {
    final vertical = MediaQuery.orientationOf(context) == Orientation.landscape;
    // The Scaffold consumes the home indicator inset before laying out its body.
    final bottom = dock
        ? MediaQueryData.fromView(View.of(context)).viewPadding.bottom
        : 0.0;
    const dockExtent = 60.0 + 8;
    final reserve = !dock
        ? EdgeInsets.zero
        : dockInset ??
            (vertical
                ? const EdgeInsets.only(right: dockExtent)
                : const EdgeInsets.only(bottom: dockExtent));
    final right = size.width - 12 - reserve.right;
    final height = size.height - bottom - reserve.vertical;
    horizontal = height < 144;
    final beside = height < 216;
    final wheelSize = horizontal ? const Size(132, 44) : const Size(44, 132);
    final y = reserve.top +
        math.max(
            0.0,
            math.min((height - wheelSize.height) * .5,
                height - wheelSize.height - (beside ? 0 : 80)));
    wheel = Offset(right - wheelSize.width, y) & wheelSize;
    final edge = beside ? wheel.left - 10 : right;
    final base = beside ? wheel.center.dy - 22 : wheel.bottom + 28;
    buttons = Rect.fromLTWH(edge - 96, base, 96, 44);
    bounds = Rect.fromLTRB(
        8 + reserve.left, reserve.top, right, height + reserve.top);
  }

  late final bool horizontal;
  late final Rect wheel, buttons, bounds;

  Offset fit(Offset position, Size size) {
    final x = position.dx
        .clamp(bounds.left, math.max(bounds.left, bounds.right - size.width))
        .toDouble();
    final y = position.dy
        .clamp(bounds.top, math.max(bounds.top, bounds.bottom - size.height))
        .toDouble();
    if ((Offset(x, y) & size).overlaps(wheel.inflate(6))) {
      return Offset(math.max(bounds.left, wheel.left - 6 - size.width), y);
    }
    return Offset(x, y);
  }
}

class _Glass extends StatelessWidget {
  const _Glass({required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(22);
    return AnimatedOpacity(
        opacity: active ? 1 : .62,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : Duration(milliseconds: active ? 80 : 360),
        child: DecoratedBox(
            decoration: BoxDecoration(borderRadius: radius, boxShadow: const [
              BoxShadow(
                  color: Color(0x30000000),
                  blurRadius: 9,
                  offset: Offset(0, 2)),
            ]),
            child: ClipRRect(
                borderRadius: radius,
                child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            color: iosCard(context).withOpacity(.88),
                            borderRadius: radius,
                            border: Border.all(
                                color: iosInk(context).withOpacity(.2),
                                width: .6)),
                        child: child)))));
  }
}

class IosMouseKey extends StatelessWidget {
  const IosMouseKey({super.key, required this.left, required this.held});
  final bool left, held;

  @override
  Widget build(BuildContext context) {
    final ink = held ? Colors.white : iosInk(context);
    return _Glass(
        active: held,
        child: Container(
            width: 44,
            height: 44,
            color: held ? iosPrimary(context) : Colors.transparent,
            alignment: Alignment.center,
            child: Container(
              width: 17,
              height: 23,
              decoration: BoxDecoration(
                  border: Border.all(color: ink, width: 1.6),
                  borderRadius: BorderRadius.circular(8)),
              alignment: left ? Alignment.topLeft : Alignment.topRight,
              child: Container(
                  width: 6,
                  height: 8,
                  decoration: BoxDecoration(
                      color: ink,
                      borderRadius: BorderRadius.only(
                          topLeft: Radius.circular(left ? 6 : 0),
                          topRight: Radius.circular(left ? 0 : 6)))),
            )));
  }
}

/// Only the wheel lives outside the canvas. The same draggable left/right
/// buttons stay inside the canvas with or without the keyboard.
class IosMouseBar extends StatefulWidget {
  const IosMouseBar(
      {super.key,
      required this.input,
      required this.canSend,
      this.dockInset,
      this.dock = false});
  final EdgeInsets? dockInset;
  final bool dock;
  final InputModel input;
  final bool Function() canSend;

  @override
  State<IosMouseBar> createState() => _IosMouseBarState();
}

class _IosMouseBarState extends State<IosMouseBar> {
  int? _wheelPointer, _arrowPointer;
  double _remainder = 0;
  bool _swiped = false;
  Timer? _repeat, _hold;
  int _direction = 0;
  bool _middleDown = false;

  @override
  void dispose() {
    _repeat?.cancel();
    _hold?.cancel();
    if (_middleDown) widget.input.tapUp(MouseButtons.wheel);
    super.dispose();
  }

  void _move(PointerMoveEvent event) {
    if (_wheelPointer != event.pointer || !widget.canSend() || _middleDown) {
      return;
    }
    _remainder += event.delta.dy;
    final ticks = _remainder ~/ 10;
    if (ticks == 0) return;
    _hold?.cancel();
    _swiped = true;
    _remainder -= ticks * 10;
    for (int i = 0; i < ticks.abs().clamp(0, 32); i++) {
      widget.input.scroll(-ticks.sign);
    }
  }

  void _end(int pointer, {bool cancel = false}) {
    if (_wheelPointer != pointer) return;
    setState(() => _wheelPointer = null);
    _hold?.cancel();
    if (_middleDown) {
      _middleDown = false;
      widget.input.tapUp(MouseButtons.wheel);
    } else if (!cancel && !_swiped && widget.canSend()) {
      widget.input.tap(MouseButtons.wheel);
    }
  }

  Widget _wheel(String label) {
    return Semantics(
      label: label,
      button: true,
      onTap: () {
        if (widget.canSend()) widget.input.tap(MouseButtons.wheel);
      },
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          if (!widget.canSend() || _wheelPointer != null) return;
          setState(() => _wheelPointer = event.pointer);
          _remainder = 0;
          _swiped = false;
          _hold = Timer(const Duration(milliseconds: 250), () {
            if (!widget.canSend()) return;
            _middleDown = true;
            widget.input.tapDown(MouseButtons.wheel);
          });
        },
        onPointerMove: _move,
        onPointerUp: (event) => _end(event.pointer),
        onPointerCancel: (event) => _end(event.pointer, cancel: true),
        child: SizedBox.square(
            dimension: 44,
            child:
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (final width in [12.0, 17.0, 12.0])
                Container(
                    width: width,
                    height: 2,
                    margin: const EdgeInsets.symmetric(vertical: 1.7),
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(1),
                        color: _wheelPointer != null
                            ? iosAccent(context)
                            : iosInk(context))),
            ])),
      ),
    );
  }

  Widget _arrow(int direction, String label) {
    void stop(PointerEvent event) {
      if (event.pointer != _arrowPointer) return;
      _repeat?.cancel();
      _arrowPointer = null;
      setState(() => _direction = 0);
    }

    return Semantics(
      label: label,
      button: true,
      onTap: () {
        if (widget.canSend()) widget.input.scroll(direction);
      },
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          if (_arrowPointer != null || !widget.canSend()) return;
          _arrowPointer = event.pointer;
          setState(() => _direction = direction);
          widget.input.scroll(direction);
          _repeat = Timer.periodic(const Duration(milliseconds: 100), (timer) {
            if (!widget.canSend()) {
              stop(event);
              return;
            }
            widget.input.scroll(direction);
          });
        },
        onPointerUp: stop,
        onPointerCancel: stop,
        child: SizedBox.square(
            dimension: 44,
            child: Icon(
                direction > 0
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: 26,
                color: _direction == direction
                    ? iosAccent(context)
                    : iosInk(context))),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, bounds) {
        final layout =
            IosMouseLayout(context, bounds.biggest, dock: widget.dock, dockInset: widget.dockInset);
        final zh = Localizations.localeOf(context).languageCode == 'zh';
        return Stack(children: [
          Positioned.fromRect(
            rect: layout.wheel,
            child: _Glass(
              active: _direction != 0 || _wheelPointer != null,
              child: Flex(
                direction: layout.horizontal ? Axis.horizontal : Axis.vertical,
                textDirection: TextDirection.ltr,
                children: [
                  _arrow(1, zh ? '向上滚动' : 'Scroll up'),
                  _wheel(zh ? '鼠标滚轮' : 'Scroll wheel'),
                  _arrow(-1, zh ? '向下滚动' : 'Scroll down'),
                ],
              ),
            ),
          ),
        ]);
      });
}
