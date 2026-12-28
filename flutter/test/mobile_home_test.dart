import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/autocomplete.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/mobile/pages/home_page.dart';
import 'package:flutter_hbb/mobile/widgets/ios_session_keyboard.dart';
import 'package:flutter_hbb/mobile/widgets/ios_voice_panel.dart';
import 'package:flutter_hbb/mobile/widgets/ios_remote_text.dart';
import 'package:flutter_hbb/mobile/widgets/ios_shortcuts.dart';
import 'package:flutter_hbb/mobile/widgets/ios_shortcut_manager.dart';
import 'package:flutter_hbb/mobile/widgets/mobile_surface.dart';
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
  for (final automatic in [true, false]) {
    testWidgets('More offers manual PiP once with auto PiP $automatic',
        (tester) async {
      platformFFI.setBindingForTesting(_OutgoingClient());
      var opened = 0;
      var display = 0, mouse = 0;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SessionMorePanel(
        onDisplay: () => display++,
        onMouse: () => mouse++,
        controls: const [Text('Lock PC')],
        tools: const [Text('Chat'), Text('Note')],
        autoPip: automatic,
        onPip: () => opened++,
        onHideToolbar: () {},
        onDisconnect: () {},
        onClose: () {},
      ))));
      await tester.tap(find.text('Display'));
      await tester.tap(find.text('Mouse mode'));
      expect([display, mouse], [1, 1]);
      final pip = find.byIcon(Icons.picture_in_picture_alt_outlined);
      expect(find.text('Chat'), findsNothing);
      expect(find.text('Disconnect'), findsOneWidget);
      expect(pip, automatic ? findsNothing : findsOneWidget);
      if (!automatic) await tester.tap(pip);
      await tester.tap(find.text('Session tools'));
      await tester.pumpAndSettle();
      expect(find.text('Chat'), findsOneWidget);
      expect(find.text('Note'), findsOneWidget);
      expect(find.text('Disconnect'), findsNothing);
      expect(pip, automatic ? findsOneWidget : findsNothing);
      if (automatic) await tester.tap(pip);
      expect(opened, 1);
      await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Control Actions'));
      await tester.pumpAndSettle();
      expect(find.text('Lock PC'), findsOneWidget);
      expect(find.text('Chat'), findsNothing);
      expect(pip, findsNothing);
    });
  }

  test(
      'iOS sends only committed text, including partial and range-only commits',
      () {
    final edits = <(int, String)>[];
    final editor = IosRemoteTextController((n, s) => edits.add((n, s)));
    addTearDown(editor.dispose);
    final marker = editor.text;
    void change(String text, [int? start]) {
      editor.value = TextEditingValue(
          text: marker + text,
          composing: start == null
              ? TextRange.empty
              : TextRange(
                  start: marker.length + start,
                  end: marker.length + text.length));
    }

    change('n', 0);
    change('nihao', 0);
    expect(edits, isEmpty);
    change('你hao', 1);
    change('你好', 1);
    change('你好');
    change('你好', 0);
    change('你好');
    expect(edits, [(0, '你'), (0, '好')]);
    change('你好1');
    change('你好1👩‍💻');
    change('你好1');
    expect(edits.skip(2), [(0, '1'), (0, '👩‍💻'), (1, '')]);
    editor.reset();
    change('ni', 0);
    change('');
    change('输入');
    expect(edits.skip(5), [(0, '输入')]);
  });

  test('iOS backspace and editor reset cannot replay a previous connection',
      () {
    final edits = <(int, String)>[];
    final editor = IosRemoteTextController((n, s) => edits.add((n, s)));
    addTearDown(editor.dispose);
    final marker = editor.text;
    editor.text = '';
    expect(editor.text, marker);
    editor.text = 'a';
    editor.text = 'ab';
    editor.text = 'ac';
    editor.reset();
    editor.text = marker + '新';
    expect(edits, [(1, ''), (0, 'a'), (0, 'b'), (1, 'c'), (0, '新')]);
    edits.clear();
    editor.text = '';
    editor.text = marker + '换输入法';
    editor.text = '';
    editor.text = 'b';
    editor.text = '';
    expect(edits, [(0, '换输入法'), (0, 'b'), (1, '')]);
  });

  test(
      'iOS pins and existing combinations survive reload, isolated by platform',
      () {
    final book = IosShortcuts('', ['Ctrl + Shift + P', 'Ctrl + V', 'Win + S']);
    book.setPins('Windows', ['legacy-Windows-0', 'Tab', 'Tab']);
    final restored = IosShortcuts(book.encode());
    expect(restored.pins('Windows'), ['legacy-Windows-0', 'Tab']);
    expect(restored.pins('Mac OS').first, 'Esc');
    expect(
        restored.save(
            from: 'Windows',
            platform: 'Windows',
            name: 'Duplicate',
            chord: 'Shift + Ctrl + P',
            pin: false,
            zh: false),
        isNotNull);
    expect(
        restored.save(
            from: 'Windows',
            platform: 'Windows',
            name: 'Reserved',
            chord: 'Ctrl + Alt + Delete',
            pin: true,
            zh: false),
        isNotNull);
    restored.remove('Windows', 'legacy-Windows-0');
    expect(restored.pins('Windows'), ['Tab']);
    expect(Chord.parse('Ctrl + PageDown')!.key, 'VK_NEXT');
    expect(Chord.parse('Insert')!.key, 'VK_INSERT');
  });

  testWidgets(
      'manage from the keyboard, reorder and save a named local shortcut',
      (t) async {
    platformFFI.setBindingForTesting(_OutgoingClient());
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    final book = IosShortcuts();
    await t.pumpWidget(MaterialApp(
        home: IosShortcutManager(book: book, platform: 'Windows', sas: false)));
    expect(find.text('Manage shortcuts'), findsOneWidget);
    await t.tap(find.byTooltip('Move up').at(1));
    await t.pumpAndSettle();
    expect(book.pins('Windows').first, 'Tab');
    await t.tap(find.text('Remove').first);
    await t.pumpAndSettle();
    expect(book.pins('Windows').contains('Tab'), isFalse);
    await t.tap(find.byTooltip('Add to toolbar').first);
    await t.pumpAndSettle();
    expect(book.pins('Windows').last, 'cut');
    await t.tap(find.text('New'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), 'Save copy');
    await t.tap(find.text('Shift'));
    await t.pumpAndSettle();
    expect(find.text('Ctrl + Shift + S'), findsOneWidget);
    await t.tap(find.widgetWithText(TextButton, 'Save'));
    await t.pumpAndSettle();
    final stored = IosShortcuts(book.encode());
    final saved =
        stored.items(t.element(find.text('New')), 'Windows', sas: false).last;
    expect(saved.name, 'Save copy');
    expect(saved.chord, 'Ctrl + Shift + S');
    expect(stored.pins('Windows').last, saved.id);
    expect(stored.pins('Mac OS').contains(saved.id), isFalse);
    expect(
        stored.save(
            from: 'Windows',
            platform: 'Windows',
            id: saved.id,
            name: 'Run',
            chord: 'Alt + F2',
            pin: true,
            zh: false),
        isNull);
    expect(stored.pins('Windows').last, saved.id);
    stored.remove('Windows', saved.id);
    expect(stored.pins('Windows').contains(saved.id), isFalse);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'native and custom keyboards share one dock throughout the IME animation',
      (t) async {
    platformFFI.setBindingForTesting(_OutgoingClient());
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    final input = _KeyboardInput();
    final book = IosShortcuts();
    book.save(
        from: 'Windows',
        platform: 'Windows',
        name: 'Run',
        chord: 'Alt + F2',
        pin: true,
        zh: false);
    book.setPins('Windows', [book.pins('Windows').last, 'Tab']);
    KeyboardPanel? mode = KeyboardPanel.system;
    t.view.viewInsets = const FakeViewPadding(bottom: 336);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            resizeToAvoidBottomInset: false,
            body: Column(children: [
              const Spacer(),
              StatefulBuilder(
                  builder: (ctx, rebuild) => IosSessionKeyboard(
                      panel: mode,
                      pinned: false,
                      onPin: () {},
                      canSend: () => true,
                      input: input,
                      shortcuts: book,
                      onPanel: (next) => rebuild(() => mode = next),
                      onChord: input.sent.add,
                      onPrompt: input.sent.add,
                      peerPlatform: 'Windows',
                      isMac: false,
                      extended: true,
                      onAction: (_, __) {}))
            ]))));
    final dock = find.byType(IosSessionKeyboard);
    final top = t.getTopLeft(dock).dy;
    expect(t.getSize(dock).height, 380);
    await t.tap(find.text('Run'));
    expect(input.sent, ['Alt + F2']);
    await t.tap(find.text('PC keyboard'));
    await t.pump();
    expect(find.text('A'), findsOneWidget);
    expect(t.getTopLeft(dock).dy, top);
    for (final inset in [184.0, 0.0]) {
      t.view.viewInsets = FakeViewPadding(bottom: inset);
      await t.pump();
      expect(t.getTopLeft(dock).dy, top);
    }
    await t.tap(find.byIcon(Icons.more_horiz_rounded));
    await t.pump();
    expect(t.getTopLeft(dock).dy, top);
    await t.tap(find.text('System keyboard'));
    await t.pump();
    expect(find.text('Common'), findsOneWidget);
    for (final inset in [60.0, 240.0, 336.0]) {
      t.view.viewInsets = FakeViewPadding(bottom: inset);
      await t.pump(const Duration(milliseconds: 40));
      expect(t.getTopLeft(dock).dy, top);
    }
    expect(find.text('Common'), findsNothing);
    expect(find.text('Run').hitTestable(), findsOneWidget);
    // Returning after the previous PageView was removed must not show its old page number.
    await t.tap(find.byIcon(Icons.more_horiz_rounded));
    await t.pump();
    t.view.resetViewInsets();
    await t.pump();
    await t.tap(find.text('Keys'));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.arrow_forward_ios_rounded));
    await t.pumpAndSettle();
    expect(find.text('2 / 5'), findsOneWidget);
    await t.tap(find.text('System keyboard'));
    await t.pump();
    t.view.viewInsets = const FakeViewPadding(bottom: 336);
    await t.pump();
    await t.tap(find.byIcon(Icons.more_horiz_rounded));
    await t.pump();
    expect(find.text('1 / 5'), findsOneWidget);
    expect(find.text('Esc').first.hitTestable(), findsOneWidget);
    await t.tap(find.text('System keyboard'));
    await t.pump();
    await t.tap(find.text('PC keyboard'));
    await t.pump();
    t.view.resetViewInsets();
    await t.pump();
    await t.tap(find.text('System keyboard'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(t.getSize(dock).height, 44);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'iOS keyboard switches surfaces and checks authorization for every key',
      (tester) async {
    final input = _KeyboardInput();
    platformFFI.setBindingForTesting(_OutgoingClient());
    final config = IosShortcuts();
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
                    shortcuts: config,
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
    final rightEdge = tester.getTopRight(find.byType(SessionSegments)).dx;
    await tester.tap(find.text('Keys'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 5'), findsOneWidget);
    expect(tester.getTopRight(manage).dx, closeTo(rightEdge, 0.5));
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
    expect(tester.getTopRight(manage).dx, closeTo(rightEdge, 0.5));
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
    final actions = IosShortcuts();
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
                    shortcuts: actions,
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

  testWidgets(
      'right keyboard shares shortcuts, respects permissions and switches to the bottom IME',
      (t) async {
    platformFFI.setBindingForTesting(_OutgoingClient());
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(667, 320);
    addTearDown(t.view.reset);
    final input = _KeyboardInput();
    final book = IosShortcuts();
    bool allowed = true;
    KeyboardPanel? panel = KeyboardPanel.computer;
    QuickAction? action;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
      resizeToAvoidBottomInset: false,
      body: StatefulBuilder(builder: (context, update) {
        final right = panel != KeyboardPanel.system;
        return Flex(
            direction: right ? Axis.horizontal : Axis.vertical,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              SizedBox(
                  width: right ? (panel == null ? 60 : 300) : null,
                  child: IosSessionKeyboard(
                    panel: panel,
                    onRight: right,
                    pinned: true,
                    onPin: () {},
                    canSend: () => allowed,
                    input: input,
                    shortcuts: book,
                    onPanel: (next) => update(() => panel = next),
                    onChord: input.sent.add,
                    onPrompt: input.sent.add,
                    peerPlatform: 'Windows',
                    isMac: false,
                    extended: true,
                    voice: VoiceHold(
                        start: () => action = QuickAction.voice,
                        move: (_) {},
                        release: () {},
                        cancel: () {}),
                    onAction: (next, _) => action = next,
                  )),
            ]);
      }),
    )));
    final keys = find.byType(IosSessionKeyboard);
    expect(t.getRect(keys), const Rect.fromLTWH(367, 0, 300, 320));
    await t.tap(find.byTooltip('Tab'));
    await t.tap(find.text('A'));
    expect(input.sent, ['VK_TAB', 'a']);
    allowed = false;
    await t.tap(find.byTooltip('Tab'));
    await t.longPress(find.byTooltip('Hold to talk'));
    expect(input.sent, hasLength(2));
    expect(action, isNull);
    allowed = true;
    await t.tap(find.byTooltip('Hold to talk'));
    expect(action, isNull);
    await t.longPress(find.byTooltip('Hold to talk'));
    expect(action, QuickAction.voice);
    await t.tap(find.text('Fn'));
    await t.pumpAndSettle();
    expect(find.text('F12').hitTestable(), findsOneWidget);
    expect(find.text('Enter').hitTestable(), findsOneWidget);
    await t.tap(find.text('Shortcuts'));
    await t.pumpAndSettle();
    expect(find.text('Common'), findsOneWidget);
    await t.tap(find.text('PC keyboard'));
    await t.pumpAndSettle();
    expect(panel, KeyboardPanel.computer);
    await t.tap(find.text('System keyboard'));
    t.view.viewInsets = const FakeViewPadding(bottom: 150);
    await t.pump();
    expect(t.getRect(keys), const Rect.fromLTWH(0, 126, 667, 194));
    expect(find.text('F12'), findsNothing);
    await t.tap(find.text('PC keyboard'));
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.keyboard_hide_outlined));
    await t.pumpAndSettle();
    expect(t.getSize(keys).width, 60);
    await t.tap(find.byIcon(Icons.keyboard_outlined));
    await t.pumpAndSettle();
    expect(panel, KeyboardPanel.computer);
    expect(t.takeException(), isNull);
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
    final id = find.byType(EditableText).first;
    await tester.tap(id);
    await tester.pumpAndSettle();
    await tester.enterText(id, '123456789');
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(id).controller.text, '123 456 789');
    final controller = tester.widget<EditableText>(id).controller;
    const selection = TextSelection(baseOffset: 0, extentOffset: 3);
    controller.selection = selection;
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    expect(controller.selection, selection);
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(controller.selection, selection);
    expect(find.byType(AutocompletePeerTile), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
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
    final themeRow = find.text('Theme');
    await tester.drag(find.text('ID/Relay Server'), const Offset(0, -250));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Language'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(themeRow).dy,
        greaterThan(tester.getTopLeft(find.text('General')).dy));
    expect(tester.getTopLeft(themeRow).dy,
        lessThan(tester.getTopLeft(find.text('Language')).dy));
    expect(find.text('Dark'), findsNothing);
    await tester.tap(themeRow);
    await tester.pumpAndSettle();
    expect(find.text('Dark').hitTestable(), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Dark'), findsNothing);
    for (final mode in [ThemeMode.dark, ThemeMode.light, ThemeMode.system]) {
      final name = switch (mode) {
        ThemeMode.dark => 'Dark',
        ThemeMode.light => 'Light',
        ThemeMode.system => 'Follow System',
      };
      await tester.tap(themeRow);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, name));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text(name), findsOneWidget);
      expect(MyTheme.getThemeModePreference(), mode);
      expect(Theme.of(tester.element(find.text('Theme'))).brightness,
          mode == ThemeMode.dark ? Brightness.dark : Brightness.light);
    }
    final pip = find.byIcon(Icons.picture_in_picture_alt_outlined);
    final toggle = find.descendant(
        of: find.ancestor(of: pip, matching: find.byType(Row)).first,
        matching: find.byType(CupertinoSwitch));
    await tester.ensureVisible(pip);
    await tester.pumpAndSettle();
    expect(tester.widget<CupertinoSwitch>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(SessionActions(api.local[SessionActions.option]!).autoPip, isFalse);
    await tester.ensureVisible(find.text('Hide after'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hide after'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15 s'));
    await tester.pumpAndSettle();
    final dockSwitch = find.descendant(
        of: find
            .ancestor(
                of: find.byIcon(Icons.dock_rounded), matching: find.byType(Row))
            .first,
        matching: find.byType(CupertinoSwitch));
    await tester.tap(dockSwitch);
    await tester.pumpAndSettle();
    final stored = SessionActions(api.local[SessionActions.option]!);
    expect(stored.dockSeconds, 15);
    expect(stored.dockAutoHide, isFalse);
    expect(stored.autoPip, isFalse);
    expect(find.text('Hide after'), findsNothing);
    final transparency = find.text('Dock background transparency');
    await tester.ensureVisible(transparency);
    await tester.pumpAndSettle();
    expect(find.text('40%'), findsOneWidget);
    await tester.tap(transparency);
    await tester.pumpAndSettle();
    final preview = find.byType(SessionDock);
    expect(tester.widget<SessionDock>(preview).backgroundTransparency, 40);
    await tester.drag(find.byType(Slider), const Offset(240, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<SessionDock>(preview).backgroundTransparency, 80);
    expect(find.text('80%'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final updated = SessionActions(api.local[SessionActions.option]!);
    expect(updated.dockTransparency, 80);
    expect(updated.dockAutoHide, isFalse);
    expect(updated.dockSeconds, 15);
    expect(find.text('80%'), findsOneWidget);
    await tester.ensureVisible(find.text('P2P'));
    await tester.pumpAndSettle();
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
    // iOS edge back goes one level and preserves the parent settings.
    await tester.dragFrom(const Offset(2, 370), const Offset(320, 0));
    await tester.pumpAndSettle();
    expect(find.text('Keyboard shortcuts'), findsOneWidget);
    expect(tester.widget<CupertinoSwitch>(toggle).value, isFalse);
    await tester.tap(find.text('Display Settings'));
    await tester.pumpAndSettle();
    final display = tester.element(find.text('Default View Style'));
    expect(Theme.of(display).appBarTheme.backgroundColor, iosPaper(display));
    expect(Theme.of(display).appBarTheme.foregroundColor, iosInk(display));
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
    await tester.dragFrom(const Offset(345, 280), const Offset(-240, 0));
    await tester.pumpAndSettle();
    expect(find.text('Build Date'), findsNothing);
    expect(find.text('About').hitTestable(), findsOneWidget);
    await tester.dragFrom(const Offset(355, 300), const Offset(-45, 0));
    await tester.pumpAndSettle();
    expect(find.text('About').hitTestable(), findsOneWidget);
    await tester.dragFrom(const Offset(2, 320), const Offset(320, 0));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    expect(find.text('Discovered'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(345, 280), const Offset(-255, 0));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
