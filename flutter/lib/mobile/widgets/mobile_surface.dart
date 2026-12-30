import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;
import 'package:flutter/services.dart';
import '../../common.dart';
import 'ios_design.dart';
import 'ios_voice_panel.dart';
export 'ios_design.dart';

bool get iosLayout =>
    isMobile && !isWeb && defaultTargetPlatform == TargetPlatform.iOS;

/// Keep the desktop visible through the draft's bottom gradient.
class SessionViewport extends StatelessWidget {
  const SessionViewport({super.key, required this.child, this.draft});

  final Widget child;
  final Widget? draft;

  static double draftHeight(BoxConstraints bounds) =>
      (bounds.maxHeight * .6).clamp(
          0.0, bounds.maxWidth >= 480 ? 100.0 : 220.0);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, bounds) => Stack(
          fit: StackFit.expand,
          children: [
            child,
            if (draft != null)
              Align(
                alignment: Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: draftHeight(bounds),
                  ),
                  child: draft,
                ),
              ),
          ],
        ),
      );
}

bool iosSidebarLayout(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return iosLayout &&
      size.width > size.height &&
      ((size.height >= 600 && size.width >= 850) ||
          (size.height < 500 && size.width >= 640));
}

class ConnectionPanel extends StatelessWidget {
  const ConnectionPanel(
      {super.key,
      required this.title,
      required this.field,
      required this.clear,
      required this.connectLabel,
      required this.onConnect,
      this.landscape = false,
      this.scan,
      this.trailing});
  final String title, connectLabel;
  final Widget field, clear;
  final Widget? trailing, scan;
  final bool landscape;
  final VoidCallback? onConnect;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).height < 500 ||
        MediaQuery.viewInsetsOf(context).bottom > 0;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final narrow = MediaQuery.sizeOf(context).width < 375;
    final fieldRadius = BorderRadius.circular(iosControlRadius);
    final height = landscape && compact ? 46.0 : iosControlHeight;
    final input = Container(
      height: height,
      padding: EdgeInsetsDirectional.only(start: narrow ? 8 : 15),
      decoration: BoxDecoration(
          color: landscape ? iosCard(context) : iosField(context),
          borderRadius: fieldRadius,
          border: Border.all(color: iosSeparator(context), width: .75)),
      child: Row(children: [
        if (landscape && !compact) ...[
          Icon(Icons.computer_rounded, color: iosSecondary(context)),
          const SizedBox(width: 12),
        ],
        Expanded(child: field),
        clear,
        if (scan != null) scan!,
      ]),
    );
    final connect = Tooltip(
      message: connectLabel,
      child: Opacity(
        opacity: onConnect == null ? (dark ? .7 : .45) : 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
              gradient: dark ? null : iosConnectGradient,
              color: dark ? iosPrimary(context) : null,
              borderRadius: fieldRadius,
              boxShadow: dark
                  ? null
                  : const [
                      BoxShadow(
                          color: Color(0x243567c9),
                          blurRadius: 8,
                          offset: Offset(0, 2)),
                    ]),
          child: SizedBox(
            width: narrow ? 74 : 96,
            height: height,
            child: TextButton(
              style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  disabledForegroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: fieldRadius)),
              onPressed: onConnect,
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(connectLabel,
                      maxLines: 1,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold))),
            ),
          ),
        ),
      ));
    final controls = Row(children: [
      Expanded(child: input),
      const SizedBox(width: 10),
      connect,
      if (landscape && trailing != null) trailing!,
    ]);
    if (landscape) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: compact ? 4 : 14),
        child: controls,
      );
    }
    return Padding(
      padding:
          EdgeInsets.only(top: compact ? 4 : 16, bottom: compact ? 10 : 20),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: iosCard(context),
          borderRadius: BorderRadius.circular(iosCardRadius),
          border: Border.all(color: iosSeparator(context), width: .6),
          boxShadow: const [
            BoxShadow(
                color: Color(0x0b203e5b), blurRadius: 14, offset: Offset(0, 3))
          ],
        ),
        child: Padding(
          padding: EdgeInsets.all(compact
              ? 9
              : narrow
                  ? 12
                  : 18),
          child: Column(children: [
            if (!compact) ...[
              Row(children: [
                Expanded(
                    child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child:
                                Text(title, style: iosTitleStyle(context))))),
                const SizedBox(width: 10),
                if (trailing != null) trailing!,
              ]),
              const SizedBox(height: 16),
            ],
            controls,
          ]),
        ),
      ),
    );
  }
}

class SessionGroup extends StatelessWidget {
  const SessionGroup({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Material(
          color: iosCard(context),
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final (index, child) in children.indexed) ...[
                if (index > 0) const Divider(height: 1, thickness: .5),
                child,
              ],
            ]),
          ),
        ),
      );
}

class SessionSegments extends StatefulWidget {
  static const height = iosToolbarHeight;
  const SessionSegments({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChange,
  }) : assert(labels.length > 1);

  final List<String> labels;
  final int selected;
  final ValueChanged<int>? onChange;

  @override
  State<SessionSegments> createState() => _SessionSegmentsState();
}

