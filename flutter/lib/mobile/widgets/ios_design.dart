import 'package:flutter/material.dart';

// CrossDesk control metrics with the RustDesk iOS palette. See docs/ios-ui.md.
const iosConnectGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xff4279dc), Color(0xff2e5eba)]);
const iosCardRadius = 20.0;
const iosControlRadius = 12.0;
const iosControlHeight = 54.0;
const iosToolbarHeight = 44.0;
const iosKeyGap = 6.0;
const iosKeyRadius = 7.0;
TextStyle iosTitleStyle(BuildContext context) => TextStyle(
    fontSize: 20, fontWeight: FontWeight.w700, color: iosInk(context));

Color _adaptive(BuildContext context, int light, int dark) =>
    Color(Theme.of(context).brightness == Brightness.dark ? dark : light);

Color iosPaper(BuildContext context) =>
    _adaptive(context, 0xfff2f2f7, 0xff10171e);
Color iosCard(BuildContext context) =>
    _adaptive(context, 0xffffffff, 0xff1b252f);
Color iosField(BuildContext context) =>
    _adaptive(context, 0xfff2f2f7, 0xff25323f);
Color iosInk(BuildContext context) =>
    _adaptive(context, 0xff151518, 0xffedf3f8);
Color iosSecondary(BuildContext context) =>
    _adaptive(context, 0xff686870, 0xffafbdca);
Color iosAccent(BuildContext context) =>
    _adaptive(context, 0xff2267ca, 0xffa2c9e6);
Color iosPrimary(BuildContext context) =>
    _adaptive(context, 0xff3567c9, 0xff315675);
Color iosKeyboard(BuildContext context) =>
    _adaptive(context, 0xffd1d1d6, 0xff141d25);
Color iosCharacterKey(BuildContext context) =>
    _adaptive(context, 0xffffffff, 0xff3b4b5a);
Color iosSpecialKey(BuildContext context) =>
    _adaptive(context, 0xffaeaeb2, 0xff293846);
Color iosBadge(BuildContext context) =>
    _adaptive(context, 0xfff2f2f7, 0xff263543);
Color iosSeparator(BuildContext context) =>
    _adaptive(context, 0x1c3c3c43, 0xff324251);

LinearGradient iosPeerGradient(BuildContext context, String platform) =>
    LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: switch (platform) {
          'Windows' => [
              _adaptive(context, 0xff3262a7, 0xff476f91),
              _adaptive(context, 0xff477cc2, 0xff203e5b),
            ],
          'Linux' => const [Color(0xff507476), Color(0xff294851)],
          'Mac OS' || 'macOS' => const [Color(0xff646f83), Color(0xff343e54)],
          'iOS' => const [Color(0xff5b7690), Color(0xff374d68)],
          _ => const [Color(0xff647583), Color(0xff374957)],
        });
