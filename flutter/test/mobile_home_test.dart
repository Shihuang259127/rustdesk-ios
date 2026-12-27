import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/mobile/pages/home_page.dart';
import 'package:flutter_hbb/mobile/widgets/ios_session_keyboard.dart';
import 'package:flutter_hbb/mobile/widgets/session_actions.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show GetMaterialApp;
import 'package:provider/provider.dart';

class _OutgoingClient extends Fake implements RustdeskImpl {
  @override
  Future<bool> mainIsUsingPublicServer({dynamic hint}) async => false;
  @override
  String mainResolveAvatarUrl({required String avatar, dynamic hint}) => '';
  @override
  String mainGetUserDefaultOption({required String key, dynamic hint}) =>
      defaults[key] ?? '';
  final defaults = <String, String>{};
  final local = <String, String>{};
  @override
  Future<void> mainSetUserDefaultOption(
      {required String key, required String value, dynamic hint}) async {
    defaults[key] = value;
  }

  @override
  String mainSupportedHwdecodings({dynamic hint}) =>
      '{"h264":true,"h265":true}';
  @override
  Future<void> mainLoadFavPeers({dynamic hint}) async {}
  @override
  Future<String> mainGetFingerprint({dynamic hint}) async => '';
  @override
  Future<String> mainGetBuildDate({dynamic hint}) async => '';
  @override
  Future<String> mainGetMyId({dynamic hint}) async => '';
  @override
  bool mainHasValid2FaSync({dynamic hint}) => false;
  @override
  bool mainHasValidBotSync({dynamic hint}) => false;
  @override
  Future<void> mainSetLocalOption(
      {required String key, required String value, dynamic hint}) async {
    local[key] = value;
  }

  @override
  bool isOutgoingOnly({dynamic hint}) => true;
  @override
  bool isDisableAb({dynamic hint}) => false;
  @override
  bool isDisableAccount({dynamic hint}) => false;
  @override
  Future<void> queryOnlines({required List<String> ids, dynamic hint}) async {}
  @override
  String mainGetOptionSync({required String key, dynamic hint}) => '';
  @override
  bool isDisableGroupPanel({dynamic hint}) => false;
  @override
  bool mainIsOptionFixed({required String key, dynamic hint}) => false;
  @override
  String mainGetLocalOption({required String key, dynamic hint}) =>
      local[key] ?? '';
  @override
  Future<void> mainChangeTheme({required String dark, dynamic hint}) async {}
  @override
  String getLocalFlutterOption({required String k, dynamic hint}) =>
      k == kOptionPeerTabVisible ? '[true,true,true,true,true]' : '';
  @override
  Future<void> setLocalFlutterOption(
      {required String k, required String v, dynamic hint}) async {}
  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
  @override
  bool isIncomingOnly({dynamic hint}) => false;
  @override
  bool isCustomClient({dynamic hint}) => false;
  @override
  bool isDisableSettings({dynamic hint}) => false;
  @override
  String mainGetAppNameSync({dynamic hint}) => 'RustDesk';
  @override
  String mainGetBuildinOption({required String key, dynamic hint}) => '';
  @override
  Future<String> mainGetLastRemoteId({dynamic hint}) async => '123456789';
  @override
  Future<void> mainLoadRecentPeers({dynamic hint}) async {}
  @override
  Future<void> mainDiscover({dynamic hint}) async {}
  @override
  Future<void> mainLoadLanPeers({dynamic hint}) async {}
}

class _KeyboardInput extends Fake implements InputModel {
  final sent = <String>[];
  @override
  bool ctrl = false;
  @override
  bool command = false;
  @override
  bool alt = false;
  @override
  bool shift = false;
  @override
  void inputKey(String name, {bool? down, bool? press}) => sent.add(name);
}