class _SessionSegmentsState extends State<SessionSegments> {
  int? _pressed;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = iosInk(context);
    final labels = widget.labels;
    final active = _pressed ?? widget.selected;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final raised = _pressed != null && !reduceMotion;
    final alignment =
        AlignmentDirectional(2 * active / (labels.length - 1) - 1, 0);
    const radius = BorderRadius.all(Radius.circular(22));
    final duration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 210);
    // The entire 44-point row is tappable, including the space around the rail.
    return SizedBox(
      height: SessionSegments.height,
      child: Stack(fit: StackFit.expand, children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              color: ink.withOpacity(dark ? .11 : .065),
            ),
            child: AnimatedAlign(
              duration: duration,
              curve: Curves.easeOutCubic,
              alignment: alignment,
              child: FractionallySizedBox(
                widthFactor: 1 / labels.length,
                heightFactor: 1,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOutCubic,
                  transformAlignment: alignment,
                  transform: raised
                      ? Matrix4.diagonal3Values(1.15, 1.38, 1)
                      : Matrix4.identity(),
                  margin: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    color: raised
                        ? null
                        : dark
                            ? iosPrimary(context)
                            : Colors.white,
                    gradient: raised
                        ? const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0x99ffffff),
                              Color(0x22ffffff),
                              Color(0x0cffffff),
                              Color(0x88ffffff)
                            ],
                            stops: [0, .24, .76, 1],
                          )
                        : null,
                    border: Border.all(
                        color: Colors.white.withOpacity(dark ? .15 : .8),
                        width: .5),
                    boxShadow: [
                      const BoxShadow(
                          color: Color(0x0e000000), blurRadius: 1.5),
                      BoxShadow(
                          color: raised
                              ? const Color(0x13000000)
                              : const Color(0x16000000),
                          blurRadius: raised ? 8 : 5,
                          offset: Offset(0, raised ? 3 : 1.5)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        Row(children: [
          for (final (i, label) in labels.indexed)
            Expanded(
              child: Semantics(
                selected: widget.selected == i,
                enabled: widget.onChange != null,
                button: true,
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: widget.onChange == null
                        ? null
                        : () => widget.onChange!(i),
                    onHighlightChanged: (down) {
                      if (down || _pressed == i) {
                        setState(() => _pressed = down ? i : null);
                      }
                    },
                    borderRadius: radius,
                    splashFactory: NoSplash.splashFactory,
                    highlightColor: Colors.transparent,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: AnimatedDefaultTextStyle(
                            duration: duration,
                            style: DefaultTextStyle.of(context).style.copyWith(
                                  fontSize: 13,
                                  color: active == i || !dark
                                      ? ink
                                      : iosSecondary(context),
                                  fontWeight: active == i
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                            child: Text(label, maxLines: 1),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ]),
    );
  }
}

class CanvasQuickButtons extends StatefulWidget {
  const CanvasQuickButtons({
    super.key,
    required this.label,
    required this.locked,
    this.onLock,
    this.onFit,
    this.shortcuts = const [],
    this.positions = const {},
    this.onMove,
  });

  final String label;
  final bool locked;
  final VoidCallback? onLock, onFit;
  final List<({String id, String name, String hint, VoidCallback onTap})>
      shortcuts;
  final Map<String, Offset> positions;
  final ValueChanged<Map<String, Offset>>? onMove;

  @override
  State<CanvasQuickButtons> createState() => _CanvasQuickButtonsState();
}

class _CanvasQuickButtonsState extends State<CanvasQuickButtons> {
  static const targetSize = 48.0;
  final _scroll = [ScrollController(), ScrollController()];
  String? _drag;
  Offset _point = Offset.zero;
  @override
  void dispose() {
    for (final controller in _scroll) {
      controller.dispose();
    }
    super.dispose();
  }

  // Keep each button near its preferred height while leaving a full hit
  // target for its neighbours. Overflow is scrolled on each side separately.
  Map<String, double> _place(
      List<String> ids, Map<String, double> desired, double height) {
    final result = <String, double>{};
    double next = 0;
    for (final (i, id) in ids.indexed) {
      final last = height - (ids.length - i) * targetSize;
      final y = desired[id]!.clamp(next, last < next ? next : last).toDouble();
      result[id] = y;
      next = y + targetSize;
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final locked = widget.locked;
    Widget button(String name, VoidCallback callback, IconData? icon,
            {bool? toggled, String? text}) =>
        Semantics(
          label: name,
          button: true,
          toggled: toggled,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: callback,
            child: SizedBox.square(
              dimension: targetSize,
              child: Center(
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: toggled == true
                      ? null
                      : const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0x7812161C),
                          border: Border.fromBorderSide(
                            BorderSide(width: 0.7, color: Color(0x4DFFFFFF)),
                          ),
                        ),
                  child: text != null
                      ? Center(
                          child: ExcludeSemantics(
                              child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(text,
                                      maxLines: 1,
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white)))))
                      : Icon(
                          icon,
                          size: 20,
                          color: toggled == true ? Colors.white60 : Colors.white,
                          shadows: toggled == true
                              ? const [
                                  Shadow(color: Colors.black54, blurRadius: 2)
                                ]
                              : null,
                        ),
                ),
              ),
            ),
          ),
        );

    return SafeArea(
      child: LayoutBuilder(builder: (context, bounds) {
        if (bounds.maxHeight < targetSize) return const SizedBox.shrink();
        final tools = <String, Widget>{
          if (widget.onLock != null)
            '@lock': button(widget.label, widget.onLock!,
                locked ? Icons.lock_outlined : Icons.lock_open_outlined,
                toggled: locked),
          if (widget.onFit != null)
            '@fit': button(zh ? '适应窗口' : 'Fit window', widget.onFit!,
                Icons.fit_screen_outlined),
          for (final item in widget.shortcuts)
            item.id: Tooltip(
                message: item.hint,
                excludeFromSemantics: true,
                triggerMode: widget.onMove == null
                    ? TooltipTriggerMode.longPress
                    : TooltipTriggerMode.manual,
                child: button(item.hint, item.onTap, null,
                    text: item.name.characters.take(3).toString())),
        };
        late final viewport = context.findRenderObject() as RenderBox;
        final height = bounds.maxHeight;
        final width = bounds.maxWidth;
        if (width < targetSize) return const SizedBox.shrink();
        final sides = [<String>[], <String>[]];
        for (final id in tools.keys) {
          sides[widget.positions[id]?.dx == 1 ? 1 : 0].add(id);
        }

        double extent(int count) =>
            height < count * targetSize ? count * targetSize : height;
        double scroll(int side) =>
            _scroll[side].hasClients ? _scroll[side].offset : 0;
        final tops = <String, double>{};
        for (final ids in sides) {
          final h = extent(ids.length);
          final desired = <String, double>{
            for (final (index, id) in ids.indexed)
              id: widget.positions[id] != null
                  ? widget.positions[id]!.dy * (h - targetSize)
                  : (h - ids.length * targetSize) / 2 + index * targetSize,
          };
          ids.sort((a, b) => desired[a]!.compareTo(desired[b]!));
          tops.addAll(_place(ids, desired, h));
        }

        void drop(String id, Offset global) {
          setState(() => _drag = null);
          final point = viewport.globalToLocal(global);
          final side = point.dx < width / 2 ? 0 : 1;
          final ids = [...sides[side]]..remove(id);
          final y = point.dy + scroll(side) - targetSize / 2;
          // Crossing a neighbour's centre exchanges their order, even when
          // the column already fills the available height.
          final index = ids.indexWhere((other) =>
              tops[other]! > y || (tops[other] == y && tops[id]! > y));
          ids.insert(index < 0 ? ids.length : index, id);
          final h = extent(ids.length);
          final placed = _place(ids, {...tops, id: y}, h);
          widget.onMove?.call({
            ...widget.positions,
            for (final e in placed.entries)
              e.key: Offset(side.toDouble(),
                  h == targetSize ? .5 : e.value / (h - targetSize)),
          });
        }

        Widget movable(String id) {
          final child = tools[id]!;
          if (widget.onMove == null) return child;
          return GestureDetector(
            key: ValueKey(id),
            onLongPressStart: (event) => setState(() {
              _drag = id;
              _point = viewport.globalToLocal(event.globalPosition);
            }),
            onLongPressMoveUpdate: (event) => setState(() {
              _point = viewport.globalToLocal(event.globalPosition);
            }),
            onLongPressCancel: () {
              if (_drag == id) setState(() => _drag = null);
            },
            onLongPressEnd: (event) {
              if (_drag == id) drop(id, event.globalPosition);
            },
            child: Opacity(opacity: _drag == id ? .25 : 1, child: child),
          );
        }

        Widget column(int side) {
          final ids = sides[side];
          final content = SizedBox(
            width: targetSize,
            height: extent(ids.length),
            child: Stack(children: [
              for (final id in ids)
                Positioned(
                    key: ValueKey(id),
                    top: tops[id],
                    left: 0,
                    child: movable(id)),
            ]),
          );
          return Positioned(
            key: ValueKey(side),
            left: side == 0 ? 6 : null,
            right: side == 1 ? 6 : null,
            top: 0,
            bottom: 0,
            width: targetSize,
            child: ids.length * targetSize > height
                ? SingleChildScrollView(
                    controller: _scroll[side], child: content)
                : content,
          );
        }

        return Stack(children: [
          for (final side in [0, 1])
            if (sides[side].isNotEmpty) column(side),
          if (tools[_drag] case final feedback?)
            Positioned(
              left: (_point.dx - 24).clamp(0.0, width - targetSize),
              top: (_point.dy - 24).clamp(0.0, height - targetSize),
              child: IgnorePointer(
                  child: ExcludeSemantics(
                      child: Transform.scale(scale: 1.15, child: feedback))),
            ),
        ]);
      }),
    );
  }
}

