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
    final dark = Theme.of(context).brightness == Brightness.dark;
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
    final tint = dark ? Colors.white : const Color(0xff373b44);
    return AbsorbPointer(
      child: SafeArea(
        child: Padding(
          padding: switch (edge) {
            AxisDirection.left => const EdgeInsets.only(left: gap),
            AxisDirection.right => const EdgeInsets.only(right: gap),
            AxisDirection.up => const EdgeInsets.only(top: gap),
            AxisDirection.down => const EdgeInsets.only(bottom: gap),
          },
          child: Align(
            alignment: switch (edge) {
              AxisDirection.left => Alignment.centerLeft,
              AxisDirection.right => Alignment.centerRight,
              AxisDirection.up => Alignment.topCenter,
              AxisDirection.down => Alignment.bottomCenter,
            },
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Container(
                key: const ValueKey('voice-feedback'),
                width: width,
                height: 88,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color:
                      dark ? const Color(0xf2292c32) : const Color(0xf2f5f6fa),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: Colors.white38, width: .5),
                  boxShadow: const [
                    BoxShadow(
                        blurRadius: 16,
                        color: Colors.black26,
                        offset: Offset(0, 4))
                  ],
                ),
                child: Column(children: [
                  SizedBox(
                      height: 24,
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(hint,
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: tint)))),
                  if (!choosing && transcript != null)
                    ValueListenableBuilder<String>(
                      valueListenable: transcript!,
                      builder: (_, text, __) {
                        if (text.isEmpty) return const SizedBox.shrink();
                        final chars = text.characters;
                        return SizedBox(
                          height: 21,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              chars.length > 13 ? '…${chars.takeLast(13)}' : text,
                              maxLines: 1,
                              style: TextStyle(fontSize: 15, color: tint),
                            ),
                          ),
                        );
                      },
                    ),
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
                                  margin: const EdgeInsets.fromLTRB(3, 5, 3, 1),
                                  decoration: BoxDecoration(
                                      color: slide != choice
                                          ? tint.withOpacity(.06)
                                          : choice == VoiceSlide.discard
                                              ? const Color(0xffd74448)
                                              : const Color(0xff148264),
                                      borderRadius: BorderRadius.circular(16)),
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
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      for (var i = 0; i < _bars.length; i++)
                                        Container(
                                            width: 4,
                                            margin: const EdgeInsets.symmetric(
                                                horizontal: 2.5),
                                            height: 5 + value * _bars[i],
                                            decoration: BoxDecoration(
                                                color: Color.lerp(
                                                    const Color(0xff37b887),
                                                    const Color(0xff39b3cd),
                                                    i / (_bars.length - 1)),
                                                borderRadius:
                                                    BorderRadius.circular(3))),
                                    ]),
                              ),
                            )),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
