import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;

/// Use the same long-press recognizer on the Dock and the keyboard. The
/// original button stays mounted until release, even under the overlay.
class VoiceHold {
  const VoiceHold(
      {required this.start,
      required this.release,
      required this.cancel,
      required this.move});

  final VoidCallback start, release, cancel;
  final GestureLongPressMoveUpdateCallback move;

  Widget wrap(Widget child, {bool Function()? allowed}) => Listener(
        onPointerCancel: (_) => cancel(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: () {
            if (allowed == null || allowed()) start();
          },
          onLongPressMoveUpdate: move,
          onLongPressUp: release,
          child: child,
        ),
      );
}

enum VoiceSlide {
  listen,
  discard,
  edit;

  static VoiceSlide fromDrag(LongPressMoveUpdateDetails details, Size screen) {
    final delta = details.offsetFromOrigin;
    if (screen.width > screen.height) {
      // The landscape microphone is at the right edge, not at the split.
      if (delta.dx > -40 && delta.dy > -48) return listen;
      final split = screen.width - IosVoicePanel.widthFor(screen.width) / 2;
      return details.globalPosition.dx < split ? discard : edit;
    }
    if (delta.dy > -48) return listen;
    // A straight upward swipe cancels. Moving right across the split edits.
    return delta.dx > 12 ? edit : discard;
  }
}

/// Visual feedback only. The original Dock microphone keeps the pointer
/// throughout the gesture, even when the finger leaves the Dock.
class IosVoicePanel extends StatelessWidget {
  const IosVoicePanel({
    super.key,
    required this.slide,
    required this.level,
    required this.started,
    this.ended = false,
    this.live = true,
    required this.finishing,
  });

  static double widthFor(double available) =>
      available.clamp(0.0, 480.0).toDouble();
  static const _bars = [6, 11, 19, 9, 25, 14, 31, 17, 24, 8, 14, 10, 6];

  final VoiceSlide slide;
  final ValueListenable<double> level;
  final bool started, finishing, ended, live;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final dark = Theme.of(context).brightness == Brightness.dark;
    final choosing = !finishing && slide != VoiceSlide.listen;
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final instruction = live
        ? landscape
            ? (zh
                ? '松手完成 · 左滑选择撤回或编辑'
                : 'Release to finish · Slide left for options')
            : (zh
                ? '松手完成 · 上滑撤回或编辑'
                : 'Release to finish · Slide up for options')
        : (zh ? '松手编辑 · 滑动可撤回' : 'Release to edit · Slide to discard');
    final hint = finishing
        ? (zh ? '正在整理文字' : 'Finishing dictation')
        : choosing
            ? slide == VoiceSlide.discard
                ? (zh ? '松手撤回' : 'Release to discard')
                : (zh ? '松手编辑' : 'Release to edit')
            : ended
                ? (zh ? '听写已结束 · 请松手' : 'Dictation ended · Release now')
                : started
                    ? instruction
                    : (zh ? '正在启动听写' : 'Starting dictation');
    final tint = dark ? const Color(0xffc5c8ce) : const Color(0xff70737a);
    return AbsorbPointer(
      child: LayoutBuilder(builder: (context, bounds) {
        final width = widthFor(bounds.maxWidth);
        final height = (width * .85).clamp(0.0, bounds.maxHeight).toDouble();
        return Align(
            alignment:
                landscape ? Alignment.centerRight : Alignment.bottomCenter,
            child: SizedBox(
              width: width,
              height: height,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(36),
                child: CustomPaint(
                  painter: _VoiceBackground(
                      dark, choosing ? slide : VoiceSlide.listen),
                  child: Stack(alignment: Alignment.center, children: [
                    Align(
                      alignment: const Alignment(0, -.78),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(hint,
                              semanticsLabel: hint,
                              style: TextStyle(
                                  color: tint,
                                  fontSize: 16,
                                  fontWeight: choosing
                                      ? FontWeight.w600
                                      : FontWeight.w400)),
                        ),
                      ),
                    ),
                    if (choosing)
                      for (final choice in [
                        VoiceSlide.discard,
                        VoiceSlide.edit
                      ])
                        Align(
                          alignment: Alignment(
                              choice == VoiceSlide.discard ? -.63 : .63, .025),
                          child: Transform.rotate(
                            angle: choice == VoiceSlide.discard ? -.17 : .17,
                            child: Text(
                                choice == VoiceSlide.discard
                                    ? (zh ? '撤回' : 'Discard')
                                    : (zh ? '编辑' : 'Edit'),
                                style: TextStyle(
                                    letterSpacing: zh ? 4 : 0,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                    color: slide != choice
                                        ? tint
                                        : choice == VoiceSlide.discard
                                            ? const Color(0xffdf5354)
                                            : const Color(0xff2eae81))),
                          ),
                        )
                    else
                      Align(
                        alignment: const Alignment(0, -.22),
                        child: ValueListenableBuilder<double>(
                          valueListenable: level,
                          builder: (context, volume, _) =>
                              TweenAnimationBuilder<double>(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 95),
                            tween: Tween<double>(end: finishing ? 0.0 : volume),
                            builder: (_, value, __) => Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (var i = 0; i < _bars.length; i++)
                                  Container(
                                    width: 4.5,
                                    margin: const EdgeInsets.symmetric(
                                        horizontal: 3.2),
                                    height: 6 + value * _bars[i],
                                    decoration: BoxDecoration(
                                      color: Color.lerp(
                                          const Color(0xff57c394),
                                          const Color(0xff5bc7d1),
                                          i / (_bars.length - 1)),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (height > 155)
                      Align(
                        alignment: const Alignment(0, .72),
                        child:
                            Icon(Icons.mic_none_rounded, size: 29, color: tint),
                      ),
                  ]),
                ),
              ),
            ));
      }),
    );
  }
}