typedef DockAction = ({IconData? icon, String label, VoidCallback onTap});

/// No raw mouse or keyboard listeners here. A tap only reveals local controls.
class SessionViewer extends StatefulWidget {
  const SessionViewer(
      {super.key,
      this.display = 0,
      required this.child,
      required this.onExit});
  final int display;
  final Widget child;
  final VoidCallback onExit;

  @override
  State<SessionViewer> createState() => _SessionViewerState();
}

class _SessionViewerState extends State<SessionViewer> {
  final _transform = TransformationController();
  bool _locked = false;
  int _fitRevision = 0;

  @override
  void didUpdateWidget(SessionViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.display != widget.display) {
      _transform.value = Matrix4.identity();
      _fitRevision++;
    }
  }

  bool _controls = false;
  Timer? _hide;

  @override
  void dispose() {
    _hide?.cancel();
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return Stack(fit: StackFit.expand, children: [
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          _hide?.cancel();
          setState(() => _controls = !_controls);
          if (_controls) {
            _hide = Timer(const Duration(seconds: 4),
                () => setState(() => _controls = false));
          }
        },
        child: InteractiveViewer(
          // Drop any running fling on lock or fit, retaining the local matrix.
          key: ValueKey((_locked, _fitRevision)),
          transformationController: _transform,
          panEnabled: !_locked,
          scaleEnabled: !_locked,
          maxScale: 8,
          child: IgnorePointer(child: widget.child),
        ),
      ),
      CanvasQuickButtons(
        label: _locked
            ? (zh ? '解锁画面' : 'Unlock canvas')
            : (zh ? '锁定画面' : 'Lock canvas'),
        locked: _locked,
        onLock: () => setState(() => _locked = !_locked),
        onFit: () {
          _transform.value = Matrix4.identity();
          setState(() => _fitRevision++);
        },
      ),
      if (_controls)
        Positioned(
            top: 12,
            right: 12,
            child: FilledButton.icon(
              onPressed: widget.onExit,
              icon: const Icon(Icons.close, size: 18),
              label: Text(zh ? '退出观看' : 'Exit watching'),
            )),
    ]);
  }
}

// Keep the session and its input connection alive under this local touchpad.
class SessionTouchpad extends StatelessWidget {
  const SessionTouchpad({
    super.key,
    required this.peer,
    required this.landscape,
    required this.showDock,
    this.dockInset,
    required this.onExit,
    required this.gestures,
  });

  final String peer;
  final bool landscape, showDock;
  final EdgeInsets? dockInset;
  final VoidCallback onExit;
  final Widget Function(Widget) gestures;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final hint = iosSecondary(context);
    return ColoredBox(
      color: iosPaper(context),
      child: SafeArea(
        child: Padding(
          padding: showDock && dockInset != null
              ? dockInset! + const EdgeInsets.all(12)
              : EdgeInsets.fromLTRB(
                  12, 0, landscape ? 84 : 12, showDock && !landscape ? 92 : 12),
          child: LayoutBuilder(builder: (context, bounds) {
            final compact = bounds.maxHeight < 190 || bounds.maxWidth < 260;
            return Column(children: [
              SizedBox(
                height: bounds.maxHeight.clamp(0.0, 52.0).toDouble(),
                child: Row(children: [
                  if (!compact) ...[
                    const SizedBox(width: 6),
                    Icon(Icons.touch_app_outlined,
                        color: iosAccent(context), size: 20),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(zh ? '遥控器 · $peer' : 'Controller · $peer',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: iosInk(context))),
                  ),
                  ConstrainedBox(
                    constraints:
                        BoxConstraints(maxWidth: bounds.maxWidth * .55),
                    child: TextButton(
                      onPressed: onExit,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(zh ? '操控模式' : 'Control mode',
                            style: TextStyle(color: iosAccent(context))),
                      ),
                    ),
                  ),
                ]),
              ),
              Expanded(
                child: gestures(Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: iosCard(context),
                    borderRadius: BorderRadius.circular(iosCardRadius),
                    border: Border.all(color: iosSeparator(context)),
                  ),
                  child: compact
                      ? null
                      : IgnorePointer(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.touch_app_outlined,
                                      size: 32, color: hint),
                                  const SizedBox(height: 12),
                                  Text(
                                      zh
                                          ? '单指移动 · 轻点左键'
                                          : 'Slide to move · Tap to click',
                                      style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w500,
                                          color: iosInk(context))),
                                  const SizedBox(height: 5),
                                  Text(
                                      zh
                                          ? '双指滚动 · 双指轻点右键'
                                          : 'Two fingers to scroll or right-click',
                                      style:
                                          TextStyle(fontSize: 14, color: hint)),
                                ]),
                          ),
                        ),
                )),
              ),
            ]);
          }),
        ),
      ),
    );
  }
}

