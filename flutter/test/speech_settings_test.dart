import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/pages/speech_settings_page.dart';
import 'package:flutter_hbb/mobile/widgets/session_actions.dart';

void main() {
  testWidgets('Offline models must be installed and all three choices persist',
      (t) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var installed = false;
    var selected = 'apple';
    var senseInstalled = false;
    var reject = false;
    messenger.setMockMethodCallHandler(remoteChannel, (call) async {
      if (call.method == 'speechSettings') {
        return {
          'selected': selected,
          'qwen': {'folder': '/test/qwen', 'installed': installed},
          'senseVoice': {'folder': '/test/sense', 'installed': senseInstalled},
        };
      }
      expect(call.method, 'chooseSpeech');
      if (reject) return false;
      selected = call.arguments as String;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(remoteChannel, null));
    Future<void> open() async {
      await t
          .pumpWidget(MaterialApp(home: SpeechSettingsPage(key: UniqueKey())));
      await t.pumpAndSettle();
    }

    await open();
    expect(find.byTooltip('Download Qwen'), findsOneWidget);
    await t.tap(find.text('Qwen 0.6B'));
    await t.pumpAndSettle();
    expect(find.text('Download and use Qwen?'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(selected, 'apple');
    expect(find.byTooltip('Download SenseVoice'), findsOneWidget);
    await t.tap(find.text('SenseVoice INT8'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(selected, 'apple');
    installed = true;
    await open();
    expect(find.text('Apple preview · Offline final'), findsOneWidget);
    await t.tap(find.text('Qwen 0.6B'));
    await t.pumpAndSettle();
    expect(selected, 'qwen');
    await open();
    expect(
        t
            .widget<RadioListTile<String>>(
                find.byType(RadioListTile<String>).first)
            .groupValue,
        'qwen');
    senseInstalled = true;
    await open();
    reject = true;
    await t.tap(find.text('SenseVoice INT8'));
    await t.pumpAndSettle();
    expect(selected, 'qwen');
    expect(
        t
            .widget<RadioListTile<String>>(
                find.byType(RadioListTile<String>).last)
            .groupValue,
        'qwen');
    reject = false;
    await t.tap(find.text('SenseVoice INT8'));
    await t.pumpAndSettle();
    expect(selected, 'senseVoice');
    await open();
    expect(
        t
            .widget<RadioListTile<String>>(
                find.byType(RadioListTile<String>).last)
            .groupValue,
        'senseVoice');
    expect(find.byTooltip('Delete Qwen model'), findsOneWidget);
    expect(find.byTooltip('Delete SenseVoice model'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline), findsNWidgets(2));
    await t.tap(find.byTooltip('Delete SenseVoice model'));
    await t.pumpAndSettle();
    expect(find.text('Dictation will use Apple Speech.'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(selected, 'senseVoice');
    await t.tap(find.text('Apple Speech'));
    await t.pumpAndSettle();
    expect(selected, 'apple');
  });
}
