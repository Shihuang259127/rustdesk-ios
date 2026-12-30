import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Keep native contacts still while distinguishing a local pinch from a swipe.
class WindowsContacts extends StatefulWidget {
  const WindowsContacts({
    super.key,
    required this.child,
    required this.toDesktop,
    required this.send,
    required this.onZoom,
  });

  final Widget child;
  final void Function(double scale, Offset center, Offset movement) onZoom;
  final Offset? Function(Offset) toDesktop;
  final void Function(int id, int phase, Offset position) send;

  @override
  State<WindowsContacts> createState() => _WindowsContactsState();
}

class _WindowsContactsState extends State<WindowsContacts>
    with WidgetsBindingObserver {
  final _slots = <int, int>{};
  final _points = <int, Offset>{};
  double? _span;
  int? _firstMove;
  Offset _start = Offset.zero;
  bool _pinching = false;

  double get _distance => (_points.values.first - _points.values.last).distance;
  Offset get _center => (_points.values.first + _points.values.last) / 2;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _cancel() {
    _points.clear();
    _span = null;
    _pinching = false;
    if (_slots.isEmpty) return;
    _slots.clear();
    widget.send(0, 0, Offset.zero);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _cancel();
  }

  @override
  void didChangeMetrics() => _cancel();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancel();
    super.dispose();
  }

  void _down(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch ||
        _pinching ||
        _slots.length >= 10) return;
    _points[event.pointer] = event.localPosition;
    if (_points.length == 2) {
      _firstMove = null;
      _span = _distance;
      _start = _center;
    } else {
      _span = null;
    }
    final position = widget.toDesktop(event.localPosition);
    if (position == null) return;
    var id = 1;
    while (_slots.containsValue(id)) {
      id++;
    }
    _slots[event.pointer] = id;
    widget.send(id, 1, position);
  }

  void _update(PointerEvent event, {required bool up}) {
    if (!_points.containsKey(event.pointer)) return;
    _points[event.pointer] = event.localPosition;
    final span = _span;
    if (up) {
      _points.remove(event.pointer);
      _span = null;
      if (_points.isEmpty) _pinching = false;
    } else if (span != null) {
      // The two move events arrive separately even for a parallel swipe.
      if (!_pinching &&
          _firstMove == null &&
          widget.toDesktop(event.localPosition) != null) {
        _firstMove = event.pointer;
        return;
      }
      final distance = _distance;
      final change = (distance - span).abs();
      final travel = (_center - _start).distance;
      if (!_pinching && change >= 8 && change > travel * 1.5) {
        _pinching = true;
        if (_slots.isNotEmpty) widget.send(0, 0, Offset.zero);
        _slots.clear();
      }
      if (_pinching) {
        if (span > 0 && distance > 0) {
          widget.onZoom(distance / span, _center, _center - _start);
        }
        _start = _center;
        _span = distance;
        return;
      }
      if ((_firstMove == event.pointer || travel < 8) &&
          widget.toDesktop(event.localPosition) != null) return;
      _span = null;
      for (final point in _points.entries) {
        if (point.key == event.pointer) continue;
        final id = _slots[point.key];
        final pos = widget.toDesktop(point.value);
        if (id != null && pos != null) widget.send(id, 2, pos);
      }
    }
    final id = _slots[event.pointer];
    if (id == null) return;
    final position = widget.toDesktop(event.localPosition);
    if (position == null) {
      _cancel();
      return;
    }
    if (up) _slots.remove(event.pointer);
    widget.send(id, up ? 3 : 2, position);
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _down,
        onPointerMove: (e) => _update(e, up: false),
        onPointerUp: (e) => _update(e, up: true),
        onPointerCancel: (e) {
          if (_points.containsKey(e.pointer)) _cancel();
        },
        child: widget.child,
      );
}