class DockPosition {
  const DockPosition(this.edge, this.fraction);

  final AxisDirection edge;
  final double fraction;
  bool get vertical =>
      edge == AxisDirection.left || edge == AxisDirection.right;
  String encode() => '${edge.name}:$fraction';

  static DockPosition? decode(String raw) {
    final parts = raw.split(':');
    if (parts.length != 2) return null;
    final fraction = double.tryParse(parts.last);
    if (fraction == null ||
        !fraction.isFinite ||
        fraction < 0 ||
        fraction > 1) {
      return null;
    }
    for (final edge in AxisDirection.values) {
      if (edge.name == parts.first) return DockPosition(edge, fraction);
    }
    return null;
  }

  EdgeInsets get inset => switch (edge) {
        AxisDirection.left => const EdgeInsets.only(left: 68),
        AxisDirection.right => const EdgeInsets.only(right: 68),
        AxisDirection.up => const EdgeInsets.only(top: 68),
        AxisDirection.down => const EdgeInsets.only(bottom: 68),
      };
}

class SessionDock extends StatefulWidget {
  static const defaultTransparency = 40;
  static const maxTransparency = 80;

  const SessionDock({
    super.key,
    required this.actions,
    this.vertical = false,
    this.position,
    this.onPositionChanged,
    this.collapsed = false,
    this.atEnd = false,
    this.paused = false,
    this.autoHideSeconds = 5,
    this.backgroundTransparency = defaultTransparency,
    this.beforeTap,
    this.microphone,
    this.collapsedMicrophone,
    this.microphoneIndex,
    this.listeningStatus,
    this.onHide,
    this.onShow,
  }) : assert(actions.length > 0);

  final List<DockAction> actions;
  final DockPosition? position;
  final ValueChanged<DockPosition>? onPositionChanged;
  final bool vertical, collapsed, atEnd, paused;
  final int autoHideSeconds;
  final int backgroundTransparency;
  final VoiceHold? microphone, collapsedMicrophone;
  final int? microphoneIndex;
  final String? listeningStatus;
  final VoidCallback? beforeTap, onShow;
  final ValueChanged<bool>? onHide;

  @override
  State<SessionDock> createState() => _SessionDockState();
}

class _SessionDockState extends State<SessionDock> {
  Timer? _idle;
  bool _current = false;
  final _touches = <int>{};
  double _distance = 0;

  DockPosition? _drag;
  final _area = GlobalKey();
  Offset _grab = Offset.zero;
  DockPosition? get _position => _drag ?? widget.position;
  bool get vertical => _position?.vertical ?? widget.vertical;
  bool get collapsed => widget.collapsed;

  void _restartIdle() {
    _idle?.cancel();
    if (!_current ||
        widget.autoHideSeconds <= 0 ||
        collapsed ||
        widget.paused ||
        widget.onHide == null ||
        widget.listeningStatus != null ||
        _touches.isNotEmpty) return;
    _idle = Timer(Duration(seconds: widget.autoHideSeconds), () {
      widget.onHide?.call(widget.atEnd);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) != false &&
        !MediaQuery.accessibleNavigationOf(context);
    if (_current != current) {
      _current = current;
      _restartIdle();
    }
  }

  @override
  void didUpdateWidget(SessionDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vertical != widget.vertical) _drag = null;
    if (oldWidget.collapsed != collapsed ||
        oldWidget.vertical != vertical ||
        oldWidget.paused != widget.paused ||
        oldWidget.autoHideSeconds != widget.autoHideSeconds ||
        oldWidget.listeningStatus != widget.listeningStatus) {
      _restartIdle();
    }
  }

  @override
  void dispose() {
    _idle?.cancel();
    super.dispose();
  }

  void _release(PointerEvent event) {
    if (event is PointerCancelEvent && _drag != null) {
      setState(() => _drag = null);
    }
    _touches.remove(event.pointer);
    _restartIdle();
  }

  void _start(DragStartDetails _) => _distance = 0;
  void _move(DragUpdateDetails event) => _distance += event.primaryDelta ?? 0;

  void _end(DragEndDetails event) {
    final speed = event.primaryVelocity ?? 0;
    if (_distance.abs() < 12 && speed.abs() < 250) return;
    final towardEnd = (_distance.abs() < 12 ? speed : _distance) > 0;
    if (!collapsed) {
      widget.onHide?.call(towardEnd);
    } else if (towardEnd != widget.atEnd) {
      widget.onShow?.call();
    }
  }

  static const _diameter = 50.0;
  static const _thickness = 60.0;
  int get _micIndex => widget.microphoneIndex ?? widget.actions.length ~/ 2;
  int get _count => widget.actions.length + (widget.microphone == null ? 0 : 1);

  double _extent(bool side, double available) {
    final desired =
        side ? 10 + _count * 54.0 : (_count * 84.0).clamp(60.0, 420.0);
    return desired.clamp(0.0, available).toDouble();
  }

  void _beginMove(LongPressStartDetails details) {
    final box = _area.currentContext!.findRenderObject() as RenderBox;
    final point = box.globalToLocal(details.globalPosition);
    final size = box.size;
    final available = vertical ? size.height : size.width;
    final length = _extent(vertical, available);
    final center = (available - length) * _fraction + length / 2;
    _grab =
        vertical ? Offset(0, point.dy - center) : Offset(point.dx - center, 0);
    HapticFeedback.selectionClick();
  }

  double get _fraction =>
      _position?.fraction ?? (collapsed ? (widget.atEnd ? 1 : 0) : .5);

