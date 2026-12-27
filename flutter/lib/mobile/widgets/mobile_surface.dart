import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../common.dart';
import 'ios_design.dart';
export 'ios_design.dart';

bool get iosLayout =>
    isMobile && !isWeb && defaultTargetPlatform == TargetPlatform.iOS;

class ConnectionPanel extends StatelessWidget {
  const ConnectionPanel(
      {super.key,
      required this.title,
      required this.field,
      required this.clear,
      required this.connectLabel,
      required this.onConnect,
      this.trailing});
  final String title, connectLabel;
  final Widget field, clear;
  final Widget? trailing;
  final VoidCallback? onConnect;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).height < 500 ||
        MediaQuery.viewInsetsOf(context).bottom > 0;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final narrow = MediaQuery.sizeOf(context).width < 375;
    final fieldRadius = BorderRadius.circular(iosControlRadius);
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
            Row(children: [
              Expanded(
                  child: Container(
                height: iosControlHeight,
                padding: EdgeInsetsDirectional.only(start: narrow ? 8 : 15),
                decoration: BoxDecoration(
                    color: iosField(context),
                    borderRadius: fieldRadius,
                    border:
                        Border.all(color: iosSeparator(context), width: .75)),
                child: Row(children: [Expanded(child: field), clear]),
              )),
              const SizedBox(width: 10),
              Tooltip(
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
                        height: iosControlHeight,
                        child: TextButton(
                          style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                              disabledForegroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                  borderRadius: fieldRadius)),
                          onPressed: onConnect,
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(connectLabel,
                                  maxLines: 1,
                                  style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold))),
                        ),
                      ),
                    ),
                  )),
            ]),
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

class SessionDock extends StatelessWidget {
  const SessionDock({super.key, required this.actions, this.beforeTap});
  final VoidCallback? beforeTap;
  final List<({IconData icon, String label, VoidCallback onTap})> actions;

  @override
  Widget build(BuildContext context) => Material(
      color: iosCard(context),
      child: SafeArea(
          top: false,
          child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 580),
                  child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(children: [
                        for (final action in actions)
                          Expanded(
                              child: Tooltip(
                                  message: action.label,
                                  child: InkWell(
                                      borderRadius: BorderRadius.circular(16),
                                      onTap: () {
                                        beforeTap?.call();
                                        action.onTap();
                                      },
                                      child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 11, horizontal: 3),
                                          child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(action.icon,
                                                    size: 24,
                                                    color: iosAccent(context)),
                                                const SizedBox(height: 4),
                                                FittedBox(
                                                    fit: BoxFit.scaleDown,
                                                    child: Text(action.label,
                                                        maxLines: 1,
                                                        style: TextStyle(
                                                            fontWeight:
                                                                FontWeight.w500,
                                                            fontSize: 12,
                                                            color: iosInk(
                                                                context))))
                                              ]))))),
                      ]))))));
}

class SessionPanel extends CustomAlertDialog {
  SessionPanel(
      {super.key,
      required String title,
      required this.onClose,
      required Widget child,
      this.onBack})
      : super(title: Text(title), content: child);
  final VoidCallback onClose;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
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
                    maxHeight: MediaQuery.sizeOf(context).height * .66),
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
                          Container(
                              width: 40,
                              height: 4,
                              margin: const EdgeInsets.only(top: 9),
                              decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface
                                      .withOpacity(.2),
                                  borderRadius: BorderRadius.circular(4))),
                          Row(children: [
                            if (onBack != null)
                              IconButton(
                                  onPressed: onBack,
                                  icon: const Icon(
                                      Icons.arrow_back_ios_new_rounded,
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
                                tooltip: MaterialLocalizations.of(context)
                                    .closeButtonTooltip,
                                icon: CircleAvatar(
                                    radius: 15,
                                    backgroundColor: iosCard(context),
                                    child: Icon(Icons.expand_more_rounded,
                                        size: 22,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurface)))
                          ]),
                          Flexible(
                              child: SafeArea(
                                  top: false,
                                  child: SingleChildScrollView(
                                      padding:
                                          MediaQuery.sizeOf(context).width < 340
                                              ? const EdgeInsets.fromLTRB(
                                                  8, 0, 8, 12)
                                              : const EdgeInsets.fromLTRB(
                                                  14, 0, 14, 12),
                                      child: content)))
                        ]))))));
  }
}
