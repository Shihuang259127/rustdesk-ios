import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;

/// Use the same long-press recognizer on the Dock and the keyboard. The
/// original button stays mounted until release, even under the overlay.
class VoiceHold {
  const VoiceHold(
      {this.onTap,
      required this.start,
      required this.release,
      required this.cancel,
      required this.move});

  final VoidCallback? onTap;
  final VoidCallback start, release, cancel;
  final GestureLongPressMoveUpdateCallback move;

  Widget wrap(Widget child, {bool Function()? allowed}) => Listener(
        onPointerCancel: (_) => cancel(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap == null
              ? null
              : () {
                  if (allowed == null || allowed()) onTap!();
                },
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

  static VoiceSlide fromDrag(LongPressMoveUpdateDetails details, Size screen,
      {double rightInset = 0, double leftInset = 0, AxisDirection? dockEdge}) {
    final delta = details.offsetFromOrigin;
    if (dockEdge != null) {
      final inward = switch (dockEdge) {
        AxisDirection.left => delta.dx,
        AxisDirection.right => -delta.dx,
        AxisDirection.up => delta.dy,
        AxisDirection.down => -delta.dy,
      };
      if (inward < 40) return listen;
      final center = (screen.width + leftInset - rightInset) / 2;
      final split = switch (dockEdge) {
        AxisDirection.left =>
          leftInset + IosVoicePanel.gap + IosVoicePanel.width / 2,
        AxisDirection.right => screen.width -
            rightInset -
            IosVoicePanel.gap -
            IosVoicePanel.width / 2,
        _ => center,
      };
      return details.globalPosition.dx < split ? discard : edit;
    }
    if (screen.width > screen.height) {
      // The landscape microphone is at the right edge, not at the split.
      if (delta.dx > -40 && delta.dy > -48) return listen;
      final split = screen.width -
          rightInset -
          IosVoicePanel.gap -
          IosVoicePanel.width / 2;
      return details.globalPosition.dx < split ? discard : edit;
    }
    if (delta.dy > -48) return listen;
    // A straight upward swipe cancels. Moving right across the split edits.
    return delta.dx > 12 ? edit : discard;
  }
}

const voiceTextStyle = TextStyle(
  color: Colors.white,
  fontSize: 21,
  fontWeight: FontWeight.w500,
  height: 1.36,
  shadows: [Shadow(color: Colors.black54, blurRadius: 4, offset: Offset(0, 1))],
);

/// Fade across the entire screen, keeping even a long draft over a dark base.
class VoiceFade extends StatelessWidget {
  const VoiceFade({super.key, required this.fade, required this.child});

  final double fade;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(children: [
        Positioned.fill(child: LayoutBuilder(builder: (_, bounds) {
          final start = fade / bounds.maxHeight.clamp(fade, double.infinity);
          return DecoratedBox(
              decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0, start * .32, start * .75, start, 1],
              colors: const [
                Color(0x00080e16),
                Color(0x20080e16),
                Color(0x92080e16),
                Color(0xc4080e16),
                Color(0xf3080e16)
              ],
            ),
          ));
        })),
        Padding(padding: EdgeInsets.only(top: fade), child: child),
      ]);
}

/// Visual feedback only. The original Dock microphone keeps the pointer
/// throughout the gesture, even when the finger leaves the Dock.
class IosVoicePanel extends StatelessWidget {
  const IosVoicePanel({
    super.key,
    required this.slide,
    this.dockEdge,
    required this.level,
    this.transcript,
    required this.started,
    this.ended = false,
    this.live = true,
    required this.finishing,
  });

  static const width = 240.0, gap = 76.0;
  static const _bars = [6, 11, 19, 9, 25, 14, 31, 17, 24, 8, 14, 10, 6];

  final VoiceSlide slide;
  final AxisDirection? dockEdge;
  final ValueListenable<double> level;
  final ValueListenable<String>? transcript;
  final bool started, finishing, ended, live;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final choosing = !finishing && slide != VoiceSlide.listen;
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final edge =
        dockEdge ?? (landscape ? AxisDirection.right : AxisDirection.down);
    final instruction = live
        ? dockEdge != null
            ? (zh
                ? '松手完成 · 向屏幕内滑动撤回或编辑'
                : 'Release to finish · Slide inward for options')
            : landscape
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
    const tint = Colors.white;
    final bottom = edge == AxisDirection.down ? gap : 0.0;
    return AbsorbPointer(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: VoiceFade(
          fade: MediaQuery.sizeOf(context).height < 360 ? 28 : 76,
          child: SafeArea(
            top: false,
            minimum: EdgeInsets.only(
              left: edge == AxisDirection.left ? gap : 0,
              right: edge == AxisDirection.right ? gap : 0,
              bottom: bottom + MediaQuery.paddingOf(context).bottom,
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (transcript case final current?)
                ValueListenableBuilder<String>(
                  valueListenable: current,
                  builder: (context, text, _) {
                    if (text.isEmpty) return const SizedBox.shrink();
                    return ConstrainedBox(
                      constraints: BoxConstraints(
                          maxWidth: 680,
                          maxHeight: MediaQuery.sizeOf(context).height < 360
                              ? 54
                              : 86),
                      child: SingleChildScrollView(
                        reverse: true,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Text(text,
                              style: voiceTextStyle,
                              textAlign: TextAlign.center),
                        ),
                      ),
                    );
                  },
                ),
              Align(
                alignment: switch (edge) {
                  AxisDirection.left => Alignment.centerLeft,
                  AxisDirection.right => Alignment.centerRight,
                  _ => Alignment.center,
                },
                child: SizedBox(
                  key: const ValueKey('voice-feedback'),
                  width: width,
                  height: 88,
                  child: Column(children: [
                    SizedBox(
                        height: 36,
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(hint,
                                style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.white70)))),
                    Expanded(
                        child: choosing
                            ? Row(children: [
                                for (final choice in [
                                  VoiceSlide.discard,
                                  VoiceSlide.edit
                                ])
                                  Expanded(
                                      child: Container(
                                    alignment: Alignment.center,
                                    margin:
                                        const EdgeInsets.fromLTRB(3, 5, 3, 1),
                                    decoration: BoxDecoration(
                                        color: slide != choice
                                            ? tint.withOpacity(.06)
                                            : choice == VoiceSlide.discard
                                                ? const Color(0xffd74448)
                                                : const Color(0xff148264),
                                        borderRadius:
                                            BorderRadius.circular(16)),
                                    child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                            choice == VoiceSlide.discard
                                                ? (zh ? '撤回' : 'Discard')
                                                : (zh ? '编辑' : 'Edit'),
                                            style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w600,
                                                color: slide == choice
                                                    ? Colors.white
                                                    : tint))),
                                  ))
                              ])
                            : ValueListenableBuilder<double>(
                                valueListenable: level,
                                builder: (context, volume, _) =>
                                    TweenAnimationBuilder<double>(
                                  duration:
                                      MediaQuery.disableAnimationsOf(context)
                                          ? Duration.zero
                                          : const Duration(milliseconds: 95),
                                  tween: Tween<double>(
                                      end: finishing ? 0.0 : volume),
                                  builder: (_, value, __) => Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        for (var i = 0; i < _bars.length; i++)
                                          Container(
                                              width: 4,
                                              margin:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 2.5),
                                              height: 5 + value * _bars[i],
                                              decoration: BoxDecoration(
                                                  color: Color.lerp(
                                                      const Color(0xff37b887),
                                                      const Color(0xff39b3cd),
                                                      i / (_bars.length - 1)),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          3))),
                                      ]),
                                ),
                              )),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
