import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/pages/speech_settings_page.dart';
import 'package:flutter_hbb/mobile/widgets/session_actions.dart';

void main() {
  testWidgets('Apple stays available until Qwen is installed and selected',
      (t) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var installed = false;
    var enabled = false;
    messenger.setMockMethodCallHandler(remoteChannel, (call) async {
      if (call.method == 'speechSettings') {
        return {'folder': '/test/qwen', 'installed': installed, 'enabled': enabled};
      }
      expect(call.method, 'chooseQwen');
      enabled = call.arguments as bool;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(remoteChannel, null));
    Future<void> open() async {
      await t
          .pumpWidget(MaterialApp(home: SpeechSettingsPage(key: UniqueKey())));
      await t.pumpAndSettle();
    }

    await open();
    expect(find.textContaining('Download Qwen'), findsOneWidget);
    await t.tap(find.text('Qwen 0.6B'));
    expect(enabled, isFalse);
    installed = true;
    await open();
    expect(find.textContaining('Apple preview'), findsOneWidget);
    await t.tap(find.text('Qwen 0.6B'));
    await t.pumpAndSettle();
    expect(enabled, isTrue);
    await open();
    expect(
        t
            .widget<RadioListTile<bool>>(find.byType(RadioListTile<bool>).last)
            .groupValue,
        isTrue);
    await t.tap(find.text('Apple Speech'));
    await t.pumpAndSettle();
    expect(enabled, isFalse);
  });
}