  void _moveDock(LongPressMoveUpdateDetails details) {
    final box = _area.currentContext!.findRenderObject() as RenderBox;
    final p = box.globalToLocal(details.globalPosition);
    final size = box.size;
    final distances = {
      AxisDirection.left: p.dx,
      AxisDirection.right: size.width - p.dx,
      AxisDirection.up: p.dy,
      AxisDirection.down: size.height - p.dy,
    };
    // Keep the current edge near corners until the finger clearly leaves it.
    final current = _position?.edge ??
        (vertical ? AxisDirection.right : AxisDirection.down);
    final edge = distances[current]! <= 32
        ? current
        : distances.entries.reduce((a, b) => a.value <= b.value ? a : b).key;
    final side = edge == AxisDirection.left || edge == AxisDirection.right;
    final available = side ? size.height : size.width;
    final length = _extent(side, available);
    final center = side ? p.dy - _grab.dy : p.dx - _grab.dx;
    final fraction = available <= length
        ? .5
        : ((center - length / 2) / (available - length))
            .clamp(0.0, 1.0)
            .toDouble();
    setState(() => _drag = DockPosition(edge, fraction));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onPositionChanged == null) return _content(context);
    final edge = _position?.edge ??
        (vertical ? AxisDirection.right : AxisDirection.down);
    return SafeArea(
      minimum: const EdgeInsets.all(8),
      child: Align(
        key: _area,
        alignment: switch (edge) {
          AxisDirection.left => Alignment.centerLeft,
          AxisDirection.right => Alignment.centerRight,
          AxisDirection.up => Alignment.topCenter,
          AxisDirection.down => Alignment.bottomCenter,
        },
        child: _content(context),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final mic = widget.microphone;
    final target = collapsed ? 0.0 : 1.0;
    final movable = !collapsed && widget.onPositionChanged != null;
    // Attach the gesture to the whole visible bar, including the microphone.
    // Transparent space left by the collapsed bar belongs to the canvas.
    return Listener(
        onPointerDown: (event) {
          _touches.add(event.pointer);
          _idle?.cancel();
        },
        onPointerUp: _release,
        onPointerCancel: _release,
        child: GestureDetector(
            onTap: collapsed ? widget.onShow : null,
            onLongPressStart: movable ? _beginMove : null,
            onLongPressMoveUpdate: movable ? _moveDock : null,
            onLongPressCancel: !movable
                ? null
                : () {
                    if (_drag != null) setState(() => _drag = null);
                  },
            onLongPressEnd: !movable
                ? null
                : (_) {
                    final position = _drag;
                    if (position == null) return;
                    setState(() => _drag = null);
                    widget.onPositionChanged!(position);
                  },
            onHorizontalDragStart: vertical ? null : _start,
            onHorizontalDragUpdate: vertical ? null : _move,
            onHorizontalDragEnd: vertical ? null : _end,
            onVerticalDragStart: vertical ? _start : null,
            onVerticalDragUpdate: vertical ? _move : null,
            onVerticalDragEnd: vertical ? _end : null,
            child: SafeArea(
              top: vertical,
              left: !vertical,
              minimum: widget.onPositionChanged != null
                  ? EdgeInsets.zero
                  : vertical
                      ? const EdgeInsets.fromLTRB(0, 8, 8, 8)
                      : const EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: Center(
                widthFactor: vertical ? 1 : null,
                heightFactor: 1,
                child: SizedBox(
                  width: vertical ? _thickness : double.infinity,
                  height: vertical ? double.infinity : _thickness,
                  child: LayoutBuilder(builder: (context, box) {
                    final available = vertical ? box.maxHeight : box.maxWidth;
                    final extent = _extent(vertical, available);
                    final scroll = _count * 44 > extent - 10;
                    return TweenAnimationBuilder<double>(
                      tween: Tween(end: target),
                      duration: reduce
                          ? Duration.zero
                          : const Duration(milliseconds: 340),
                      curve: Curves.easeInOutCubicEmphasized,
                      child: _buttons(context, scroll),
                      builder: (context, value, buttons) {
                        final open = reduce ? target : value;
                        final length = _diameter + (extent - _diameter) * open;
                        final breadth =
                            _diameter + (_thickness - _diameter) * open;
                        final start = _position != null
                            ? (available - length) * _fraction
                            : (available - extent) / 2 * open +
                                (widget.atEnd ? available - _diameter : 0) *
                                    (1 - open);
                        final slot = (extent - 10) / _count;
                        final micSize = slot.clamp(0.0, _diameter).toDouble();
                        final micStart = start +
                            (length - micSize) / 2 +
                            (_micIndex + .5 - _count / 2) * slot * open;
                        return Stack(children: [
                          Positioned(
                            left: vertical ? (_thickness - breadth) / 2 : start,
                            bottom: vertical ? null : 0,
                            top: vertical ? start : null,
                            width: vertical ? breadth : length,
                            height: vertical ? length : breadth,
                            child: _bar(context, extent, open, buttons!),
                          ),
                          if (!scroll && mic != null && open > 0)
                            Positioned(
                              left: vertical
                                  ? (_thickness - micSize) / 2
                                  : micStart,
                              top: vertical ? micStart : null,
                              bottom: vertical ? null : (breadth - micSize) / 2,
                              width: micSize,
                              height: micSize,
                              child: IgnorePointer(
                                ignoring: collapsed || open < .95,
                                child: Opacity(
                                    opacity: open,
                                    child: Transform.scale(
                                        scale: open, child: _voice(mic))),
                              ),
                            ),
                        ]);
                      },
                    );
                  }),
                ),
              ),
            )));
  }

  // Keep icons legible against a high-contrast desktop at low tint strength.
  List<Shadow>? _iconShadows(BuildContext context) {
    final strength = (widget.backgroundTransparency - 50) /
        (SessionDock.maxTransparency - 50);
    if (strength <= 0) return null;
    return [
      Shadow(
          color:
              iosCard(context).withOpacity(strength.clamp(0.0, 1.0).toDouble()),
          blurRadius: 3),
    ];
  }

  Widget _bar(
      BuildContext context, double extent, double open, Widget buttons) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final opacity = 1.0 -
        widget.backgroundTransparency.clamp(0, SessionDock.maxTransparency) /
            100;
    final radius = BorderRadius.circular(32);
    final show = Localizations.localeOf(context).languageCode == 'zh'
        ? '展开工具栏'
        : 'Show toolbar';
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: radius, boxShadow: const [
        BoxShadow(
            color: Color(0x21000000), blurRadius: 18, offset: Offset(0, 3))
      ]),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                  width: .6,
                  color: dark ? Colors.white30 : const Color(0x303c3c43)),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  (dark ? const Color(0xff2e2e30) : Colors.white)
                      .withOpacity(opacity),
                  Color(dark ? 0xff1e1e20 : 0xfffafafc).withOpacity(opacity),
                ],
              ),
            ),
            child: Stack(children: [
              if (open > 0)
                Positioned(
                  left: widget.atEnd && !vertical ? null : 5,
                  right: widget.atEnd && !vertical ? 5 : null,
                  top: widget.atEnd && vertical ? null : 5,
                  bottom: widget.atEnd && vertical ? 5 : null,
                  width: (vertical ? _thickness : extent) - 10,
                  height: (vertical ? extent : _thickness) - 10,
                  child: IgnorePointer(
                    ignoring: collapsed || open < .95,
                    child: Opacity(
                      opacity: Curves.easeIn.transform(open),
                      child: buttons,
                    ),
                  ),
                ),
              if (open < 1)
                Positioned(
                  left: widget.atEnd && !vertical ? null : 0,
                  right: widget.atEnd && !vertical ? 0 : null,
                  top: widget.atEnd && vertical ? null : 0,
                  bottom: widget.atEnd && vertical ? 0 : null,
                  width: _diameter,
                  height: _diameter,
                  child: Opacity(
                    opacity: (1 - open * 2).clamp(0.0, 1.0),
                    child: _collapsedButton(context, show),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _collapsedButton(BuildContext context, String show) {
    final mic = widget.collapsedMicrophone;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final icon = Icon(
      mic == null ? Icons.home_rounded : Icons.mic_none_rounded,
      size: 25,
      color: mic != null && widget.listeningStatus != null
          ? iosAccent(context)
          : iosInk(context),
      shadows: _iconShadows(context),
      semanticLabel: mic == null
          ? show
          : (zh ? '轻点展开，按住说话' : 'Tap to expand, hold to dictate'),
    );
    if (mic == null || !collapsed) return icon;
    return mic.wrap(icon);
  }

  Widget _buttons(BuildContext context, bool scroll) {
    final axis = vertical ? Axis.vertical : Axis.horizontal;
    final microphone = scroll && widget.microphone != null
        ? Expanded(child: Center(child: SizedBox.square(
            dimension: _diameter, child: _voice(widget.microphone!))))
        : const Spacer();
    final buttons = Material(
        color: Colors.transparent,
        child: _DockHighlight(
          vertical: vertical,
          count: _count,
          child: Flex(
            direction: axis,
            children: [
              for (final (index, action) in widget.actions.indexed) ...[
                if (widget.microphone != null && index == _micIndex)
                  microphone,
                Expanded(
                  child: Tooltip(
                    message: action.label,
                    triggerMode: widget.onPositionChanged == null
                        ? null
                        : TooltipTriggerMode.manual,
                    child: InkWell(
                      splashFactory: NoSplash.splashFactory,
                      highlightColor: Colors.transparent,
                      borderRadius: BorderRadius.circular(26),
                      onTap: () {
                        widget.beforeTap?.call();
                        action.onTap();
                      },
                      child: Center(
                          child: action.icon == null
                              ? Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 4),
                                  child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                          action.label.characters
                                              .take(4)
                                              .toString(),
                                          maxLines: 1,
                                          style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                              color: iosInk(context),
                                              shadows: _iconShadows(context)))))
                              : Icon(action.icon,
                                  size: 28,
                                  color: iosInk(context),
                                  shadows: _iconShadows(context))),
                    ),
                  ),
                ),
              ],
              if (widget.microphone != null &&
                  _micIndex == widget.actions.length)
                microphone,
            ],
          ),
        ),
      );

    if (!scroll) return buttons;
    return SingleChildScrollView(
      scrollDirection: axis,
      primary: false,
      child: SizedBox(
        width: vertical ? null : _count * _diameter,
        height: vertical ? _count * _diameter : null,
        child: buttons,
      ),
    );
  }

  Widget _voice(VoiceHold mic) {
    final status = widget.listeningStatus;
    final color =
        status != null ? const Color(0xffe33943) : const Color(0xff4496e7);
    return Semantics(
      button: true,
      liveRegion: status != null,
      value: status,
      child: Tooltip(
        message: mic.onTap == null
            ? (Localizations.localeOf(context).languageCode == 'zh'
                ? '按住说话'
                : 'Hold to talk')
            : (Localizations.localeOf(context).languageCode == 'zh'
                ? '轻点打开键盘，长按说话'
                : 'Tap for keyboard, hold to dictate'),
        triggerMode: TooltipTriggerMode.manual,
        child: mic.wrap(DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white38, width: 1),
            gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color.alphaBlend(Colors.white12, color), color]),
            boxShadow: [
              BoxShadow(
                  color: color.withOpacity(.20),
                  blurRadius: 12,
                  offset: const Offset(0, 3)),
              const BoxShadow(color: Colors.black12, blurRadius: 2),
            ],
          ),
          child: Icon(
              status == null
                  ? Icons.mic_none_rounded
                  : Icons.graphic_eq_rounded,
              color: Colors.white,
              size: 28),
        )),
      ),
    );
  }
}

