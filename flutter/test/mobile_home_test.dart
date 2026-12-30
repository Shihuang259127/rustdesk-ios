import 'package:flutter_hbb/common/widgets/peer_tab_page.dart' show PeerSearchBar;
import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/autocomplete.dart';
import 'package:flutter_hbb/common/widgets/peer_card.dart';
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
import 'package:flutter_hbb/models/peer_model.dart';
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
  testWidgets('custom keys, pins and Dock survive beyond the old caps', (t) async {
    platformFFI.setBindingForTesting(_OutgoingClient());
    final book = IosShortcuts();
    book.setPins('Windows', []);
    for (final key in 'ABCDEFGHIJKLMNOPQRST'.split('')) {
      expect(book.save(from: 'Windows', platform: 'Windows', name: 'Key $key',
          chord: 'Ctrl + $key', pin: true, zh: false), isNull);
    }
    final ids = book.pins('Windows');
    expect(ids, hasLength(20));
    book.setDock('Windows', [...ids, ids.first]);
    final restored = IosShortcuts(book.encode());
    expect(restored.dock('Windows'), [...ids, '@more']);
    expect(restored.pins('Windows'), ids);
    await t.pumpWidget(const MaterialApp(home: Scaffold()));
    final items = restored.items(t.element(find.byType(Scaffold)), 'Windows',
        sas: false);
    expect(items.where((item) => ids.contains(item.id)), hasLength(20));
  });

  for (final vertical in [false, true]) {
    testWidgets('overflow Dock scrolls to the last action (vertical $vertical)',
        (t) async {
      var tapped = -1;
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(
        width: 320,
        height: 320,
        child: SessionDock(
          vertical: vertical,
          onHide: (_) => fail('scroll should not hide the Dock'),
          autoHideSeconds: 0,
          microphoneIndex: 2,
          microphone: VoiceHold(start: () {}, move: (_) {},
              cancel: () {}, release: () {}),
          actions: [
            for (final i in List.generate(20, (i) => i))
              (icon: null, label: 'K$i', onTap: () { tapped = i; }),
          ],
        ),
      ))));
      await t.pumpAndSettle();
      expect(find.text('K19').hitTestable(), findsNothing);
      await t.drag(find.text('K0'), vertical
          ? const Offset(0, -1100) : const Offset(-1100, 0));
      await t.pumpAndSettle();
      await t.tap(find.text('K19'));
      expect(tapped, 19);
    });
  }

  testWidgets('remote shortcut leaves a composing local draft focused', (t) async {
    final draft = TextEditingController();
    addTearDown(draft.dispose);
    final sent = <String>[];
    await t.pumpWidget(MaterialApp(home: Scaffold(body: DictationSheet(
      ios: true,
      focusKeyboard: true,
      controller: draft,
      remoteKeys: RemoteShortcutStrip(
        buttons: const [IosShortcut('Tab', 'Tab', 'Tab', 1)],
        ink: Colors.white,
        execute: (item) => sent.add(item.chord),
      ),
    ))));
    await t.pumpAndSettle();
    const value = TextEditingValue(text: 'draft',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 0, end: 5));
    t.testTextInput.updateEditingValue(value);
    await t.pump();
    await t.tap(find.text('Tab'));
    await t.pumpAndSettle();
    expect(sent, ['Tab']);
    expect(draft.value, value);
    expect(t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
        isTrue);
  });

  testWidgets('More stays usable as the only Dock action without input',
      (tester) async {
    platformFFI.setBindingForTesting(_OutgoingClient());
    var exits = 0;
    for (final local in [true, false]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Builder(builder: (context) => SessionDock(
          onPositionChanged: (_) {},
          actions: [
            (icon: Icons.more_horiz, label: 'More', onTap: () {
              showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (sheet) => SessionMorePanel(
                  inputBlocked: true,
                  viewOnly: local,
                  onLeaveViewOnly: local ? () => exits++ : null,
                  controls: const [],
                  tools: const [],
                  autoPip: false,
                  onPip: () {},
                  onHideToolbar: () {},
                  onDisconnect: () => Navigator.pop(sheet),
                  onClose: () => Navigator.pop(sheet),
                ),
              );
            }),
          ],
        ))),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.more_horiz));
      await tester.pumpAndSettle();
      final status = find.text(local ? 'Switch to control mode' : 'Remote input unavailable');
      expect(status.hitTestable(), findsOneWidget);
      await tester.tap(status);
      expect(exits, 1);
      await tester.tap(find.text('Disconnect'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Dock settings hide voice, reorder, add a custom key and reset',
      (t) async {
    platformFFI.setBindingForTesting(_OutgoingClient());
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    final book = IosShortcuts();
    book.save(
        from: 'Windows',
        platform: 'Windows',
        name: 'Build',
        chord: 'Ctrl + B',
        pin: false,
        zh: false);
    await t.pumpWidget(MaterialApp(home: DockLayoutSettings(book: book)));
    await t.pumpAndSettle();
    expect(book.dock('Windows'), IosShortcuts.defaultDock);
    await t.tap(find.descendant(
        of: find.byKey(const ValueKey('@voice')),
        matching: find.byTooltip('Remove')));
    await t.pumpAndSettle();
    expect(find.byTooltip('Hold to talk'), findsNothing);
    final add = find.byTooltip('Add').first;
    if (add.hitTestable().evaluate().isEmpty) await t.ensureVisible(add);
    await t.pumpAndSettle();
    await t.tap(add);
    await t.pumpAndSettle();
    final custom =
        book.dock('Windows').firstWhere((id) => id.startsWith('custom-'));
    expect(book.pins('Windows'), isNot(contains(custom)));
    final handle = find.byType(ReorderableDragStartListener).first;
    await t.ensureVisible(handle);
    await t.pumpAndSettle();
    await t.drag(handle, const Offset(0, 122));
    await t.pumpAndSettle();
    expect(book.dock('Windows').first, 'Enter');
    final restored = IosShortcuts(book.encode());
    expect(restored.dock('Windows'), book.dock('Windows'));
    expect(restored.dock('Mac OS'), IosShortcuts.defaultDock);
    restored.remove('Windows', custom);
    expect(restored.dock('Windows'), isNot(contains(custom)));
    restored.setDock('Windows', ['Tab', 'Tab']);
    expect(restored.dock('Windows'), ['Tab', '@more']);
    await t.tap(find.text('Reset'));
    await t.pumpAndSettle();
    expect(book.dock('Windows'), IosShortcuts.defaultDock);
    final dockContext = t.element(find.byType(DockLayoutSettings));
    expect(
        dockItems(dockContext, book, 'Windows',
            keyboard: true, canSend: true, sas: false),
        contains('@unlock'));
    expect(
        dockItems(dockContext, book, 'Mac OS',
            keyboard: true, canSend: true, sas: false),
        isNot(contains('@unlock')));
    expect(
        dockItems(t.element(find.byType(DockLayoutSettings)), book, 'Windows',
                keyboard: false, canSend: false, sas: false)
            .keys,
        ['@more']);
  });

  testWidgets(
      'Dock microphone follows the first and last slots in both orientations',
      (t) async {
    var starts = 0, taps = 0;
    for (final vertical in [false, true]) {
      for (final index in [0, 2]) {
        await t.pumpWidget(MaterialApp(
            home: Scaffold(
                body: SessionDock(
                    vertical: vertical,
                    microphoneIndex: index,
                    autoHideSeconds: 0,
                    microphone: VoiceHold(
                        start: () => starts++,
                        release: () {},
                        cancel: () {},
                        move: (_) {}),
                    actions: [
              (icon: Icons.keyboard, label: 'Keys', onTap: () => taps++),
              (icon: Icons.more_horiz, label: 'More', onTap: () => taps++)
            ]))));
        await t.pumpAndSettle();
        final mic = find.byTooltip('Hold to talk');
        double axis(Finder f) =>
            vertical ? t.getCenter(f).dy : t.getCenter(f).dx;
        expect(
            axis(mic),
            index == 0
                ? lessThan(axis(find.byTooltip('Keys')))
                : greaterThan(axis(find.byTooltip('More'))));
        await t.longPress(mic);
        await t.tap(find.byTooltip('Keys'));
        await t.tap(find.byTooltip('More'));
      }
    }
    expect(starts, 4);
    expect(taps, 8);
  });

  for (final size in [const Size(440, 956), const Size(568, 320)]) {
    testWidgets('Disconnect stays reachable while More scrolls at $size',
        (tester) async {
      platformFFI.setBindingForTesting(_OutgoingClient());
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.view.padding = const FakeViewPadding(bottom: 34);
      addTearDown(tester.view.reset);
      var disconnected = 0;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SessionMorePanel(
        unlock: const ListTile(title: Text('Unlock PC')),
        onDisplay: () {},
        onWatch: () {},
        onController: () {},
        onMouse: () {},
        controls: const [Text('Lock PC')],
        tools: const [Text('Chat')],
        autoPip: false,
        onPip: () {},
        onHideToolbar: () {},
        onDisconnect: () => disconnected++,
        onClose: () {},
      ))));
      final exit = find.text('Disconnect').hitTestable();
      expect(exit, findsOneWidget);
      final origin = tester.getCenter(exit);
      expect(tester.getBottomLeft(exit).dy, lessThan(size.height - 34));
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -550));
      await tester.pumpAndSettle();
      expect(find.text('Hide Toolbar'), findsNothing);
      expect(find.byIcon(Icons.picture_in_picture_alt_outlined).hitTestable(),
          findsOneWidget);
      expect(tester.getCenter(exit), origin);
      await tester.tap(exit);
      expect(disconnected, 1);
    });
  }

  testWidgets('collapsed Dock choice and orientation positions stay on this device',
      (t) async {
    final book = IosShortcuts();
    await t.pumpWidget(MaterialApp(home: DockLayoutSettings(book: book)));
    expect(book.collapsedVoice, isFalse);
    await t.tap(find.text('Voice'));
    await t.pumpAndSettle();
    await t.tap(find.text('Collapsed position'));
    await t.pumpAndSettle();
    await t.tap(find.text('Follow Dock').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Left').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Follow Dock').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Bottom').last);
    await t.pumpAndSettle();
    final restored = IosShortcuts(book.encode());
    expect(restored.collapsedVoice, isTrue);
    expect(restored.collapsedPositions[Orientation.portrait]?.edge, AxisDirection.left);
    expect(restored.collapsedPositions[Orientation.landscape]?.edge, AxisDirection.down);
    expect(restored.dock('Windows'), IosShortcuts.defaultDock);
    await t.tap(find.text('Reset'));
    await t.pumpAndSettle();
    expect(book.collapsedVoice, isFalse);
    expect(book.collapsedPositions, isEmpty);
  });

  testWidgets('More restores scroll after a subpage or a settings overlay',
      (tester) async {
    platformFFI.setBindingForTesting(_OutgoingClient());
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(568, 320);
    addTearDown(tester.view.reset);
    final history = PageStorageBucket();
    Widget menu() => MaterialApp(
        home: Scaffold(
            body: PageStorage(
                bucket: history,
                child: SessionMorePanel(
                  onDisplay: () {},
                  onMouse: () {},
                  controls: const [Text('Lock PC')],
                  tools: const [Text('Chat')],
                  autoPip: true,
                  onPip: () {},
                  onHideToolbar: () {},
                  onDisconnect: () {},
                  onClose: () {},
                ))));
    await tester.pumpWidget(menu());
    final tools = find.text('Session tools');
    await tester.ensureVisible(tools);
    await tester.pumpAndSettle();
    double offset() =>
        tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;
    final saved = offset();
    expect(saved, greaterThan(0));
    await tester.tap(tools);
    await tester.pumpAndSettle();
    expect(offset(), 0);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(offset(), saved);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(menu());
    await tester.pumpAndSettle();
    expect(offset(), saved);
  });

  for (final automatic in [true, false]) {
    testWidgets('More offers manual PiP once with auto PiP $automatic',
        (tester) async {
      platformFFI.setBindingForTesting(_OutgoingClient());
      var opened = 0;
      var display = 0, mouse = 0, hidden = 0;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SessionMorePanel(
        onDisplay: () => display++,
        onMouse: () => mouse++,
        controls: const [Text('Lock PC')],
        tools: const [Text('Chat'), Text('Note')],
        autoPip: automatic,
        onPip: () => opened++,
        onHideToolbar: () => hidden++,
        onDisconnect: () {},
        onClose: () {},
      ))));
      await tester.tap(find.text('Display'));
      await tester.tap(find.text('Mouse mode'));
      expect([display, mouse], [1, 1]);
      final pip = find.byIcon(Icons.picture_in_picture_alt_outlined);
      expect(find.text('Hide Toolbar'), findsNothing);
      expect(find.text('Chat'), findsNothing);
      expect(find.text('Disconnect'), findsOneWidget);
      expect(pip, automatic ? findsNothing : findsOneWidget);
      if (!automatic) await tester.tap(pip);
      await tester.tap(find.text('Session tools'));
      await tester.pumpAndSettle();
      expect(find.text('Chat'), findsOneWidget);
      expect(find.text('Note'), findsOneWidget);
      await tester.tap(find.text('Hide Toolbar'));
      expect(hidden, 1);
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

  testWidgets('iOS delta refills replace the restored voice draft only', (t) async {
    var remote = '';
    final editor = IosRemoteTextController((n, text) {
      remote = remote.substring(0, remote.length - n) + text;
    });
    final focus = FocusNode();
    addTearDown(focus.dispose);
    addTearDown(editor.dispose);
    await t.pumpWidget(MaterialApp(
        home: IosRemoteEditor(controller: editor, focusNode: focus)));
    focus.requestFocus();
    await t.pump();
    final client = t.state<EditableTextState>(find.byType(IosRemoteEditor))
        as DeltaTextInputClient;
    final marker = editor.text;
    TextEditingDelta insert(String old, String text) => TextEditingDeltaInsertion(
        oldText: old, textInserted: text, insertionOffset: old.length,
        selection: TextSelection.collapsed(offset: old.length + text.length),
        composing: TextRange.empty);
    const draft = '好像还是会会重复收收';
    const revised = '好像还是会重复收入';
    for (final batch in [false, true]) {
      for (final prefix in [marker, '', '${marker}前文']) {
        editor.reset();
        remote = '';
        client.updateEditingValueWithDeltas([insert(marker, prefix.endsWith('前文') ? '前文$draft' : draft)]);
        final clear = TextEditingDeltaDeletion(
            oldText: editor.text,
            deletedRange: TextRange(start: prefix.length, end: editor.text.length),
            selection: TextSelection.collapsed(offset: prefix.length),
            composing: TextRange.empty);
        final refill = insert(prefix, '$draft$revised');
        if (batch) {
          client.updateEditingValueWithDeltas([clear, refill]);
        } else {
          client.updateEditingValueWithDeltas([clear]);
          client.updateEditingValueWithDeltas([refill]);
        }
        final expected = prefix.replaceFirst(marker, '') + revised;
        expect(remote, expected);
        expect(editor.text.replaceFirst(marker, ''), expected);
        client.updateEditingValueWithDeltas([insert(editor.text, '好好看看')]);
        expect(remote, '${expected}好好看看');
      }
    }
  });

  testWidgets('iOS platform edit ranges replace long dictation across pauses',
      (tester) async {
    final edits = <(int, String)>[];
    final editor = IosRemoteTextController((n, s) => edits.add((n, s)));
    final focus = FocusNode();
    addTearDown(focus.dispose);
    addTearDown(editor.dispose);
    await tester.pumpWidget(MaterialApp(
        home: IosRemoteEditor(controller: editor, focusNode: focus)));
    focus.requestFocus();
    await tester.pump();
    expect(tester.testTextInput.setClientArgs!['enableDeltaModel'], true);
    final client = tester.state<EditableTextState>(find.byType(IosRemoteEditor))
        as DeltaTextInputClient;
    final marker = editor.text;
    TextEditingDelta insert(String old, String text) => TextEditingDeltaInsertion(
        oldText: old, textInserted: text, insertionOffset: old.length,
        selection: TextSelection.collapsed(offset: old.length + text.length),
        composing: TextRange.empty);
    TextEditingDelta clear(String old) => TextEditingDeltaDeletion(
        oldText: old, deletedRange: TextRange(start: 0, end: old.length),
        selection: const TextSelection.collapsed(offset: 0),
        composing: TextRange.empty);
    const draft = '不信还还还是没没行，还是没有解决决，我先先微信输入法这个问题';
    const finalText = '不行，还是没有解决微信输入法这个问题。';
    client.updateEditingValueWithDeltas([insert(marker, draft)]);
    expect(edits, [(0, draft)]);
    await tester.pump(const Duration(seconds: 2));
    client.updateEditingValueWithDeltas([clear(editor.text), insert('', finalText)]);
    expect(edits.last, (draft.length - 1, finalText.substring(1)));
    client.updateEditingValueWithDeltas([clear(editor.text)]);
    await tester.pump(const Duration(seconds: 2));
    client.updateEditingValueWithDeltas([insert('', '完全改写')]);
    expect(edits.skip(2), [(finalText.length, ''), (0, '完全改写')]);
    final old = editor.text;
    client.updateEditingValueWithDeltas([TextEditingDeltaReplacement(
        oldText: old, replacedRange: TextRange(start: 0, end: old.length),
        replacementText: '好好👩‍💻', selection: const TextSelection.collapsed(offset: 7),
        composing: TextRange.empty)]);
    expect(edits.last, (4, '好好👩‍💻'));
    client.updateEditingValueWithDeltas([insert(editor.text, '好好👩‍💻')]);
    expect(edits.last, (0, '好好👩‍💻'));
    final stale = clear(editor.text);
    editor.reset();
    client.updateEditingValueWithDeltas([stale]);
    expect(edits.length, 6);

    // Exercise the actual platform channel, including a range-only commit.
    Future<void> update(String old, int start, int end, String text,
        {bool marked = false}) async {
      final length = old.length + text.length - (end - start);
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          SystemChannels.textInput.name,
          SystemChannels.textInput.codec.encodeMethodCall(MethodCall(
              'TextInputClient.updateEditingStateWithDeltas', [
            -1,
            {
              'deltas': [
                {
                  'oldText': old, 'deltaStart': start, 'deltaEnd': end,
                  'deltaText': text, 'selectionBase': length,
                  'selectionExtent': length, 'selectionIsDirectional': false,
                  'selectionAffinity': 'TextAffinity.downstream',
                  'composingBase': marked ? 1 : -1,
                  'composingExtent': marked ? length : -1,
                }
              ]
            }
          ])), (_) {});
    }
    await update(marker, 1, 1, 'ni', marked: true);
    await update(editor.text, 1, 3, '你', marked: true);
    expect(edits.length, 6);
    await update(editor.text, -1, -1, '');
    expect(edits.last, (0, '你'));
    await update(editor.text, 2, 2, '\n');
    await update(marker + '你\n', 3, 3, '下一行');
    expect(edits.skip(7), [(0, '\n'), (0, '下一行')]);
    client.updateEditingValueWithDeltas([clear(editor.text)]);
    expect(edits.length, 9);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('iOS IME buffer replacement does not replay dictated text',
      (tester) async {
    final edits = <(int, String)>[];
    final editor = IosRemoteTextController((n, s) => edits.add((n, s)));
    addTearDown(editor.dispose);
    final marker = editor.text;
    editor.text = marker + '没事就现在这样';
    editor.text = '';
    await tester.pump(const Duration(milliseconds: 25));
    editor.text = '没事就现在这样吧';
    editor.text = '';
    editor.text = marker + '没事就现在这样吧';
    editor.text = marker + '没事就现在这样吧好好';
    expect(edits, [(0, '没事就现在这样'), (0, '吧'), (0, '好好')]);

    editor.text = '';
    editor.reset();
    editor.text = marker + '没事就现在这样吧好好';
    expect(edits.last, (0, '没事就现在这样吧好好'));
    editor.text = '';
    await tester.pump(const Duration(seconds: 1));
    editor.text = marker + '没事就现在这样吧好好';
    expect(edits.length, 5);
  });

  testWidgets('iOS voice revisions after clear only replace the changed tail',
      (tester) async {
    final edits = <(int, String)>[];
    final editor = IosRemoteTextController((n, s) => edits.add((n, s)));
    addTearDown(editor.dispose);
    final marker = editor.text;
    const head = '还有这个微信语音输入法的问题，怎么又出现这个';
    editor.text = marker + head + '个个问题题';
    final generation = editor.generation;
    editor.text = '';
    await tester.pump(const Duration(milliseconds: 450));
    editor.value = TextEditingValue(
        text: marker + head + '问题',
        composing: TextRange(start: marker.length + head.length,
            end: marker.length + head.length + 2));
    expect(edits.length, 1);
    editor.text = marker + head + '问题了';
    expect(edits.last, (5, '问题了'));
    expect(editor.generation, generation);
    editor.text = '';
    editor.text = head + '问题了';
    expect(edits.length, 2);
    editor.text = head + '问题了好好看看';
    expect(edits.last, (0, '好好看看'));
    editor.reset();
    expect(editor.generation, isNot(generation));
  });

  testWidgets('iOS short dictation replaces a repeated syllable after clear',
      (tester) async {
    final edits = <(int, String)>[];
    final editor = IosRemoteTextController((n, s) => edits.add((n, s)));
    addTearDown(editor.dispose);
    final marker = editor.text;
    editor.text = marker + '好像还是会会重复收收';
    editor.text = '';
    editor.text = '好像还是会重复收入';
    expect(edits, [(0, '好像还是会会重复收收'), (5, '重复收入')]);
    editor.text = '好像还是会重复收入好好看看';
    expect(edits.last, (0, '好好看看'));
    editor.text = '';
    editor.text = '好像还是会下雨';
    expect(edits.last, (0, '好像还是会下雨'));
  });

  testWidgets('iOS short dictation retains context while marked text settles',
      (tester) async {
    final edits = <(int, String)>[];
    final editor = IosRemoteTextController((n, s) => edits.add((n, s)));
    addTearDown(editor.dispose);
    editor.text = '好像还是会会重复收收';
    editor.text = '';
    editor.value = const TextEditingValue(
        text: '好像还是会重复', composing: TextRange(start: 0, end: 7));
    await tester.pump(const Duration(seconds: 1));
    editor.text = '好像还是会重复输入';
    expect(edits, [(0, '好像还是会会重复收收'), (5, '重复输入')]);
  });

  testWidgets('iOS short dictation handles a restored draft plus its revision',
      (tester) async {
    const draft = '好像还是会会重复收收';
    const revised = '好像还是会重复收入';
    for (final restored in ['', '好像还是', draft]) {
      var remote = '';
      final editor = IosRemoteTextController((count, text) {
        remote = remote.substring(0, remote.length - count) + text;
      });
      addTearDown(editor.dispose);
      final marker = editor.text;
      editor.text = '$marker$draft';
      editor.text = marker;
      if (restored.isNotEmpty) editor.text = '$marker$restored';
      editor.text = '$marker$draft$revised';
      expect(remote, revised);
      expect(editor.text, '$marker$revised');
      editor.text = '${editor.text}好好看看';
      expect(remote, '${revised}好好看看');
      editor.text = '${editor.text}$draft';
      for (var j = 0; j < draft.length; j++) {
        editor.text = editor.text.substring(0, editor.text.length - 1);
      }
      editor.text = '${editor.text}$draft$revised';
      expect(remote, '${revised}好好看看$revised');
      editor.reset();
      editor.text = '$marker$draft$revised';
      expect(remote, '${revised}好好看看$revised$draft$revised');
    }
  });

  testWidgets('iOS preserves deliberate repeats outside a draft revision',
      (tester) async {
    final edits = <(int, String)>[];
    final editor = IosRemoteTextController((n, s) => edits.add((n, s)));
    addTearDown(editor.dispose);
    final marker = editor.text;
    const draft = '好像还是会会重复收收';
    const revised = '好像还是会重复收入';
    editor.text = '$marker$draft';
    editor.text = marker;
    await tester.pump(const Duration(seconds: 1));
    editor.text = '$marker$draft$revised';
    expect(edits.last, (0, '$draft$revised'));
    editor.text = marker;
    editor.text = '$marker$draft$revised$draft$revised';
    expect(edits.last, (0, '$draft$revised$draft$revised'));
  });

  testWidgets('iOS rebuilds a cleared transcript in chunks without replay',
      (tester) async {
    final edits = <(int, String)>[];
    final editor = IosRemoteTextController((n, s) => edits.add((n, s)));
    addTearDown(editor.dispose);
    const first = '回看一下这个语音输入是怎么回事';
    const draft = '$first，为什么老老';
    editor.text = editor.text + draft;
    editor.text = '';
    editor.text = '回看';
    await tester.pump(const Duration(milliseconds: 100));
    editor.text = first;
    expect(edits, [(0, draft)]);
    editor.text = '$first，为什么老是重复输入';
    expect(edits.last, (1, '是重复输入'));
    editor.text = '';
    editor.text = '回看';
    editor.text = '回看视频';
    expect(edits.last, (0, '回看视频'));
    editor.text = '';
    editor.text = '回看';
    await tester.pump(const Duration(seconds: 1));
    expect(edits.last, (0, '回看'));
    editor.text = '';
    editor.text = '回';
    editor.reset();
    await tester.pump(const Duration(seconds: 1));
    expect(edits.length, 4);
  });

  testWidgets('iOS separate phrases after a clear do not erase earlier text',
      (tester) async {
    final edits = <(int, String)>[];
    final editor = IosRemoteTextController((n, s) => edits.add((n, s)));
    addTearDown(editor.dispose);
    editor.text = '刚才看到的内容\n';
    editor.text = '';
    editor.text = '刚才看到的内容改了';
    editor.text = '';
    editor.text = '刚才还有个问题';
    expect(edits, [(0, '刚才看到的内容\n'), (0, '刚才看到的内容改了'), (0, '刚才还有个问题')]);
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

  testWidgets('layout settings preview edits both orientations locally',
      (t) async {
    platformFFI.setBindingForTesting(_OutgoingClient());
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    final book = IosShortcuts()..showOnDesktop('Windows', 'Esc', true);
    await t.pumpWidget(MaterialApp(
        home: CanvasLayoutSettings(
            book: book,
            platform: 'Windows',
            sas: false,
            showLock: true,
            showFit: true)));
    final esc = find.text('Esc');
    Future<void> moveRight() async {
      final area = t.getRect(find.byType(CanvasQuickButtons));
      final gesture = await t.startGesture(t.getCenter(esc));
      await t.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(area.centerRight - const Offset(24, 0));
      await t.pump();
      await gesture.up();
      await t.pumpAndSettle();
      expect(t.getCenter(esc).dx, greaterThan(area.center.dx));
    }

    await moveRight();
    await t.tap(find.text('Landscape'));
    await t.pumpAndSettle();
    expect(t.getCenter(esc).dx,
        lessThan(t.getCenter(find.byType(CanvasQuickButtons)).dx));
    await moveRight();
    for (final orientation in Orientation.values) {
      expect(book.layout('Windows', orientation)['Esc']!.dx, 1);
    }
    await t.tap(find.text('Reset'));
    await t.pumpAndSettle();
    for (final orientation in Orientation.values) {
      expect(book.layout('Windows', orientation), isEmpty);
    }
    expect(book.desktop('Windows'), {'Esc'});
    expect(t.takeException(), isNull);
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
    expect(book.desktop('Windows'), isEmpty);
    await t.tap(find.byTooltip('Show on desktop').first);
    await t.pumpAndSettle();
    expect(book.desktop('Windows'), {'Esc'});
    expect(book.desktop('Mac OS'), isEmpty);
    await t.tap(find.byTooltip('Hide on desktop').first);
    await t.pumpAndSettle();
    expect(book.desktop('Windows'), isEmpty);
    await t.tap(find.byTooltip('Move up').at(1));
    await t.pumpAndSettle();
    expect(book.pins('Windows').first, 'Tab');
    await t.tap(find.text('Remove').first);
    await t.pumpAndSettle();
    expect(book.pins('Windows').contains('Tab'), isFalse);
    await t.ensureVisible(find.byTooltip('Add to toolbar').first);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Add to toolbar').first);
    await t.pumpAndSettle();
    expect(book.pins('Windows').last, 'cut');
    await t.tap(find.text('New'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), 'Save copy');
    await t.ensureVisible(find.byType(CupertinoSwitch).last);
    await t.pumpAndSettle();
    await t.tap(find.byType(CupertinoSwitch).last);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Shift'));
    await t.pumpAndSettle();
    await t.tap(find.text('Shift'));
    await t.pumpAndSettle();
    expect(find.text('Ctrl + Shift + S'), findsOneWidget);
    await t.tap(find.widgetWithText(TextButton, 'Save'));
    await t.pumpAndSettle();
    final stored = IosShortcuts(book.encode());
    final saved =
        stored.items(t.element(find.text('New')), 'Windows', sas: false).last;
    expect(saved.name, 'Save copy');
    expect(stored.desktop('Windows'), {saved.id});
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
    expect(stored.desktop('Windows'), {saved.id});
    stored.remove('Windows', saved.id);
    expect(stored.desktop('Windows'), isEmpty);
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
    expect(find.text('Direct'), findsNothing);
    expect(find.text('Edit'), findsNothing);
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

  testWidgets('local draft overlays the canvas across keyboard and rotation',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final draft = TextEditingController(text: '保留草稿');
    addTearDown(draft.dispose);
    const canvas = Key('remote-image');
    Widget page(bool editing) => MaterialApp(
        home: Scaffold(
            body: SessionViewport(
              draft: editing
                  ? DictationSheet(
                      ios: true, controller: draft, onSubmit: (_) async {})
                  : null,
              child: const ColoredBox(key: canvas, color: Colors.black),
            )));
    for (final size in const [Size(440, 494), Size(852, 132), Size(320, 230)]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(page(true));
      await tester.pumpAndSettle();
      final image = tester.getRect(find.byKey(canvas));
      expect(image.size, size);
      expect(image.contains(tester.getCenter(find.byType(TextField))), isTrue);
      expect(find.text('发送').hitTestable(), findsOneWidget);
      expect(find.text('仅输入').hitTestable(), findsOneWidget);
      expect(draft.text, '保留草稿');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(page(false));
      expect(tester.getSize(find.byKey(canvas)), size);
    }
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
    final peers = gFFI.recentPeersModel;
    peers.peers.add(Peer.fromJson({
      'id': '987654321',
      'platform': 'Windows',
      'alias': 'Test desktop',
    }));
    peers.notifyListeners();
    stateGlobal.isPortrait.value = false;
    for (final size in [
      const Size(844, 390),
      const Size(956, 440),
      const Size(736, 375),
      const Size(1194, 834),
      const Size(1366, 1024),
      const Size(850, 600),
      const Size(744, 600),
      const Size(568, 320)
    ]) {
      tester.view.physicalSize = size;
      final inset = size.height < 500 ? 44.0 : 0.0;
      tester.view.padding =
          FakeViewPadding(left: inset, right: inset, bottom: 20);
      await tester.pumpAndSettle();
      expect(controller.selection, selection);
      final picker = find.byIcon(Icons.unfold_more_rounded);
      final desktop = find.text('Test desktop');
      expect(desktop.hitTestable(), findsOneWidget);
      expect(find.byIcon(Icons.qr_code_scanner).hitTestable(), findsOneWidget);
      final settings = find.byIcon(Icons.settings_outlined);
      expect(settings.hitTestable(), findsOneWidget);
      if ((size.height >= 600 && size.width >= 850) ||
          (size.height < 500 && size.width >= 736)) {
        final recent = find.text('Recent sessions');
        expect(recent, findsOneWidget);
        expect(tester.getCenter(recent).dy, closeTo(tester.getCenter(id).dy, 5));
        expect(tester.getRect(find.byIcon(Icons.search_rounded)).bottom,
            lessThan(tester.getRect(id).top));
      }
      if (size.height >= 600 && size.width >= 850) {
        expect(picker, findsNothing);
        expect(
            tester.getRect(settings).right, lessThan(tester.getRect(id).left));
        if (size.width == 1194) {
          await tester.tap(find.byIcon(Icons.grid_view_rounded));
          await tester.pumpAndSettle();
          await tester.tap(find.byIcon(Icons.view_list_rounded).last);
          await tester.pumpAndSettle();
          expect(peerCardUiType.value, PeerUiType.list);
          expect(desktop.hitTestable(), findsOneWidget);
          peerCardUiType.value = PeerUiType.grid;
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Discovered'));
        await tester.pumpAndSettle();
        expect(find.text('Discovered'), findsOneWidget);
        await tester.tap(find.text('Recent sessions'));
        await tester.pumpAndSettle();
        expect(desktop.hitTestable(), findsOneWidget);
      } else if (size.height < 500 && size.width >= 736) {
        expect(picker, findsNothing);
        final connect = find.descendant(
            of: find.byType(ConnectionPanel), matching: find.byType(TextButton));
        expect(tester.getRect(connect).top, greaterThanOrEqualTo(18));
        expect(tester.getRect(settings).right, lessThan(tester.getRect(id).left));
        expect(tester.getRect(id).bottom, lessThan(tester.getRect(desktop).top));
        await tester.tap(find.text('Discovered'));
        await tester.pumpAndSettle();
        expect(desktop, findsNothing);
        await tester.tap(find.text('Recent sessions'));
        await tester.pumpAndSettle();
        expect(desktop.hitTestable(), findsOneWidget);
      } else {
        expect(picker.hitTestable(), findsOneWidget);
        expect(tester.getRect(id).bottom, lessThan(tester.getRect(picker).top));
        expect(tester.getRect(desktop).left, lessThan(size.width / 3));
      }
      expect(tester.getRect(id).left, greaterThan(inset));
      if (size.height < 500) {
        tester.view.viewInsets = const FakeViewPadding(bottom: 210);
        await tester.pumpAndSettle();
        expect(id.hitTestable(), findsOneWidget,
            reason: 'ID field at $size: ${tester.getRect(id)}');
        if (size.width >= 736) {
          final connect = find.descendant(
              of: find.byType(ConnectionPanel), matching: find.byType(TextButton));
          expect(connect.hitTestable(), findsOneWidget);
          expect(tester.getRect(connect).left, greaterThan(tester.getRect(id).right));
        }
        tester.view.resetViewInsets();
      }
    }
    tester.view.resetPadding();
    tester.view.physicalSize = const Size(1194, 834);
    tester.view.viewInsets = const FakeViewPadding(bottom: 385);
    await tester.pumpAndSettle();
    expect(id.hitTestable(), findsOneWidget);
    expect(find.byIcon(Icons.settings_outlined).hitTestable(), findsOneWidget);
    tester.view.resetViewInsets();
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(of: find.byType(PeerSearchBar), matching: find.byType(EditableText)),
        'not-a-match');
    await tester.pumpAndSettle();
    expect(find.text('Test desktop'), findsNothing);
    tester.view.physicalSize = const Size(744, 600);
    await tester.pumpAndSettle();
    expect(find.text('not-a-match'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('Test desktop').hitTestable(), findsOneWidget);
    peers.peers.clear();
    peers.notifyListeners();
    stateGlobal.isPortrait.value = true;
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
    expect(find.byType(Switch), findsNothing);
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
    stateGlobal.isPortrait.value = false;
    for (final size in [const Size(844, 390), const Size(1194, 834)]) {
      tester.view.physicalSize = size;
      tester.view.padding = const FakeViewPadding(left: 44, right: 44);
      await tester.pumpAndSettle();
      final settings = tester.getRect(find.byType(Scrollable).first);
      expect(settings.left, greaterThanOrEqualTo(44));
      expect(settings.right, lessThanOrEqualTo(size.width - 44));
    }
    tester.view.resetPadding();
    tester.view.physicalSize = const Size(390, 844);
    stateGlobal.isPortrait.value = true;
    await tester.pumpAndSettle();
    final themeRow = find.text('Theme');
    await tester.dragUntilVisible(find.text('Language'),
        find.byType(Scrollable).first, const Offset(0, -160));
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
    final modeTile = find.text('Edit on phone');
    await tester.ensureVisible(modeTile);
    await tester.pumpAndSettle();
    final modeSwitch = find.descendant(
        of: find.ancestor(of: modeTile, matching: find.byType(Row)).first,
        matching: find.byType(CupertinoSwitch));
    await tester.tap(modeSwitch);
    await tester.pumpAndSettle();
    expect(SessionActions(api.local[SessionActions.option]!).editLocally, isTrue);
    final padSettings = find.text('Windows controller');
    await tester.dragUntilVisible(padSettings,
        find.byType(Scrollable).first, const Offset(0, -100));
    await tester.pumpAndSettle();
    await tester.ensureVisible(padSettings);
    await tester.pumpAndSettle();
    await tester.tap(padSettings);
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNWidgets(2));
    await tester.drag(find.byType(Slider).first, const Offset(230, 0));
    await tester.tap(find.text('Natural scrolling'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final settings = SessionActions(api.local[SessionActions.option]!);
    expect(settings.pointerSpeed, 200);
    expect(settings.scrollSpeed, 100);
    expect(settings.naturalScroll, false);
    final layoutTile = find.text('Dock layout');
    await tester.ensureVisible(layoutTile);
    await tester.pumpAndSettle();
    await tester.tap(layoutTile);
    await tester.pumpAndSettle();
    expect(find.byType(DockLayoutSettings), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('@voice')),
        matching: find.byTooltip('Remove')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(IosShortcuts(api.local[IosShortcuts.option]!).dock('Windows'),
        isNot(contains('@voice')));
    await tester.tap(layoutTile);
    await tester.pumpAndSettle();
    expect(tester.widget<SessionDock>(find.byType(SessionDock)).microphone,
        isNull);
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(IosShortcuts(api.local[IosShortcuts.option]!).dock('Windows'),
        IosShortcuts.defaultDock);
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
    await tester.dragUntilVisible(find.text('P2P'),
        find.byType(Scrollable).first, const Offset(0, 180));
    await tester.pumpAndSettle();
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
    expect(find.text('View Mode'), findsNothing);
    await tester.tap(find.byIcon(Icons.arrow_back_ios));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Display Settings'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('About').hitTestable(), findsOneWidget);
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    expect(find.text('Privacy Statement'), findsOneWidget);
    await tester.tap(find.text('诊断日志'));
    await tester.pumpAndSettle();
    expect(find.text('上传到腾讯云'), findsOneWidget);
    expect(find.text('导出日志'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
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