void main() {
  testWidgets(
      'iOS keyboard switches surfaces and checks authorization for every key',
      (tester) async {
    final input = _KeyboardInput();
    platformFFI.setBindingForTesting(_OutgoingClient());
    final config = SessionActions();
    KeyboardPanel? panel = KeyboardPanel.system;
    var allowed = true;
    var edited = false;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
                builder: (context, rebuild) => IosSessionKeyboard(
                    panel: panel,
                    pinned: false,
                    onPin: () {},
                    canSend: () => allowed,
                    input: input,
                    actions: config,
                    onPanel: (next) => rebuild(() => panel = next),
                    onChord: input.sent.add,
                    onPrompt: (key) => input.sent.add(key),
                    peerPlatform: 'Windows',
                    isMac: false,
                    extended: true,
                    onAction: (a, i) => edited = a == QuickAction.settings)))));
    await tester.tap(find.text('Esc'));
    expect(input.sent, ['VK_ESCAPE']);
    await tester.tap(find.text('PC keyboard'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ctrl'));
    await tester.pump();
    expect(input.ctrl, isTrue);
    await tester.tap(find.text('A'));
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    for (final code in ['C', 'V', 'X', 'A', 'Z', 'S']) {
      final shortcut = find.text('Ctrl + $code');
      expect(shortcut.hitTestable(), findsOneWidget);
      await tester.tap(shortcut);
    }
    expect(input.sent,
        ['VK_ESCAPE', 'a', 'VK_C', 'VK_V', 'VK_X', 'VK_A', 'VK_Z', 'VK_S']);
    final manage = find.text('Configure shortcuts...');
    final footer = tester.getCenter(manage);
    await tester.tap(find.text('Keys'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 5'), findsOneWidget);
    expect(tester.getCenter(manage).dy, footer.dy);
    for (final label in [
      'Esc',
      'Tab',
      'Enter',
      'Backspace',
      'Delete',
      'Home'
    ]) {
      await tester.tap(find.text(label).first);
    }
    expect(input.sent.skip(8), [
      'VK_ESCAPE',
      'VK_TAB',
      'VK_RETURN',
      'VK_BACK',
      'VK_DELETE',
      'VK_HOME'
    ]);
    final next = find.byIcon(Icons.arrow_forward_ios_rounded);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('2 / 5'), findsOneWidget);
    await tester.tap(find.text('PageDown').first);
    expect(input.sent.last, 'VK_NEXT');
    await tester.drag(find.byType(PageView), const Offset(-270, 0));
    await tester.pumpAndSettle();
    expect(find.text('3 / 5'), findsOneWidget);
    await tester.tap(find.text('F1').first);
    expect(input.sent.last, 'VK_F1');
    for (var i = 0; i < 2; i++) {
      await tester.tap(next);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('F12').first);
    expect(input.sent.last, 'VK_F12');
    expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(
                IconButton, Icons.arrow_forward_ios_rounded))
            .onPressed,
        isNull);
    await tester.tap(find.text('System'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(manage).dy, footer.dy);
    await tester.tap(find.text('Win + D'));
    expect(input.sent.last, 'Win + D');
    expect(find.text('Ctrl + Alt + Del'), findsNothing);
    await tester.tap(find.text('My shortcuts'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(manage).dy, footer.dy);
    await tester.tap(manage);
    expect(edited, isTrue);
    allowed = false;
    await tester.tap(find.text('System'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alt + Tab'));
    expect(input.sent.last, 'Win + D');
    expect(input.sent.length, 18);
    await tester.tap(find.byIcon(Icons.keyboard_hide_outlined));
    await tester.pump();
    expect(panel, isNull);
  });
  testWidgets(
      'compact keyboard keeps both ends of the strip and the Mac shortcuts visible in dark mode',
      (tester) async {
    platformFFI.setBindingForTesting(_OutgoingClient());
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    final input = _KeyboardInput();
    final actions = SessionActions();
    KeyboardPanel? panel = KeyboardPanel.system;
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
            body: StatefulBuilder(
                builder: (_, update) => IosSessionKeyboard(
                    panel: panel,
                    pinned: false,
                    onPin: () {},
                    canSend: () => true,
                    input: input,
                    actions: actions,
                    peerPlatform: 'Mac OS',
                    isMac: true,
                    extended: false,
                    onPanel: (next) => update(() => panel = next),
                    onChord: input.sent.add,
                    onPrompt: input.sent.add,
                    onAction: (_, __) {})))));
    expect(find.text('PC keyboard').hitTestable(), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_hide_outlined).hitTestable(),
        findsOneWidget);
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cmd + Z'));
    expect(input.sent, ['VK_Z']);
    await tester.tap(find.text('System'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cmd + Space'));
    expect(input.sent.last, 'Cmd + Space');
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    expect(panel, KeyboardPanel.system);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile home renders and can clear last ID', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('uni_links/events'), (call) async => null);
    isTest = true;
    isMobile = true;
    stateGlobal.isPortrait.value = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final api = _OutgoingClient();
    platformFFI.setBindingForTesting(api);
    await initGlobalFFI();
    await tester.pumpWidget(GetMaterialApp(
      theme: MyTheme.lightTheme,
      darkTheme: MyTheme.darkTheme,
      themeMode: MyTheme.getThemeModePreference(),
      home: MultiProvider(providers: [
        ChangeNotifierProvider.value(value: gFFI.peerTabModel),
        ChangeNotifierProvider.value(value: gFFI.ffiModel),
      ], child: HomePage()),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byIcon(Icons.cancel), findsOneWidget);
    await tester.tap(find.byIcon(Icons.cancel));
    await tester.pump();
    expect(find.byIcon(Icons.cancel), findsNothing);
    expect(find.byType(BottomNavigationBar), findsNothing);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(api.defaults[kOptionViewOnly], 'Y');
    await tester.tap(find.byIcon(Icons.unfold_more_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discovered').last);
    await tester.pumpAndSettle();
    expect(find.text('Discovered'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('ID/Relay Server'), findsOneWidget);
    // The iOS widget variant still uses the host platform's settings bridge.
    final previousDesktopType = desktopType;
    if (isDesktop) desktopType = DesktopType.main;
    addTearDown(() => desktopType = previousDesktopType);
    expect(find.text('Follow System').hitTestable(), findsOneWidget);
    for (final mode in [ThemeMode.dark, ThemeMode.light, ThemeMode.system]) {
      final name = switch (mode) {
        ThemeMode.dark => 'Dark',
        ThemeMode.light => 'Light',
        ThemeMode.system => 'Follow System',
      };
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      expect(MyTheme.getThemeModePreference(), mode);
      expect(Theme.of(tester.element(find.text('Theme'))).brightness,
          mode == ThemeMode.dark ? Brightness.dark : Brightness.light);
    }
    final pip = find.byIcon(Icons.picture_in_picture_alt_outlined);
    final toggle = find.descendant(
        of: find.ancestor(of: pip, matching: find.byType(Row)).first,
        matching: find.byType(CupertinoSwitch));
    expect(tester.widget<CupertinoSwitch>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(SessionActions(api.local[SessionActions.option]!).autoPip, isFalse);
    await tester.tap(find.text('P2P'));
    await tester.pumpAndSettle();
    for (final name in [
      'Enable TCP hole punching',
      'Enable UDP hole punching',
      'Enable IPv6 P2P connection',
      'Enable WebRTC P2P connection'
    ]) {
      expect(find.text(name), findsOneWidget);
    }
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Keyboard shortcuts'), findsOneWidget);
    expect(tester.widget<CupertinoSwitch>(toggle).value, isFalse);
    await tester.tap(find.text('Display Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Default View Style'), findsOneWidget);
    expect(find.text('Default Codec'), findsOneWidget);
    expect(find.text('View Mode'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_ios));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Display Settings'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('About').hitTestable(), findsOneWidget);
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    expect(find.text('Privacy Statement'), findsOneWidget);
    expect(find.text('Build Date'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