/// Paint the touch feedback independently of the buttons. Moving across a
/// button must never invoke it or steal the Dock's swipe/hold recognizers.
class _DockHighlight extends StatefulWidget {
  const _DockHighlight(
      {required this.vertical, required this.count, required this.child});

  final bool vertical;
  final int count;
  final Widget child;

  @override
  State<_DockHighlight> createState() => _DockHighlightState();
}

class _DockHighlightState extends State<_DockHighlight>
    with TickerProviderStateMixin {
  static const _spring =
      SpringDescription(mass: 1, stiffness: 490, damping: 34);
  late final _position = AnimationController.unbounded(vsync: this);
  late final _stretch = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 135));
  late final _lift = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 115),
      reverseDuration: const Duration(milliseconds: 210))
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed && _pointer == null) _settle();
    });
  int? _pointer;

  void _settle() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _lift.value = 0;
    } else {
      final position = _position.value;
      _position.animateWith(SpringSimulation(
          _spring, position, position.roundToDouble(), _position.velocity));
      _lift.reverse();
    }
  }

  @override
  void didUpdateWidget(_DockHighlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vertical != widget.vertical ||
        oldWidget.count != widget.count) {
      _pointer = null;
      _lift.value = 0;
      _stretch.value = 0;
      _position.stop();
    }
  }

  @override
  void dispose() {
    _position.dispose();
    _stretch.dispose();
    _lift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final vertical = widget.vertical;
    final rtl = !vertical && Directionality.of(context) == TextDirection.rtl;
    return SizedBox(
      height: vertical ? null : 50,
      child: LayoutBuilder(builder: (context, bounds) {
        final length = vertical ? bounds.maxHeight : bounds.maxWidth;
        final unit = length / widget.count;
        final last = widget.count - 1.0;
        void track(PointerEvent event) {
          final p = event.localPosition;
          final axis = vertical
              ? p.dy
              : rtl
                  ? length - p.dx
                  : p.dx;
          final index = (axis / unit - .5).clamp(0.0, last);
          if (event is PointerDownEvent) {
            _position.value = index.roundToDouble();
            return;
          }
          // Restarting a spring at each pointer sample can leave it on
          // frame zero during a continuous drag. Track directly until up.
          final delta = vertical ? event.delta.dy : event.delta.dx;
          if (delta == 0) return;
          _position.value = index;
          if (!reduce) {
            _stretch.reverse(from: (delta.abs() * 8 / unit).clamp(0.0, 1.0));
          }
        }

        void release(PointerEvent event) {
          if (_pointer != event.pointer) return;
          _pointer = null;
          if (_lift.isCompleted || reduce) _settle();
        }

        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            if (_pointer != null) return;
            _pointer = event.pointer;
            track(event);
            if (reduce) {
              _lift.value = 1;
            } else {
              _lift.forward();
            }
          },
          onPointerMove: (event) {
            if (_pointer == event.pointer) track(event);
          },
          onPointerUp: release,
          onPointerCancel: release,
          child:
              Stack(fit: StackFit.expand, clipBehavior: Clip.none, children: [
            IgnorePointer(
                child: AnimatedBuilder(
                    animation: Listenable.merge([_position, _lift, _stretch]),
                    builder: (context, _) {
                      if (_lift.isDismissed) {
                        return const SizedBox.shrink();
                      }
                      final lift =
                          reduce ? 0.0 : Curves.easeOut.transform(_lift.value);
                      final pos = _position.value.clamp(0.0, last);
                      final stretch = reduce ? 0.0 : _stretch.value * .20;
                      final along = (unit * (1 + .075 * lift + stretch))
                          .clamp(0.0, length);
                      final across =
                          (vertical ? bounds.maxWidth : bounds.maxHeight) +
                              7 * lift;
                      final center = ((rtl ? last - pos : pos) + .5) * unit;
                      final offset = (center - along / 2)
                          .clamp(-3.5 * lift, length - along + 3.5 * lift);
                      final tint = dark
                          ? Colors.white.withOpacity(.16 * _lift.value)
                          : Colors.black.withOpacity(.07 * _lift.value);
                      return Stack(clipBehavior: Clip.none, children: [
                        Positioned(
                          left: vertical ? -3.5 * lift : offset,
                          top: vertical ? offset : -3.5 * lift,
                          width: vertical ? across : along,
                          height: vertical ? along : across,
                          child: DecoratedBox(
                            key: const ValueKey('dock-highlight'),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(48),
                              gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    for (final alpha in [.60, .06, .32])
                                      Color.alphaBlend(
                                          Colors.white
                                              .withOpacity(alpha * lift),
                                          tint),
                                  ]),
                              border: Border.all(
                                  color: Colors.white.withOpacity(.82 * lift),
                                  width: .9),
                              boxShadow: lift == 0
                                  ? null
                                  : [
                                      BoxShadow(
                                          color: Colors.black
                                              .withOpacity(.15 * lift),
                                          blurRadius: lift * 10,
                                          offset: Offset(0, 2 * lift)),
                                    ],
                            ),
                          ),
                        ),
                      ]);
                    })),
            widget.child,
          ]),
        );
      }),
    );
  }
}

