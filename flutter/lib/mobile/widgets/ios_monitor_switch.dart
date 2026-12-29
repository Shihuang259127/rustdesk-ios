import 'package:flutter/material.dart';

class IosMonitorSwitch extends StatelessWidget {
  const IosMonitorSwitch(
      {super.key,
      required this.count,
      required this.current,
      required this.onSelect,
      required this.color});
  final int count, current;
  final ValueChanged<int> onSelect;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (count < 2 || current < 0 || current >= count) {
      return const SizedBox.shrink();
    }
    return Material(
      color: const Color(0xA6222226),
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < count; i++)
            Semantics(
                selected: i == current,
                button: true,
                child: InkWell(
                    onTap: i == current ? null : () => onSelect(i),
                    child: SizedBox.square(
                        dimension: 44,
                        child: Center(
                            child: CircleAvatar(
                          radius: 16,
                          backgroundColor:
                              i == current ? color : Colors.transparent,
                          child: Text('${i + 1}',
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 15)),
                        ))))),
        ]),
      ),
    );
  }
}