class _VoiceBackground extends CustomPainter {
  const _VoiceBackground(this.dark, this.slide);
  final bool dark;
  final VoiceSlide slide;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final box = Offset.zero & size;
    final base = dark ? const Color(0xff282d36) : const Color(0xffdedfe5);
    canvas.drawRect(box, Paint()..color = base);
    void glow(double x, Color color) {
      final area = Rect.fromCenter(
          center: Offset(x * w, h * .64), width: w * .96, height: h);
      canvas.drawRect(
          box,
          Paint()
            ..shader = RadialGradient(colors: [color, color.withOpacity(0)])
                .createShader(area));
    }

    glow(.5, const Color(0x6626b8f3));
    glow(
        slide == VoiceSlide.edit ? .77 : .23,
        slide == VoiceSlide.discard
            ? const Color(0x66f99089)
            : const Color(0x554ce2a7));
    if (slide != VoiceSlide.listen) {
      // Two curved, rounded targets on a common arc.
      for (final choice in [VoiceSlide.discard, VoiceSlide.edit]) {
        canvas.save();
        if (choice == VoiceSlide.edit) {
          canvas.translate(w, 0);
          canvas.scale(-1, 1);
        }
        final selected = choice == slide;
        final path = Path()
          ..moveTo(-.04 * w, .63 * h)
          ..quadraticBezierTo(.13 * w, .52 * h, .39 * w, .49 * h);
        canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = (selected ? .18 : .15) * h
              ..strokeCap = StrokeCap.round
              ..color = selected
                  ? Colors.white
                  : (dark ? Colors.white12 : Colors.white60));
        canvas.restore();
      }
    }
    final arc = Path()
      ..moveTo(0, h * .8)
      ..cubicTo(w * .19, h * .58, w * .81, h * .58, w, h * .8);
    final floor = Path.from(arc)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
        floor,
        Paint()
          ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(base, Colors.white, dark ? .1 : .62)!,
                base,
                base
              ],
              stops: const [
                0,
                .44,
                1
              ]).createShader(floor.getBounds()));
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = dark ? Colors.white24 : Colors.white70;
    canvas.drawPath(arc, line);
    canvas.drawRRect(
        RRect.fromRectAndRadius(box.deflate(.5), const Radius.circular(36)),
        line);
  }

  @override
  bool shouldRepaint(_VoiceBackground old) =>
      slide != old.slide || dark != old.dark;
}
