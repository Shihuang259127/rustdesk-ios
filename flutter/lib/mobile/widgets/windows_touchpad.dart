import 'dart:async';

import 'package:flutter/material.dart';

/// Shared gesture arbitration for direct touch and relative pointer control.
class WindowsTouchpad extends StatefulWidget {
  const WindowsTouchpad({
    super.key,
    required this.child,
    required this.onMove,
    required this.onScroll,
    required this.onClick,
    required this.onDrag,
    required this.onChord,
    this.pointAt,
    this.onZoom,
  }) : assert(pointAt == null || onZoom != null);

  // Direct touch targets a point in the canvas. Reject taps in the margins.
  final bool Function(Offset)? pointAt;
  final void Function(double, Offset, Offset)? onZoom;
  final Widget child;
  final ValueChanged<Offset> onMove, onScroll;
  final ValueChanged<bool> onClick, onDrag;
  final ValueChanged<String> onChord;

  @override
  State<WindowsTouchpad> createState() => _WindowsTouchpadState();
}

enum _Motion { pending, pointer, scroll, pinch, done }

class _WindowsTouchpadState extends State<WindowsTouchpad>
    with WidgetsBindingObserver {
  final _points = <int, Offset>{};
  final _origins = <int, Offset>{};
  _Motion _motion = _Motion.pending;
  Offset _start = Offset.zero, _last = Offset.zero, _tap = Offset.zero;
  double _span = 0;
  bool _waitingForPair = false;
  Duration? _lastTap;
  Timer? _hold;
  bool _held = false;
  bool get _direct => widget.pointAt != null;
  Duration _down = Duration.zero;
  Duration _lastMove = Duration.zero;
  double? _velocity;
  bool _second = false, _dragging = false, _moved = false;

  Offset get _center =>
      _points.values.reduce((a, b) => a + b) / _points.length.toDouble();
  double get _distance => (_points.values.first - _points.values.last).distance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _cancel();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancel();
    super.dispose();
  }

  void _cancel() {
    _hold?.cancel();
    if (_dragging) widget.onDrag(false);
    _dragging = false;
    _lastTap = null;
    _points.clear();
    _origins.clear();
  }

  void _begin(PointerDownEvent event) {
    _hold?.cancel();
    _held = false;
    final p = event.localPosition;
    if (_points.isEmpty) {
      _moved = false;
      if (_direct) {
        _hold = Timer(const Duration(milliseconds: 450), () => _held = true);
      }
      _down = event.timeStamp;
      _lastMove = _down;
      _velocity = null;
      _second = _lastTap != null &&
          _down - _lastTap! <= const Duration(milliseconds: 300) &&
          (p - _tap).distance < 32;
      _lastTap = null;
      _motion = _Motion.pending;
    } else if (_motion != _Motion.pending ||
        _points.length >= 4 ||
        _points.length != _origins.length) {
      if (_dragging) widget.onDrag(false);
      _dragging = false;
      _motion = _Motion.done;
    }
    _origins[event.pointer] = _points[event.pointer] = p;
    _start = _last = _center;
    if (_points.length == 2) {
      _span = _distance;
      _waitingForPair = true;
    }
  }

  Offset _pointerDelta(Offset delta, Duration now) {
    final micros = (now - _lastMove).inMicroseconds;
    _lastMove = now;
    if (micros <= 0) return delta;
    // Smooth brief timing variations on both 60 Hz and 120 Hz displays.
    final speed = delta.distance * 1000000 / micros;
    final weight = micros / (micros + 24000);
    final previous = _velocity;
    final velocity = previous == null || micros > 100000
        ? speed
        : previous + (speed - previous) * weight;
    _velocity = velocity;
    // Keep the selected speed around 400 logical pixels per second.
    final gain = velocity < 400
        ? 0.55 + 0.45 * ((velocity - 80) / 320).clamp(0.0, 1.0)
        : 1.0 + 0.7 * ((velocity - 400) / 800).clamp(0.0, 1.0);
    return delta * gain;
  }

  void _move(PointerMoveEvent event) {
    if (!_points.containsKey(event.pointer) || _motion == _Motion.done) return;
    _points[event.pointer] = event.localPosition;
    final n = _points.length;
    final center = _center;
    final travel = center - _start;
    if ((event.localPosition - _origins[event.pointer]!).distance > 5) {
      _moved = true;
    }
    if (n == 1) {
      if (!_moved) return;
      _hold?.cancel();
      if (_direct && _motion == _Motion.pending && !_held) {
        if (!widget.pointAt!(_start)) {
          _motion = _Motion.done;
          return;
        }
        _motion = _Motion.scroll;
      }
      if (_motion == _Motion.scroll) {
        widget.onScroll(center - _last);
        _last = center;
        return;
      }
      if (_motion == _Motion.pending && (_direct ? _held : _second)) {
        if (_direct && !widget.pointAt!(_start)) {
          _motion = _Motion.done;
          return;
        }
        _dragging = true;
        widget.onDrag(true);
      }
      _motion = _Motion.pointer;
      if (_direct && _dragging) {
        widget.pointAt!(center);
      } else {
        widget.onMove(_pointerDelta(center - _last, event.timeStamp));
      }
      _last = center;
    } else if (n == 2) {
      final change = _distance - _span;
      // Ignore the first isolated move of a parallel swipe. A pinch may
      // still have one stationary finger after the next sample.
      if (_motion == _Motion.pending) {
        final a = _points.values.first - _origins.values.first;
        final b = _points.values.last - _origins.values.last;
        if (_waitingForPair) {
          _waitingForPair = false;
          return;
        }
        if (change.abs() >= 8 && change.abs() > travel.distance * 1.5) {
          _motion = _Motion.pinch;
        } else if (a.distance >= 2 && b.distance >= 2 &&
            travel.distance >= 5 && a.dx * b.dx + a.dy * b.dy > 0) {
          _motion = widget.onZoom != null ? _Motion.pointer : _Motion.scroll;
        }
      }
      if (_motion == _Motion.pointer) {
        if (_direct) {
          widget.onMove(center - _last);
        } else {
          // Translate by the midpoint only. Separate finger samples must not
          // introduce accidental zoom or mouse acceleration during a pan.
          widget.onZoom!(1, center, center - _last);
        }
        _last = center;
      } else if (_motion == _Motion.scroll) {
        widget.onScroll(center - _last);
        _last = center;
      } else if (_motion == _Motion.pinch && widget.onZoom != null) {
        if (_span > 0 && _distance > 0) {
          widget.onZoom!(_distance / _span, center, center - _last);
        }
        _last = center;
        _span = _distance;
      }
    } else if (!_direct && travel.distance >= 44) {
      final horizontal = travel.dx.abs() > travel.dy.abs();
      final direction =
          horizontal ? Offset(travel.dx.sign, 0) : Offset(0, travel.dy.sign);
      if (_points.entries.any((entry) {
        final d = entry.value - _origins[entry.key]!;
        return d.dx * direction.dx + d.dy * direction.dy < 20;
      })) {
        return;
      }
      _motion = _Motion.done;
      if (n == 3) {
        widget.onChord(horizontal
            ? (travel.dx < 0 ? 'Alt+Tab' : 'Alt+Shift+Tab')
            : (travel.dy < 0 ? 'Win+Tab' : 'Win+D'));
      } else if (n == 4 && horizontal) {
        widget.onChord(travel.dx < 0 ? 'Win+Ctrl+Right' : 'Win+Ctrl+Left');
      }
    }
  }

  void _end(PointerUpEvent event) {
    _hold?.cancel();
    if (!_points.containsKey(event.pointer)) return;
    if (_dragging) widget.onDrag(false);
    _dragging = false;
    if (_motion == _Motion.pending &&
        !_moved &&
        (_direct || event.timeStamp - _down < const Duration(milliseconds: 350)) &&
        (!_direct || (_points.length <= 2 && widget.pointAt!(_start)))) {
      if (_direct && _held) {
        widget.onClick(true);
      } else if (_points.length == 1) {
        widget.onClick(false);
        _lastTap = _second ? null : event.timeStamp;
        _tap = event.localPosition;
      } else if (_points.length == 2) {
        widget.onClick(true);
      }
    }
    _motion = _Motion.done;
    _points.remove(event.pointer);
    if (_points.isEmpty) _origins.clear();
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _begin,
        onPointerMove: _move,
        onPointerUp: _end,
        onPointerCancel: (_) => _cancel(),
        child: widget.child,
      );
}