class SessionMorePanel extends StatefulWidget {
  const SessionMorePanel({
    super.key,
    this.mobileActions,
    this.onDisplay,
    this.onMouse,
    this.onController,
    this.unlock,
    this.inputBlocked = false,
    this.viewOnly = false,
    this.onLeaveViewOnly,
    this.onWatch,
    this.controller = false,
    required this.controls,
    required this.tools,
    required this.autoPip,
    required this.onPip,
    required this.onHideToolbar,
    required this.onDisconnect,
    required this.onClose,
  });

  final Widget? mobileActions, unlock;
  final bool inputBlocked, viewOnly;
  final VoidCallback? onLeaveViewOnly;
  final VoidCallback? onDisplay, onMouse, onController, onWatch;
  final bool controller;
  final List<Widget> controls, tools;
  final bool autoPip;
  final VoidCallback onPip, onHideToolbar, onDisconnect, onClose;

  @override
  State<SessionMorePanel> createState() => _SessionMorePanelState();
}

enum _MorePage { main, controls, tools }

class _SessionMorePanelState extends State<SessionMorePanel> {
  _MorePage page = _MorePage.main;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    String title(_MorePage target) => switch (target) {
          _MorePage.main => translate('More'),
          _MorePage.controls => translate('Control Actions'),
          _MorePage.tools => zh ? '会话工具' : 'Session tools',
        };
    Widget link(_MorePage target, IconData icon) => ListTile(
        leading: Icon(icon),
        title: Text(title(target)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => setState(() => page = target));
    final pip = ListTile(
        leading: const Icon(Icons.picture_in_picture_alt_outlined),
        title: Text(zh ? '进入小窗' : 'Picture in Picture'),
        onTap: widget.onPip);
    return SessionPanel(
      key: PageStorageKey(page),
      title: title(page),
      onClose: widget.onClose,
      onBack: page == _MorePage.main
          ? null
          : () => setState(() => page = _MorePage.main),
      footer: page == _MorePage.main
          ? SessionGroup(children: [
              ListTile(
                  title: Text(translate('Disconnect'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xffff948c)
                              : const Color(0xffc3343f))),
                  onTap: widget.onDisconnect),
            ])
          : null,
      child: SessionGroup(children: [
        if (page == _MorePage.controls)
          ...widget.controls
        else if (page == _MorePage.tools) ...[
          ...widget.tools,
          if (widget.autoPip) pip,
          ListTile(
              leading: const Icon(Icons.expand_more),
              title: Text(translate('Hide Toolbar')),
              onTap: widget.onHideToolbar),
        ] else ...[
          if (widget.inputBlocked)
            ListTile(
              leading: const Icon(Icons.visibility_outlined),
              title: Text(widget.onLeaveViewOnly != null
                  ? (zh ? '切换到操控模式' : 'Switch to control mode')
                  : widget.viewOnly
                      ? (zh ? '当前仅可观看' : 'View only')
                      : (zh ? '远端未授权键鼠控制' : 'Remote input unavailable')),
              onTap: widget.onLeaveViewOnly,
            ),
          if (widget.unlock != null) widget.unlock!,
          if (widget.onDisplay != null)
            ListTile(
                leading: const Icon(Icons.desktop_windows_outlined),
                title: Text(translate('Display')),
                trailing: const Icon(Icons.chevron_right),
                onTap: widget.onDisplay),
          if (widget.onWatch != null)
            ListTile(
                leading: const Icon(Icons.monitor_outlined),
                title: Text(zh ? '观看模式' : 'Watch mode'),
                onTap: widget.onWatch),
          if (widget.onController != null)
            ListTile(
                leading: const Icon(Icons.touch_app_outlined),
                title: Text(widget.controller
                    ? (zh ? '操控模式' : 'Control mode')
                    : (zh ? '遥控器模式' : 'Controller mode')),
                onTap: widget.onController),
          if (widget.onMouse != null)
            ListTile(
                leading: const Icon(Icons.mouse_outlined),
                title: Text(zh ? '鼠标与手势' : translate('Mouse mode')),
                trailing: const Icon(Icons.chevron_right),
                onTap: widget.onMouse),
          if (widget.mobileActions != null) widget.mobileActions!,
          link(_MorePage.tools, Icons.work_outline_rounded),
          if (widget.controls.isNotEmpty)
            link(_MorePage.controls, Icons.settings_remote_outlined),
          if (!widget.autoPip) pip,
        ],
      ]),
    );
  }
}

class SessionPanel extends CustomAlertDialog {
  SessionPanel(
      {super.key,
      required String title,
      required this.onClose,
      required Widget child,
      Widget? titleTrailing,
      this.footer,
      this.onBack})
      : super(
          title: titleTrailing == null
              ? Text(title)
              : Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [Text(title), titleTrailing],
                ),
          content: child,
        );
  final VoidCallback onClose;
  final VoidCallback? onBack;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final inset = size.width < 340 ? 8.0 : 14.0;
    var drag = 0.0;
    return FocusScope(
        autofocus: true,
        onKeyEvent: (_, event) {
          if (event.logicalKey != LogicalKeyboardKey.escape) {
            return KeyEventResult.ignored;
          }
          if (event is KeyDownEvent) onClose();
          return KeyEventResult.handled;
        },
        child: Align(
            alignment: Alignment.bottomCenter,
            heightFactor: 1,
            child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth: 600,
                    maxHeight: size.height *
                        (footer != null && size.height < 500 ? .9 : .66)),
                child: Theme(
                    data: Theme.of(context).copyWith(
                        colorScheme: Theme.of(context).colorScheme.copyWith(
                            primary: iosAccent(context),
                            surface: iosCard(context)),
                        dividerColor: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withOpacity(.09),
                        listTileTheme: ListTileThemeData(
                          contentPadding: EdgeInsets.zero,
                          iconColor: iosAccent(context),
                          minLeadingWidth: 22,
                          horizontalTitleGap: 12,
                          titleTextStyle: TextStyle(
                              color: iosInk(context),
                              fontSize: 16,
                              fontWeight: FontWeight.w500),
                        ),
                        expansionTileTheme: ExpansionTileThemeData(
                          shape: const Border(),
                          collapsedShape: const Border(),
                          iconColor: iosAccent(context),
                          collapsedIconColor: Theme.of(context).hintColor,
                        )),
                    child: Material(
                        color: iosPaper(context),
                        clipBehavior: Clip.antiAlias,
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(24)),
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onVerticalDragStart:
                                  onBack == null ? null : (_) => drag = 0,
                              onVerticalDragUpdate: onBack == null
                                  ? null
                                  : (details) => drag += details.delta.dy,
                              onVerticalDragEnd: onBack == null
                                  ? null
                                  : (details) {
                                      if (drag > 40 ||
                                          (details.primaryVelocity ?? 0) >
                                              400) {
                                        onClose();
                                      }
                                    },
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                        width: 40,
                                        height: 4,
                                        margin: const EdgeInsets.only(top: 9),
                                        decoration: BoxDecoration(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurface
                                                .withOpacity(.2),
                                            borderRadius:
                                                BorderRadius.circular(4))),
                                    Row(children: [
                                      if (onBack != null)
                                        IconButton(
                                            onPressed: onBack,
                                            tooltip: MaterialLocalizations.of(
                                                    context)
                                                .backButtonTooltip,
                                            icon: const Icon(
                                                Icons
                                                    .arrow_back_ios_new_rounded,
                                                size: 18))
                                      else
                                        const SizedBox(width: 18),
                                      Expanded(
                                          child: DefaultTextStyle(
                                              style: TextStyle(
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onSurface,
                                                  fontSize: 19,
                                                  fontWeight: FontWeight.w600),
                                              child: title!)),
                                      IconButton(
                                          onPressed: onClose,
                                          tooltip:
                                              MaterialLocalizations.of(context)
                                                  .closeButtonTooltip,
                                          icon: CircleAvatar(
                                              radius: 15,
                                              backgroundColor: iosCard(context),
                                              child: Icon(
                                                  Icons.expand_more_rounded,
                                                  size: 22,
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onSurface)))
                                    ]),
                                  ])),
                          Flexible(
                            child: SafeArea(
                              top: false,
                              bottom: footer == null,
                              child: SingleChildScrollView(
                                padding: EdgeInsets.fromLTRB(
                                    inset, 0, inset, footer == null ? 12 : 0),
                                child: content,
                              ),
                            ),
                          ),
                          if (footer != null)
                            SafeArea(
                              top: false,
                              child: Padding(
                                padding:
                                    EdgeInsets.fromLTRB(inset, 8, inset, 0),
                                child: footer,
                              ),
                            ),
                        ]))))));
  }
}
